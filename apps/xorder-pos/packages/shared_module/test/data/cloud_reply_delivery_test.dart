import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';

/// Whether an unanswered request may still have reached the platform
/// (review 2026-11-29, M1). The table queue folds later edits into a queued
/// add only when the platform certainly never saw it.
void main() {
  Future<CloudReply> failWith(DioException Function(RequestOptions) error) {
    final dio = Dio(BaseOptions(validateStatus: (_) => true))
      ..httpClientAdapter = _Failing(error);
    final api = PosCloudApi(baseUrl: 'https://demo.example.test', client: dio);
    return api.tableOps(5, {'ops': []});
  }

  test('a socket that never opened: offline, never delivered', () async {
    final reply = await failWith(
      (o) => DioException.connectionError(
        requestOptions: o,
        reason: 'refused',
        error: const SocketException('Connection refused'),
      ),
    );
    expect(reply.offline, isTrue);
    expect(reply.maybeDelivered, isFalse);
  });

  test('a connect timeout: never delivered', () async {
    final reply = await failWith(
      (o) => DioException.connectionTimeout(
        requestOptions: o,
        timeout: const Duration(seconds: 10),
      ),
    );
    expect(reply.maybeDelivered, isFalse);
  });

  test('closed before the answer came back: may have been delivered', () async {
    final reply = await failWith(
      (o) => DioException.connectionError(
        requestOptions: o,
        reason: 'Connection closed before full header was received',
        error: const HttpException(
          'Connection closed before full header was received',
        ),
      ),
    );
    expect(reply.offline, isTrue);
    expect(reply.maybeDelivered, isTrue);
  });

  test('no answer within the receive timeout: may have been delivered', () async {
    final reply = await failWith(
      (o) => DioException.receiveTimeout(
        requestOptions: o,
        timeout: const Duration(seconds: 30),
      ),
    );
    expect(reply.maybeDelivered, isTrue);
  });
}

class _Failing implements HttpClientAdapter {
  _Failing(this._error);
  final DioException Function(RequestOptions) _error;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => throw _error(options);

  @override
  void close({bool force = false}) {}
}
