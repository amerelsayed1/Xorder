/// Whether this build of the till and the database it opened agree on the
/// schema (XORD-075).
///
/// Every till of an offline branch shares one PostgreSQL. Migrations 62 and
/// 64 renamed tables, so a till one build behind the database, or one build
/// ahead of it, failed on its first query with a raw SQL error — and one till
/// updated mid-service took the others down with it. The till now asks
/// first, and stops at a screen that says which side has to be updated.
enum SchemaAgreement {
  /// The database holds exactly the migrations this build knows.
  current,

  /// The database holds a migration this build has never heard of: the
  /// database was upgraded by a newer build. **This till** must be updated.
  /// Never allowed to sell, because an older build writing to a newer schema
  /// is how a renamed column turns into a lost sale.
  tillBehind,

  /// This build knows a migration the database has not applied: the till was
  /// updated before the database. **The database** must be updated — by the
  /// installer on the computer that holds it, or by the back office's door.
  databaseBehind,
}

/// What the check found, with the two versions for whoever is on the phone.
class SchemaCheck {
  const SchemaCheck({
    required this.agreement,
    required this.databaseVersion,
    required this.tillVersion,
  });

  /// Compare the versions the database has [applied] with the ones this
  /// build [known]s.
  ///
  /// **Sets, not the highest number.** Two branches of development each add
  /// a migration, and a database that ran one of them has the same highest
  /// version as a build that carries the other; only the sets tell them
  /// apart. A database with a version this build lacks is [tillBehind] even
  /// if it also lacks one this build has: that till must not write to it
  /// whatever else is true, and updating the till is the step that comes
  /// first.
  factory SchemaCheck.compare({
    required Set<int> applied,
    required Iterable<int> known,
  }) {
    final build = known.toSet();
    final agreement = applied.difference(build).isNotEmpty
        ? SchemaAgreement.tillBehind
        : build.difference(applied).isNotEmpty
        ? SchemaAgreement.databaseBehind
        : SchemaAgreement.current;
    int highest(Iterable<int> versions) =>
        versions.fold(0, (top, v) => v > top ? v : top);
    return SchemaCheck(
      agreement: agreement,
      databaseVersion: highest(applied),
      tillVersion: highest(build),
    );
  }

  final SchemaAgreement agreement;

  /// The highest migration the database has applied. 0 when none.
  final int databaseVersion;

  /// The highest migration this build carries.
  final int tillVersion;

  bool get isCurrent => agreement == SchemaAgreement.current;
}
