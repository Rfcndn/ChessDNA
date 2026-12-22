import 'package:flutter/foundation.dart';

import '../models/game_stats.dart';
import '../models/game_view.dart';
import '../request.dart';
import 'api_client.dart';
import 'chess_com_service.dart';
import 'storage_service.dart';

enum GamePlatform {
  lichess('Lichess'),
  chessCom('Chess.com');

  /// Display name; also the storage key used by earlier versions.
  final String label;
  const GamePlatform(this.label);
}

/// Connected account and its games for one platform.
class PlatformState {
  String? username;
  Map<String, dynamic>? profile;

  /// Newest first, unique by id, at most [GameRepository.maxGames].
  List<Map<String, dynamic>> games = const [];

  bool loading = false;
  bool loadingMore = false;

  /// False once the platform has returned its oldest game.
  bool hasMore = true;

  /// Last failure of a user-initiated action, cleared by the next success.
  AppException? error;

  /// The cached games miss fields that newer versions store; the next
  /// refresh fetches a full page to replace them.
  bool outdated = false;

  /// When the games were last fetched successfully in this session.
  DateTime? syncedAt;

  bool get isConnected => username != null;
}

/// One shared source of truth for accounts and games. The dashboard and the
/// games tab both read from here, so a platform's list is fetched, merged and
/// cached in exactly one place.
class GameRepository extends ChangeNotifier {
  GameRepository({
    LichessService? lichess,
    ChessComService? chessCom,
    StorageService? storage,
  })  : _lichess = lichess ?? LichessService(),
        _chessCom = chessCom ?? ChessComService(),
        _storage = storage ?? StorageService();

  /// The app's repository. Tests replace it before building a page.
  static GameRepository instance = GameRepository();

  static const int maxGames = 500;
  static const int _initialCount = 100;
  static const int _syncCount = 20;
  static const int _pageCount = 100;

  final LichessService _lichess;
  final ChessComService _chessCom;
  final StorageService _storage;

  final Map<GamePlatform, PlatformState> _states = {
    for (final p in GamePlatform.values) p: PlatformState(),
  };

  PlatformState of(GamePlatform platform) => _states[platform]!;

  bool get hasAnyAccount => _states.values.any((s) => s.isConnected);

  /// The most recent game across both platforms.
  ({Map<String, dynamic> game, GamePlatform platform})? get latestGame {
    ({Map<String, dynamic> game, GamePlatform platform})? best;
    for (final p in GamePlatform.values) {
      final games = of(p).games;
      if (games.isEmpty) continue;
      final g = games.first;
      if (best == null || _time(g) > _time(best.game)) {
        best = (game: g, platform: p);
      }
    }
    return best;
  }

  /// Games per day for the last 7 days (oldest first), both platforms.
  List<({DateTime day, int games, int seconds, Record record})>
      get weeklyActivity => _weeklyActivity ??= _computeActivity();
  List<({DateTime day, int games, int seconds, Record record})>?
      _weeklyActivity;

  @override
  void notifyListeners() {
    _weeklyActivity = null;
    super.notifyListeners();
  }

  /// Restores saved accounts from disk, then fetches anything new.
  Future<void> init() async {
    await _storage.removeLegacyAnalysis();
    await Future.wait(GamePlatform.values.map((p) async {
      final username = await _storage.getAccount(p.label);
      if (username == null) return;
      final profile = await _storage.getCachedProfile(p.label);
      final cached = await _storage.getCachedGames(p.label, username);
      // Connected only once everything is read: a refresh in between would
      // be overwritten by the cache.
      final state = of(p)
        ..username = username
        ..profile = profile;
      // Chess.com caches from before opening names were kept. They stay
      // usable without a network and are replaced by the next refresh.
      state
        ..outdated = p == GamePlatform.chessCom &&
            cached.isNotEmpty &&
            !cached.first.containsKey('opening')
        ..games = cached;
      notifyListeners();
    }));
    await Future.wait(GamePlatform.values
        .where((p) => of(p).isConnected)
        .map((p) => refresh(p).catchError((_) => 0)));
  }

  /// Refreshes accounts whose games are older than [age], quietly: called
  /// when the app comes back to the foreground.
  Future<void> refreshStale(
      {Duration age = const Duration(minutes: 10)}) async {
    final now = DateTime.now();
    await Future.wait(GamePlatform.values.where((p) {
      final synced = of(p).syncedAt;
      return of(p).isConnected &&
          (synced == null || now.difference(synced) > age);
    }).map((p) => refresh(p).catchError((_) => 0)));
  }

