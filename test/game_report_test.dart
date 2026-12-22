import 'dart:convert';
import 'dart:io';

import 'package:chessdna/calculation.dart';
import 'package:chessdna/models/game_export.dart';
import 'package:chessdna/models/game_report.dart';
import 'package:chessdna/services/device_analysis.dart';
import 'package:chessdna/services/stockfish_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

Map<int, dynamic> evals(List<int> cps) => {
      for (int i = 0; i < cps.length; i++) i: {'eval': cps[i]}
    };

void main() {
  group('move quality', () {
    test('uses the thresholds of Lichess', () {
      expect(MoveQuality.fromDrop(4.9), isNull);
      expect(MoveQuality.fromDrop(5), MoveQuality.inaccuracy);
      expect(MoveQuality.fromDrop(10), MoveQuality.mistake);
      expect(MoveQuality.fromDrop(15), MoveQuality.blunder);
    });

    test('reads the winner of a mate', () {
      expect(winChanceOf({'mate': 3}), greaterThan(90));
      expect(winChanceOf({'mate': -3}), lessThan(10));
      expect(winChanceOf({'mate': 0, 'eval': 10000.0}), greaterThan(90));
      expect(winChanceOf({'mate': 0, 'eval': -10000.0}), lessThan(10));
      expect(winChanceOf({'eval': 0.0}), 50);
      expect(winChanceOf({}), isNull);
      expect(winChanceOf(null), isNull);
    });

    test('blames the side that moved', () {
      // White drops a piece on move 0, Black gives it back on move 1.
      expect(judgeMoves(evals([-300, 20]), 2),
          {0: MoveQuality.blunder, 1: MoveQuality.blunder});
      // The same numbers are good moves when Black starts.
      expect(judgeMoves(evals([-300, 20]), 2, whiteStarts: false), isEmpty);
    });

    test('skips moves without both evaluations', () {
      expect(
          judgeMoves({
            0: {'eval': 0},
            2: {'eval': -900}
          }, 3),
          isEmpty);
    });
  });

  group('buildReport', () {
    test('waits until every move is evaluated', () {
      expect(buildReport(evals([10, 20]), 3), isNull);
      expect(buildReport(evals([10]), 1), isNull);
    });

    test('gives a level game full accuracy', () {
      final r = buildReport(evals(List.filled(20, 15)), 20)!;
      expect(r.white.accuracy, closeTo(100, 0.1));
      expect(r.black.accuracy, closeTo(100, 0.1));
      expect(r.white.counts, isEmpty);
    });

    test('charges a blunder to the player who made it', () {
      final r = buildReport(
          evals([for (int i = 0; i < 20; i++) i < 10 ? 15 : -500]), 20)!;
      expect(r.white.count(MoveQuality.blunder), 1);
      expect(r.black.counts, isEmpty);
      expect(r.white.accuracy, lessThan(r.black.accuracy));
    });

    test('accepts a mated position without evaluation', () {
      final e = evals([15, 15, 900, 900]); // move 4 is White's mate
      expect(buildReport(e, 5), isNull);
      final r = buildReport(e, 5, endsInMate: true)!;
      expect(r.white.counts, isEmpty);
    });

    test('comes close to the error counts Lichess gives', () {
      final games = File('test/fixtures/lichess_sample.ndjson')
          .readAsLinesSync()
          .where((l) => l.trim().isNotEmpty)
          .map((l) => jsonDecode(l) as Map<String, dynamic>)
          .where((g) => g['analysis'] is List && g['initialFen'] == null);
      int compared = 0;
      for (final g in games) {
        final report = buildReport(
            (g['analysis'] as List).asMap(), sanTokens(g['moves']).length,
            endsInMate: g['status'] == 'mate');
        if (report == null) continue;
        compared++;
        for (final (side, color) in [
          (report.white, 'white'),
          (report.black, 'black')
        ]) {
          final lichess = g['players'][color]['analysis'];
          expect(side.accuracy, inInclusiveRange(20, 100));
          expect(
              side.count(MoveQuality.blunder), closeTo(lichess['blunder'], 1),
              reason: '${g['id']} $color');
        }
      }
      expect(compared, greaterThan(0));
    });
  });

  group('export', () {
    test('links to the game on its platform', () {
      expect(gameUrl({'id': 'abcd1234'}), 'https://lichess.org/abcd1234');
      expect(gameUrl({'id': 'abcd1234'}, asBlack: true),
          'https://lichess.org/abcd1234/black');
      expect(gameUrl({'id': 'https://www.chess.com/game/live/1'}),
          'https://www.chess.com/game/live/1');
      expect(gameUrl({'id': 'g1'}), isNull);
      expect(gameUrl({}), isNull);
    });

    test('writes tags and numbered moves', () {
      final pgn = buildPgn(game('abcd1234', 0, white: 'A "x"', winner: 'black'),
          ['f3', 'e5', 'g4', 'Qh4#']);
      expect(pgn, contains(r'[White "A \"x\""]'));
      expect(pgn, contains('[Result "0-1"]'));
      expect(pgn, contains('1. f3 e5 2. g4 Qh4# 0-1'));
      expect(pgn, isNot(contains('FEN')));
    });

    test('numbers a game that Black starts', () {
      final pgn = buildPgn({
        ...game('g', 0),
        'initialFen': '4k3/8/8/8/8/8/8/R3K3 b - - 0 1',
      }, [
        'Kd7',
        'Ra7+'
      ]);
      expect(pgn, contains('1... Kd7 2. Ra7+ 1/2-1/2'));
      expect(pgn, contains('[SetUp "1"]'));
    });

    test('translates engine moves', () {
      const start = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
      expect(uciToSan(start, 'g1f3'), 'Nf3');
      expect(uciToSan(start, 'g1g5'), isNull);
      expect(uciToSan(start, null), isNull);
      expect(uciToSan('8/P7/8/8/8/8/8/k1K5 w - - 0 1', 'a7a8n'), 'a8=N');
    });
  });

  group('DeviceAnalysis', () {
    const moves = 'e4 e5 Nf3 Nc6 Bb5 a6 Ba4 Nf6 O-O Be7';

    test('picks standard games of some length', () {
      final games = [
        {...game('ok', 5), 'moves': moves},
        {...game('short', 4), 'moves': 'e4 e5'},
        {...game('variant', 3), 'moves': moves, 'variant': 'atomic'},
        {...game('position', 2), 'moves': moves, 'initialFen': '8/8 w'},
      ];
      expect(DeviceAnalysis.candidates(games).map((g) => g['id']), ['ok']);
    });

    test('evaluates every position and leaves analysed games alone', () async {
      int asked = 0;
      double last = 0;
      final done = {
        ...game('done', 2),
        'moves': moves,
        'analysis': [
          {'eval': 1}
        ]
      };
      final result = await DeviceAnalysis.run([
        {...game('new', 3), 'moves': moves},
        done,
      ], (_) async {
        asked++;
        return {'eval': 20};
      }, onProgress: (share, _) {
        expect(share, greaterThanOrEqualTo(last));
        last = share;
      });
      expect(asked, 10);
      expect(result!.first['analysis'], hasLength(10));
      expect(result.last, same(done));
      expect(ChessCalculation().processGames(result, 'me').first['accuracies'],
          hasLength(5));
    });

    test('gives nothing when interrupted', () async {
      expect(
          await DeviceAnalysis.run([
            {...game('new', 3), 'moves': moves}
          ], (_) async => null),
          isNull);
    });

    test('turns engine output to White\'s side', () {
      EngineInfo info({int? cp, int? mate}) =>
          EngineInfo(depth: 1, cp: cp, mate: mate);
      expect(analysisNode(info(cp: 30), whiteToMove: false), {'eval': -30});
      expect(analysisNode(info(mate: 2), whiteToMove: false), {'mate': -2});
      // Black to move and mated: White has won.
      expect(analysisNode(info(mate: 0), whiteToMove: false), {'mate': 1});
      expect(analysisNode(info(mate: 0), whiteToMove: true), {'mate': -1});
    });
  });
}
