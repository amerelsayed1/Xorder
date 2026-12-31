import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/domain/models/permissions.dart';
import 'package:shared_module/domain/models/shift.dart';

/// A cloud till's owner, as the platform describes them.
///
/// The platform sends a restaurant owner every capability it knows. It has no
/// `terminal.manage` — that string exists only on the till — so the owner on a
/// cloud till could not open Settings, pair a waiter handheld, or pass the
/// terminal reset's PIN gate. `pos.provision` (create terminals, issue pairing
/// codes) is the platform's nearest key and now carries it.
PosStaff _staffHolding(Set<String> platformCapabilities) => PosStaff(
  id: 2,
  name: 'Owner',
  username: 'owner',
  capabilities: platformCapabilities,
);

void main() {
  test('a person the platform lets provision terminals may manage this one', () {
    final owner = _staffHolding({'pos.operate', 'pos.provision'});

    expect(owner.can(PosCapability.terminalManage), isTrue);
  });

  test('a cashier without pos.provision does not get it', () {
    final cashier = _staffHolding({'pos.operate', 'pos.shift_open'});

    expect(cashier.can(PosCapability.terminalManage), isFalse);
  });

  test('the owner does not gain Admin Mode or backups from it', () {
    final owner = _staffHolding({'pos.operate', 'pos.provision'});

    expect(owner.can(PosCapability.adminEnter), isFalse);
    expect(owner.can(PosCapability.backupManage), isFalse);
  });

  test('the canonical set carries it, which is what the seeder stores', () {
    expect(
      PosCapability.canonicalAll({'pos.provision'}),
      containsAll(['pos.provision', PosCapability.terminalManage]),
    );
  });
}
