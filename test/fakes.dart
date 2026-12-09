import 'package:chessdna/models/player_data.dart';
import 'package:chessdna/request.dart';
import 'package:chessdna/services/api_client.dart';
import 'package:chessdna/services/chess_com_service.dart';
import 'package:chessdna/services/storage_service.dart';

/// A minimal game in the app's shared (Lichess-like) shape.
Map<String, dynamic> game(
  String id,
  int createdAt, {
  String white = 'me',
  String black = 'them',
  String speed = 'blitz',
  String? winner,
}) =>
    {
      'id': id,
      'createdAt': createdAt,
      'speed': speed,
      'perf': speed,
      if (winner != null) 'winner': winner,
      'players': {
        'white': {
          'user': {'name': white}
        },
        'black': {
          'user': {'name': black}
        },
      },
    };

class FakeLichess extends LichessService {
  List<Map<String, dynamic>> games = [];

  /// Returned for `onlyAnalysed` requests (Piece DNA); defaults to [games].
  List<Map<String, dynamic>>? analysedGames;
  bool missing = false;

  /// The profile request answers with something that is not JSON.
  bool malformed = false;

  /// Extra profile fields, e.g. `perfs`.
  Map<String, dynamic> profile = {};

  @override
  Future<List<Map<String, dynamic>>> fetchGamesForAnalysis({
    required String username,
    int count = 50,
    bool onlyAnalysed = false,
    int? until,
  }) async =>
      (onlyAnalysed ? analysedGames ?? games : games)
          .where((g) => until == null || (g['createdAt'] as int) < until)
          .take(count)
          .toList();

  @override
  Future<Map<String, dynamic>?> fetchUserProfile(String username) async {
    if (missing) throw const AppException(AppErrorCode.notFound);
    if (malformed) throw const FormatException('Unexpected character');
    return {'username': username, ...profile};
  }
}

class FakeChessCom extends ChessComService {
  List<Map<String, dynamic>> games = [];

  @override
  Future<List<Map<String, dynamic>>> fetchGames({
    required String username,
    int count = 100,
    int? until,
  }) async =>
      games
          .where((g) => until == null || (g['createdAt'] as int) < until)
          .take(count)
          .toList();

  @override
  Future<Map<String, dynamic>?> fetchUserStats(String username) async => {};
}

class MemoryStorage extends StorageService {
  final Map<String, String> accounts = {};
  final Map<String, List<Map<String, dynamic>>> cache = {};
  final Map<String, Map<String, dynamic>> profiles = {};
  final List<PlayerData> saved = [];

  @override
  Future<String?> getAccount(String platform) async => accounts[platform];
  @override
  Future<void> setAccount(String platform, String username) async =>
      accounts[platform] = username;
  @override
  Future<void> clearAccount(String platform) async => accounts.remove(platform);
  @override
  Future<void> saveCachedGames(String platform, String username,
          List<Map<String, dynamic>> games) async =>
      cache['$platform:$username'] = games;
  @override
  Future<List<Map<String, dynamic>>> getCachedGames(
          String platform, String username) async =>
      cache['$platform:$username'] ?? [];
  @override
  Future<void> clearCachedGames(String platform, String username) async =>
      cache.remove('$platform:$username');
  @override
  Future<void> removeLegacyAnalysis() async {}

  @override
  Future<Map<String, dynamic>?> getCachedProfile(String platform) async =>
      profiles[platform];
  @override
  Future<void> saveCachedProfile(
      String platform, Map<String, dynamic>? profile) async {
    if (profile == null) {
      profiles.remove(platform);
    } else {
      profiles[platform] = profile;
    }
  }

  @override
  Future<List<PlayerData>> getSaved() async => List.of(saved);
  @override
  Future<void> saveToFavorites(PlayerData data) async {
    saved.removeWhere(
        (p) => p.username.toLowerCase() == data.username.toLowerCase());
    saved.insert(0, data);
  }

  @override
  Future<void> deleteFromSaved(PlayerData data) async => saved.remove(data);
}
