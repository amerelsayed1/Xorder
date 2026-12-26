import 'package:flutter_test/flutter_test.dart';
import 'package:xorder_pos_waiter/mode.dart';

/// Where the cloud flavor's wire is served, and when it may be plaintext.
void main() {
  test('by default the cloud wire is https on xorder.io, under the slug', () {
    expect(
      cloudWaiterUri('Demo ', domain: 'xorder.io', scheme: 'https', debug: false).toString(),
      'https://xorder.io/api/pos/waiter/demo',
    );
  });

  test('a debug build may be pointed at a local plaintext stack', () {
    expect(
      cloudWaiterUri('mahsoub-restaurnt', domain: '192.168.1.20:8080', scheme: 'http', debug: true).toString(),
      'http://192.168.1.20:8080/api/pos/waiter/mahsoub-restaurnt',
    );
  });

  test('a release build ignores the plaintext setting', () {
    expect(
      cloudWaiterUri('demo', domain: 'localhost:8080', scheme: 'http', debug: false).scheme,
      'https',
    );
  });
}
