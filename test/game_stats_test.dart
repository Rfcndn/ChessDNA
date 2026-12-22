import 'package:chessdna/models/game_stats.dart';
import 'package:chessdna/models/game_view.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

/// [game] with ratings and the other fields the statistics read.
Map<String, dynamic> rated(
  String id,
  int createdAt, {
  String white = 'me',
  String black = 'them',
  String speed = 'blitz',
  String? winner,
  int? whiteRating,
  int? blackRating,
  int? whiteDiff,
  bool isRated = true,
  String? status,
  String? opening,
}) {
  final g = game(id, createdAt,
      white: white, black: black, speed: speed, winner: winner);
  g['players'] = <String, dynamic>{
    'white': <String, dynamic>{
      'user': {'name': white},
      'rating': whiteRating,
      if (whiteDiff != null) 'ratingDiff': whiteDiff,
    },
    'black': <String, dynamic>{
      'user': {'name': black},
      'rating': blackRating,
    },
  };
  g['rated'] = isRated;
  g['status'] = status;
  if (opening != null) g['opening'] = {'name': opening};
  return g;
}

GameStats stats(List<Map<String, dynamic>> games,
        {String speed = 'all', DateTime? since}) =>
    GameStats.compute([(source: 'lichess', username: 'Me', games: games)],
        speed: speed, since: since);

