import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/player_data.dart';

class StorageService {
  static const String _keyHistory = 'history_data';
  static const String _keySaved = 'saved_data';
  static const String _keyMyProfile = 'my_profile_username';
  static const String _keyLichessUser = 'lichess_user';
  static const String _keyChessComUser = 'chess_com_user';
  static const int _historyLimit = 20;

  // v2: only finished searches, mates stored as 'mate', white-relative.
  static const String _analysisPrefix = 'analysis_v2_';

  // Cache keys are now user-scoped to prevent stale data on user switch
  String _lichessGamesKey(String username) =>
      'lichess_games_cache_${username.toLowerCase()}';
  String _chessComGamesKey(String username) =>
      'chess_com_games_cache_${username.toLowerCase()}';

  Future<void> addToHistory(PlayerData data) async {
    final prefs = await SharedPreferences.getInstance();

    // Get current history
    List<PlayerData> history = await getHistory();

    // Check duplication (same user, same timestamp? Or just simply append new analyzes)
    // We append new analysis even if it's same user, because time is different.
    // Insert at beginning (newest first)
    history.insert(0, data);

    // Limit
    if (history.length > _historyLimit) {
      history = history.sublist(0, _historyLimit);
    }

    // Save
    final String jsonString =
        jsonEncode(history.map((e) => e.toJson()).toList());
    await prefs.setString(_keyHistory, jsonString);
  }

  Future<void> saveToFavorites(PlayerData data) async {
    final prefs = await SharedPreferences.getInstance();
    List<PlayerData> saved = await getSaved();

    // Avoid exact duplicates
    bool exists = saved.any((p) =>
        p.username == data.username &&
        p.timestamp.isAtSameMomentAs(data.timestamp));

    if (!exists) {
      saved.insert(0, data);
      final String jsonString =
          jsonEncode(saved.map((e) => e.toJson()).toList());
      await prefs.setString(_keySaved, jsonString);
    }
  }

  Future<List<PlayerData>> getHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final String? jsonString = prefs.getString(_keyHistory);
    if (jsonString == null) return [];

    try {
      final List<dynamic> jsonList = jsonDecode(jsonString);
      return jsonList.map((e) => PlayerData.fromJson(e)).toList();
    } catch (e) {
      return [];
    }
  }

  Future<List<PlayerData>> getSaved() async {
    final prefs = await SharedPreferences.getInstance();
    final String? jsonString = prefs.getString(_keySaved);
    if (jsonString == null) return [];

    try {
      final List<dynamic> jsonList = jsonDecode(jsonString);
      return jsonList.map((e) => PlayerData.fromJson(e)).toList();
    } catch (e) {
      return [];
    }
  }

  Future<void> deleteFromHistory(PlayerData data) async {
    final prefs = await SharedPreferences.getInstance();
    List<PlayerData> history = await getHistory();

    history.removeWhere((p) =>
        p.username == data.username &&
        p.timestamp.isAtSameMomentAs(data.timestamp));

    final String jsonString =
        jsonEncode(history.map((e) => e.toJson()).toList());
    await prefs.setString(_keyHistory, jsonString);
  }

  Future<void> deleteFromSaved(PlayerData data) async {
    final prefs = await SharedPreferences.getInstance();
    List<PlayerData> saved = await getSaved();

    saved.removeWhere((p) =>
        p.username == data.username &&
        p.timestamp.isAtSameMomentAs(data.timestamp));

    final String jsonString = jsonEncode(saved.map((e) => e.toJson()).toList());
    await prefs.setString(_keySaved, jsonString);
  }

  // --- MY PROFILE ---

  Future<String?> getOwnerProfile() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyMyProfile);
  }

  Future<void> setOwnerProfile(String username) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyMyProfile, username);
  }

  Future<void> clearOwnerProfile() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyMyProfile);
  }

  // --- LICHESS PROFILE ---
  Future<String?> getLichessProfile() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyLichessUser);
  }

  Future<void> setLichessProfile(String username) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLichessUser, username);
  }

  Future<void> clearLichessProfile() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyLichessUser);
  }

  // --- CHESS.COM PROFILE ---
  Future<String?> getChessComProfile() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyChessComUser);
  }

  Future<void> setChessComProfile(String username) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyChessComUser, username);
  }

  Future<void> clearChessComProfile() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyChessComUser);
  }

  // --- GAME CACHE ---
  Future<void> saveCachedGames(
      String platform, String username, List<Map<String, dynamic>> games) async {
    final prefs = await SharedPreferences.getInstance();
    final key = platform == 'Lichess'
        ? _lichessGamesKey(username)
        : _chessComGamesKey(username);
    final jsonString = jsonEncode(games);
    await prefs.setString(key, jsonString);
  }

  Future<List<Map<String, dynamic>>> getCachedGames(
      String platform, String username) async {
    final prefs = await SharedPreferences.getInstance();
    final key = platform == 'Lichess'
        ? _lichessGamesKey(username)
        : _chessComGamesKey(username);
    final jsonString = prefs.getString(key);
    if (jsonString == null) return [];

    try {
      final List<dynamic> jsonList = jsonDecode(jsonString);
      return jsonList.cast<Map<String, dynamic>>();
    } catch (e) {
      return [];
    }
  }

  Future<void> clearCachedGames(String platform, String username) async {
    final prefs = await SharedPreferences.getInstance();
    final key = platform == 'Lichess'
        ? _lichessGamesKey(username)
        : _chessComGamesKey(username);
    await prefs.remove(key);
  }

  // --- GAME ANALYSIS CACHE ---
  Future<void> saveGameAnalysis(
      String gameId, Map<int, Map<String, dynamic>> analysis) async {
    final prefs = await SharedPreferences.getInstance();
    // Convert int keys to String for JSON
    final Map<String, dynamic> jsonMap =
        analysis.map((k, v) => MapEntry(k.toString(), v));
    await prefs.setString('$_analysisPrefix$gameId', jsonEncode(jsonMap));
  }

  Future<Map<int, Map<String, dynamic>>> getGameAnalysis(String gameId) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonString = prefs.getString('$_analysisPrefix$gameId');
    if (jsonString == null) return {};

    try {
      final Map<String, dynamic> jsonMap = jsonDecode(jsonString);
      return jsonMap.map((k, v) => MapEntry(int.parse(k), v));
    } catch (e) {
      return {};
    }
  }
}
