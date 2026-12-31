import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/labels.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';

/// XORD-101: the platform answers in the till's language.
///
/// The platform's `SetLocale` middleware (global, `bootstrap/app.php`) takes
/// `X-Locale: ar|en`; the till sent nothing, so on 14 Dec 2026 an Arabic
/// setup wizard showed the seat-limit refusal in English although the
/// platform's `lang/ar` already had it.
void main() {
  group('X-Locale', () {
    Future<Map<String, dynamic>> headersFor(String? Function() locale) async {
      final adapter = _Recording();
      final api = PosCloudApi(
        baseUrl: 'https://demo.example.test',
        locale: locale,
        client: Dio(BaseOptions(validateStatus: (_) => true))
          ..httpClientAdapter = adapter,
      );
      await api.heartbeat(const {});
      return adapter.headers.single;
    }

    test('is sent on every request, in the till\'s language', () async {
      expect((await headersFor(() => 'ar'))['X-Locale'], 'ar');
      expect((await headersFor(() => 'en'))['X-Locale'], 'en');
    });

    test('is read per request, so a language switch applies to the next call',
        () async {
      var language = 'ar';
      final adapter = _Recording();
      final api = PosCloudApi(
        baseUrl: 'https://demo.example.test',
        locale: () => language,
        client: Dio(BaseOptions(validateStatus: (_) => true))
          ..httpClientAdapter = adapter,
      );
      await api.heartbeat(const {});
      language = 'en';
      await api.heartbeat(const {});
      expect(adapter.headers.map((h) => h['X-Locale']), ['ar', 'en']);
    });

    test('is left off for a language the platform does not speak', () async {
      // `SetLocale` ignores anything but ar|en; sending it would say nothing
      // and look like it meant something.
      expect((await headersFor(() => 'fr')).containsKey('X-Locale'), isFalse);
      expect((await headersFor(() => null)).containsKey('X-Locale'), isFalse);
    });

    test('the till\'s client follows the screen language', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(deploymentProvider.notifier)
          .apply(
            const DeploymentConfig(
              mode: DeploymentMode.cloud,
              baseUrl: 'https://demo.example.test',
            ),
          );
      final api = container.read(posCloudApiProvider)!;
      expect(api.locale, 'ar', reason: 'an unconfigured till opens in Arabic');

      container.read(localeProvider.notifier).apply('en');
      expect(api.locale, 'en', reason: 'the same client, not a rebuilt one');
      expect(container.read(posCloudApiProvider), same(api));
    });
  });

  group('the seat-limit refusal', () {
    const en = EnStrings();
    const ar = ArStrings();

    test('the platform\'s sentence wins: it carries the counts', () {
      const platform = 'تغطي هذه الخطة 1 جهازًا وهناك 1 قيد الاستخدام بالفعل.';
      expect(
        provisioningRefusal(ar, 'TERMINAL_SEAT_LIMIT', fallback: platform),
        platform,
      );
    });

    test('with no sentence from the platform, the till\'s own, in the '
        'wizard\'s language', () {
      expect(
        provisioningRefusal(ar, 'TERMINAL_SEAT_LIMIT', fallback: ''),
        ar.refusalTerminalSeatLimit,
      );
      expect(
        provisioningRefusal(en, 'TERMINAL_SEAT_LIMIT', fallback: ''),
        en.refusalTerminalSeatLimit,
      );
      expect(ar.refusalTerminalSeatLimit, isNot(en.refusalTerminalSeatLimit));
      expect(ar.refusalTerminalSeatLimit, isNotEmpty);
    });
  });
}

/// Answers 200 `{}` and keeps the headers of every request.
class _Recording implements HttpClientAdapter {
  final headers = <Map<String, dynamic>>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    headers.add(Map.of(options.headers));
    return ResponseBody.fromString(
      jsonEncode(const <String, Object?>{}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
