import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/domain/models/held_sync.dart';
import 'package:xorder_pos_cloud/data/cloud/outbox_drain.dart';

/// XORD-110: every code the drain writes to `quarantine_code` is one the till
/// can put into words.
///
/// The list of what a held record means lives in the shared package
/// (`QuarantineCode`) and the drain that writes the codes lives here, and the
/// shared package may not import this app — so nothing made the two agree.
/// The free-bill codes (XORD-107) were added to the drain only, and a comped
/// table held for a person read "held for a reason this version does not
/// recognise" on the very till that held it.
void main() {
  /// What the drain holds a record under: the platform's refusals it decides
  /// condemn the record ([OutboxDrain.classify]), and its own codes. The two
  /// literals are written inline in the drain.
  final written = <String>{
    for (final code in const [
      'VALIDATION_FAILED',
      'IDEMPOTENCY_PAYLOAD_MISMATCH',
      'MENU_ITEM_NOT_FOUND',
      'BRANCH_NOT_IN_TENANT',
      'CUSTOMER_NOT_FOUND',
      'REFUND_EXCEEDS_SOLD',
    ])
      if (OutboxDrain.classify(code) == DrainAction.quarantine) code,
    OutboxDrain.tenderNotFromPlatform,
    OutboxDrain.refundHasNoLines,
    OutboxDrain.freeBillSettleHeld,
    OutboxDrain.freeBillCheckChanged,
    'SALE_NEVER_QUEUED',
    'LOCAL_SOURCE_MISSING',
  };

  test('the platform refusals listed here are the ones the drain holds', () {
    expect(written, hasLength(12));
  });

  for (final code in written) {
    test('$code is a reason the till can name', () {
      expect(QuarantineCode.fromWire(code), isNot(QuarantineCode.unknown));
      expect(QuarantineCode.fromWire(code).wire, code);
    });
  }
}
