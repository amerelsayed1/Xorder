import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/postgres/money_config_codec.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';

void main() {
  test('the platform authors the rates, and says so', () {
    final config = MoneyConfigCodec.toTaxConfig(const {
      'tax_rules': [
        {'id': 1, 'name': 'VAT', 'rate_bp': 1400, 'mode': 'exclusive'},
      ],
      'charges': [
        {
          'id': 1,
          'name': 'Service',
          'kind': 'percent',
          'rate_bp': 1000,
          'applies_to': {'order_types': ['dine_in']},
        },
      ],
    });

    expect(config.vatBp, 1400);
    expect(config.serviceBp, 1000);
    expect(config.serviceDineInOnly, isTrue);
    expect(config.source, TaxSource.server,
        reason: 'a receipt must be able to say the rates came from the server');
  });

  test('a tenant with no rules charges NOTHING, not the old default', () {
    // The bug this file exists to end: the till charged 12% service + 14% VAT
    // from device config while the platform charged none, so the customer paid
    // 27.68% more than the ledger recorded.
    final config = MoneyConfigCodec.toTaxConfig(const {
      'tax_rules': [],
      'charges': [],
      'tender_types': [
        {'id': 1, 'name': 'Cash'},
      ],
    });

    expect(config.serviceBp, 0);
    expect(config.vatBp, 0);
    expect(config.source, TaxSource.server);
  });

  test('an unscoped service charge applies to every order type', () {
    final config = MoneyConfigCodec.toTaxConfig(const {
      'charges': [
        {'kind': 'percent', 'rate_bp': 1200, 'applies_to': {'order_types': []}},
      ],
    });
    expect(config.serviceBp, 1200);
    expect(config.serviceDineInOnly, isFalse);
  });

  test('a float rate is refused rather than rounded into a bill', () {
    // Rates are basis points by contract. A float here is a violation, and
    // guessing what it meant is how a bill ends up a piastre wrong forever.
    final config = MoneyConfigCodec.toTaxConfig(const {
      'tax_rules': [
        {'rate_bp': 14.0},
      ],
    });
    expect(config.vatBp, 0);
  });

  test('garbage decodes to zero rates, never a throw', () {
    expect(MoneyConfigCodec.toTaxConfig(const {}).vatBp, 0);
    expect(
      MoneyConfigCodec.toTaxConfig(const {'tax_rules': 'nonsense'}).serviceBp,
      0,
    );
  });

  // ── Owner report 2026-12-27: both cloud sales refused with 422. ──────────
  // The platform marks inclusive VAT on the rule itself; the till read only a
  // payload-wide `tax_mode` the platform never sends, added 14% on top, and
  // the platform refused a payment larger than its own total.

  group('inclusive or on top', () {
    // The money block elmenzlawy's platform sent, verbatim in shape.
    const platform = {
      'tax_rules': [
        {
          'id': 2,
          'name': 'VAT',
          'rate_bp': 1400,
          'mode': 'inclusive',
          'applies_to': {
            'order_types': ['dine_in', 'takeaway', 'delivery', 'drive_thru'],
          },
        },
      ],
      'charges': [
        {
          'id': 2,
          'kind': 'percent',
          'rate_bp': 1200,
          'taxable': true,
          'applies_to': {
            'order_types': ['dine_in'],
          },
        },
      ],
    };

    test('the platform\'s inclusive rule is read as inclusive', () {
      final config = MoneyConfigCodec.toTaxConfig(platform);
      expect(config.taxMode, TaxMode.inclusive);
      expect(config.vatBp, 1400);
    });

    test('and the refused takeaway sale now totals what the platform '
        'priced it at, 1,595.00', () {
      final config = MoneyConfigCodec.toTaxConfig(platform);
      var ticket = Ticket(
        id: 'txn-7e14',
        orderType: OrderType.takeaway,
        taxConfig: config,
      );
      for (final (id, minor) in [
        (35, 4500),
        (31, 5000),
        (17, 34000),
        (18, 22000),
        (37, 94000),
      ]) {
        ticket = TicketEngine.addLine(
          ticket,
          Product(id: id, categoryId: 1, nameEn: 'P$id', price: Money(minor)),
        ).ticket!;
      }
      expect(ticket.totals.total.minor, 159500);
    });

    test('dine-in: the taxable service goes on, the VAT stays inside — '
        'the platform\'s 1,786.40 (PosPricingEngine: total = base + charges, '
        'inclusive tax extracted from both)', () {
      final config = MoneyConfigCodec.toTaxConfig(platform);
      final ticket = TicketEngine.addLine(
        Ticket(id: 'txn-dine', orderType: OrderType.dineIn, taxConfig: config),
        const Product(id: 1, categoryId: 1, nameEn: 'P', price: Money(159500)),
      ).ticket!;
      expect(ticket.totals.service.minor, 19140);
      expect(ticket.totals.vat.minor, 21938);
      expect(ticket.totals.total.minor, 178640);
    });

    test('a rule that says exclusive stays exclusive', () {
      final config = MoneyConfigCodec.toTaxConfig(const {
        'tax_rules': [
          {'rate_bp': 1400, 'mode': 'exclusive'},
        ],
      });
      expect(config.taxMode, TaxMode.exclusive);
    });

    test('the rule\'s own word wins over the payload-wide one', () {
      final config = MoneyConfigCodec.toTaxConfig(const {
        'tax_mode': 'exclusive',
        'tax_rules': [
          {'rate_bp': 1400, 'mode': 'inclusive'},
        ],
      });
      expect(config.taxMode, TaxMode.inclusive);
    });

    test('a rule with no mode keeps the back office\'s tax_mode', () {
      for (final mode in TaxMode.values) {
        final config = MoneyConfigCodec.toTaxConfig(
          MoneyConfigCodec.fromTaxConfig(
            TaxConfig(serviceBp: 1200, vatBp: 1400, taxMode: mode),
          ),
        );
        expect(config.taxMode, mode);
      }
    });

    test('an unknown or missing mode is exclusive — nobody\'s bill moves', () {
      for (final rule in [
        {'rate_bp': 1400},
        {'rate_bp': 1400, 'mode': 'compound'},
        {'rate_bp': 1400, 'mode': 7},
      ]) {
        final config = MoneyConfigCodec.toTaxConfig({
          'tax_rules': [rule],
        });
        expect(config.taxMode, TaxMode.exclusive, reason: '$rule');
      }
    });
  });
}
