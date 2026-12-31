import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/labels.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/data/cloud/device_token_vault.dart';
import 'package:shared_module/data/postgres/pos_database.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:xorder_pos_cloud/data/cloud/cloud_provisioning_repository.dart';

/// Only the owner sets up a cloud till (pos-cloud-sign-in-setup, D3, AC-7).
///
/// The platform lets any account holding `pos.provision` provision a terminal;
/// the till is stricter, and reads the role the login reply carries
/// (`UserResource.role`: `RESTAURANT_ADMIN` for the owner). A refused account
/// must not reach the branch list, the terminal list, a pairing code or a
/// registration — the token it was issued goes no further than the reply.
void main() {
  late _Platform platform;

  CloudProvisioningRepository repository() => CloudProvisioningRepository(
    api: PosCloudApi(
      baseUrl: 'http://127.0.0.1:9',
      client: Dio(BaseOptions(validateStatus: (_) => true))
        ..httpClientAdapter = platform,
    ),
    vault: DeviceTokenVault(),
    database: PosDatabase(credentials: InMemoryPosDbCredentials('unused')),
    config: const DeploymentConfig(
      mode: DeploymentMode.cloud,
      baseUrl: 'http://127.0.0.1:9',
      tenantSlug: 'cafe-nile',
    ),
    fingerprint: () async => 'fingerprint',
  );

  Map<String, Object?> login(String role) => {
    'token': 'jwt-for-$role',
    'data': {
      'role': role,
      'restaurant': {'name': 'Cafe Nile'},
    },
  };

  const branches = {
    'data': [
      {
        'id': 1,
        'name': 'Maadi',
        'code': 'MAADI',
        'supported_order_types': ['takeaway'],
      },
    ],
  };
  const terminals = {'data': <Object?>[]};

  group('signing in', () {
    test('the owner goes on to the branches and the tills', () async {
      platform = _Platform({
        '/api/auth/login': (200, login('RESTAURANT_ADMIN')),
        '/api/dashboard/branches': (200, branches),
        '/api/dashboard/pos/terminals': (200, terminals),
      });

      final result = await repository().connect(
        tenantSlug: 'cafe-nile',
        username: 'owner',
        password: 'secret',
      );

      expect(result.succeeded, isTrue);
      expect(result.tenantName, 'Cafe Nile');
      expect(result.branches.single.name, 'Maadi');
    });

    test('each till carries what it last reported, so the wizard can say '
        'whether it may be replaced (pos-replace-till-on-setup)', () async {
      platform = _Platform({
        '/api/auth/login': (200, login('RESTAURANT_ADMIN')),
        '/api/dashboard/branches': (200, branches),
        '/api/dashboard/pos/terminals': (
          200,
          {
            'data': [
              {
                'id': 6,
                'name': 'كاشير ١',
                'branch_id': 1,
                'state': 'active',
                'shift_open': true,
                'pending_count': 3,
                'last_seen_at': '2026-12-28T10:15:00+00:00',
              },
              // An older server, or a till that never reported: nothing
              // reported is not a reason to refuse.
              {'id': 7, 'name': 'Bar', 'branch_id': 1, 'state': 'active'},
            ],
          },
        ),
      });

      final result = await repository().connect(
        tenantSlug: 'cafe-nile',
        username: 'owner',
        password: 'secret',
      );

      final busy = result.terminals.firstWhere((t) => t.id == 6);
      expect(busy.shiftOpen, isTrue);
      expect(busy.pendingCount, 3);
      expect(busy.lastSeenAt, DateTime.utc(2026, 12, 28, 10, 15).toLocal());
      expect(busy.isReplaceable, isFalse);

      final quiet = result.terminals.firstWhere((t) => t.id == 7);
      expect(quiet.shiftOpen, isFalse);
      expect(quiet.pendingCount, 0);
      expect(quiet.lastSeenAt, isNull);
      expect(quiet.isReplaceable, isTrue);
      expect(quiet.isAdoptable, isFalse);
    });

    test('any other account is refused, and nothing more is asked', () async {
      platform = _Platform({
        '/api/auth/login': (200, login('RESTAURANT_STAFF')),
        '/api/dashboard/branches': (200, branches),
        '/api/dashboard/pos/terminals': (200, terminals),
      });

      final result = await repository().connect(
        tenantSlug: 'cafe-nile',
        username: 'manager',
        password: 'secret',
      );

      expect(result.succeeded, isFalse);
      expect(result.code, 'NOT_OWNER');
      expect(platform.paths, ['/api/auth/login']);
    });

    test('a reply with no role is not taken for the owner', () async {
      platform = _Platform({
        '/api/auth/login': (200, {'token': 'jwt', 'data': <String, Object?>{}}),
      });

      final result = await repository().connect(
        tenantSlug: 'cafe-nile',
        username: 'owner',
        password: 'secret',
      );

      expect(result.code, 'NOT_OWNER');
      expect(platform.paths, ['/api/auth/login']);
    });

    test('a wrong password is still a wrong password', () async {
      platform = _Platform({
        '/api/auth/login': (401, {'message': 'These credentials do not match'}),
      });

      final result = await repository().connect(
        tenantSlug: 'cafe-nile',
        username: 'owner',
        password: 'wrong',
      );

      expect(result.code, 'CREDENTIALS_REJECTED');
    });
  });

  group('a sign-in that does not succeed leaves nothing behind '
      '(tablet-cloud-onboarding AC-3)', () {
    // The vault is the one thing a sign-in could leave on the tablet; the
    // business itself is written only by `complete()`, which these never reach.
    CloudProvisioningRepository withVault(
      DeviceTokenVault vault,
      HttpClientAdapter adapter,
    ) => CloudProvisioningRepository(
      api: PosCloudApi(
        baseUrl: 'http://127.0.0.1:9',
        client: Dio(BaseOptions(validateStatus: (_) => true))
          ..httpClientAdapter = adapter,
      ),
      vault: vault,
      database: PosDatabase(credentials: InMemoryPosDbCredentials('unused')),
      config: const DeploymentConfig(
        mode: DeploymentMode.cloud,
        baseUrl: 'http://127.0.0.1:9',
        tenantSlug: 'cafe-nile',
      ),
      fingerprint: () async => 'fingerprint',
    );

    test('no internet is named, and no token is kept', () async {
      final vault = DeviceTokenVault();

      final result = await withVault(
        vault,
        _Down(),
      ).connect(tenantSlug: 'cafe-nile', username: 'owner', password: 'secret');

      expect(result.succeeded, isFalse);
      expect(result.code, 'PLATFORM_UNREACHABLE');
      expect(vault.isSet, isFalse);
    });

    test('a wrong password keeps no token', () async {
      final vault = DeviceTokenVault();

      final result = await withVault(
        vault,
        _Platform({
          '/api/auth/login': (401, {'message': 'no'}),
        }),
      ).connect(tenantSlug: 'cafe-nile', username: 'owner', password: 'bad');

      expect(result.code, 'CREDENTIALS_REJECTED');
      expect(vault.isSet, isFalse);
    });

    test('a staff account keeps no token', () async {
      final vault = DeviceTokenVault();

      final result = await withVault(
        vault,
        _Platform({'/api/auth/login': (200, login('RESTAURANT_STAFF'))}),
      ).connect(tenantSlug: 'cafe-nile', username: 'staff', password: 'pw');

      expect(result.code, 'NOT_OWNER');
      expect(vault.isSet, isFalse);
    });

    test('a throttled login is not reported as a wrong password', () async {
      final vault = DeviceTokenVault();

      final result = await withVault(
        vault,
        _Platform({
          '/api/auth/login': (429, {'message': 'Too many'}),
        }),
      ).connect(tenantSlug: 'cafe-nile', username: 'owner', password: 'pw');

      expect(result.succeeded, isFalse);
      expect(result.code, isNot('CREDENTIALS_REJECTED'));
      expect(vault.isSet, isFalse);
    });
  });

  group('a registration whose answer was lost (tablet-cloud-onboarding)', () {
    test(
      'is retried with the same transaction id, so it is one terminal',
      () async {
        final adapter = _DropsFirstRegister();
        final repo = CloudProvisioningRepository(
          api: PosCloudApi(
            baseUrl: 'http://127.0.0.1:9',
            client: Dio(BaseOptions(validateStatus: (_) => true))
              ..httpClientAdapter = adapter,
          ),
          vault: DeviceTokenVault(),
          database: PosDatabase(
            credentials: InMemoryPosDbCredentials('unused'),
          ),
          config: const DeploymentConfig(
            mode: DeploymentMode.cloud,
            baseUrl: 'http://127.0.0.1:9',
            tenantSlug: 'cafe-nile',
          ),
          fingerprint: () async => 'fingerprint',
        );

        Future<ClaimResult> register() => repo.registerManually(
          tenantSlug: 'cafe-nile',
          username: 'owner',
          password: 'secret',
          terminalName: 'Tablet',
          branchId: 1,
          installId: null,
        );

        final first = await register();
        expect(first.claim, isNull);
        expect(first.code, 'PLATFORM_UNREACHABLE');

        final second = await register();
        expect(second.claim, isNotNull);

        expect(adapter.transactionIds, hasLength(2));
        expect(adapter.transactionIds[0], adapter.transactionIds[1]);

        // Once answered, the id is spent: a later registration is a new one.
        await register();
        expect(adapter.transactionIds, hasLength(3));
        expect(adapter.transactionIds[2], isNot(adapter.transactionIds[0]));
      },
    );
  });

  group('adopting and registering sign in again, and check again', () {
    test('a non-owner cannot adopt a waiting till', () async {
      platform = _Platform({
        '/api/auth/login': (200, login('RESTAURANT_STAFF')),
      });

      final result = await repository().adoptTerminal(
        tenantSlug: 'cafe-nile',
        username: 'manager',
        password: 'secret',
        terminalId: 11,
      );

      expect(result.claim, isNull);
      expect(result.code, 'NOT_OWNER');
      expect(platform.paths, ['/api/auth/login']);
    });

    test('a non-owner cannot register a new till', () async {
      platform = _Platform({
        '/api/auth/login': (200, login('RESTAURANT_STAFF')),
      });

      final result = await repository().registerManually(
        tenantSlug: 'cafe-nile',
        username: 'manager',
        password: 'secret',
        terminalName: 'Counter 3',
        branchId: 1,
        installId: null,
      );

      expect(result.claim, isNull);
      expect(result.code, 'NOT_OWNER');
      expect(platform.paths, ['/api/auth/login']);
    });

    test('a full till count is said as the platform said it', () async {
      platform = _Platform({
        '/api/auth/login': (200, login('RESTAURANT_ADMIN')),
        '/api/pos/terminals/register': (
          422,
          {
            'code': 'TERMINAL_SEAT_LIMIT',
            'message': 'All 2 tills are in use.',
            'details': {
              'seats': {'max': 2, 'claimed': 2, 'occupied': 2},
            },
          },
        ),
      });

      final result = await repository().registerManually(
        tenantSlug: 'cafe-nile',
        username: 'owner',
        password: 'secret',
        terminalName: 'Counter 3',
        branchId: 1,
        installId: null,
      );

      expect(result.claim, isNull);
      expect(result.code, 'TERMINAL_SEAT_LIMIT');
      expect(result.message, 'All 2 tills are in use.');
    });

    test('a full till count with no sentence is said in the wizard\'s '
        'language (XORD-101)', () async {
      platform = _Platform({
        '/api/auth/login': (200, login('RESTAURANT_ADMIN')),
        '/api/pos/terminals/register': (
          422,
          {'code': 'TERMINAL_SEAT_LIMIT'},
        ),
      });

      final result = await repository().registerManually(
        tenantSlug: 'cafe-nile',
        username: 'owner',
        password: 'secret',
        terminalName: 'Counter 3',
        branchId: 1,
        installId: null,
      );

      expect(result.code, 'TERMINAL_SEAT_LIMIT');
      expect(
        provisioningRefusal(
          const ArStrings(),
          result.code,
          fallback: result.message!,
        ),
        const ArStrings().refusalTerminalSeatLimit,
        reason: 'an English sentence made up on the till was the old answer',
      );
    });
  });
}

