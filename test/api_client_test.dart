import 'dart:async';
import 'dart:io';

import 'package:chessdna/services/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Matcher throwsApp(AppErrorCode code) =>
    throwsA(isA<AppException>().having((e) => e.code, 'code', code));

void main() {
  final uri = Uri.https('lichess.org', '/api/user/me');

  setUp(ApiClient.resetRateLimits);
  tearDown(() => ApiClient.testClient = null);

  test('sends the User-Agent and returns a 200 response', () async {
    late http.Request seen;
    ApiClient.testClient = MockClient((request) async {
      seen = request;
      return http.Response('ok', 200);
    });

    final response = await ApiClient.get(uri, headers: {'Accept': 'x'});

    expect(response.body, 'ok');
    expect(seen.headers['User-Agent'], ApiClient.userAgent);
    expect(seen.headers['Accept'], 'x');
  });

  test('maps status codes to error codes', () async {
    ApiClient.testClient = MockClient((_) async => http.Response('', 404));
    await expectLater(ApiClient.get(uri), throwsApp(AppErrorCode.notFound));

    ApiClient.testClient = MockClient((_) async => http.Response('', 503));
    await expectLater(ApiClient.get(uri), throwsApp(AppErrorCode.server));
  });

  test('after a 429 the host is left alone until the pause is over', () async {
    int calls = 0;
    ApiClient.testClient = MockClient((_) async {
      calls++;
      return http.Response('', calls == 1 ? 429 : 200);
    });
    const pause = Duration(milliseconds: 80);

    await expectLater(ApiClient.get(uri, rateLimitPause: pause),
        throwsApp(AppErrorCode.rateLimited));
    // Refused locally, without another request.
    await expectLater(ApiClient.get(uri), throwsApp(AppErrorCode.rateLimited));
    expect(calls, 1);

    // Other hosts are not affected.
    await ApiClient.get(Uri.https('api.chess.com', '/pub/player/me'));
    expect(calls, 2);

    await Future<void>.delayed(pause * 2);
    expect((await ApiClient.get(uri)).statusCode, 200);
    expect(calls, 3);
  });

  test('network failures and timeouts are reported as such', () async {
    ApiClient.testClient =
        MockClient((_) async => throw const SocketException('offline'));
    await expectLater(ApiClient.get(uri), throwsApp(AppErrorCode.network));

    ApiClient.testClient =
        MockClient((_) async => throw http.ClientException('reset'));
    await expectLater(ApiClient.get(uri), throwsApp(AppErrorCode.network));

    ApiClient.testClient = MockClient((_) => Completer<http.Response>().future);
    await expectLater(
        ApiClient.get(uri, timeout: const Duration(milliseconds: 20)),
        throwsApp(AppErrorCode.timeout));
  });
}
