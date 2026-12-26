import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/domain/models/sync_outcome.dart';

/// XORD-098: a pass that could not apply the platform's bundle reaches the
/// state the sync pill reads. The same wiring trap as `terminal_rejected_test`:
/// a field the pass computes and nobody reads is invisible to a widget test.
void main() {
  late ProviderContainer container;

  setUp(() => container = ProviderContainer());
  tearDown(() => container.dispose());

  test('a till starts not behind', () {
    expect(container.read(platformBundleBehindProvider), isFalse);
  });

  test('a till behind the platform reaches the UI state, and clears', () {
    applySyncOutcome(
      container,
      const SyncOutcome(drain: DrainReport(), behindPlatform: true),
    );
    expect(container.read(platformBundleBehindProvider), isTrue);

    applySyncOutcome(
      container,
      const SyncOutcome(drain: DrainReport(), reseeded: true),
    );
    expect(container.read(platformBundleBehindProvider), isFalse);
  });
}