  /// Joins newly fetched games with the ones already known. When [fresh] is
  /// a full page without any known game, games in between are missing: the
  /// older ones are dropped so the list has no silent gap, and "load older
  /// games" can fetch everything again.
  static List<Map<String, dynamic>> _join(List<Map<String, dynamic>> fresh,
      List<Map<String, dynamic>> known, int requested) {
    return fresh.length >= requested && !_overlap(fresh, known)
        ? fresh
        : _merge(fresh, known);
  }

  static bool _overlap(
      List<Map<String, dynamic>> a, List<Map<String, dynamic>> b) {
    if (b.isEmpty) return true;
    final ids = {for (final g in b) g['id'].toString()};
    return a.any((g) => ids.contains(g['id'].toString()));
  }

  /// Validates [username], stores it and loads its recent games.
  ///
  /// The account counts as connected as soon as its profile is found;
  /// [onValidated] is called at that point, before the games are fetched,
  /// which can take a while for accounts with very large archives. Throws
  /// [AppException] if the account doesn't exist or can't be reached; a
  /// failure after validation leaves the account connected with whatever
  /// games were cached.
  Future<void> connect(GamePlatform platform, String username,
      {void Function()? onValidated}) async {
    final state = of(platform);
    state
      ..loading = true
      ..error = null;
    notifyListeners();
    try {
      final profile = await _fetchProfile(platform, username);
      if (!identical(of(platform), state)) return; // disconnected meanwhile
      final cached = await _storage.getCachedGames(platform.label, username);

      final previous = state.username;
      state
        ..username = username
        ..profile = profile
        ..hasMore = true
        ..games = cached;
      await _storage.setAccount(platform.label, username);
      await _storage.saveCachedProfile(platform.label, profile);
      if (previous != null &&
          previous.toLowerCase() != username.toLowerCase()) {
        await _storage.clearCachedGames(platform.label, previous);
      }
      notifyListeners();
      onValidated?.call();

      final fresh = await _fetchGames(platform, username, _initialCount);
      if (state.username != username) return; // switched meanwhile
      if (fresh.length < _initialCount) state.hasMore = false;
      state
        ..games = _join(fresh, cached, _initialCount)
        ..outdated = false
        ..syncedAt = DateTime.now();
      await _storage.saveCachedGames(platform.label, username, state.games);
    } on AppException catch (e) {
      state.error = e;
      rethrow;
    } finally {
      state.loading = false;
      notifyListeners();
    }
  }

  Future<void> disconnect(GamePlatform platform) async {
    final state = of(platform);
    final username = state.username;
    // Requests still in flight compare against this and drop their result.
    state.username = null;
    _states[platform] = PlatformState();
    notifyListeners();
    await _storage.clearAccount(platform.label);
    await _storage.saveCachedProfile(platform.label, null);
    if (username != null) {
      await _storage.clearCachedGames(platform.label, username);
    }
  }

  /// Fetches the newest games and the profile; returns how many games were
  /// new.
  Future<int> refresh(GamePlatform platform) async {
    final state = of(platform);
    final username = state.username;
    if (username == null || state.loading) return 0;

    state
      ..loading = true
      ..error = null;
    notifyListeners();
    try {
      var requested =
          state.games.isEmpty || state.outdated ? _initialCount : _syncCount;
      final results = await Future.wait([
        _fetchProfile(platform, username),
        _fetchGames(platform, username, requested),
      ]);
      if (state.username != username) return 0; // switched meanwhile
      var fresh = results[1] as List<Map<String, dynamic>>;
      if (requested < _initialCount &&
          fresh.length >= requested &&
          !_overlap(fresh, state.games)) {
        // More games than one small page were played since the last sync.
        requested = _initialCount;
        fresh = await _fetchGames(platform, username, requested);
        if (state.username != username) return 0;
      }
      // Counted by id: at the cap the list length no longer grows.
      final known = {for (final g in state.games) g['id'].toString()};
      final added =
          fresh.where((g) => !known.contains(g['id'].toString())).length;
      await _storage.saveCachedProfile(
          platform.label, results[0] as Map<String, dynamic>?);
      if (state.username != username) return 0;
      final wasOutdated = state.outdated;
      final joined = _join(fresh, state.games, requested);
      if (fresh.length < requested) {
        state.hasMore = false;
      } else if (state.games.isEmpty || identical(joined, fresh)) {
        state.hasMore = true;
      }
      state
        ..profile = results[0] as Map<String, dynamic>?
        ..games = joined
        ..outdated = false
        ..syncedAt = DateTime.now();
      if (added > 0 || wasOutdated) {
        await _storage.saveCachedGames(platform.label, username, state.games);
      }
      return added;
    } on AppException catch (e) {
      state.error = e;
      rethrow;
    } finally {
      state.loading = false;
      notifyListeners();
    }
  }

