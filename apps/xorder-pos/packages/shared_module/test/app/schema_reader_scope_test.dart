import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/app/schema_providers.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/data/sql/embedded_datastore.dart';

/// XORD-075's check is between a till and a branch database other tills
/// share. A cloud till's database is a file only it opens, which nothing on
/// the till migrates after an update and which no door on it can upgrade —
/// gated, it would stop for good on "update the database first".
void main() {
  ProviderContainer containerFor({EmbeddedDatastore? embedded}) {
    final container = ProviderContainer(
      overrides: [
        setupCompleteProvider.overrideWith(_Configured.new),
        deploymentProvider.overrideWith(
          () => _Fixed(
            DeploymentConfig.unconfigured.copyWith(
              databaseHost: DeploymentConfig.localhost,
            ),
          ),
        ),
        embeddedDatastoreProvider.overrideWithValue(embedded),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('a till on a branch database asks it', () {
    expect(containerFor().read(appliedSchemaVersionsReaderProvider), isNotNull);
  });

  test('a till whose database is its own file does not', () {
    expect(
      containerFor(
        embedded: _File(),
      ).read(appliedSchemaVersionsReaderProvider),
      isNull,
    );
  });
}

class _Configured extends SetupCompletionController {
  @override
  bool build() => true;
}

class _Fixed extends DeploymentController {
  _Fixed(this.value);

  final DeploymentConfig value;

  @override
  DeploymentConfig build() => value;
}

class _File implements EmbeddedDatastore {
  @override
  Future<EmbeddedDatastoreReport> prepare(DeploymentConfig config) =>
      throw UnimplementedError();
}