/// A platform that answers each path with a scripted status and JSON body, and
/// remembers the paths it was asked for, in order. A path it was not given is
/// a 404, so an unexpected call shows up as a recorded path, not a hang.
class _Platform implements HttpClientAdapter {
  _Platform(this.replies);

  final Map<String, (int, Map<String, Object?>)> replies;
  final paths = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    paths.add(path);
    final (status, body) = replies[path] ?? (404, const {'message': 'none'});
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// No route to the platform at all: the adapter throws what Dio throws.
class _Down implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => throw DioException.connectionError(
    requestOptions: options,
    reason: 'no route to host',
  );

  @override
  void close({bool force = false}) {}
}

/// Sign-in works; the first registration's reply never arrives, later ones do.
class _DropsFirstRegister implements HttpClientAdapter {
  final transactionIds = <Object?>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Map<String, Object?> body;
    var status = 200;
    switch (options.uri.path) {
      case '/api/auth/login':
        body = {
          'token': 'jwt',
          'data': {'role': 'RESTAURANT_ADMIN'},
        };
      case '/api/pos/terminals/register':
        transactionIds.add((options.data as Map)['client_transaction_id']);
        if (transactionIds.length == 1) {
          throw DioException.connectionTimeout(
            timeout: const Duration(seconds: 1),
            requestOptions: options,
          );
        }
        status = 201;
        body = {
          'device_token': 'xdt_test',
          'terminal': {'id': 5, 'branch_id': 1, 'name': 'Tablet'},
        };
      default:
        status = 404;
        body = const {'message': 'none'};
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
