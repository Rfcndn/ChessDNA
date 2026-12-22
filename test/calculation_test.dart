import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:chessdna/calculation.dart';
import 'package:chessdna/models/piece_strength_data.dart';

Map<String, dynamic> rawGame({
  required String moves,
  List<Map<String, dynamic>>? analysis,
  String white = 'Hero',
  String black = 'Villain',
  String? winner,
  String status = 'mate',
}) =>
    {
      'id': 'g1',
      'players': {
        'white': {
          'user': {'name': white}
        },
        'black': {
          'user': {'name': black}
        },
      },
      'winner': winner,
      'moves': moves,
      'analysis': analysis,
      'status': status,
      'opening': {'name': 'Test Opening'},
    };

GameDnaResult syntheticGame(Map<String, List<(GamePhase, double, int)>> data) {
  final g = GameDnaResult();
  data.forEach((piece, entries) {
    for (final (phase, acc, n) in entries) {
      for (int i = 0; i < n; i++) {
        g.accuracy[piece]!.add(phase, acc);
      }
    }
  });
  return g;
}

void main() {
  group('WinChance', () {
    test('is 50% at equality and symmetric', () {
      expect(WinChance.fromCp(0), closeTo(50, 1e-9));
      expect(
          WinChance.fromCp(300) + WinChance.fromCp(-300), closeTo(100, 1e-9));
    });

    test('caps evaluations at the ceiling and maps mate to it', () {
      expect(WinChance.fromCp(5000), WinChance.fromCp(1000));
      expect(WinChance.fromNode({'mate': 3}), WinChance.fromCp(1000));
      expect(WinChance.fromNode({'mate': -1}), WinChance.fromCp(-1000));
      expect(WinChance.fromNode({}), isNull);
    });

    test('move accuracy is ~100 for no loss and falls monotonically', () {
      expect(WinChance.moveAccuracy(60, 60), closeTo(100, 0.01));
      final small = WinChance.moveAccuracy(60, 55);
      final big = WinChance.moveAccuracy(60, 20);
      final huge = WinChance.moveAccuracy(98, 2);
      expect(small, greaterThan(big));
      expect(big, greaterThan(huge));
      expect(huge, greaterThanOrEqualTo(0));
    });
  });

  test('sanTokens strips numbers, comments, NAGs and results', () {
    expect(
      sanTokens(
          '1. e4 {[%clk 0:03:00]} 1... e5 2.Nf3 Nc6!? \$1 3. Bb5 (3. Bc4) a6 1-0'),
      ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6'],
    );
  });

  group('processGames', () {
    final game = rawGame(
      moves: 'e4 e5 Qh5 Nc6 Bc4 Nf6 Qxf7#',
      winner: 'white',
      analysis: [
        {'eval': 30},
        {'eval': 25},
        {'eval': 10},
        {'eval': 20},
        {'eval': 15},
        {'mate': 1}, // Nf6?? allows mate
        {}, // no eval after checkmate
      ],
    );

    test('assigns accuracies to the right colour', () {
      final white = ChessCalculation().processGames([game], 'hero').single;
      final black = ChessCalculation().processGames([game], 'Villain').single;

      expect(white['isWhite'], isTrue);
      expect(white['didWin'], isTrue);
      expect((white['accuracies'] as List).length, 4);
      expect((black['accuracies'] as List).length, 3);
      // Mate has no evaluation after it, but the mating move is judged.
      expect((white['accuracies'] as List).last as double, greaterThan(99));
      // Black's Nf6 throws away the game.
      expect((black['accuracies'] as List).last as double, lessThan(15));
    });

    test('games against the AI (no user) do not crash', () {
      final g = rawGame(moves: 'e4 e5')..['players']['white'].remove('user');
      expect(ChessCalculation().processGames([g], 'Villain'), hasLength(1));
    });
  });

  group('analyzeGame', () {
    test('counts the player\'s piece moves, captures and mates', () {
      final processed = ChessCalculation().processGames([
        rawGame(
            moves: '1. e4 e5 2. Qh5 Nc6 3. Bc4 Nf6 4. Qxf7#', winner: 'white')
      ], 'Hero');
      final r = ChessValueCalculator.analyzeGame(processed.single);
      expect(r.partial, isFalse);
      expect(r.stats.pieceStats['p']!.moveCount, 1);
      expect(r.stats.pieceStats['q']!.moveCount, 2);
      expect(r.stats.pieceStats['q']!.captureCount, 1);
      expect(r.stats.pieceStats['q']!.checkmateCount, 1);
      expect(r.stats.pieceStats['b']!.moveCount, 1);
    });

    test('stops at an unreadable move instead of misaligning accuracies', () {
      final r = ChessValueCalculator.analyzeGame({
        'isWhite': true,
        'didWin': false,
        'moves': 'e4 e5 Zz9 Nc6 Nf3',
        'accuracies': [90.0, 10.0, 10.0],
        'opening': 'Unknown',
        'status': 'resign',
      });
      expect(r.partial, isTrue);
      // Only e4 was attributed; the bad accuracies never reach other pieces.
      expect(r.accuracy['p']!.total, 1);
      expect(r.accuracy['n']!.total, 0);
    });
  });

  group('aggregate', () {
    test('few moves say little about a piece, many say more', () {
      double knight(int moves) => ChessValueCalculator.aggregate([
            syntheticGame({
              'n': [(GamePhase.middlegame, 90.0, moves)],
              'p': [(GamePhase.middlegame, 85.0, 1000)],
            })
          ]).deviations['n']!;
      expect(knight(10), inExclusiveRange(0, 0.3));
      expect(knight(2000), greaterThan(4));
    });

    test('a hard phase does not count against the piece played in it', () {
      // Queen and knight are only moved in the middlegame, where this player
      // averages 70; pawns are only moved in the easy opening at 95.
      final result = ChessValueCalculator.aggregate([
        syntheticGame({
          'p': [(GamePhase.opening, 95.0, 400)],
          'n': [(GamePhase.middlegame, 70.0, 400)],
          'q': [(GamePhase.middlegame, 70.0, 400)],
        })
      ]);
      expect(result.deviations['q']!.abs(), lessThan(1));
      expect(result.deviations['n']!.abs(), lessThan(1));
    });

    test('a player with the usual pattern sits on the ring', () {
      // Other pieces at 80 and the queen exactly as much lower as for
      // everybody else.
      final result = ChessValueCalculator.aggregate([
        syntheticGame({
          'p': [(GamePhase.middlegame, 80.0, 400)],
          'q': [
            (
              GamePhase.middlegame,
              80 + ChessValueCalculator.typicalDeviation['q']!,
              400
            )
          ],
        })
      ]);
      expect(result.deviations['q'], closeTo(0, 1e-3));
    });

    test('better and worse pieces move in the right direction', () {
      final result = ChessValueCalculator.aggregate([
        syntheticGame({
          'n': [(GamePhase.middlegame, 85.0, 40)],
          'q': [(GamePhase.middlegame, 65.0, 40)],
          'p': [(GamePhase.middlegame, 75.0, 40)],
        })
      ]);
      expect(result.deviations['n']!, greaterThan(0));
      expect(result.deviations['q']!, lessThan(0));
    });

    test('the stronger player is ahead even with a lower accuracy', () {
      PieceStrengthData player(double rating, double accuracy) {
        final game = syntheticGame({
          for (final p in PieceStrengthData.axisOrder)
            p: [(GamePhase.middlegame, accuracy, 300)],
        })
          ..rating = rating;
        final r = ChessValueCalculator.aggregate([game]);
        return PieceStrengthData(r.deviations,
            sampleCounts: r.sampleCounts, rating: r.rating);
      }

      final weak = player(1000, 88).chartValues(absolute: true);
      final strong = player(2000, 86).chartValues(absolute: true);
      for (int i = 0; i < 5; i++) {
        expect(strong[i] - weak[i], greaterThan(30));
      }
    });
  });

  test('real Lichess games process end to end', () {
    final lines = File('test/fixtures/lichess_sample.ndjson')
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .map((l) => jsonDecode(l) as Map<String, dynamic>)
        .toList();
    final processed = ChessCalculation().processGames(lines, 'EricRosen');
    expect(processed, hasLength(lines.length));

    final result = ChessValueCalculator.calculate(processed);
    expect(result.partialGames, 0);
    expect(result.overallAccuracy, isNotNull);
    expect(result.overallAccuracy!, inInclusiveRange(40, 100));
    final evaluatedMoves =
        result.sampleCounts.values.fold<int>(0, (a, b) => a + b);
    expect(evaluatedMoves, greaterThan(20));
  });

  test('the heatmap is drawn from the own side for both colours', () {
    Map<String, dynamic> played(bool isWhite) => {
          'isWhite': isWhite,
          'didWin': false,
          'moves': 'e4 e5 Nf3 Nc6',
          'accuracies': const <double?>[],
        };
    List<int> kingMap(bool isWhite) =>
        ChessValueCalculator.analyzeGame(played(isWhite))
            .stats
            .pieceStats['k']!
            .heatmap;

    // Index 0..7 is the player's own back rank, left to right as they see
    // it: the white king starts on the fifth square (e1), the black king on
    // the fourth (e8 seen from black's side).
    final white = kingMap(true);
    final black = kingMap(false);
    expect(white[4], greaterThan(0));
    expect(black[3], greaterThan(0));
    // Neither map has the king on the far side of the board.
    expect(white.sublist(56).every((n) => n == 0), isTrue);
    expect(black.sublist(56).every((n) => n == 0), isTrue);
  });

  test('the radar scale spreads small differences and keeps the reference', () {
    const data = PieceStrengthData({'p': 0, 'n': 1, 'b': -1, 'r': -9, 'q': 0.2},
        rating: 1700);
    // Order: pawn, knight, bishop, rook, queen.
    final values = data.chartValues(absolute: false);
    expect(values[0], closeTo(PieceStrengthData.chartReference, 1e-9));
    expect(values[1] - values[2], greaterThan(35));
    expect(values.every((v) => v >= 0 && v <= 100), isTrue);

    expect(data.level('n'), 1800);
    expect(const PieceStrengthData({}).level('n'), isNull);
    expect(PieceStrengthData.chartValueOfLevel(1500),
        PieceStrengthData.chartReference);

    final copy = PieceStrengthData.fromJson(
        jsonDecode(jsonEncode(data.toJson())) as Map<String, dynamic>);
    expect(copy.deviations, data.deviations);
    expect(copy.rating, 1700);
  });

  test('games of other people are left out, names are trimmed', () {
    final g = rawGame(moves: 'e4 e5', winner: 'white');
    expect(ChessCalculation().processGames([g], 'stranger'), isEmpty);
    expect(ChessCalculation().processGames([g], ' HERO '), hasLength(1));
  });

  test('a mating move is accurate whatever sign the mate node has', () {
    for (final node in [
      {'mate': 0},
      {'mate': -1},
      <String, dynamic>{},
      null, // left out
    ]) {
      final game = ChessCalculation().processGames([
        rawGame(
          moves: 'e4 e5 Qh5 Nc6 Bc4 Nf6 Qxf7#',
          winner: 'white',
          analysis: [
            for (int i = 0; i < 5; i++) {'eval': 30},
            {'mate': 1},
            if (node != null) node,
          ],
        )
      ], 'Hero').single;
      expect((game['accuracies'] as List).last as double, greaterThan(99));
    }
  });

  test('a draw by timeout is not a loss on time', () {
    Map<String, dynamic> flagged(String? winner) => {
          'id': '$winner',
          'moves': 'e4 e5',
          'status': 'outoftime',
          if (winner != null) 'winner': winner,
          'players': {
            'white': {
              'user': {'name': 'me'}
            },
            'black': {
              'user': {'name': 'them'}
            },
          },
        };
    final result = ChessValueCalculator.calculate(ChessCalculation()
        .processGames([flagged(null), flagged('black')], 'me'));
    expect(result.stats.lossesByFlag, 1);
    expect(result.stats.winsByFlag, 0);
  });
}
