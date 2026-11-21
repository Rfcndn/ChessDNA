import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:chessdna/calculation.dart';
import 'package:chessdna/request.dart';
import 'package:chessdna/services/api_client.dart';
import 'package:chessdna/services/chess_com_service.dart';
import 'package:chessdna/services/game_repository.dart';
import 'package:chessdna/services/storage_service.dart';

Map<String, dynamic> game(String id, int createdAt) => {
      'id': id,
      'createdAt': createdAt,
      'speed': 'blitz',
      'players': {
        'white': {
          'user': {'name': 'me'}
        },
        'black': {
          'user': {'name': 'them'}
        },
      },
    };

class FakeLichess extends LichessService {
  List<Map<String, dynamic>> games = [];
  bool missing = false;

  @override
  Future<List<Map<String, dynamic>>> fetchGamesForAnalysis({
    required String username,
    int count = 50,
    bool onlyAnalysed = false,
    int? until,
  }) async =>
      games
          .where((g) => until == null || (g['createdAt'] as int) < until)
          .take(count)
          .toList();

  @override
  Future<Map<String, dynamic>?> fetchUserProfile(String username) async {
    if (missing) throw const AppException(AppErrorCode.notFound);
    return {'username': username};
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
      games.take(count).toList();

  @override
  Future<Map<String, dynamic>?> fetchUserStats(String username) async => {};
}

class MemoryStorage extends StorageService {
  final Map<String, String> accounts = {};
  final Map<String, List<Map<String, dynamic>>> cache = {};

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

