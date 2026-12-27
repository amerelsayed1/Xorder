import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/data/postgres/postgres_orders_repository.dart';
import 'package:shared_module/data/sql/sql.dart';

/// Owner, 27 Dec 2026: a cloud till speaks the language its business is set
/// to in the dashboard, picked up after every sync pass.
void main() {
  group('screenLanguageFor', () {
    test('takes the two languages the till speaks', () {
      expect(screenLanguageFor('ar'), 'ar');
      expect(screenLanguageFor('EN'), 'en');
      expect(screenLanguageFor(' en '), 'en');
    });
    test('and nothing else', () {
      expect(screenLanguageFor(null), isNull);
      expect(screenLanguageFor(''), isNull);
      expect(screenLanguageFor('fr'), isNull);
    });
  });

  ProviderContainer tillWith(SqlDatabase db, {bool setUp = true}) {
    final container = ProviderContainer(
      overrides: [
        posDatabaseProvider.overrideWithValue(db),
        posWriteContextProvider.overrideWithValue(
          setUp
              ? const PosWriteContext(
                  businessId: 7,
                  branchId: 1,
                  terminalId: 'T1',
                  branchCode: 'MAIN',
                )
              : null,
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('the business language replaces the one on screen', () async {
    final db = _Answers('en');
    final container = tillWith(db);
    container.read(localeProvider.notifier).apply('ar');

    await followBusinessLanguage(container);

    expect(container.read(localeProvider).languageCode, 'en');
    expect(db.asked, [7], reason: 'this business, not another');
  });

  test('a language the till does not speak leaves the screen alone', () async {
    final container = tillWith(_Answers('fr'));
    container.read(localeProvider.notifier).apply('ar');

    await followBusinessLanguage(container);

    expect(container.read(localeProvider).languageCode, 'ar');
  });

  test('no row, a broken database, or no business: nothing changes and '
      'nothing throws', () async {
    for (final db in [
      _Answers(null, empty: true),
      _Answers(null, fails: true),
    ]) {
      final container = tillWith(db);
      container.read(localeProvider.notifier).apply('ar');
      await followBusinessLanguage(container);
      expect(container.read(localeProvider).languageCode, 'ar');
    }
    final unset = tillWith(_Answers('en'), setUp: false);
    unset.read(localeProvider.notifier).apply('ar');
    await followBusinessLanguage(unset);
    expect(unset.read(localeProvider).languageCode, 'ar');
  });
}

class _Answers implements SqlDatabase {
  _Answers(this.language, {this.empty = false, this.fails = false});

  final String? language;
  final bool empty;
  final bool fails;
  final asked = <Object?>[];

  @override
  Future<Result> query(
    DeploymentConfig config,
    String sql, {
    Object? parameters,
  }) async {
    if (fails) throw StateError('database unreachable');
    asked.add((parameters as Map)['r']);
    return Result([
      if (!empty) ResultRow([language]),
    ], affectedRows: 0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
