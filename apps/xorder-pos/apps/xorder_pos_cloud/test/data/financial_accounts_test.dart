@Tags(['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:xorder_pos_cloud/data/cloud/bootstrap_bundle.dart';
import 'package:xorder_pos_cloud/data/cloud/bootstrap_seeder.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/data/postgres/postgres_financial_accounts_admin_repository.dart';
import 'package:shared_module/data/postgres/postgres_financial_accounts_repository.dart';
import 'package:shared_module/domain/models/financial_account.dart';
import 'package:shared_module/domain/models/permissions.dart';
import 'package:shared_module/domain/models/shift.dart';
import 'package:shared_module/domain/repositories/admin_repositories.dart';

import 'package:xorder_pos_test_support/pg_fixture.dart';
import 'package:shared_module/data/sql/sql.dart' show SqlDatabase;

/// Financial accounts, stage 1 (XORD-015), against a real PostgreSQL.
///
/// What is proved here is the part a unit test cannot see: the constraints the
/// migration adds, the owner getting the key on an existing install, an offline
/// till authoring accounts and the account each payment method pays into, and a
/// cloud till seeding the platform's accounts without ever deleting one.
void main() {
  if (PgFixture.host == null) {
    test('financial accounts (skipped — set POS_PG_HOST to run)', () {}, skip: true);
    return;
  }

  late PgFixture pg;
  late SqlDatabase db;
  late int businessId;
  late int branchId;
  late int cashId;
  late int cardId;

  PosStaff holder(Set<String> capabilities) => PosStaff(
    id: 1,
    name: 'Amer M.',
    role: PosRole(id: 1, code: 'x', nameEn: 'X', capabilities: capabilities),
  );
  final owner = holder({PosCapability.financeAccounts});
  final cashier = holder({PosCapability.operate});

  setUp(() async {
    pg = await PgFixture.open('financial_accounts');
    db = pg.database;
    await PosMigrator(db).migrate(pg.config);
    await pg.truncate();
    await db.query(pg.config, 'DELETE FROM pos_businesses');

    businessId = (await db.query(
      pg.config,
      "INSERT INTO pos_businesses (slug, name) VALUES ('fa', 'Accounts') "
      'RETURNING id',
    )).first[0]! as int;
    branchId = (await db.query(
      pg.config,
      "INSERT INTO pos_branches (business_id, code, name) "
      "VALUES (@r, 'MAIN', 'Main') RETURNING id",
      parameters: {'r': businessId},
    )).first[0]! as int;
    final ids = await db.query(
      pg.config,
      "INSERT INTO pos_tender_types (business_id, code, name_en, kind, "
      "  counts_as_cash, opens_drawer, sort_order) VALUES "
      "(@r, 'cash', 'Cash', 'cash', true, true, 1), "
      "(@r, 'card', 'Card', 'card', false, false, 2) RETURNING id",
      parameters: {'r': businessId},
    );
    cashId = ids[0][0]! as int;
    cardId = ids[1][0]! as int;
  });

  tearDown(() => pg.close());

  PostgresFinancialAccountsAdminRepository admin({
    bool offline = true,
    bool adminAvailable = true,
    int? onBusiness,
  }) => PostgresFinancialAccountsAdminRepository(
    database: db,
    config: pg.config,
    businessId: onBusiness ?? businessId,
    branchId: branchId,
    offline: offline,
    adminAvailable: adminAvailable,
  );

  PostgresFinancialAccountsRepository reader({int? onBusiness}) =>
      PostgresFinancialAccountsRepository(
        database: db,
        config: pg.config,
        businessId: onBusiness ?? businessId,
      );

  FinancialAccount draft({
    String name = 'Company bank',
    AccountKind kind = AccountKind.bank,
    int? branch,
    String? reference,
    bool active = true,
    int id = 0,
  }) => FinancialAccount(
    id: id,
    name: name,
    kind: kind,
    branchId: branch,
    referenceLabel: reference,
    isActive: active,
  );

  Future<FinancialAccount> save(FinancialAccount a) async {
    final result = await admin().saveAccount(a, by: owner);
    expect(result.refusal, isNull, reason: '${result.refusal}');
    return result.value!;
  }

  Future<List<String>> audit() async => [
    for (final row in await db.query(
      pg.config,
      'SELECT action FROM pos_audit_events WHERE business_id = @r '
      "AND action IN ('financial_account.saved', 'tender_account_default.saved') "
      'ORDER BY id',
      parameters: {'r': businessId},
    ))
      row[0]! as String,
  ];

  group('the schema', () {
    test('an account has one of three kinds, and a name', () async {
      Future<void> insert(String name, String kind) => db.query(
        pg.config,
        'INSERT INTO pos_financial_accounts (business_id, name, kind) '
        'VALUES (@r, @n, @k)',
        parameters: {'r': businessId, 'n': name, 'k': kind},
      );

      await expectLater(insert('Bad', 'crypto'), throwsA(anything));
      await expectLater(insert('   ', 'cash'), throwsA(anything));
      await insert('Fine', 'wallet');
    });

    test('a payment method has one default per branch, and one for the business',
        () async {
      final account = await save(draft());

      Future<void> insert(int? branch) => db.query(
        pg.config,
        'INSERT INTO pos_tender_account_defaults (business_id, '
        '  tender_type_id, branch_id, branch_key, financial_account_id) '
        'VALUES (@r, @t, @b, @k, @a)',
        parameters: {
          'r': businessId,
          't': cardId,
          'b': branch,
          'k': branch ?? 0,
          'a': account.id,
        },
      );

      await insert(null);
      // The business-wide row is unique even though its branch is NULL — the
      // whole reason `branch_key` exists.
      await expectLater(insert(null), throwsA(anything));
      await insert(branchId);
      await expectLater(insert(branchId), throwsA(anything));
    });

    test('the key always agrees with the branch', () async {
      final account = await save(draft());
      await expectLater(
        db.query(
          pg.config,
          'INSERT INTO pos_tender_account_defaults (business_id, '
          '  tender_type_id, branch_id, branch_key, financial_account_id) '
          'VALUES (@r, @t, NULL, 7, @a)',
          parameters: {'r': businessId, 't': cardId, 'a': account.id},
        ),
        throwsA(anything),
      );
    });

    test('an account cannot be deleted while a default points at it', () async {
      final account = await save(draft());
      await admin().setDefault(
        tenderTypeId: cardId,
        branchId: null,
        accountId: account.id,
        by: owner,
      );
      await expectLater(
        db.query(
          pg.config,
          'DELETE FROM pos_financial_accounts WHERE id = @a',
          parameters: {'a': account.id},
        ),
        throwsA(anything),
      );
    });
  });

  group('migration 60', skip: PgFixture.onSqlite ? 'replays a PostgreSQL migration' : false, () {
    Future<List<String>> held(String code) async => ((await db.query(
      pg.config,
      'SELECT capabilities FROM pos_roles WHERE business_id = @r AND code = @c',
      parameters: {'r': businessId, 'c': code},
    )).first[0]! as List).cast<String>();

    Future<void> role(String code, Set<String> capabilities) => db.query(
      pg.config,
      'INSERT INTO pos_roles (business_id, code, name_en, name_ar, '
      '  capabilities, is_system) VALUES (@r, @c, @c, @c, @caps, false)',
      parameters: {'r': businessId, 'c': code, 'caps': capabilities.toList()},
    );

    Future<List<int>> rerun() => pg.replay(60);

    test('the owner is given the key, and nobody else', () async {
      await role('owner', {PosCapability.operate, PosCapability.settingsManage});
      await role('manager', {PosCapability.operate, PosCapability.settingsManage});

      expect(await rerun(), [60]);
      expect(await held('owner'), contains(PosCapability.financeAccounts));
      expect(await held('manager'), isNot(contains(PosCapability.financeAccounts)));
    });

    test('nothing is taken away, and running it again adds it once', () async {
      await role('owner', {PosCapability.operate});
      await rerun();
      await rerun();

      final owner = await held('owner');
      expect(owner.where((c) => c == PosCapability.financeAccounts), hasLength(1));
      expect(owner, contains(PosCapability.operate));
    });

    test('re-running the tables is harmless and loses no account', () async {
      await save(draft());
      await rerun();

      expect(await reader().accounts(), hasLength(1));
    });
  });

  group('an offline till authors accounts', () {
    test('the owner adds one; it is stored trimmed and shared by default',
        () async {
      final saved = await save(draft(name: '  Company bank  ', reference: 'CIB 4521'));

      expect(saved.id, greaterThan(0));
      expect(saved.name, 'Company bank');
      expect(saved.branchId, isNull);
      expect(saved.referenceLabel, 'CIB 4521');
      expect(saved.currency, isNull, reason: 'nothing offline knows it');
      expect(await audit(), ['financial_account.saved']);
    });

    test('and nothing is queued for the cloud: it is this location\'s alone',
        () async {
      Future<int> queued() async => (await db.query(
        pg.config,
        'SELECT count(*) FROM pos_outbox',
      )).first[0]! as int;

      final before = await queued();
      final bank = await save(draft());
      await admin().setDefault(
        tenderTypeId: cardId,
        branchId: null,
        accountId: bank.id,
        by: owner,
      );

      expect(await queued(), before);
    });

    test('an account can be tied to the branch, and renamed and switched off',
        () async {
      final saved = await save(draft(name: 'Drawer', kind: AccountKind.cash, branch: branchId));
      expect(saved.branchId, branchId);

      final renamed = await save(
        draft(id: saved.id, name: 'Main drawer', kind: AccountKind.cash, branch: branchId),
      );
      expect(renamed.name, 'Main drawer');

      final off = await save(
        draft(id: saved.id, name: 'Main drawer', kind: AccountKind.cash, branch: branchId, active: false),
      );
      expect(off.isActive, isFalse);
      expect(await reader().accounts(), isEmpty);
      expect(await reader().accounts(includeInactive: true), hasLength(1));
    });

    test('is refused to a cashier, on a cloud till, and without the credential',
        () async {
      for (final (repo, by) in [
        (admin(), cashier),
        (admin(offline: false), owner),
      ]) {
        final result = await repo.saveAccount(draft(), by: by);
        expect(result.refusal, isA<NotPermitted>());
      }
      final noCredential = await admin(adminAvailable: false).saveAccount(draft(), by: owner);
      expect(noCredential.refusal, isA<AdministratorCredentialRequired>());
      expect(await reader().accounts(includeInactive: true), isEmpty);
    });

    test('each rule is a refusal, not an exception', () async {
      await save(draft(name: 'Company bank'));

      Future<AccountProblem?> problem(FinancialAccount a) async {
        final refusal = (await admin().saveAccount(a, by: owner)).refusal;
        return refusal is AccountRefused ? refusal.problem : null;
      }

      expect(await problem(draft(name: '   ')), AccountProblem.nameMissing);
      expect(await problem(draft(name: 'company BANK')), AccountProblem.nameTaken);
      expect(
        await problem(draft(name: 'Other', reference: '1234 5678 9012')),
        AccountProblem.referenceLooksLikeNumber,
      );
      expect(
        await problem(draft(name: 'Other', reference: '٠١٢٣٤٥٦٧٨٩٠١')),
        AccountProblem.referenceLooksLikeNumber,
        reason: 'an Arabic-Indic number is a number',
      );
      expect(
        await problem(draft(name: '1234 5678 9012')),
        AccountProblem.nameLooksLikeNumber,
      );
      expect(await problem(draft(name: 'Other', branch: 99999)), AccountProblem.branchUnknown);
    });

    test('another business\'s branch and accounts are not reachable', () async {
      final other = (await db.query(
        pg.config,
        "INSERT INTO pos_businesses (slug, name) VALUES ('other', 'Other') RETURNING id",
      )).first[0]! as int;
      final theirBranch = (await db.query(
        pg.config,
        "INSERT INTO pos_branches (business_id, code, name) "
        "VALUES (@r, 'X', 'X') RETURNING id",
        parameters: {'r': other},
      )).first[0]! as int;

      final result = await admin().saveAccount(draft(branch: theirBranch), by: owner);
      expect((result.refusal! as AccountRefused).problem, AccountProblem.branchUnknown);

      final theirs = (await admin(onBusiness: other).saveAccount(draft(name: 'Theirs'), by: owner)).value!;
      expect(await reader().accounts(includeInactive: true), isEmpty);
      expect(await reader(onBusiness: other).accounts(), hasLength(1));

      // Editing another business's account by id is a lost row, not an edit.
      final edit = await admin().saveAccount(draft(id: theirs.id, name: 'Mine now'), by: owner);
      expect(edit.refusal, isA<EditedElsewhere>());
    });
  });

  group('the account a payment method pays into', () {
    test('is set, replaced and cleared as one row', () async {
      final bank = await save(draft(name: 'Bank'));
      // A second bank: a card pays into a bank, not a wallet (the pairing is
      // `AccountRules.kindsFor`), so "replaced" means one bank for another.
      final wallet = await save(draft(name: 'Second bank'));

      Future<void> set(int? account) async {
        final r = await admin().setDefault(
          tenderTypeId: cardId,
          branchId: null,
          accountId: account,
          by: owner,
        );
        expect(r.refusal, isNull, reason: '${r.refusal}');
      }

      await set(bank.id);
      await set(wallet.id);
      final rows = await reader().defaults();
      expect(rows, hasLength(1));
      expect(rows.single.accountId, wallet.id);
      expect(rows.single.branchId, isNull);

      await set(null);
      expect(await reader().defaults(), isEmpty);
      expect(
        await audit(),
        containsAllInOrder([
          'financial_account.saved',
          'financial_account.saved',
          'tender_account_default.saved',
          'tender_account_default.saved',
          'tender_account_default.saved',
        ]),
      );
    });

    test('a branch can have its own, beside the business-wide one', () async {
      // Cash pays into a cash account: a shared safe for the business, the
      // branch's own drawer for the branch.
      final bank = await save(draft(name: 'Safe', kind: AccountKind.cash));
      final drawer = await save(draft(name: 'Drawer', kind: AccountKind.cash, branch: branchId));

      await admin().setDefault(tenderTypeId: cashId, branchId: null, accountId: bank.id, by: owner);
      final branchRow = await admin().setDefault(
        tenderTypeId: cashId,
        branchId: branchId,
        accountId: drawer.id,
        by: owner,
      );
      expect(branchRow.refusal, isNull);

      final rows = await reader().defaults();
      expect(rows, hasLength(2));
      expect(
        AccountRules.effectiveAccountId(rows, tenderTypeId: cashId, branchId: branchId),
        drawer.id,
      );
      expect(
        AccountRules.effectiveAccountId(rows, tenderTypeId: cashId, branchId: null),
        bank.id,
      );
    });

    test('a method only pays into an account of its own kind', () async {
      final bank = await save(draft(name: 'Bank'));
      final safe = await save(draft(name: 'Safe', kind: AccountKind.cash));
      final wallet = await save(draft(name: 'Wallet', kind: AccountKind.wallet));

      Future<AccountProblem?> set(int tender, int account) async {
        final refusal = (await admin().setDefault(
          tenderTypeId: tender,
          branchId: null,
          accountId: account,
          by: owner,
        )).refusal;
        return refusal is AccountRefused ? refusal.problem : null;
      }

      expect(await set(cashId, bank.id), AccountProblem.accountKindMismatch);
      expect(await set(cashId, wallet.id), AccountProblem.accountKindMismatch);
      expect(await set(cardId, safe.id), AccountProblem.accountKindMismatch);
      expect(await set(cardId, wallet.id), AccountProblem.accountKindMismatch);
      expect(await reader().defaults(), isEmpty, reason: 'nothing was stored');

      expect(await set(cashId, safe.id), isNull);
      expect(await set(cardId, bank.id), isNull);
      expect(await reader().defaults(), hasLength(2));
    });

    test('a pairing saved before the rule is kept, and replaced only by a '
        'fitting account or none', () async {
      final bank = await save(draft(name: 'Bank'));
      final safe = await save(draft(name: 'Safe', kind: AccountKind.cash));

      // Written straight into the table, as an older build would have.
      await db.query(
        pg.config,
        'INSERT INTO pos_tender_account_defaults (business_id, '
        '  tender_type_id, branch_id, branch_key, financial_account_id) '
        'VALUES (@r, @t, NULL, 0, @a)',
        parameters: {'r': businessId, 't': cardId, 'a': safe.id},
      );
      expect((await reader().defaults()).single.accountId, safe.id);

      final again = await admin().setDefault(
        tenderTypeId: cardId,
        branchId: null,
        accountId: safe.id,
        by: owner,
      );
      expect(again.refusal, isA<AccountRefused>(), reason: 'saving it anew is refused');
      expect((await reader().defaults()).single.accountId, safe.id,
          reason: 'and the old row was not touched');

      expect((await admin().setDefault(
        tenderTypeId: cardId, branchId: null, accountId: bank.id, by: owner,
      )).refusal, isNull);
      expect((await reader().defaults()).single.accountId, bank.id);
    });

    test('each rule is a refusal, and a refused default changes nothing', () async {
      final bank = await save(draft(name: 'Bank'));
      final drawer = await save(draft(name: 'Drawer', kind: AccountKind.cash, branch: branchId));
      final off = await save(draft(name: 'Old', active: false));

      Future<AccountProblem?> problem({
        int? tender,
        int? branch,
        int? account,
      }) async {
        final refusal = (await admin().setDefault(
          tenderTypeId: tender ?? cardId,
          branchId: branch,
          accountId: account,
          by: owner,
        )).refusal;
        return refusal is AccountRefused ? refusal.problem : null;
      }

      expect(await problem(tender: 99999, account: bank.id), AccountProblem.methodUnknown);
      expect(await problem(branch: 99999, account: bank.id), AccountProblem.branchUnknown);
      expect(await problem(account: 99999), AccountProblem.accountUnavailable);
      expect(await problem(account: off.id), AccountProblem.accountUnavailable);
      // The drawer belongs to this branch: not to the whole business.
      expect(await problem(account: drawer.id), AccountProblem.accountOfAnotherBranch);

      expect(await reader().defaults(), isEmpty);
    });

    test('is refused to a cashier and on a cloud till', () async {
      final bank = await save(draft(name: 'Bank'));

      final byCashier = await admin().setDefault(
        tenderTypeId: cardId, branchId: null, accountId: bank.id, by: cashier);
      final onCloud = await admin(offline: false).setDefault(
        tenderTypeId: cardId, branchId: null, accountId: bank.id, by: owner);

      expect(byCashier.refusal, isA<NotPermitted>());
      expect(onCloud.refusal, isA<NotPermitted>());
      expect(await reader().defaults(), isEmpty);
    });

    test('an account that is a default cannot be switched off or retied', () async {
      final bank = await save(draft(name: 'Bank'));
      await admin().setDefault(tenderTypeId: cardId, branchId: null, accountId: bank.id, by: owner);

      final off = await admin().saveAccount(
        draft(id: bank.id, name: 'Bank', active: false), by: owner);
      expect((off.refusal! as AccountRefused).problem, AccountProblem.accountIsDefault);

      final retied = await admin().saveAccount(
        draft(id: bank.id, name: 'Bank', branch: branchId), by: owner);
      expect((retied.refusal! as AccountRefused).problem, AccountProblem.accountIsDefault);

      // Once the default is cleared it can be retied, and once it is unlinked
      // too it can be switched off.
      await admin().setDefault(tenderTypeId: cardId, branchId: null, accountId: null, by: owner);
      expect((await admin().saveAccount(draft(id: bank.id, name: 'Bank', branch: branchId), by: owner)).refusal, isNull);
      expect((await admin().saveAccount(draft(id: bank.id, name: 'Bank'), by: owner)).refusal, isNull);
      await admin().setLinks(tenderTypeId: cardId, expected: {bank.id}, accountIds: const [], by: owner);
      expect((await admin().saveAccount(draft(id: bank.id, name: 'Bank', active: false), by: owner)).refusal, isNull);
    });
  });

  group('a payment method can pay into several accounts', () {
    Future<AdminResult<List<TenderAccountLink>>> link(
      int tender,
      List<int> accounts, {
      PosStaff? by,
      PostgresFinancialAccountsAdminRepository? repo,
      Set<int>? expected,
    }) async => (repo ?? admin()).setLinks(
      tenderTypeId: tender,
      // What a screen just read, unless the test says otherwise.
      expected: expected ??
          AccountRules.linkedAccountIds(
            await reader().links(),
            tenderTypeId: tender,
          ),
      accountIds: accounts,
      by: by ?? owner,
    );

    AccountProblem? problemOf(AdminRefusal? refusal) =>
        refusal is AccountRefused ? refusal.problem : null;

    Future<Set<int>> linkedTo(int tender) async => AccountRules.linkedAccountIds(
      await reader().links(),
      tenderTypeId: tender,
    );

    Future<void> makeDefault(int tender, int? account, {int? branch}) async {
      final r = await admin().setDefault(
        tenderTypeId: tender,
        branchId: branch,
        accountId: account,
        by: owner,
      );
      expect(r.refusal, isNull, reason: '${r.refusal}');
    }

    Future<List<Object?>> linkAudit() async => [
      for (final row in await db.query(
        pg.config,
        'SELECT after_value FROM pos_audit_events WHERE business_id = @r '
        "AND action = 'tender_account_links.saved' ORDER BY id",
        parameters: {'r': businessId},
      ))
        row[0],
    ];

    test('two banks for the card, and the default moves between them', () async {
      final cib = await save(draft(name: 'CIB'));
      final elahly = await save(draft(name: 'Elahly'));

      final result = await link(cardId, [cib.id, elahly.id, cib.id]);
      expect(result.refusal, isNull);
      expect(result.value!.map((l) => l.accountId), [cib.id, elahly.id]);
      expect(await linkedTo(cardId), {cib.id, elahly.id});
      expect(await linkedTo(cashId), isEmpty);
      expect(await linkAudit(), hasLength(1));

      await makeDefault(cardId, cib.id);
      await makeDefault(cardId, elahly.id);
      expect((await reader().defaults()).single.accountId, elahly.id);
      expect(await linkedTo(cardId), {cib.id, elahly.id});
      expect(await linkAudit(), hasLength(1), reason: 'both were linked already');
    });

    test('saving the same set again changes and records nothing', () async {
      final cib = await save(draft(name: 'CIB'));
      await link(cardId, [cib.id]);
      await link(cardId, [cib.id]);

      expect(await reader().links(), hasLength(1));
      expect(await linkAudit(), hasLength(1));
    });

    test('an account of another kind, switched off or unknown is refused, and '
        'nothing is stored', () async {
      final cib = await save(draft(name: 'CIB'));
      final safe = await save(draft(name: 'Safe', kind: AccountKind.cash));
      final off = await save(draft(name: 'Old', active: false));

      Future<AccountProblem?> problem(int tender, List<int> ids) async =>
          problemOf((await link(tender, ids)).refusal);

      // The good one beside the bad one is not stored either.
      expect(await problem(cardId, [cib.id, safe.id]), AccountProblem.accountKindMismatch);
      expect(await problem(cardId, [cib.id, off.id]), AccountProblem.accountUnavailable);
      expect(await problem(cardId, [cib.id, 99999]), AccountProblem.accountUnavailable);
      expect(await problem(99999, [cib.id]), AccountProblem.methodUnknown);
      expect(await reader().links(), isEmpty);
      expect(await linkAudit(), isEmpty);
    });

    test('another business\'s accounts, methods and links are not reachable',
        () async {
      final mine = await save(draft(name: 'CIB'));
      await link(cardId, [mine.id]);
      final other = (await db.query(
        pg.config,
        "INSERT INTO pos_businesses (slug, name) VALUES ('other', 'Other') RETURNING id",
      )).first[0]! as int;
      final theirs = (await admin(onBusiness: other)
              .saveAccount(draft(name: 'Theirs'), by: owner))
          .value!;

      expect(
        problemOf((await link(cardId, [mine.id, theirs.id])).refusal),
        AccountProblem.accountUnavailable,
      );
      expect(
        problemOf((await link(cardId, const [], repo: admin(onBusiness: other))).refusal),
        AccountProblem.methodUnknown,
      );
      expect(await reader(onBusiness: other).links(), isEmpty);
      expect(await linkedTo(cardId), {mine.id});
    });

    test('is refused to a cashier, on a cloud till and without the credential',
        () async {
      final cib = await save(draft(name: 'CIB'));

      expect((await link(cardId, [cib.id], by: cashier)).refusal, isA<NotPermitted>());
      expect(
        (await link(cardId, [cib.id], repo: admin(offline: false))).refusal,
        isA<NotPermitted>(),
      );
      expect(
        (await link(cardId, [cib.id], repo: admin(adminAvailable: false))).refusal,
        isA<AdministratorCredentialRequired>(),
      );
      expect(await reader().links(), isEmpty);
    });

    test('a default cannot be unlinked until another is chosen, at any branch',
        () async {
      final cib = await save(draft(name: 'CIB'));
      final elahly = await save(draft(name: 'Elahly'));
      await link(cardId, [cib.id, elahly.id]);
      await makeDefault(cardId, elahly.id, branch: branchId);

      expect(
        problemOf((await link(cardId, [cib.id])).refusal),
        AccountProblem.accountLinkIsDefault,
      );
      expect(
        problemOf((await link(cardId, const [])).refusal),
        AccountProblem.accountLinkIsDefault,
      );
      expect(await linkedTo(cardId), {cib.id, elahly.id});

      await makeDefault(cardId, cib.id, branch: branchId);
      expect((await link(cardId, [cib.id])).refusal, isNull);
      expect(await linkedTo(cardId), {cib.id});
    });

    test('choosing a default that is not linked links it in the same save',
        () async {
      final cib = await save(draft(name: 'CIB'));
      await makeDefault(cardId, cib.id);

      expect(await linkedTo(cardId), {cib.id});
      expect(await linkAudit(), hasLength(1));

      // Clearing the default leaves the link: it is still an account to use.
      await makeDefault(cardId, null);
      expect(await linkedTo(cardId), {cib.id});
    });

    test('a refused default links nothing', () async {
      final drawer = await save(
        draft(name: 'Drawer', kind: AccountKind.cash, branch: branchId),
      );
      final r = await admin().setDefault(
        tenderTypeId: cashId, branchId: null, accountId: drawer.id, by: owner);

      expect(problemOf(r.refusal), AccountProblem.accountOfAnotherBranch);
      expect(await reader().links(), isEmpty);
      // But the link itself has no branch, so it may be made.
      expect((await link(cashId, [drawer.id])).refusal, isNull);
    });

    test('a linked account cannot be switched off until it is unlinked',
        () async {
      final cib = await save(draft(name: 'CIB'));
      await link(cardId, [cib.id]);

      Future<AdminRefusal?> switchOff() async => (await admin().saveAccount(
        draft(id: cib.id, name: 'CIB', active: false), by: owner)).refusal;

      expect(problemOf(await switchOff()), AccountProblem.accountIsLinked);
      // Renaming it is nobody's business but its own.
      expect((await save(draft(id: cib.id, name: 'CIB main'))).name, 'CIB main');

      await link(cardId, const []);
      expect(await switchOff(), isNull);
    });

    test('a pairing from before the kind rule stays through another change',
        () async {
      final cib = await save(draft(name: 'CIB'));
      final safe = await save(draft(name: 'Safe', kind: AccountKind.cash));
      await db.query(
        pg.config,
        'INSERT INTO pos_tender_account_links (business_id, tender_type_id, '
        '  financial_account_id) VALUES (@r, @t, @a)',
        parameters: {'r': businessId, 't': cardId, 'a': safe.id},
      );

      expect((await link(cardId, [safe.id, cib.id])).refusal, isNull);
      expect(await linkedTo(cardId), {safe.id, cib.id});
      expect((await link(cardId, [cib.id])).refusal, isNull);
      expect(
        problemOf((await link(cardId, [cib.id, safe.id])).refusal),
        AccountProblem.accountKindMismatch,
        reason: 'once removed it is a new link, held to the rule',
      );
    });

    test('two administrators: a default being chosen and the same account being '
        'unlinked never leave a default that is not linked', () async {
      final cib = await save(draft(name: 'CIB'));
      for (var i = 0; i < 10; i++) {
        await makeDefault(cardId, null);
        await link(cardId, [cib.id]);
        await Future.wait([
          admin().setDefault(
            tenderTypeId: cardId, branchId: null, accountId: cib.id, by: owner),
          link(cardId, const [], expected: {cib.id}),
        ]);
        expect((await reader().defaults()).single.accountId, cib.id);
        expect(await linkedTo(cardId), {cib.id});
      }
    });
  });

  test('a save built on an old list is refused, not applied over another '
      'till\'s change', () async {
    final cib = await save(draft(name: 'CIB'));
    final elahly = await save(draft(name: 'Elahly'));
    final third = await save(draft(name: 'QNB'));
    Future<AdminResult<List<TenderAccountLink>>> set(
      Set<int> expected,
      List<int> accounts,
    ) => admin().setLinks(
      tenderTypeId: cardId,
      expected: expected,
      accountIds: accounts,
      by: owner,
    );

    await set(const {}, [cib.id]);
    await set({cib.id}, [cib.id, elahly.id]);
    final stale = await set({cib.id}, [cib.id, third.id]);

    expect(stale.refusal, isA<EditedElsewhere>());
    expect(
      (await reader().links()).map((l) => l.accountId),
      [cib.id, elahly.id],
    );
  });

  test('an account being linked while it is switched off is never left both',
      () async {
    for (var i = 0; i < 10; i++) {
      final a = await save(draft(name: 'Bank $i'));
      await Future.wait([
        admin().saveAccount(draft(id: a.id, name: 'Bank $i', active: false), by: owner),
        admin().setLinks(
          tenderTypeId: cardId, expected: const {}, accountIds: [a.id], by: owner),
      ]);
      final linked = (await reader().links()).isNotEmpty;
      final active = (await reader().accounts()).any((x) => x.id == a.id);
      expect(linked, active, reason: 'one of the two won, whole');
      if (linked) {
        await admin().setLinks(
          tenderTypeId: cardId, expected: {a.id}, accountIds: const [], by: owner);
      }
    }
  });

  group('migration 72', () {
    test('every default already saved becomes one link, and stays the default',
        () async {
      final cib = await save(draft(name: 'CIB'));
      final safe = await save(draft(name: 'Safe', kind: AccountKind.cash));
      for (final (tender, branch, account) in [
        (cardId, null, cib.id),
        (cardId, branchId, cib.id),
        (cashId, null, safe.id),
      ]) {
        await admin().setDefault(
          tenderTypeId: tender, branchId: branch, accountId: account, by: owner);
      }
      final before = await reader().defaults();

      // Back to 71, as an installed till is, then upgraded the way it would be.
      await db.query(pg.config, 'DROP TABLE pos_tender_account_links');
      await db.query(pg.config, 'DELETE FROM schema_migrations WHERE version = 72');
      expect(await PosMigrator(db).migrate(pg.config), [72]);

      final links = await reader().links();
      expect(
        {for (final l in links) (l.tenderTypeId, l.accountId)},
        {(cardId, cib.id), (cashId, safe.id)},
      );
      expect(links, hasLength(2), reason: 'one per pair, not one per branch');
      expect(
        [for (final d in await reader().defaults()) (d.tenderTypeId, d.branchId, d.accountId)],
        [for (final d in before) (d.tenderTypeId, d.branchId, d.accountId)],
      );
      expect(await PosMigrator(db).migrate(pg.config), isEmpty);
    });
  });

  group('a cloud till takes the platform\'s accounts', () {
    late DeploymentConfig cloud;

    setUp(() => cloud = pg.config.copyWith(mode: DeploymentMode.cloud));

    BootstrapBundle bundle(
      int version, {
      List<Map<String, Object?>>? accounts,
      List<Map<String, Object?>>? defaults,
      List<Map<String, Object?>>? links,
      List<Map<String, Object?>>? tenders,
    }) => BootstrapBundle(
      configVersion: version,
      business: BootstrapBusiness(
        id: businessId,
        name: 'Accounts',
        slug: 'fa',
        currency: 'EGP',
        exponent: 2,
      ),
      terminal: BootstrapTerminal(
        id: '0c9adf1e-9e3f-4a2e-b8a5-6a1f6f0f2f10',
        name: 'Bar 1',
        branchId: branchId,
      ),
      branches: [BootstrapBranch(id: branchId, name: 'Main', code: 'MAIN')],
      money: {
        'tax_rules': const [],
        'charges': const [],
        'tender_types': tenders ?? const [
          {'id': 501, 'name': 'Card', 'kind': 'card'},
        ],
        'financial_accounts': ?accounts,
        'tender_account_defaults': ?defaults,
        'tender_account_links': ?links,
      },
    );

    Future<void> seed(BootstrapBundle b) =>
        BootstrapSeeder(database: db, config: cloud).seed(b);

    const bank = {
      'id': 71,
      'name': 'CIB main',
      'kind': 'bank',
      'currency': 'EGP',
      'branch_id': null,
      'reference_label': 'CIB 4521',
      'is_active': true,
      'sort_order': 1,
    };

    test('keeping their ids, currency and branch', () async {
      await seed(bundle(1, accounts: [
        bank,
        {'id': 72, 'name': 'Drawer', 'kind': 'cash', 'currency': 'EGP', 'branch_id': branchId, 'sort_order': 2},
      ]));

      final accounts = await reader().accounts();
      expect(accounts.map((a) => a.id), [71, 72]);
      expect(accounts[0].currency, 'EGP');
      expect(accounts[0].branchId, isNull);
      expect(accounts[1].branchId, branchId);
    });

    test('and the default of each payment method, found through its platform id',
        () async {
      await seed(bundle(
        1,
        accounts: [bank],
        defaults: [
          {'tender_type_id': 501, 'branch_id': null, 'financial_account_id': 71},
          {'tender_type_id': 501, 'branch_id': branchId, 'financial_account_id': 71},
        ],
      ));

      final localCard = (await db.query(
        pg.config,
        'SELECT id FROM pos_tender_types WHERE business_id = @r AND platform_id = 501',
        parameters: {'r': businessId},
      )).first[0]! as int;
      final rows = await reader().defaults();

      expect(rows, hasLength(2));
      expect(rows.every((r) => r.tenderTypeId == localCard && r.accountId == 71), isTrue,
          reason: 'the LOCAL method id, not the platform\'s 501');
    });

    test('an account the platform stops sending is switched off, never deleted',
        () async {
      await seed(bundle(1, accounts: [bank]));
      await seed(bundle(2, accounts: const []));

      final all = await reader().accounts(includeInactive: true);
      expect(all, hasLength(1));
      expect(all.single.isActive, isFalse);
    });

    test('an older platform that sends no accounts leaves the till\'s alone',
        () async {
      await seed(bundle(1, accounts: [bank], defaults: [
        {'tender_type_id': 501, 'branch_id': null, 'financial_account_id': 71},
      ]));
      await seed(bundle(2));

      expect(await reader().accounts(), hasLength(1));
      expect(await reader().defaults(), hasLength(1));
    });

    test('defaults are replaced wholesale, and an empty list clears them', () async {
      await seed(bundle(1, accounts: [bank], defaults: [
        {'tender_type_id': 501, 'branch_id': null, 'financial_account_id': 71},
      ]));
      await seed(bundle(2, accounts: [bank], defaults: const []));

      expect(await reader().defaults(), isEmpty);
      expect(await reader().accounts(), hasLength(1));
    });

    test('a row it cannot place is skipped, and the rest still seed', () async {
      await seed(bundle(
        1,
        accounts: [
          bank,
          // Tied to a branch this till does not hold: skipped, NOT widened into
          // an account the whole business shares.
          {'id': 80, 'name': 'Ghost drawer', 'kind': 'cash', 'branch_id': 999999},
          {'id': 81, 'name': 'Crypto', 'kind': 'crypto'},
        ],
        defaults: [
          {'tender_type_id': 501, 'branch_id': null, 'financial_account_id': 71},
          {'tender_type_id': 777, 'branch_id': null, 'financial_account_id': 71},
          {'tender_type_id': 501, 'branch_id': 999999, 'financial_account_id': 71},
          {'tender_type_id': 501, 'branch_id': branchId, 'financial_account_id': 80},
        ],
      ));

      expect((await reader().accounts()).map((a) => a.id), [71]);
      expect(await reader().defaults(), hasLength(1));
    });

    group('and the accounts each payment method may use', () {
      const elahly = {'id': 73, 'name': 'Elahly', 'kind': 'bank', 'sort_order': 2};
      const toCib = {'tender_type_id': 501, 'financial_account_id': 71};
      const toElahly = {'tender_type_id': 501, 'financial_account_id': 73};
      const cibDefault = {
        'tender_type_id': 501, 'branch_id': null, 'financial_account_id': 71,
      };

      Future<Set<int>> linked() async {
        final localCard = (await db.query(
          pg.config,
          'SELECT id FROM pos_tender_types WHERE business_id = @r AND platform_id = 501',
          parameters: {'r': businessId},
        )).first[0]! as int;
        final links = await reader().links();
        expect(links.every((l) => l.tenderTypeId == localCard), isTrue,
            reason: 'the LOCAL method id, not the platform\'s 501');
        return {for (final l in links) l.accountId};
      }

      test('are taken, and replaced by the next bundle', () async {
        await seed(bundle(1, accounts: [bank, elahly], defaults: [cibDefault], links: [toCib, toElahly]));
        expect(await linked(), {71, 73});

        await seed(bundle(2, accounts: [bank, elahly], defaults: [cibDefault], links: [toCib]));
        expect(await linked(), {71});

        await seed(bundle(3, accounts: [bank, elahly], defaults: const [], links: const []));
        expect(await linked(), isEmpty);
      });

      test('a pair it cannot place is skipped, and the rest still seed', () async {
        await seed(bundle(1, accounts: [bank], links: [
          toCib,
          toElahly,
          {'tender_type_id': 777, 'financial_account_id': 71},
          {'financial_account_id': 71},
        ]));
        expect(await linked(), {71});
      });

      test('an older platform sends defaults and no links: each default is its '
          'method\'s only account', () async {
        await seed(bundle(1, accounts: [bank, elahly], defaults: [cibDefault], links: [toCib, toElahly]));
        await seed(bundle(2, accounts: [bank, elahly], defaults: [cibDefault]));
        expect(await linked(), {71});
      });

      test('a default the till holds stays linked whatever the links say',
          () async {
        await seed(bundle(1, accounts: [bank, elahly], defaults: [cibDefault], links: [toCib]));
        await seed(bundle(2, accounts: [bank, elahly], links: [toElahly]));
        expect(await linked(), {71, 73});
      });

      test('a platform that sends neither changes nothing', () async {
        await seed(bundle(1, accounts: [bank, elahly], defaults: [cibDefault], links: [toCib, toElahly]));
        await seed(bundle(2));
        expect(await linked(), {71, 73});
      });
    });
  });

  test('the branches an account can be tied to are this business\'s own', () async {
    final other = (await db.query(
      pg.config,
      "INSERT INTO pos_businesses (slug, name) VALUES ('o2', 'O2') RETURNING id",
    )).first[0]! as int;
    await db.query(
      pg.config,
      "INSERT INTO pos_branches (business_id, code, name) VALUES (@r, 'Z', 'Zed')",
      parameters: {'r': other},
    );

    expect((await reader().branches()).map((b) => b.name), ['Main']);
  });
}
