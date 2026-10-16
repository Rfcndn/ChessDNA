import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class ChessComService {
  static const String _baseUrl = 'api.chess.com';
  // Contact info required by Chess.com API policies
  static const Map<String, String> _headers = {
    'User-Agent': 'ChessDNA/1.0 (contact: chessdnaofficial@gmail.com)'
  };

  /// Fetches games for the last month(s) until [count] is reached.
  Future<List<Map<String, dynamic>>> fetchGames({
    required String username,
    int count = 100,
    int? until,
  }) async {
    List<Map<String, dynamic>> allGames = [];

    // 1. Get List of Archives (Monthly endpoints)
    final archivesUri =
        Uri.https(_baseUrl, '/pub/player/$username/games/archives');

    try {
      final archivesRes = await http.get(archivesUri, headers: _headers);
      if (archivesRes.statusCode == 404) {
        throw Exception("Chess.com kullanıcısı bulunamadı.");
      }
      if (archivesRes.statusCode != 200) {
        throw Exception("Chess.com API Hatası: ${archivesRes.statusCode}");
      }

      final Map<String, dynamic> archivesJson = jsonDecode(archivesRes.body);
      List<String> archiveUrls =
          List<String>.from(archivesJson['archives'] ?? []);

      // Reverse to get latest months first
      archiveUrls = archiveUrls.reversed.toList();

      // 2. Fetch games from archives until we satisfy count
      for (final url in archiveUrls) {
        if (allGames.length >= count) break;

        final response = await http.get(Uri.parse(url), headers: _headers);
        if (response.statusCode == 200) {
          final Map<String, dynamic> data = jsonDecode(response.body);
          List<dynamic> gamesList = data['games'] ?? [];

          // Reverse games in the month to get latest first
          gamesList = gamesList.reversed.toList();

          for (final game in gamesList) {
            if (allGames.length >= count) break;

            // Transform to match our internal format (similar to Lichess structure if possible)
            // Or just store raw compatibility.
            // Our app expects: 'pgn', 'createdAt' (or date), 'players', 'analysis' (optional)

            final normalized = _normalizeGame(game, username);
            if (normalized != null) {
              // Filtering: only games older than 'until' (if provided)
              if (until != null) {
                final int gameTime = normalized['createdAt'] ?? 0;
                if (gameTime >= until) continue; // Skip newer games
              }
              allGames.add(normalized);
            }
          }
        }
      }

      return allGames;
    } catch (e) {
      throw Exception("Chess.com bağlantı hatası: $e");
    }
  }

  Map<String, dynamic>? _normalizeGame(
      Map<String, dynamic> raw, String targetUser) {
    // Chess.com structure: { url, pgn, time_control, end_time, white: {rating, result, @id, username}, black: {...} }
    if (!raw.containsKey('pgn')) return null; // We need PGN

    return {
      'id': raw['url'] ?? DateTime.now().millisecondsSinceEpoch.toString(),
      'moves': _cleanPgn(
          raw['pgn']), // Mapped to 'moves' for Calculation compatibility
      'createdAt': (raw['end_time'] ?? 0) * 1000, // Unix timestamp (s) -> ms
      'rated': raw['rated'] == true,
      'speed': raw['time_class'] ?? 'unknown',
      'perf': raw['time_class'] ?? 'unknown',
      'players': {
        'white': {
          'user': {
            'name': raw['white']['username'] ?? 'White',
            'id': raw['white']['username'] ?? 'white'
          },
          'rating': raw['white']['rating'] ?? 0
        },
        'black': {
          'user': {
            'name': raw['black']['username'] ?? 'Black',
            'id': raw['black']['username'] ?? 'black'
          },
          'rating': raw['black']['rating'] ?? 0
        }
      },
      'winner': _determineWinner(raw),
      // Chess.com doesn't give analysis in public API usually, so 'analysis' will be null/empty
      'analysis': null,
      'clocks': _extractClocks(raw['pgn']),
    };
  }

  String? _determineWinner(Map<String, dynamic> raw) {
    if (raw['white']['result'] == 'win') return 'white';
    if (raw['black']['result'] == 'win') return 'black';
    return null; // Draw or aborted
  }

  List<int> _extractClocks(String? rawPgn) {
    if (rawPgn == null) return [];
    final List<int> clocks = [];

    // Regex for [%clk 0:00:59.9] or [%clk 0:05:00]
    final regExp = RegExp(r'\[%clk\s+(\d+):(\d+):(\d+(\.\d+)?)\]');
    final matches = regExp.allMatches(rawPgn);

    for (final match in matches) {
      if (match.groupCount >= 3) {
        final h = int.parse(match.group(1)!);
        final m = int.parse(match.group(2)!);
        final sVal = double.parse(match.group(3)!);

        final totalSeconds = (h * 3600) + (m * 60) + sVal;
        final centiSeconds = (totalSeconds * 100).toInt();
        clocks.add(centiSeconds);
      }
    }
    return clocks;
  }

  String _cleanPgn(String rawPgn) {
    var pgn = rawPgn;
    // 1. Remove Headers [...]
    pgn = pgn.replaceAll(RegExp(r'\[.*?\]', multiLine: true), ' ');
    // 2. Remove Comments { ... }
    pgn = pgn.replaceAll(RegExp(r'\{.*?\}', multiLine: true), ' ');
    // 3. Remove Variations ( ... )
    pgn = pgn.replaceAll(RegExp(r'\(.*?\)', multiLine: true), ' ');
    // 4. Remove Numeric Annotation Glyphs $...
    pgn = pgn.replaceAll(RegExp(r'\$\d+'), ' ');
    // 5. Remove Result at end
    pgn = pgn.replaceAll(RegExp(r'(1-0|0-1|1\/2-1\/2)\s*$'), '');

    return pgn.trim();
  }

  /// Fetches user stats (Blitz, Rapid, Bullet ratings)
  Future<Map<String, dynamic>?> fetchUserStats(String username) async {
    final uri = Uri.https(_baseUrl, '/pub/player/$username/stats');
    try {
      final response = await http.get(uri, headers: _headers);
      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
      return null;
    } catch (e) {
      if (kDebugMode) debugPrint("Chess.com Stats Error: $e");
      return null;
    }
  }
}
