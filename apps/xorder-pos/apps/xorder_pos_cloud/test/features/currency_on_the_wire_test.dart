import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:xorder_pos_cloud/data/cloud/outbox_drain.dart';

/// An Arabic screen says ج.م; the sale sent to the platform still says EGP.
void main() {
  test('the order request carries the money\'s own code, never the label', () {
    const total = Money(38500);
    expect(total.shownIn(const ArStrings()), contains('ج.م'));

    final request = OutboxDrain.buildOrderRequest(
      clientTransactionId: '3f2b9d0e-1111-2222-3333-444455556666',
      branchId: 3,
      orderType: 'takeaway',
      currency: total.currency,
      exponent: total.exponent,
      occurredAt: DateTime.utc(2026, 12, 29),
      subtotalMinor: total.minor,
      serviceMinor: 0,
      vatMinor: 0,
      totalMinor: total.minor,
      lines: const [],
      payments: const [],
    );

    expect(request['currency'], 'EGP');
    expect((request['asserted_totals']! as Map)['total_minor'], 38500);
    expect(jsonEncode(request), isNot(contains('ج.م')));
  });
}
