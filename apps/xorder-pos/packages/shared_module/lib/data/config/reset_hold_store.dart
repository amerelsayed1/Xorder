import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Why the hard reset stays closed after an ordinary reset, if it does
/// (security review 2026-11-29, XORD-064 proposal, H3).
///
/// The hard reset throws away the licence, the device token and this
/// machine's identity, so it is offered only when the till could check that
/// nothing is left behind: a PIN was checked, no shift is open, nothing is
/// unsent. The ordinary reset is allowed in every case, because it is the
/// rescue. But once it has run, the till is "not set up" and has no database
/// to ask, so on its own the next reset would see nothing open and offer the
/// hard one: two steps around the rule.
///
/// So an ordinary reset taken while one of those checks failed leaves this
/// note behind, and the hard reset stays refused until setup finishes again
/// (when the till can ask its database once more). Nothing secret is in it.
abstract interface class ResetHoldStore {
  /// The reason the hard reset is held, or null when it is not.
  Future<String?> read();
  Future<void> write(String reason);
  Future<void> clear();
}

/// The note, in a small file beside `config.json`. The ordinary reset does
/// not delete it (that is the point); finishing setup and the hard reset do.
class FileResetHoldStore implements ResetHoldStore {
  FileResetHoldStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;

  static const fileName = 'reset-hold.txt';

  Future<File> _file() async {
    final directory = await _directory();
    await directory.create(recursive: true);
    return File(p.join(directory.path, fileName));
  }

  @override
  Future<String?> read() async {
    try {
      final file = await _file();
      if (!file.existsSync()) return null;
      final reason = (await file.readAsString()).trim();
      // A file that is there but empty still means "held": it was written for
      // a reason, and failing open would undo the rule.
      return reason.isEmpty ? 'unknown' : reason;
    } on FileSystemException {
      // Cannot tell: held, for the same reason.
      return 'unknown';
    }
  }

  @override
  Future<void> write(String reason) async {
    final target = await _file();
    final temporary = File('${target.path}.tmp');
    await temporary.writeAsString(reason, flush: true);
    await temporary.rename(target.path);
  }

  @override
  Future<void> clear() async {
    final file = await _file();
    if (file.existsSync()) await file.delete();
  }
}

/// For tests, and anything else that must not touch Application Support.
class InMemoryResetHoldStore implements ResetHoldStore {
  InMemoryResetHoldStore([this.reason]);

  String? reason;

  @override
  Future<String?> read() async => reason;

  @override
  Future<void> write(String reason) async => this.reason = reason;

  @override
  Future<void> clear() async => reason = null;
}
