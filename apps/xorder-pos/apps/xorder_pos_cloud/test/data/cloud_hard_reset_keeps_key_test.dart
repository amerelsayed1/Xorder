import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/data/config/file_secret_store.dart';
import 'package:shared_module/data/config/setup_progress_store.dart';
import 'package:shared_module/data/config/terminal_config_store.dart';
import 'package:shared_module/features/licensing/data/file_license_store.dart';
import 'package:shared_module/features/licensing/data/licence_check_store.dart';
import 'package:xorder_pos_cloud/data/local/cloud_datastore.dart';
import 'package:xorder_pos_cloud/wiring.dart';
import 'package:xorder_pos_test_support/fakes.dart';

/// pos-hard-reset-from-set-up-till, AC-5: the cloud app's hard reset keeps the
/// key to the till's encrypted data file.
///
/// A cloud till keeps its sales, unsent ones included, in one encrypted file.
/// The hard reset wipes every saved secret, and the key is one of them; the
/// shared package leaves the survivors empty and this app names the key
/// (`cloudOverrides`). Without it the file could never be read again, and the
/// reset promises not to touch a sale.
///
/// This uses the cloud app's REAL overrides, so a change to its wiring that
/// drops the key fails here. The OS keychain itself is not exercised: the
/// store is the in-memory one from `fakeRepositoryOverrides`.
void main() {
  test('a hard reset on the cloud app keeps the data-file key and wipes the '
      'rest', () async {
    // Real files in a temporary folder, as `hard_reset_test.dart` does: the
    // reset deletes through the stores, and path_provider needs a device.
    final directory = await Directory.systemTemp.createTemp('xorder_cloud_hr');
    addTearDown(() => directory.delete(recursive: true));
    Future<Directory> here() async => directory;

    final container = ProviderContainer(
      overrides: [
        ...fakeRepositoryOverrides(),
        ...cloudOverrides(),
        terminalConfigStoreProvider.overrideWithValue(
          FileTerminalConfigStore(directory: here),
        ),
        setupProgressStoreProvider.overrideWithValue(
          FileSetupProgressStore(directory: here),
        ),
        licenseStoreProvider.overrideWithValue(
          FileLicenseStore(directory: here),
        ),
        licenceCheckStoreProvider.overrideWithValue(
          FileLicenceCheckStore(directory: here),
        ),
        adminDbSecretStoreProvider.overrideWithValue(
          FileSecretStore(
            key: FileSecretStore.adminPasswordKey,
            directory: here,
          ),
        ),
        secretsFileProvider.overrideWithValue(
          FileSecretStore(
            key: FileSecretStore.databasePasswordKey,
            directory: here,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final secrets = container.read(secretStoreProvider);
    await secrets.write(cloudDataKeyName, 'k' * 64);
    await secrets.write(FileSecretStore.deviceTokenKey, 'a-device-token');

    await container.read(terminalResetProvider).runHard();

    expect(await secrets.read(cloudDataKeyName), 'k' * 64);
    expect(await secrets.read(FileSecretStore.deviceTokenKey), isNull);
  });
}
