import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'services/api_client.dart';

class LichessService {
  static const String _baseUrl = 'lichess.org';

  /// Fetches the user's games, newest first.
  /// [onlyAnalysed] limits the export to games with a server analysis.
  /// [until] returns only games created before that timestamp (ms).
  Future<List<Map<String, dynamic>>> fetchGamesForAnalysis({
    required String username,
    int count = 50,
    bool onlyAnalysed = false,
    int? until,
  }) async {
    final queryParams = {
      'max': count.toString(),
      'evals': 'true',
      'clocks': 'true',
      'opening': 'true',
      'perfType': 'rapid,blitz,bullet,classical',
      if (onlyAnalysed) 'analysed': 'true',
      if (until != null) 'until': until.toString(),
    };

    final uri = Uri.https(_baseUrl, '/api/games/user/$username', queryParams);
    // The export streams at roughly 20 games per second.
    final response = await ApiClient.get(
      uri,
      headers: {'Accept': 'application/x-ndjson'},
      timeout: Duration(seconds: 30 + count ~/ 5),
    );
    final body = response.body;
    // With several perf types the export can return more than `max`.
    final games = await Isolate.run(() => parseNdjson(body));
    return games.length > count ? games.sublist(0, count) : games;
  }

  Future<Map<String, dynamic>?> fetchUserProfile(String username) async {
    final response =
        await ApiClient.get(Uri.https(_baseUrl, '/api/user/$username'));
    final profile = jsonDecode(response.body) as Map<String, dynamic>;
    // Closed accounts are still served, flagged as disabled.
    if (profile['disabled'] == true) {
      throw const AppException(AppErrorCode.notFound);
    }
    return profile;
  }

  Future<Map<String, dynamic>?> fetchDailyPuzzle() async {
    try {
      final response =
          await ApiClient.get(Uri.https(_baseUrl, '/api/puzzle/daily'));
      return jsonDecode(response.body);
    } catch (e) {
      if (kDebugMode) debugPrint('Puzzle error: $e');
      return null;
    }
  }
}

/// Parses Lichess NDJSON (one game per line), skipping broken lines.
List<Map<String, dynamic>> parseNdjson(String body) {
  final games = <Map<String, dynamic>>[];
  for (final line in const LineSplitter().convert(body)) {
    if (line.trim().isEmpty) continue;
    try {
      games.add(jsonDecode(line) as Map<String, dynamic>);
    } catch (_) {}
  }
  return games;
}
