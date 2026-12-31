import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:sqlite3/sqlite3.dart' as sq;

import '../../core/config/deployment.dart';
import '../postgres/pos_database.dart' show PosDbException, PosDbFailure;
import '../sql/sql.dart';
import 'sqlite_statement.dart';

/// A cloud till's data: one encrypted SQLite file (pos-cloud-single-till-sqlite).
///
/// **One connection, one writer.** A till is one machine with one app on it, so
/// every statement goes through one connection, one at a time: a transaction is
/// `BEGIN IMMEDIATE` (it takes the file's write lock up front, which is what
/// PostgreSQL's `FOR UPDATE` gave each row) and nothing else runs until it
/// commits or rolls back. A read issued from inside a transaction's callback
/// runs inside that transaction instead of waiting for it.
///
/// **Encrypted.** SQLite3MultipleCiphers in SQLCipher-compatible mode, keyed
/// with 32 random bytes the till keeps in its secret store ([key]). A file
/// copied off the machine is unreadable without that store.
///
/// **Durable.** Write-ahead log, `synchronous = FULL`: a sale the cashier was
/// told is saved has reached the disk (BR-7).
class SqliteDatabase implements SqlDatabase {
  SqliteDatabase({
    String? path,
    Future<String> Function()? locate,
    required this.key,
    this.upgrade,
    this.onOpen,
  }) : assert(path != null || locate != null, 'a file, or a way to find it'),
       _path = path,
       _locate = locate;

  /// What must be true of the file before anything reads it, run once each
  /// time it is opened, first, in a transaction of its own (XORD-141: a cloud
  /// till brought up to the schema of the build it was updated to).
  ///
  /// Unlike [onOpen], a failure here is not swallowed. It is rolled back
  /// whole, the file is closed again, and the statement that opened it
  /// throws — as does every statement after it, each of which tries the open
  /// again. That is the point: the alternative, opening anyway, is a till
  /// that sells on a schema its build does not match and fails at whichever
  /// screen first reads what is new, mid-service. Refusing at the open puts
  /// the till on the start screen's "can't open its database" instead,
  /// before a shift, with the reason underneath for support.
  final Future<void> Function(SqlDatabase database)? upgrade;

  /// Upkeep run once each time the file is opened, after [upgrade] has
  /// committed and ahead of the statement that opened it, in a transaction of
  /// its own (XORD-133: a cloud till's own defaults, seeded where a wizard of
  /// an older build left them out).
  ///
  /// Statements it issues through this database run inside that transaction;
  /// queued behind the opening statement instead, they would wait for it for
  /// ever. A failure rolls the upkeep back and is swallowed: the till opening
  /// its own sales is worth more than any repair, and a file with no schema
  /// yet — the first open during setup — is expected to refuse it.
  final Future<void> Function(SqlDatabase database)? onOpen;

  /// The file, or how to find it (the app's support folder is only known
  /// asynchronously). Created on first open.
  final String? _path;
  final Future<String> Function()? _locate;

  /// The file's key: 32 bytes, as 64 hex characters. Null refuses to open,
  /// so a till never writes an unencrypted file.
  final Future<String?> Function() key;

  sq.Database? _db;

  /// The tail of the queue every statement waits in.
  Future<void> _tail = Future.value();

  static final _inTransaction = Object();

  @override
  SqlDialect get dialect => SqlDialect.sqlite;

  /// The open file, opening (and keying) it the first time.
  Future<sq.Database> _open() async {
    final existing = _db;
    if (existing != null) return existing;
    final hex = await key();
    if (hex == null || !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(hex)) {
      throw PosDbException(
        PosDbFailure.auth,
        'No key for this till\'s data file.',
      );
    }
    final sq.Database db;
    try {
      final path = _path ?? await _locate!();
      await File(path).parent.create(recursive: true);
      db = sq.sqlite3.open(path);
      try {
        db.execute("PRAGMA cipher = 'sqlcipher'");
        db.execute('PRAGMA legacy = 4');
        db.execute("PRAGMA key = \"x'$hex'\"");
        // The first read is what proves the key: a wrong one fails here, as
        // "file is not a database", not on the first sale.
        db.select('SELECT count(*) FROM sqlite_master');
        db.execute('PRAGMA journal_mode = WAL');
        db.execute('PRAGMA synchronous = FULL');
        db.execute('PRAGMA foreign_keys = ON');
        db.execute('PRAGMA busy_timeout = 5000');
        _registerFunctions(db);
      } on Object {
        db.close();
        rethrow;
      }
    } on PosDbException {
      rethrow;
    } on Object catch (error) {
      throw _translate(error);
    }
    // Not kept as [_db] until [upgrade] has committed: kept first, a failed
    // upgrade would leave the next statement an open file it never upgraded.
    if (upgrade case final upgrade?) {
      try {
        await _alone(db, upgrade);
      } on Object catch (error) {
        db.close();
        // `query`, whatever went wrong: the start screen reads `auth` as a
        // key problem and `missingDatabase` as a lost file, and neither is
        // what to tell the person at the counter about a schema.
        throw switch (error) {
          PosDbException(failure: PosDbFailure.query) => error,
          PosDbException(:final raw, :final sqlState) => PosDbException(
            PosDbFailure.query,
            raw,
            sqlState: sqlState,
          ),
          _ => PosDbException(PosDbFailure.query, error),
        };
      }
    }
    if (onOpen case final upkeep?) {
      try {
        await _alone(db, upkeep);
      } on Object {
        // See [onOpen] for why a repair that fails is not a till that fails.
      }
    }
    return _db = db;
  }

