import 'package:flutter_test/flutter_test.dart';
import 'package:xorder_pos_waiter/mode.dart';
import 'package:xorder_pos_waiter/strings.dart';
import 'package:xorder_waiter_link/xorder_waiter_link.dart';

/// XORD-203: a phone whose branch was closed is told so at sign-in; any other
/// refusal keeps the general words.
void main() {
  for (final s in <WaiterStrings>[const EnWaiterStrings(WaiterMode.cloud), const ArWaiterStrings(WaiterMode.cloud)]) {
    test('a closed branch has its own words: ${s.runtimeType}', () {
      expect(
        s.failure(const WaiterLinkFailure(WaiterError.notPermitted, 403, detail: 'branch_not_set')),
        s.branchNotSet,
      );
      expect(s.failure(const WaiterLinkFailure(WaiterError.notPermitted, 403)), s.notPermitted);
      expect(
        s.failure(const WaiterLinkFailure(WaiterError.notPermitted, 403, detail: 'service_unavailable')),
        s.notPermitted,
      );
      expect(s.branchNotSet, isNot(s.notPermitted));
    });
  }
}
