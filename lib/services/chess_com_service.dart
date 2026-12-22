import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../models/game_stats.dart' show openingNameFromUrl;
import 'api_client.dart';

class ChessComService {
  static const String _baseUrl = 'api.chess.com';

  /// Fetches up to [count] games, newest first, walking the monthly archives
  /// backwards. With [until] (ms) only older games are returned.
  Future<List<Map<String, dynamic>>> fetchGames({
    required String username,
    int count = 100,
    int? until,
  }) async {
    final archivesRes = await ApiClient.get(
        Uri.https(_baseUrl, '/pub/player/$username/games/archives'));
    final archiveUrls = List<String>.from(
            (jsonDecode(archivesRes.body) as Map)['archives'] ?? const [])
        .reversed
        .where((url) => until == null || !archiveIsAfter(url, until))
        .toList();

    final games = <Map<String, dynamic>>[];
    // Two archives at a time: faster than one-by-one, still polite.
    for (int i = 0; i < archiveUrls.length && games.length < count; i += 2) {
      final batch = archiveUrls.skip(i).take(2).toList();
      final months = await Future.wait(batch.map((url) async {
        // A busy month of a very active player is several megabytes.
        final response = await ApiClient.get(Uri.parse(url),
            timeout: const Duration(seconds: 40));
        final body = response.body;
        return Isolate.run(() => normalizeArchive(body, until));
      }));
      for (final month in months) {
        games.addAll(month.take(count - games.length));
        if (games.length >= count) break;
      }
    }
    return games;
  }

  /// True when the monthly archive at [url] (".../games/YYYY/MM") starts
  /// after [until] (ms), so none of its games can be older than [until].
  /// Unrecognised URLs are kept.
  @visibleForTesting
  static bool archiveIsAfter(String url, int until) {
    final match = RegExp(r'/(\d{4})/(\d{2})/?$').firstMatch(url);
    if (match == null) return false;
    final monthStart =
        DateTime.utc(int.parse(match.group(1)!), int.parse(match.group(2)!));
    return monthStart.millisecondsSinceEpoch > until;
  }

  Future<Map<String, dynamic>?> fetchUserStats(String username) async {
    final response =
        await ApiClient.get(Uri.https(_baseUrl, '/pub/player/$username/stats'));
    return jsonDecode(response.body);
  }
}

/// Parses one monthly archive into the app's Lichess-like game shape,
/// newest first. Runs in a background isolate.
@visibleForTesting
List<Map<String, dynamic>> normalizeArchive(String body, int? until) {
  final List<dynamic> raw = (jsonDecode(body) as Map)['games'] ?? const [];
  final games = <Map<String, dynamic>>[];
  for (final game in raw.reversed) {
    if (game is! Map<String, dynamic> || game['pgn'] == null) continue;
    if (game['rules'] != null && game['rules'] != 'chess') continue;
    final normalized = _normalizeGame(game);
    if (until != null && normalized['createdAt'] >= until) continue;
    games.add(normalized);
  }
  return games;
}

Map<String, dynamic> _normalizeGame(Map<String, dynamic> raw) {
  final white = raw['white'] as Map? ?? const {};
  final black = raw['black'] as Map? ?? const {};
  final pgn = raw['pgn'] as String;
  final eco = RegExp(r'\[ECO "([^"]+)"\]').firstMatch(pgn)?.group(1);
  final openingUrl = raw['eco']?.toString() ??
      RegExp(r'\[ECOUrl "([^"]+)"\]').firstMatch(pgn)?.group(1);

  return {
    'id': raw['url'] ?? raw['uuid'],
    'moves': _cleanPgn(pgn),
    'createdAt': ((raw['end_time'] ?? 0) as int) * 1000,
    'rated': raw['rated'] == true,
    'speed': raw['time_class'] ?? 'unknown',
    'perf': raw['time_class'] ?? 'unknown',
    'status': _status(white['result'], black['result']),
    'eco': eco,
    'opening': {'eco': eco, 'name': openingNameFromUrl(openingUrl)},
    if (raw['initial_setup'] != null &&
        raw['initial_setup'] !=
            'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1')
      'initialFen': raw['initial_setup'],
    'players': {
      'white': {
        'user': {'name': white['username'] ?? 'White', 'id': white['username']},
        'rating': white['rating'],
      },
      'black': {
        'user': {'name': black['username'] ?? 'Black', 'id': black['username']},
        'rating': black['rating'],
      },
    },
    'winner': white['result'] == 'win'
        ? 'white'
        : black['result'] == 'win'
            ? 'black'
            : null,
    // The public API has no engine analysis.
    'analysis': null,
    'clocks': _extractClocks(pgn),
  };
}

/// Maps Chess.com result codes to Lichess game statuses.
String _status(dynamic whiteResult, dynamic blackResult) {
  final loser = whiteResult == 'win' ? blackResult : whiteResult;
  switch (loser) {
    case 'checkmated':
      return 'mate';
    case 'resigned':
      return 'resign';
    case 'timeout':
      return 'outoftime';
    case 'abandoned':
      return 'timeout';
    case 'stalemate':
      return 'stalemate';
    case 'agreed':
    case 'repetition':
    case 'insufficient':
    case '50move':
    case 'timevsinsufficient':
      return 'draw';
    default:
      return 'unknown';
  }
}

List<int> _extractClocks(String pgn) {
  final clocks = <int>[];
  final regExp = RegExp(r'\[%clk\s+(\d+):(\d+):(\d+(\.\d+)?)\]');
  for (final match in regExp.allMatches(pgn)) {
    final seconds = int.parse(match.group(1)!) * 3600 +
        int.parse(match.group(2)!) * 60 +
        double.parse(match.group(3)!);
    clocks.add((seconds * 100).toInt());
  }
  return clocks;
}

String _cleanPgn(String rawPgn) {
  return rawPgn
      .replaceAll(RegExp(r'\[[^\]]*\]'), ' ') // headers
      .replaceAll(RegExp(r'\{[^}]*\}'), ' ') // comments incl. clocks
      .replaceAll(RegExp(r'\([^)]*\)'), ' ') // variations
      .replaceAll(RegExp(r'\$\d+'), ' ') // NAGs
      .replaceAll(RegExp(r'\d+\.+'), ' ') // move numbers
      .replaceAll(RegExp(r'(1-0|0-1|1/2-1/2|\*)\s*$'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}
