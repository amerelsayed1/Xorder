import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/data/postgres/local_bootstrap.dart';

/// What a till's database role is allowed to do, asserted on the statements
/// themselves so it holds without a server.
///
/// The finding behind this file: the till role was granted INSERT/UPDATE on
/// `pos_users` and INSERT/UPDATE/DELETE on the whole catalogue, unconditionally.
/// That is what `BootstrapSeeder` needs to replace the local cache with the
/// platform's copy, and on a cloud till it is defensible — the cache is not
/// authoritative, every order is re-priced server-side, so rewriting the
/// display buys an attacker nothing at settlement.
///
/// An offline till has no server-side second opinion. Its database IS the
/// business. The same grants there mean a till password recovered from the
/// machine (or off the LAN) can reprice the menu for real, and can point a
/// staff row at the owner role — reaching Management without ever knowing the
/// administrator's password. The seeder never runs offline, so the grants were
/// pure attack surface.
void main() {
  List<String> grants({required bool cloudSeeding}) => LocalBootstrap.tillGrants(
    database: 'xorder_pos',
    role: 'pos_till',
    cloudSeeding: cloudSeeding,
  );

  /// Statements that HAND [table] anything other than SELECT. `REVOKE …` is
  /// excluded deliberately — it names the same verbs while doing the opposite,
  /// and counting it as a write is how this file would pass while the grant
  /// list handed out everything it claims to withhold.
  Iterable<String> writesTo(List<String> statements, String table) =>
      statements.where(
        (s) =>
            s.startsWith('GRANT') &&
            s.contains(table) &&
            (s.contains('INSERT') ||
                s.contains('UPDATE') ||
                s.contains('DELETE')),
      );

  Iterable<String> revokes(List<String> statements) =>
      statements.where((s) => s.startsWith('REVOKE'));

  group('an offline till', () {
    final offline = grants(cloudSeeding: false);

    test('cannot write the menu', () {
      for (final table in [
        'pos_categories',
        'pos_products',
        'pos_modifier_groups',
        'pos_modifiers',
        'pos_product_modifier_groups',
        'pos_modifier_group_categories',
      ]) {
        expect(
          writesTo(offline, table),
          isEmpty,
          reason: '$table is authored over the ADMIN credential, not this one',
        );
      }
    });

    test('cannot write staff, which is how it would reach Management', () {
      expect(writesTo(offline, 'pos_users'), isEmpty);
    });

    test('cannot write the business or its branches', () {
      expect(writesTo(offline, 'pos_businesses'), isEmpty);
      expect(writesTo(offline, 'pos_branches'), isEmpty);
    });

    test('cannot change what the receipt says about the seller', () {
      // The trade name and the tax registration number on a legal document.
      // Offline this row is not a cache of anything — there is no platform to
      // re-send it — so authoring stays on the administrator's credential.
      expect(writesTo(offline, 'pos_receipt_profiles'), isEmpty);
    });

    test('cannot write the accounts or where a payment method pays in', () {
      // XORD-015. Offline these are the owner's, authored over the
      // administrator credential; the till only reads them.
      expect(writesTo(offline, 'pos_financial_accounts'), isEmpty);
      expect(writesTo(offline, 'pos_tender_account_defaults'), isEmpty);
      expect(writesTo(offline, 'pos_tender_account_links'), isEmpty);
      expect(
        offline.any(
          (s) =>
              s.startsWith('GRANT SELECT ON pos_financial_accounts') &&
              s.contains('pos_tender_account_defaults') &&
              s.contains('pos_tender_account_links'),
        ),
        isTrue,
        reason: 'a cloud-less till still has to show them',
      );
    });

    test('still reads everything a sale screen needs', () {
      expect(
        offline.any(
          (s) => s.startsWith('GRANT SELECT ON pos_businesses, pos_branches'),
        ),
        isTrue,
      );
    });

    test('still sells: orders, payments, shifts and the invoice counter', () {
      expect(
        writesTo(offline, 'pos_orders'),
        isNotEmpty,
        reason: 'a till that cannot insert an order is not a till',
      );
      expect(writesTo(offline, 'pos_order_payments'), isNotEmpty);
      expect(writesTo(offline, 'pos_shifts'), isNotEmpty);
      expect(writesTo(offline, 'pos_invoice_sequences'), isNotEmpty);
      expect(
        writesTo(offline, 'pos_order_day_counters'),
        isNotEmpty,
        reason: 'the order-number trigger runs as the till and bumps this',
      );
      expect(
        writesTo(offline, 'pos_parked_tickets'),
        isNotEmpty,
        reason: 'seating and settling a table both write here',
      );
    });

    test('can read back every table order history joins', () {
      // History is a read, but it is a read across six tables. A missing SELECT
      // on any one of them is a screen that throws a permission error at
      // whoever opened it — and it would not show up in a suite run as the
      // superuser, because a superuser needs no grant at all.
      Iterable<String> readsOf(String table) => offline.where(
        (s) =>
            s.startsWith('GRANT') && s.contains('SELECT') && s.contains(table),
      );

      for (final table in [
        'pos_orders',
        'pos_order_lines',
        'pos_order_payments',
        'pos_order_discounts',
        'pos_reason_codes',
        'pos_users',
      ]) {
        expect(readsOf(table), isNotEmpty, reason: 'history joins $table');
      }
    });

    test('can record a refund, and cannot touch either counter', () {
      // The refund tables need INSERT. The two counters do NOT: migration 12
      // maintains them from a SECURITY DEFINER trigger, so the number and the
      // refund row it summarises cannot disagree. A grant here would put that
      // back under the till's own hand.
      expect(writesTo(offline, 'pos_refunds'), isNotEmpty);
      expect(writesTo(offline, 'pos_refund_lines'), isNotEmpty);
      expect(writesTo(offline, 'pos_refund_payments'), isNotEmpty);

      final orderUpdates = offline.where(
        (s) => s.startsWith('GRANT UPDATE') && s.contains('pos_orders'),
      );
      for (final grant in orderUpdates) {
        expect(
          grant.contains('refunded_minor'),
          isFalse,
          reason: 'the trigger owns this counter, not the till',
        );
      }

      final lineUpdates = offline.where(
        (s) => s.startsWith('GRANT UPDATE') && s.contains('pos_order_lines'),
      );
      for (final grant in lineUpdates) {
        expect(grant.contains('refunded_quantity'), isFalse);
      }
    });

    test('never gets UPDATE or DELETE on a refund', () {
      // A refund already given is a record of money that left the drawer.
      // Correcting one is a second refund, not an edit of the first.
      //
      // Still true offline after POS-BE-010: the one column-scoped UPDATE the
      // drain needs is in the cloud block, because an offline till has no
      // platform to draw a credit note number from. See the cloud group below.
      for (final table in [
        'pos_refunds',
        'pos_refund_lines',
        'pos_refund_payments',
      ]) {
        final grants = offline.where(
          (s) => s.startsWith('GRANT') && s.contains(table),
        );
        for (final grant in grants) {
          expect(grant.contains('UPDATE'), isFalse, reason: table);
          expect(grant.contains('DELETE'), isFalse, reason: table);
        }
      }
    });

    test('records a free bill and reads it back, and never edits one', () {
      // XORD-107. The row is written with its sale and read by history and the
      // Z report; its triggers read pos_orders, pos_order_payments and
      // pos_reason_codes, which the till reads already (above). Who approved
      // a bill given away is not something the till that gave it may change.
      final grants = offline.where(
        (s) => s.startsWith('GRANT') && s.contains('pos_order_free_bills'),
      );
      expect(grants, isNotEmpty);
      expect(grants.any((g) => g.contains('SELECT')), isTrue);
      expect(grants.any((g) => g.contains('INSERT')), isTrue);
      for (final grant in grants) {
        expect(grant.contains('UPDATE'), isFalse);
        expect(grant.contains('DELETE'), isFalse);
      }
    });

    test('takes the writes away from an install that already had them', () {
      // Upgrade, not just a new default. Every offline branch server built
      // before the split was granted the seeding block; a list that only ever
      // adds would leave them permissive forever.
      final taken = revokes(offline);
      expect(taken, isNotEmpty);
      expect(
        taken.any((s) => s.contains('pos_users') && s.contains('pos_products')),
        isTrue,
      );
      expect(
        revokes(grants(cloudSeeding: true)),
        isEmpty,
        reason: 'a cloud till needs them; taking them back would break sync',
      );
    });

    test('never gets DELETE on a sale or on the audit ledger', () {
      for (final statement in offline.where(
        (s) => s.startsWith('GRANT') && s.contains('DELETE'),
      )) {
        expect(
          statement,
          contains('pos_parked_tickets'),
          reason: 'the parked ticket is the only row a till may remove',
        );
      }
      expect(
        offline.any((s) => s.contains('UPDATE') && s.contains('pos_audit_events')),
        isFalse,
      );
    });
  });

  group('a cloud till', () {
    final cloud = grants(cloudSeeding: true);

    test('gets the seeding writes, because BootstrapSeeder needs them', () {
      expect(writesTo(cloud, 'pos_products'), isNotEmpty);
      expect(writesTo(cloud, 'pos_users'), isNotEmpty);
      expect(writesTo(cloud, 'pos_categories'), isNotEmpty);
      // Granted with the rest of the catalogue so the seeder can be taught to
      // write it, though today it only goes by cascade — see `_seedCatalog`.
      expect(writesTo(cloud, 'pos_modifier_group_categories'), isNotEmpty);
      // A3: the bundle carries `receipt_profiles[]` and the seeder upserts it.
      // Without this grant the whole seed fails on a real cloud install and
      // passes in every suite here, which all run as the superuser.
      expect(writesTo(cloud, 'pos_receipt_profiles'), isNotEmpty);
    });

    test('gets the account writes the seeder needs, and never deletes an account',
        () {
      // XORD-015. An account is retired, because a payment will one day name
      // it; the defaults hold no history, so the seeder may replace them.
      expect(writesTo(cloud, 'pos_financial_accounts'), isNotEmpty);
      expect(
        cloud.where(
          (s) =>
              s.startsWith('GRANT') &&
              s.contains('pos_financial_accounts') &&
              s.contains('DELETE'),
        ),
        isEmpty,
      );
      expect(
        cloud.any(
          (s) =>
              s.startsWith('GRANT INSERT, UPDATE, DELETE ON pos_tender_account_defaults'),
        ),
        isTrue,
      );
      expect(
        cloud.any(
          (s) => s.startsWith('GRANT INSERT, DELETE ON pos_tender_account_links'),
        ),
        isTrue,
      );
    });

    test('and only the till writes them — no DELETE on the receipt profile',
        () {
      // A branch the platform stopped naming keeps its row: `pos_branches`
      // switches the branch off rather than removing it, and the cascade is
      // what eventually takes both. A DELETE here would be a grant with no
      // caller.
      expect(
        cloud.where(
          (s) => s.startsWith('GRANT') &&
              s.contains('pos_receipt_profiles') &&
              s.contains('DELETE'),
        ),
        isEmpty,
      );
    });

    test('may write back a credit note number and nothing else on a refund',
        () {
      // POS-BE-010. The drain stores the platform's credit note number the way
      // it stores an invoice number on a sale. If this grant were ever widened
      // to the table, a recovered till credential could rewrite a refund's
      // total or the order it names — which is precisely what the offline
      // claim above forbids, and it must stay forbidden here too.
      final refundUpdates = cloud.where(
        (s) =>
            s.startsWith('GRANT') &&
            s.contains('UPDATE') &&
            s.contains('pos_refunds'),
      );
      expect(refundUpdates, hasLength(1));
      expect(refundUpdates.single, contains('(server_credit_note_number)'));
      for (final column in [
        'total_minor',
        'order_id',
        'refunded_by',
        'approved_by_id',
        'client_refund_id',
      ]) {
        expect(refundUpdates.single.contains(column), isFalse, reason: column);
      }
      // And the child tables stay untouchable outright: a refund's lines and
      // its tender are what the receipt said.
      for (final table in ['pos_refund_lines', 'pos_refund_payments']) {
        expect(
          cloud.where(
            (s) =>
                s.startsWith('GRANT') &&
                s.contains(table) &&
                (s.contains('UPDATE') || s.contains('DELETE')),
          ),
          isEmpty,
          reason: table,
        );
      }
    });

    test('takes that one grant back if the till stops being a cloud till', () {
      // An install migrated from cloud to offline keeps its role. A grant list
      // that only ever adds would leave the UPDATE behind on a till that has
      // nothing left to write it with.
      expect(
        revokes(grants(cloudSeeding: false)).any(
          (s) => s.contains('UPDATE') && s.contains('pos_refunds'),
        ),
        isTrue,
      );
    });

    test('holds every grant the offline set holds, and more', () {
      final offlineGrants =
          grants(cloudSeeding: false).where((s) => s.startsWith('GRANT'));
      expect(cloud, containsAll(offlineGrants));
      expect(cloud.length, greaterThan(offlineGrants.length));
    });
  });

  test('the safe answer is the default', () {
    // Anybody adding a third caller and forgetting the parameter gets the
    // offline set, which cannot escalate. The opposite default would make an
    // omission silently permissive.
    expect(
      LocalBootstrap.tillGrants(database: 'xorder_pos', role: 'pos_till'),
      grants(cloudSeeding: false),
    );
  });
}
