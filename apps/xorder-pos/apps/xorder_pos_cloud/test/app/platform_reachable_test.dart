import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/domain/models/sync_outcome.dart';

/// XORD-104: whether the last pass reached the platform reaches the state the
/// sync pill reads. `PosUiState.online` was a prototype toggle nothing ever
/// called, so a cloud till with its cable out still said "synced".
void main() {
  late ProviderContainer container;

  setUp(() => container = ProviderContainer());
  tearDown(() => container.dispose());

  test('a till starts online, before any pass has said otherwise', () {
    expect(container.read(posUiProvider).online, isTrue);
  });

  test('a pass that could not reach the platform turns the pill offline, '
      'and one that could turns it back', () {
    applySyncOutcome(
      container,
      const SyncOutcome(drain: DrainReport(), platformReached: false),
    );
    expect(container.read(posUiProvider).online, isFalse);

    applySyncOutcome(container, const SyncOutcome(drain: DrainReport()));
    expect(container.read(posUiProvider).online, isTrue);
  });

  test('the rest of the sale screen state survives the change', () {
    container.read(posUiProvider.notifier)
      ..selectCategory(7)
      ..setQuery('kofta');
    applySyncOutcome(
      container,
      const SyncOutcome(drain: DrainReport(), platformReached: false),
    );
    final ui = container.read(posUiProvider);
    expect(ui.selectedCategoryId, 7);
    expect(ui.query, 'kofta');
  });
}
