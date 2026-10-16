import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class LichessService {
  static const String _baseUrl = 'lichess.org';

  /// Kullanıcının analiz edilmiş oyunlarını çeker.
  /// [username]: Lichess kullanıcı adı
  /// [count]: Analiz edilecek oyun sayısı (Örn: 50)
  /// [onlyAnalysed]: Sadece analizli oyunları getirir (API seviyesinde).
  Future<List<Map<String, dynamic>>> fetchGamesForAnalysis({
    required String username,
    int count = 50,
    bool onlyAnalysed = false,
    int? until,
  }) async {
    // 1. URL Oluşturma
    // 'evals=true': Lichess'in motor analizlerini (ACPL) getirir (Hayati Önemli!)
    // 'pgnInJson=true': Hamleleri JSON içinde sunar, parse etmesi kolaylaşır.
    // 'perfType': Rapid, Blitz ve Bullet oyunlarını al
    // ...
    final queryParams = {
      'max': count.toString(),
      'evals': 'true',
      'pgnInJson': 'true',
      'clocks': 'true',
      'opening': 'true',
      'literate': 'true',
      'perfType': 'rapid,blitz,bullet,classical',
    };

    if (onlyAnalysed) {
      queryParams['analysed'] = 'true';
    }

    if (until != null) {
      queryParams['until'] = until.toString();
    }

    final uri = Uri.https(_baseUrl, '/api/games/user/$username', queryParams);
// ...

    try {
      // 2. İsteği Gönder (NDJSON formatı istenir)
      final response = await http.get(
        uri,
        headers: {'Accept': 'application/x-ndjson'},
      );

      if (response.statusCode == 200) {
        return _parseNdjson(response.body);
      } else if (response.statusCode == 404) {
        throw Exception("Böyle bir Lichess hesabı bulunamadı.");
      } else {
        throw Exception('API Hatası: ${response.statusCode}');
      }
    } catch (e) {
      // Re-throw if it's already an Exception we created above
      if (e.toString().contains("Böyle bir Lichess hesabı")) rethrow;
      throw Exception('Bağlantı hatası: $e');
    }
  }

  /// Lichess NDJSON (Satır bazlı JSON) yanıtını parse eder.
  List<Map<String, dynamic>> _parseNdjson(String body) {
    final List<Map<String, dynamic>> games = [];

    // Satır satır ayır (Her satır bir oyundur)
    const LineSplitter splitter = LineSplitter();
    final List<String> lines = splitter.convert(body);

    for (final line in lines) {
      if (line.trim().isEmpty) continue;

      try {
        final Map<String, dynamic> rawGame = jsonDecode(line);
        games.add(rawGame);
      } catch (e) {
        if (kDebugMode) debugPrint("Satır parse hatası: $e"); // Bozuk veriyi atla
      }
    }
    return games;
  }

  /// Kullanıcı profili ve rating bilgilerini çeker
  Future<Map<String, dynamic>?> fetchUserProfile(String username) async {
    final uri = Uri.https(_baseUrl, '/api/user/$username');
    try {
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
      return null;
    } catch (e) {
      if (kDebugMode) debugPrint("Lichess Profil Hatası: $e");
      return null;
    }
  }

  /// Günün bulmacasını çeker
  Future<Map<String, dynamic>?> fetchDailyPuzzle() async {
    final uri = Uri.https(_baseUrl, '/api/puzzle/daily');
    try {
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
      return null;
    } catch (e) {
      if (kDebugMode) debugPrint("Puzzle Hatası: $e");
      return null;
    }
  }
}
