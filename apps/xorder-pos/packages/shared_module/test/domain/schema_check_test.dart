import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/domain/models/schema_check.dart';

/// XORD-075: which side of a till/database version mismatch must move.
void main() {
  SchemaAgreement compare(Set<int> applied, Set<int> known) =>
      SchemaCheck.compare(applied: applied, known: known).agreement;

  test('the same migrations: current', () {
    expect(compare({1, 2, 3}, {1, 2, 3}), SchemaAgreement.current);
  });

  test('a migration the build has never heard of: the till is behind', () {
    final check = SchemaCheck.compare(applied: {1, 2, 3, 4}, known: {1, 2, 3});
    expect(check.agreement, SchemaAgreement.tillBehind);
    expect((check.databaseVersion, check.tillVersion), (4, 3));
  });

  test('a migration the database lacks: the database is behind', () {
    final check = SchemaCheck.compare(applied: {1, 2}, known: {1, 2, 3});
    expect(check.agreement, SchemaAgreement.databaseBehind);
    expect((check.databaseVersion, check.tillVersion), (2, 3));
  });

  test('the same highest number from two lines of work is not current', () {
    // A database that ran 70 from one branch, a build that carries a
    // different 69 and no 70: a highest-number check would call this current.
    expect(compare({1, 2, 70}, {1, 2, 69, 70}), SchemaAgreement.databaseBehind);
    expect(compare({1, 2, 69, 71}, {1, 2, 69, 70}), SchemaAgreement.tillBehind);
  });

  test('a database ahead in one way and behind in another: update the till '
      'first, it must not write there', () {
    expect(compare({1, 3}, {1, 2}), SchemaAgreement.tillBehind);
  });
}