  /// [work] in a transaction of its own on [db], which nothing else can use
  /// yet: committed if it returns, rolled back whole if it throws.
  Future<void> _alone(
    sq.Database db,
    Future<void> Function(SqlDatabase) work,
  ) async {
    final tx = _SqliteTx(db);
    try {
      db.execute('BEGIN IMMEDIATE');
      await runZoned(() => work(this), zoneValues: {_inTransaction: tx});
      db.execute(tx.rolledBack ? 'ROLLBACK' : 'COMMIT');
    } on Object {
      if (db.autocommit == false) db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// `now()` and `gen_random_uuid()`, by the names the repositories call.
  static void _registerFunctions(sq.Database db) {
    db.createFunction(
      functionName: 'now',
      argumentCount: const sq.AllowedArgumentCount(0),
      deterministic: false,
      directOnly: false,
      function: (_) => SqliteStatement.isoUtc(DateTime.now()),
    );
    db.createFunction(
      functionName: 'gen_random_uuid',
      argumentCount: const sq.AllowedArgumentCount(0),
      deterministic: false,
      directOnly: false,
      function: (_) => uuidV4(),
    );
  }

  /// Run [work] alone: after everything queued before it, before anything
  /// queued after.
  Future<T> _serialised<T>(Future<T> Function() work) {
    final result = _tail.then((_) => work());
    _tail = result.then((_) {}, onError: (_) {});
    return result;
  }

  @override
  Future<T> runTx<T>(
    DeploymentConfig config,
    Future<T> Function(TxSession) action,
  ) async {
    // Already inside a transaction (a repository calling another from its
    // callback): join it rather than queue behind it for ever.
    if (Zone.current[_inTransaction] case final _SqliteTx tx) {
      return action(tx);
    }
    return _serialised(() async {
      final db = await _open();
      final tx = _SqliteTx(db);
      try {
        db.execute('BEGIN IMMEDIATE');
      } on Object catch (error) {
        throw _translate(error);
      }
      try {
        final result = await runZoned(
          () => action(tx),
          zoneValues: {_inTransaction: tx},
        );
        db.execute(tx.rolledBack ? 'ROLLBACK' : 'COMMIT');
        return result;
      } on Object catch (error) {
        if (db.autocommit == false) db.execute('ROLLBACK');
        if (error is PosDbException) rethrow;
        throw _translate(error);
      }
    });
  }

  @override
  Future<Result> query(
    DeploymentConfig config,
    String sql, {
    Object? parameters,
  }) async {
    if (Zone.current[_inTransaction] case final _SqliteTx tx) {
      return tx.execute(Sql.named(sql), parameters: parameters);
    }
    return _serialised(() async {
      final db = await _open();
      try {
        return _run(db, sql, parameters);
      } on Object catch (error) {
        throw _translate(error);
      }
    });
  }

  @override
  Future<PosDbFailure?> probe(DeploymentConfig config) async {
    try {
      await query(config, 'SELECT 1');
      return null;
    } on PosDbException catch (error) {
      return error.failure;
    }
  }

  @override
  Future<void> close() async {
    await _serialised(() async {
      _db?.close();
      _db = null;
    });
  }

  /// Close the file and delete it, with the journal files SQLite keeps beside
  /// it. **Destroys every sale in it**; only the guarded "change business"
  /// action calls this (tablet-cloud-onboarding, Stage 5). A later open creates
  /// a new empty file, which needs a key again.
  Future<void> deleteFile() async {
    await close();
    await _serialised(() async {
      final path = _path ?? await _locate!();
      for (final suffix in const ['', '-wal', '-shm', '-journal']) {
        final file = File('$path$suffix');
        if (await file.exists()) await file.delete();
      }
    });
  }

  /// A consistent copy of the whole file at [target], encrypted with the same
  /// key — the day-close backup (`VACUUM INTO`).
  Future<void> copyTo(String target) => _serialised(() async {
    final db = await _open();
    try {
      final escaped = target.replaceAll("'", "''");
      db.execute("VACUUM INTO '$escaped'");
    } on Object catch (error) {
      throw _translate(error);
    }
  });

  /// Run one statement — schema text with several statements, which takes no
  /// parameters, runs as it is.
  Future<void> executeScript(String script) => _serialised(() async {
    final db = await _open();
    try {
      db.execute(script);
    } on Object catch (error) {
      throw _translate(error);
    }
  });
}

class _SqliteTx implements TxSession {
  _SqliteTx(this._db);

  final sq.Database _db;
  bool rolledBack = false;

  @override
  Future<Result> execute(Object query, {Object? parameters}) async {
    final text = query is Sql ? query.text : query.toString();
    try {
      return _run(_db, text, parameters);
    } on Object catch (error) {
      throw _translate(error);
    }
  }

  @override
  Future<void> rollback() async => rolledBack = true;
}

final _changes = RegExp(
  r'^\s*(WITH\b.*?\)\s*)?(INSERT|UPDATE|DELETE|REPLACE)\b',
  caseSensitive: false,
  dotAll: true,
);

final _truncate = RegExp(
  r'^\s*TRUNCATE\s+(?:TABLE\s+)?(.+?)(\s+RESTART\s+IDENTITY)?(\s+CASCADE)?\s*;?\s*$',
  caseSensitive: false,
  dotAll: true,
);

/// PostgreSQL's `TRUNCATE a, b [RESTART IDENTITY] [CASCADE]`, which SQLite
/// does not have: the tables are emptied — with CASCADE, every table that
/// refers to them however indirectly first — and with RESTART IDENTITY their
/// ids start again from 1. Row triggers fire, so an append-only table still
/// refuses, as PostgreSQL's TRUNCATE triggers make it refuse.
Result _runTruncate(sq.Database db, RegExpMatch m) {
  final named = [
    for (final t in m[1]!.split(',')) t.trim().replaceAll('"', ''),
  ];
  final order = <String>[];
  if (m[3] != null) {
    final refersTo = <String, Set<String>>{};
    for (final row in db.select(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    )) {
      final table = row.values.first! as String;
      for (final fk in db.select(
        'SELECT "table" FROM pragma_foreign_key_list(?)',
        [table],
      )) {
        refersTo.putIfAbsent(fk.values.first! as String, () => {}).add(table);
      }
    }
    void visit(String table) {
      if (order.contains(table)) return;
      for (final child in refersTo[table] ?? const <String>{}) {
        if (child != table) visit(child);
      }
      order.add(table);
    }

    named.forEach(visit);
  } else {
    order.addAll(named);
  }
  for (final table in order) {
    db.execute('DELETE FROM "$table"');
    if (m[2] != null) {
      db.execute('DELETE FROM sqlite_sequence WHERE name = ?', [table]);
    }
  }
  return Result(const [], affectedRows: 0);
}

Result _run(sq.Database db, String text, Object? parameters) {
  if (_truncate.firstMatch(text) case final m?) return _runTruncate(db, m);
  final statement = SqliteStatement.from(text, parameters);
  final prepared = db.prepare(statement.sql);
  try {
    final rows = prepared.select(statement.values);
    return Result([
      for (final row in rows) ResultRow(List<Object?>.of(row.values)),
    ], affectedRows: _changes.hasMatch(text) ? db.updatedRows : 0);
  } finally {
    prepared.close();
  }
}

/// A SQLite failure as the till's own: the same [PosDbFailure] kinds, and the
/// SQLSTATE PostgreSQL would have sent for the constraint kinds a repository
/// asks about (`23505` duplicate, `23503` reference, `23514` check, `23502`
/// missing value, `42703` no such column, `42P01` no such table).
PosDbException _translate(Object error) {
  if (error is PosDbException) return error;
  if (error is sq.SqliteException) {
    final message = error.message.toLowerCase();
    final sqlState = switch (error.extendedResultCode) {
      2067 || 1555 => '23505', // UNIQUE, PRIMARY KEY
      787 => '23503', // FOREIGN KEY
      275 => '23514', // CHECK
      1299 => '23502', // NOT NULL
      _ when message.contains('no such column') => '42703',
      _ when message.contains('no such table') => '42P01',
      // A trigger's RAISE(ABORT, …): the repositories' own refusals, which
      // PostgreSQL raised as P0001 with the same message.
      _ when error.resultCode == 19 => 'P0001',
      _ => null,
    };
    final failure = switch (error.resultCode) {
      26 => PosDbFailure.auth, // NOTADB: wrong key, or not our file
      14 => PosDbFailure.missingDatabase, // CANTOPEN
      _ => PosDbFailure.query,
    };
    return PosDbException(failure, error, sqlState: sqlState);
  }
  return PosDbException(PosDbFailure.classify(error), error);
}

/// A random (version 4) UUID, as PostgreSQL's `gen_random_uuid()` writes one.
String uuidV4() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')];
  return '${hex.sublist(0, 4).join()}-${hex.sublist(4, 6).join()}-'
      '${hex.sublist(6, 8).join()}-${hex.sublist(8, 10).join()}-'
      '${hex.sublist(10).join()}';
}

/// A new key for a new till's file: 32 random bytes as 64 hex characters.
String newSqliteKey() {
  final random = Random.secure();
  return [
    for (var i = 0; i < 32; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}
