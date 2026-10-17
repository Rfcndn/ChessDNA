import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

enum AppErrorCode { notFound, rateLimited, network, timeout, server, noGames }

/// Error shown to the user through the `error_<code>` localization key.
class AppException implements Exception {
  final AppErrorCode code;
  final String? detail;

  const AppException(this.code, [this.detail]);

  String get l10nKey => 'error_${code.name}';

  @override
  String toString() => 'AppException(${code.name}${detail == null ? '' : ': $detail'})';
}

/// Thin wrapper around `http.get` with a User-Agent, timeouts and errors
/// mapped to [AppException].
class ApiClient {
  static const String userAgent =
      'ChessDNA/1.0 (+https://github.com/Rfcndn/ChessDNA; contact: chessdnaofficial@gmail.com)';

  /// Lichess asks clients to wait a full minute after a 429.
  static final Map<String, DateTime> _blockedUntil = {};

  static Future<http.Response> get(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 15),
    Duration rateLimitPause = const Duration(minutes: 1),
  }) async {
    final blocked = _blockedUntil[uri.host];
    if (blocked != null && DateTime.now().isBefore(blocked)) {
      throw const AppException(AppErrorCode.rateLimited);
    }

    final http.Response response;
    try {
      response = await http
          .get(uri, headers: {'User-Agent': userAgent, ...headers})
          .timeout(timeout);
    } on TimeoutException {
      throw const AppException(AppErrorCode.timeout);
    } on SocketException catch (e) {
      throw AppException(AppErrorCode.network, e.message);
    } on http.ClientException catch (e) {
      throw AppException(AppErrorCode.network, e.message);
    }

    switch (response.statusCode) {
      case 200:
        return response;
      case 404:
        throw const AppException(AppErrorCode.notFound);
      case 429:
        _blockedUntil[uri.host] = DateTime.now().add(rateLimitPause);
        throw const AppException(AppErrorCode.rateLimited);
      default:
        throw AppException(AppErrorCode.server, 'HTTP ${response.statusCode}');
    }
  }
}