  /// Appends a page of older games.
  Future<void> loadMore(GamePlatform platform) async {
    final state = of(platform);
    final username = state.username;
    if (username == null || state.loadingMore || state.games.isEmpty) return;
    if (!canLoadMore(platform)) return;

    state
      ..loadingMore = true
      ..error = null;
    notifyListeners();
    try {
      final oldest = state.games.last;
      final older = await _fetchGames(platform, username, _pageCount,
          until: _time(oldest));
      if (state.username != username) return;
      // A refresh started the list over: this page no longer joins on.
      if (state.games.isEmpty || state.games.last['id'] != oldest['id']) return;
      final before = state.games.length;
      state.games = _merge(state.games, older);
      if (older.length < _pageCount || state.games.length == before) {
        state.hasMore = false;
      }
      await _storage.saveCachedGames(platform.label, username, state.games);
    } on AppException catch (e) {
      state.error = e;
      rethrow;
    } finally {
      state.loadingMore = false;
      notifyListeners();
    }
  }

  bool canLoadMore(GamePlatform platform) =>
      of(platform).games.isNotEmpty &&
      of(platform).hasMore &&
      of(platform).games.length < maxGames;

  Future<Map<String, dynamic>?> _fetchProfile(
      GamePlatform platform, String username) {
    return _guard(() => platform == GamePlatform.lichess
        ? _lichess.fetchUserProfile(username)
        : _chessCom.fetchUserStats(username));
  }

  /// A reply that is not the JSON we expect (a proxy's HTML page, a changed
  /// API) is reported like any other server error.
  static Future<T> _guard<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on FormatException catch (e) {
      throw AppException(AppErrorCode.server, e.message);
    } on TypeError catch (e) {
      throw AppException(AppErrorCode.server, e.toString());
    }
  }

  Future<List<Map<String, dynamic>>> _fetchGames(
      GamePlatform platform, String username, int count,
      {int? until}) {
    return _guard(() => platform == GamePlatform.lichess
        ? _lichess.fetchGamesForAnalysis(
            username: username, count: count, until: until)
        : _chessCom.fetchGames(username: username, count: count, until: until));
  }

  static int _time(Map<String, dynamic> game) =>
      (game['createdAt'] as num?)?.toInt() ?? 0;

  /// Newest first, unique by id, capped.
  static List<Map<String, dynamic>> _merge(
      List<Map<String, dynamic>> a, List<Map<String, dynamic>> b) {
    final seen = <String>{};
    final merged = <Map<String, dynamic>>[];
    for (final g in [...a, ...b]) {
      if (seen.add(g['id'].toString())) merged.add(g);
    }
    merged.sort((x, y) => _time(y).compareTo(_time(x)));
    return merged.length > maxGames ? merged.sublist(0, maxGames) : merged;
  }

  List<({DateTime day, int games, int seconds, Record record})>
      _computeActivity() {
    // Rough duration per game by speed, for the "time played" tooltip.
    const seconds = {
      'bullet': 120,
      'blitz': 300,
      'rapid': 900,
      'classical': 1800
    };
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = DateTime(today.year, today.month, today.day - 6);
    final counts = List.filled(7, 0);
    final time = List.filled(7, 0);
    final records = List.generate(7, (_) => Record());

    for (final state in _states.values) {
      for (final g in state.games) {
        final date = DateTime.fromMillisecondsSinceEpoch(_time(g));
        final day = DateTime(date.year, date.month, date.day);
        if (day.isBefore(start)) break; // games are newest first
        // Round to whole days so DST changes don't shift the bucket.
        final i = (day.difference(start).inHours / 24).round();
        if (i < 0 || i > 6) continue;
        counts[i]++;
        records[i].add(GameView(g).outcome(state.username ?? ''));
        time[i] += seconds[g['speed']] ?? 300;
      }
    }
    return [
      for (int i = 0; i < 7; i++)
        (
          day: DateTime(start.year, start.month, start.day + i),
          games: counts[i],
          record: records[i],
          seconds: time[i],
        ),
    ];
  }
}