void main() {
  group('GameStats', () {
    test('is empty without games', () {
      final s = stats([]);
      expect(s.overall.total, 0);
      expect(s.overall.score, 0);
      expect(s.ratings, isEmpty);
      expect(s.bestWin, isNull);
      expect(s.currentOutcome, isNull);
    });

    test('counts results from the user\'s side and by colour', () {
      final s = stats([
        rated('1', 1, winner: 'white'),
        rated('2', 2, winner: 'black'),
        rated('3', 3, white: 'them', black: 'ME', winner: 'black'),
        rated('4', 4),
      ]);
      expect([s.overall.wins, s.overall.draws, s.overall.losses], [2, 1, 1]);
      expect(s.overall.score, 2.5 / 4);
      expect([s.asWhite.total, s.asBlack.total], [3, 1]);
      expect(s.asBlack.wins, 1);
    });

    test('filters by time control, with daily games under classical', () {
      final games = [
        rated('1', 1, speed: 'daily'),
        rated('2', 2, speed: 'classical'),
        rated('3', 3),
      ];
      expect(stats(games, speed: 'classical').overall.total, 2);
      expect(stats(games, speed: 'blitz').overall.total, 1);
      expect(stats(games).bySpeed.keys, {'classical', 'blitz'});
    });

    test('leaves out games from before the period', () {
      final since = DateTime(2026, 5, 2);
      final s = stats([
        rated('1', since.millisecondsSinceEpoch - 1),
        rated('2', since.millisecondsSinceEpoch),
      ], since: since);
      expect(s.overall.total, 1);
    });

    test('follows the rating after each rated game, oldest first', () {
      final s = stats([
        rated('3', 30, whiteRating: 1510, whiteDiff: -8),
        rated('casual', 25, whiteRating: 1900, isRated: false),
        rated('1', 10, whiteRating: 1500, whiteDiff: 10),
        rated('other', 5, whiteRating: 1200, speed: 'rapid'),
      ]);
      final series = s.ratings.single; // one rapid game is no history
      expect(series.points.map((p) => p.rating), [1510, 1502]);
      expect(series.change, -8);
      expect(series.peak, 1510);
    });

    test('treats a rating without a change as the one after the game', () {
      final s = stats([
        rated('1', 1, whiteRating: 1000),
        rated('2', 2, whiteRating: 1009),
      ]);
      expect(s.ratings.single.points.map((p) => p.rating), [1000, 1009]);
    });

    test('groups opponents by rating difference, 50 points being similar', () {
      final s = stats([
        for (final r in [1550, 1450, 1551, 1449, 1449])
          rated('$r', r, whiteRating: 1500, blackRating: r),
      ]);
      expect(s.byStrength[OpponentStrength.similar]!.total, 2);
      expect(s.byStrength[OpponentStrength.stronger]!.total, 1);
      expect(s.byStrength[OpponentStrength.weaker]!.total, 2);
    });

    test('finds streaks in time order whatever order games come in', () {
      final s = stats([
        rated('5', 5, winner: 'black'),
        rated('4', 4, winner: 'black'),
        rated('1', 1, winner: 'white'),
        rated('3', 3, winner: 'white'),
        rated('2', 2, winner: 'white'),
      ]);
      expect(s.longestWinStreak, 3);
      expect(s.currentStreak, 2);
      expect(s.currentOutcome, GameOutcome.loss);
    });

    test('keeps the win against the strongest opponent', () {
      final s = stats([
        rated('lost', 1, winner: 'black', blackRating: 2500),
        rated('good', 2, winner: 'white', blackRating: 1800),
        rated('ok', 3, winner: 'white', blackRating: 1700),
      ]);
      expect(s.bestWin!.game['id'], 'good');
      expect(s.bestWin!.rating, 1800);
    });

    test('counts how decided games end', () {
      final s = stats([
        rated('1', 1, winner: 'white', status: 'mate'),
        rated('2', 2, winner: 'white', status: 'cheat'),
        rated('3', 3, winner: 'black', status: 'outoftime'),
        rated('4', 4, status: 'stalemate'),
      ]);
      expect(s.winEndings, {GameEnding.mate: 1, GameEnding.other: 1});
      expect(s.lossEndings, {GameEnding.time: 1});
    });

    test('sorts games into parts of the local day', () {
      final s = stats([
        for (final hour in [0, 6, 12, 18, 23])
          rated('$hour', DateTime(2026, 5, 2, hour).millisecondsSinceEpoch),
      ]);
      expect([for (final p in DayPart.values) s.byDayPart[p]!.total],
          [1, 1, 2, 1]);
    });

    test('ranks openings per colour with variations together', () {
      final s = stats([
        rated('1', 1, opening: 'Italian Game: Two Knights Defense'),
        rated('2', 2, opening: 'Ruy Lopez: Berlin Defense'),
        rated('3', 3, opening: 'Italian Game'),
        rated('4', 4,
            white: 'them', black: 'me', opening: 'Sicilian Defense: Najdorf'),
      ]);
      expect(s.whiteOpenings.map((o) => o.name), ['Italian Game', 'Ruy Lopez']);
      expect(s.whiteOpenings.first.record.total, 2);
      expect(s.blackOpenings.single.name, 'Sicilian Defense');
    });
  });

  test('openingFamily cuts variations off both naming styles', () {
    expect(openingFamily("Queen's Gambit Declined: Exchange"),
        "Queen's Gambit Declined");
    expect(openingFamily("Queen's Gambit Accepted Old Variation"),
        "Queen's Gambit Accepted");
    expect(openingFamily('Sicilian Defense Open Najdorf Variation'),
        'Sicilian Defense');
    expect(
        openingFamily('Ruy Lopez Opening Berlin Defense'), 'Ruy Lopez Opening');
    expect(openingFamily('Ruy Lopez'), 'Ruy Lopez');
    for (final none in [null, '', '?', 'Unknown']) {
      expect(openingFamily(none), isNull);
    }
  });

  test('openingNameFromUrl reads Chess.com addresses', () {
    const base = 'https://www.chess.com/openings/';
    expect(
        openingNameFromUrl('${base}Caro-Kann-Defense-Exchange-3...cxd5-4.Bd3'),
        'Caro-Kann Defense Exchange');
    expect(
        openingNameFromUrl('${base}Kings-Pawn-Opening'), "King's Pawn Opening");
    expect(openingNameFromUrl('${base}Undefined'), isNull);
    expect(openingNameFromUrl('https://www.chess.com/games'), isNull);
    expect(openingNameFromUrl(null), isNull);
  });
}