  final Map<String, Map<String, dynamic>> profiles = {};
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
}

void main() {
  late FakeLichess lichess;
  late FakeChessCom chessCom;
  late MemoryStorage storage;
  late GameRepository repo;

  setUp(() {
    lichess = FakeLichess();
    chessCom = FakeChessCom();
    storage = MemoryStorage();
    repo = GameRepository(
        lichess: lichess, chessCom: chessCom, storage: storage);
  });

  test('platforms never mix games', () async {
    lichess.games = [game('l1', 300), game('l2', 100)];
    chessCom.games = [game('c1', 200)];

    await repo.connect(GamePlatform.lichess, 'me');
    await repo.connect(GamePlatform.chessCom, 'me');

    expect(repo.of(GamePlatform.lichess).games.map((g) => g['id']),
        ['l1', 'l2']);
    expect(repo.of(GamePlatform.chessCom).games.map((g) => g['id']), ['c1']);
    expect(storage.cache['Lichess:me']!.map((g) => g['id']), ['l1', 'l2']);
    expect(repo.latestGame!.platform, GamePlatform.lichess);
  });

  test('refresh merges new games newest-first without duplicates', () async {
    lichess.games = [game('a', 100)];
    await repo.connect(GamePlatform.lichess, 'me');

    lichess.games = [game('b', 200), game('a', 100)];
    final added = await repo.refresh(GamePlatform.lichess);

    expect(added, 1);
    expect(repo.of(GamePlatform.lichess).games.map((g) => g['id']), ['b', 'a']);
  });

  test('loadMore appends older games only', () async {
    lichess.games = [for (int i = 300; i > 0; i--) game('g$i', i)];
    await repo.connect(GamePlatform.lichess, 'me');
    expect(repo.of(GamePlatform.lichess).games, hasLength(100));

    await repo.loadMore(GamePlatform.lichess);
    final games = repo.of(GamePlatform.lichess).games;
    expect(games, hasLength(200));
    expect(games.last['id'], 'g101');
  });

  test('unknown account is reported and not saved', () async {
    lichess.missing = true;
    await expectLater(repo.connect(GamePlatform.lichess, 'nobody'),
        throwsA(isA<AppException>()
            .having((e) => e.code, 'code', AppErrorCode.notFound)));
    expect(repo.of(GamePlatform.lichess).isConnected, isFalse);
    expect(storage.accounts, isEmpty);
  });

  test('init restores accounts and cached games', () async {
    storage.accounts['Lichess'] = 'me';
    storage.cache['Lichess:me'] = [game('cached', 50)];
    lichess.games = [game('fresh', 60)];

    await repo.init();
    expect(repo.of(GamePlatform.lichess).games.map((g) => g['id']),
        ['fresh', 'cached']);
  });

  test('Chess.com archives are normalized to the Lichess shape', () {
    const pgn = '[Event "Live Chess"]\n[White "me"]\n[ECO "C20"]\n\n'
        '1. e4 {[%clk 0:02:59.9]} 1... e5 {[%clk 0:02:58.1]} '
        '2. Qh5 {[%clk 0:02:57]} 2... Nc6 3. Bc4 Nf6 4. Qxf7# 1-0';
    final archive = jsonEncode({
      'games': [
        {
          'url': 'https://www.chess.com/game/live/1',
          'pgn': pgn,
          'end_time': 1700000000,
          'rated': true,
          'time_class': 'blitz',
          'rules': 'chess',
          'white': {'username': 'me', 'rating': 1500, 'result': 'win'},
          'black': {'username': 'them', 'rating': 1480, 'result': 'checkmated'},
        },
        {
          'url': 'https://www.chess.com/game/live/2',
          'pgn': '1. e4 *',
          'end_time': 1700000100,
          'rules': 'chess960',
          'white': {},
          'black': {},
        },
      ]
    });

    final games = normalizeArchive(archive, null);
    expect(games, hasLength(1)); // chess960 skipped
    final g = games.single;
    expect(sanTokens(g['moves']),
        ['e4', 'e5', 'Qh5', 'Nc6', 'Bc4', 'Nf6', 'Qxf7#']);
    expect(g['winner'], 'white');
    expect(g['status'], 'mate');
    expect(g['createdAt'], 1700000000000);
    expect(g['clocks'], hasLength(3));
    expect(g['eco'], 'C20');

    expect(normalizeArchive(archive, 1700000000000), isEmpty);
  });

  test('Chess.com abandoned games are not counted as flag falls', () {
    Map<String, dynamic> game(String loserResult) => {
          'url': 'u-$loserResult',
          'pgn': '1. e4 e5 1-0',
          'end_time': 1700000000,
          'rules': 'chess',
          'white': {'username': 'me', 'result': 'win'},
          'black': {'username': 'them', 'result': loserResult},
        };
    String status(String loserResult) => normalizeArchive(
            jsonEncode({
              'games': [game(loserResult)]
            }),
            null)
        .single['status'];

    expect(status('timeout'), 'outoftime');
    expect(status('abandoned'), 'timeout');
    expect(status('resigned'), 'resign');
  });

  test('connect reports the account before its games are loaded', () async {
    lichess.games = [game('g1', 1000)];
    bool? connectedAtValidation;
    int? gamesAtValidation;
    await repo.connect(GamePlatform.lichess, 'me', onValidated: () {
      final state = repo.of(GamePlatform.lichess);
      connectedAtValidation = state.isConnected;
      gamesAtValidation = state.games.length;
    });
    expect(connectedAtValidation, isTrue);
    expect(gamesAtValidation, 0);
    expect(repo.of(GamePlatform.lichess).games, hasLength(1));
  });

  test('Chess.com archives newer than the paging point are skipped', () {
    final until = DateTime.utc(2026, 10, 15).millisecondsSinceEpoch;
    const base = 'https://api.chess.com/pub/player/me/games';
    expect(ChessComService.archiveIsAfter('$base/2026/11', until), isTrue);
    expect(ChessComService.archiveIsAfter('$base/2026/10', until), isFalse);
    expect(ChessComService.archiveIsAfter('$base/2025/12', until), isFalse);
    expect(ChessComService.archiveIsAfter('$base/odd', until), isFalse);
  });

  test('the profile is restored from disk before the network answers',
      () async {
    await repo.connect(GamePlatform.lichess, 'me');
    final restored = GameRepository(
        lichess: FakeLichess()..missing = true,
        chessCom: chessCom,
        storage: storage);
    await restored.init();
    expect(restored.of(GamePlatform.lichess).profile, {'username': 'me'});

    await restored.disconnect(GamePlatform.lichess);
    expect(storage.profiles, isEmpty);
  });
}
