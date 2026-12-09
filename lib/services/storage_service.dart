import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/player_data.dart';

/// Small settings and saved profiles live in SharedPreferences; game lists
/// and engine analysis are larger and live in files, decoded off the UI
/// thread.
class StorageService {
  static const String _keySaved = 'saved_data';
  static const String _keyLichessUser = 'lichess_user';
  static const String _keyChessComUser = 'chess_com_user';

  /// Most recently used per-game analyses kept on disk.
  static const int _analysisFileLimit = 300;

  // ---------------------------------------------------------------- profiles

  Future<List<PlayerData>> _readPlayers(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonString = prefs.getString(key);
    if (jsonString == null) return [];
    try {
      final List<dynamic> jsonList = jsonDecode(jsonString);
      return jsonList.map((e) => PlayerData.fromJson(e)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _writePlayers(String key, List<PlayerData> players) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        key, jsonEncode(players.map((e) => e.toJson()).toList()));
  }

  bool _same(PlayerData a, PlayerData b) =>
      a.username == b.username && a.timestamp.isAtSameMomentAs(b.timestamp);

  Future<List<PlayerData>> getSaved() => _readPlayers(_keySaved);

  Future<void> saveToFavorites(PlayerData data) async {
    final saved = await getSaved();
    // One saved analysis per username; the newest wins.
    saved.removeWhere(
        (p) => p.username.toLowerCase() == data.username.toLowerCase());
    saved.insert(0, data);
    await _writePlayers(_keySaved, saved);
  }

  Future<void> deleteFromSaved(PlayerData data) async {
    final saved = await getSaved();
    saved.removeWhere((p) => _same(p, data));
    await _writePlayers(_keySaved, saved);
  }

  // ---------------------------------------------------------------- accounts

  String _accountKey(String platform) =>
      platform == 'Lichess' ? _keyLichessUser : _keyChessComUser;

  Future<String?> getAccount(String platform) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_accountKey(platform));
  }

  Future<void> setAccount(String platform, String username) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_accountKey(platform), username);
  }

  Future<void> clearAccount(String platform) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_accountKey(platform));
  }

  /// Last profile fetched for an account, so ratings show without a network.
  String _profileKey(String platform) => 'profile_${_accountKey(platform)}';

  Future<Map<String, dynamic>?> getCachedProfile(String platform) async {
    final prefs = await SharedPreferences.getInstance();
    final body = prefs.getString(_profileKey(platform));
    if (body == null) return null;
    try {
      return jsonDecode(body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCachedProfile(
      String platform, Map<String, dynamic>? profile) async {
    final prefs = await SharedPreferences.getInstance();
    if (profile == null) {
      await prefs.remove(_profileKey(platform));
    } else {
      await prefs.setString(_profileKey(platform), jsonEncode(profile));
    }
  }

  // -------------------------------------------------------------- game cache

  Future<Directory> _dir(String name) async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/$name');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// File-name-safe key for usernames and Chess.com game URLs.
  String _safe(String value) =>
      base64Url.encode(utf8.encode(value.toLowerCase())).replaceAll('=', '');

  Future<File> _gamesFile(String platform, String username) async => File(
      '${(await _dir('games')).path}/${_safe('$platform:$username')}.json');

  Future<void> saveCachedGames(String platform, String username,
      List<Map<String, dynamic>> games) async {
    final file = await _gamesFile(platform, username);
    final encoded = await Isolate.run(() => jsonEncode(games));
    await file.writeAsString(encoded, flush: true);
  }

  Future<List<Map<String, dynamic>>> getCachedGames(
      String platform, String username) async {
    final file = await _gamesFile(platform, username);
    String? body;
    if (await file.exists()) {
      body = await file.readAsString();
    } else {
      body = await _takeLegacyGames(platform, username);
      if (body != null) await file.writeAsString(body, flush: true);
    }
    if (body == null) return [];
    final text = body;
    try {
      return await Isolate.run(() =>
          (jsonDecode(text) as List).cast<Map<String, dynamic>>().toList());
    } catch (_) {
      return [];
    }
  }

  /// Moves a game list cached by older versions out of SharedPreferences.
  Future<String?> _takeLegacyGames(String platform, String username) async {
    final prefs = await SharedPreferences.getInstance();
    final prefix =
        platform == 'Lichess' ? 'lichess_games_cache' : 'chess_com_games_cache';
    final key = '${prefix}_${username.toLowerCase()}';
    final legacy = prefs.getString(key);
    // Unscoped keys from the first release could mix accounts; just drop them.
    await prefs.remove(prefix);
    if (legacy != null) await prefs.remove(key);
    return legacy;
  }

  /// Removes per-game analyses that older versions kept in SharedPreferences.
  Future<void> removeLegacyAnalysis() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().toList()) {
      if (key.startsWith('analysis_')) await prefs.remove(key);
    }
  }

  Future<void> clearCachedGames(String platform, String username) async {
    final file = await _gamesFile(platform, username);
    if (await file.exists()) await file.delete();
  }

  // ---------------------------------------------------------- analysis cache

  Future<File> _analysisFile(String gameId) async =>
      File('${(await _dir('analysis_v2')).path}/${_safe(gameId)}.json');

  Future<void> saveGameAnalysis(
      String gameId, Map<int, Map<String, dynamic>> analysis) async {
    final jsonMap = analysis.map((k, v) => MapEntry(k.toString(), v));
    final file = await _analysisFile(gameId);
    // Write beside the file and rename, so a reader never sees half a file.
    // The name is unique because the review page can save twice at once
    // (its timer and its dispose).
    final tmp =
        File('${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
    try {
      await tmp.writeAsString(jsonEncode(jsonMap), flush: true);
      await tmp.rename(file.path);
      await _trimAnalysisFiles();
    } on FileSystemException {
      // The analysis is only a cache; it is computed again when needed.
      try {
        if (await tmp.exists()) await tmp.delete();
      } on FileSystemException {
        // Nothing more to do.
      }
    }
  }

  Future<Map<int, Map<String, dynamic>>> getGameAnalysis(String gameId) async {
    final file = await _analysisFile(gameId);
    if (!await file.exists()) return {};
    try {
      final Map<String, dynamic> jsonMap =
          jsonDecode(await file.readAsString());
      // Touch so the least recently used files are trimmed first.
      await file.setLastModified(DateTime.now());
      return jsonMap
          .map((k, v) => MapEntry(int.parse(k), Map<String, dynamic>.from(v)));
    } catch (_) {
      return {};
    }
  }

  Future<void> _trimAnalysisFiles() async {
    final dir = await _dir('analysis_v2');
    final files = await dir
        .list()
        .where((e) => e is File && e.path.endsWith('.json'))
        .cast<File>()
        .toList();
    if (files.length <= _analysisFileLimit) return;
    final dated = <(File, DateTime)>[
      for (final f in files) (f, await f.lastModified()),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    for (final (file, _) in dated.take(files.length - _analysisFileLimit)) {
      await file.delete();
    }
  }
}
