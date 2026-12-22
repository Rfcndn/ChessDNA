import 'dart:math' as math;

import 'package:chess/chess.dart' as chess_lib;
import 'models/analysis_stats.dart';

/// Lichess-style conversions between engine evaluations and win chances.
class WinChance {
  /// Lichess caps centipawn evaluations at ±1000 before converting.
  static const int cpCeiling = 1000;

  /// Win percentage (0-100) for white given a centipawn eval from white's
  /// perspective. Same formula Lichess uses for its accuracy metric.
  static double fromCp(int cp) {
    final clamped = cp.clamp(-cpCeiling, cpCeiling);
    return 50 + 50 * (2 / (1 + math.exp(-0.00368208 * clamped)) - 1);
  }

  /// Win percentage for white given a lichess analysis node, or null if the
  /// node carries no evaluation.
  static double? fromNode(dynamic node) {
    if (node is! Map) return null;
    final mate = node['mate'];
    if (mate is int) return fromCp(mate > 0 ? cpCeiling : -cpCeiling);
    final cp = node['eval'];
    if (cp is int) return fromCp(cp);
    return null;
  }

  /// Lichess move accuracy (0-100) from the drop in the mover's win chance.
  static double moveAccuracy(double winBefore, double winAfter) {
    final drop = math.max(0.0, winBefore - winAfter);
    final acc = 103.1668 * math.exp(-0.04354 * drop) - 3.1669;
    return acc.clamp(0.0, 100.0);
  }
}

/// Splits a SAN move list (with or without move numbers, comments, NAGs and
/// results) into bare SAN tokens.
List<String> sanTokens(String pgn) {
  final stripped = pgn
      .replaceAll(RegExp(r'\{[^}]*\}'), ' ')
      .replaceAll(RegExp(r'\([^)]*\)'), ' ')
      .replaceAll(RegExp(r'\$\d+'), ' ');
  final tokens = <String>[];
  for (var token in stripped.split(RegExp(r'\s+'))) {
    // "12." / "12..." on their own, or glued to the move as in "12.Nf3".
    token = token.replaceFirst(RegExp(r'^\d+\.+'), '');
    token = token.replaceAll(RegExp(r'[!?]+$'), '');
    if (token.isEmpty) continue;
    if (token == '1-0' ||
        token == '0-1' ||
        token == '1/2-1/2' ||
        token == '*') {
      continue;
    }
    tokens.add(token);
  }
  return tokens;
}

class ChessCalculation {
  /// Turns raw Lichess/Chess.com game JSON into the compact per-game shape the
  /// calculator works with. Games that cannot be read are skipped.
  List<Map<String, dynamic>> processGames(
      List<Map<String, dynamic>> rawGames, String targetUser) {
    final processedGames = <Map<String, dynamic>>[];
    for (final game in rawGames) {
      final processed = _extractCrucialMetrics(game, targetUser);
      if (processed != null) processedGames.add(processed);
    }
    return processedGames;
  }

  Map<String, dynamic>? _extractCrucialMetrics(
      Map<String, dynamic> game, String targetUser) {
    try {
      // The piece statistics replay the moves on a standard board.
      final variant = game['variant'];
      if (game['initialFen'] != null ||
          (variant != null && variant != 'standard')) {
        return null;
      }
      final target = targetUser.trim().toLowerCase();
      bool plays(String color) {
        final user = game['players']?[color]?['user'];
        return [user?['name'], user?['id']]
            .any((n) => n?.toString().toLowerCase() == target);
      }

      final isWhite = plays('white');
      // Somebody else's game would credit the player with a stranger's moves.
      if (!isWhite && !plays('black')) return null;
      final myColor = isWhite ? 'white' : 'black';
      final didWin = game['winner'] == myColor;
      final analysis = game['analysis'];

      // accuracies[k] = accuracy of the player's k-th move, null when the
      // engine evaluation needed to judge it is missing.
      final List<double?> accuracies = [];
      int? minPlayerEval;

      if (analysis is List) {
        // analysis[i] is the evaluation after ply i; the start position is
        // roughly +15cp for white.
        double? prevWin = WinChance.fromCp(15);
        // "Mate 0" does not say who delivered it; the game's winner does.
        final matePly = game['status'] == 'mate' && game['winner'] != null
            ? sanTokens((game['moves'] ?? '').toString()).length - 1
            : null;
        // Lichess may also leave the mated position out altogether.
        final plies =
            matePly == analysis.length ? matePly! + 1 : analysis.length;
        for (int i = 0; i < plies; i++) {
          final node = i == matePly
              ? {'mate': game['winner'] == 'white' ? 1 : -1}
              : analysis[i];
          final whiteMoved = i.isEven;
          final isMyMove = whiteMoved == isWhite;
          final win = WinChance.fromNode(node);

          if (isMyMove) {
            if (prevWin != null && win != null) {
              final before = isWhite ? prevWin : 100 - prevWin;
              final after = isWhite ? win : 100 - win;
              accuracies.add(WinChance.moveAccuracy(before, after));
            } else {
              accuracies.add(null);
            }

            final cp = _nodeCp(node);
            if (cp != null) {
              final mine = isWhite ? cp : -cp;
              if (minPlayerEval == null || mine < minPlayerEval) {
                minPlayerEval = mine;
              }
            }
          }
          prevWin = win;
        }
      }

      return {
        'id': game['id'],
        'isWhite': isWhite,
        'didWin': didWin,
        'drawn': game['winner'] == null,
        'moves': game['moves'] ?? '',
        'accuracies': accuracies,
        'minPlayerEval': minPlayerEval,
        'opening': game['opening']?['name'] ?? 'Unknown',
        'status': game['status'] ?? 'unknown',
        'rating': game['players'][myColor]?['rating'],
      };
    } catch (_) {
      return null;
    }
  }

  static int? _nodeCp(dynamic node) {
    if (node is! Map) return null;
    final mate = node['mate'];
    if (mate is int) return mate > 0 ? 10000 : -10000;
    final cp = node['eval'];
    return cp is int ? cp : null;
  }
}

/// Game phase of the position a move was played from.
enum GamePhase { opening, middlegame, endgame }

/// Per-piece sums of move accuracy, split by phase so they can be
/// re-weighted against the player's own phase averages after aggregation.
class AccuracySums {
  final List<double> sum = List.filled(GamePhase.values.length, 0.0);
  final List<int> count = List.filled(GamePhase.values.length, 0);

  void add(GamePhase phase, double accuracy) {
    sum[phase.index] += accuracy;
    count[phase.index]++;
  }

  void merge(AccuracySums other) {
    for (int i = 0; i < sum.length; i++) {
      sum[i] += other.sum[i];
      count[i] += other.count[i];
    }
  }

  int get total => count.fold(0, (a, b) => a + b);
}

/// Everything learned from a single game. Results from many games are combined
/// with [ChessValueCalculator.aggregate].
class GameDnaResult {
  final AnalysisStats stats = AnalysisStats.empty();

  /// Accuracy sums per piece type ('p','n','b','r','q','k').
  final Map<String, AccuracySums> accuracy = {
    for (final p in ['p', 'n', 'b', 'r', 'q', 'k']) p: AccuracySums(),
  };

  bool didWin = false;

  /// The player's rating in this game.
  double? rating;

  /// True when a move could not be replayed; accuracy after that point was
  /// discarded instead of being attributed to the wrong pieces.
  bool partial = false;
}

class ChessValueCalculator {
  /// Deviation of each piece from the own average that is normal for any
  /// player: bishops and queens are harder to play than pawns. Measured over
  /// 200 analysed blitz and rapid games each of 20 Lichess players rated
  /// 900-2350. Without removing it every radar has the same shape.
  static const Map<String, double> typicalDeviation = {
    'p': 0.25,
    'n': -0.14,
    'b': -1.30,
    'r': -0.20,
    'q': -1.42,
  };

  /// Moves at which measured and assumed deviation weigh the same. Single
  /// moves scatter by about 20 points and real differences between players
  /// are about one point, so a small sample is mostly chance: (20 / 1)^2.
  static const int _shrinkage = 400;

  /// Entry point used with `compute`.
  static CalculationResult calculate(List<Map<String, dynamic>> games) {
    return aggregate(games.map(analyzeGame).toList());
  }

  static GameDnaResult analyzeGame(Map<String, dynamic> gameData) {
    final result = GameDnaResult();
    final funStats = result.stats;

    final bool isWhite = gameData['isWhite'] ?? true;
    final bool didWin = gameData['didWin'] ?? false;
    final List<double?> accuracies =
        (gameData['accuracies'] as List? ?? const []).cast<double?>();
    result.didWin = didWin;
    result.rating = (gameData['rating'] as num?)?.toDouble();

    final String opening = gameData['opening'] ?? 'Unknown';
    if (opening.isNotEmpty && opening != 'Unknown') {
      funStats.openingStats[opening] = 1;
    }

    final int? minEval = gameData['minPlayerEval'];
    if (didWin && minEval != null && minEval < -200) funStats.comebackWins++;

    final myColor = isWhite ? chess_lib.Color.WHITE : chess_lib.Color.BLACK;
    final chess = chess_lib.Chess();
    int playerMoveIndex = 0;
    int ply = 0;

    for (final san in sanTokens(gameData['moves'] ?? '')) {
      final isPlayerMove = chess.turn == myColor;
      final phase = _phaseOf(chess.board, ply);
      final myPiecesBefore =
          isPlayerMove ? null : _countPieces(chess.board, myColor);

      bool moved;
      try {
        moved = chess.move(san);
      } catch (_) {
        moved = false;
      }
      if (!moved) {
        // The board no longer matches the game; stop rather than attribute
        // later accuracies to the wrong moves.
        result.partial = true;
        break;
      }
      ply++;

      final pieceType = _sanPieceType(san);
      final isCapture = san.contains('x');
      final isCheckmate = chess.in_checkmate;

      if (isPlayerMove) {
        final ps = funStats.pieceStats[pieceType]!;
        ps.moveCount++;
        final cleanSan = san.replaceAll(RegExp(r'[+#]'), '');
        ps.topMoves[cleanSan] = (ps.topMoves[cleanSan] ?? 0) + 1;
        if (isCapture) ps.captureCount++;
        if (isCheckmate) ps.checkmateCount++;

        _addOccupation(funStats, chess.board, myColor);

        if (playerMoveIndex < accuracies.length) {
          final acc = accuracies[playerMoveIndex];
          if (acc != null) result.accuracy[pieceType]!.add(phase, acc);
        }
        playerMoveIndex++;
      } else {
        if (isCapture && myPiecesBefore != null) {
          final after = _countPieces(chess.board, myColor);
          myPiecesBefore.forEach((type, count) {
            final lost = count - (after[type] ?? 0);
            if (lost > 0) funStats.pieceStats[type]!.victimCount += lost;
          });
        }
        if (isCheckmate) funStats.enemyStats[pieceType]!.checkmateCount++;
      }
    }

    final String status = gameData['status'] ?? '';
    if (gameData['drawn'] == true) {
      // Running out of time against a bare king is a draw, not a loss.
    } else if (status == 'outoftime') {
      didWin ? funStats.winsByFlag++ : funStats.lossesByFlag++;
    } else if (status == 'resign') {
      didWin ? funStats.winsByResign++ : funStats.lossesByResign++;
    }

    return result;
  }

  static CalculationResult aggregate(List<GameDnaResult> games) {
    final stats = AnalysisStats.empty();
    final accuracy = {
      for (final p in ['p', 'n', 'b', 'r', 'q', 'k']) p: AccuracySums(),
    };
    int partialGames = 0;

    for (final g in games) {
      _mergeStats(stats, g.stats);
      g.accuracy.forEach((p, sums) => accuracy[p]!.merge(sums));
      if (g.partial) partialGames++;
    }

    // Accuracy per phase and overall, across all pieces.
    final phaseSum = List.filled(GamePhase.values.length, 0.0);
    final phaseCount = List.filled(GamePhase.values.length, 0);
    for (final sums in accuracy.values) {
      for (int i = 0; i < phaseSum.length; i++) {
        phaseSum[i] += sums.sum[i];
        phaseCount[i] += sums.count[i];
      }
    }
    final totalCount = phaseCount.fold(0, (a, b) => a + b);

    final deviations = <String, double>{};
    final samples = <String, int>{};
    typicalDeviation.forEach((piece, typical) {
      final sums = accuracy[piece]!;
      samples[piece] = sums.total;

      // Against the other pieces in the same phase: that removes the bias of
      // pieces that are mostly moved in sharp (queen) or quiet (pawn) phases.
      double deviation = 0;
      int compared = 0;
      for (int i = 0; i < sums.sum.length; i++) {
        final others = phaseCount[i] - sums.count[i];
        if (sums.count[i] == 0 || others == 0) continue;
        final othersAverage = (phaseSum[i] - sums.sum[i]) / others;
        deviation += sums.sum[i] - sums.count[i] * othersAverage;
        compared += sums.count[i];
      }
      deviations[piece] = compared == 0
          ? 0
          : _round((deviation / compared - typical) *
              compared /
              (compared + _shrinkage));
    });

    final ratings = [
      for (final g in games)
        if (g.rating != null) g.rating!
    ];

    return CalculationResult(
      deviations,
      stats,
      sampleCounts: samples,
      rating: ratings.isEmpty
          ? null
          : ratings.fold(0.0, (a, b) => a + b) / ratings.length,
      overallAccuracy: totalCount == 0
          ? null
          : phaseSum.fold(0.0, (a, b) => a + b) / totalCount,
      partialGames: partialGames,
    );
  }

  static void _mergeStats(AnalysisStats into, AnalysisStats from) {
    void mergePieces(
        Map<String, PieceStatDetail> a, Map<String, PieceStatDetail> b) {
      b.forEach((type, s) {
        final t = a[type]!;
        t.moveCount += s.moveCount;
        t.captureCount += s.captureCount;
        t.victimCount += s.victimCount;
        t.checkmateCount += s.checkmateCount;
        s.topMoves.forEach((m, c) => t.topMoves[m] = (t.topMoves[m] ?? 0) + c);
        for (int i = 0; i < 64; i++) {
          t.heatmap[i] += s.heatmap[i];
        }
      });
    }

    mergePieces(into.pieceStats, from.pieceStats);
    mergePieces(into.enemyStats, from.enemyStats);
    into.winsByFlag += from.winsByFlag;
    into.lossesByFlag += from.lossesByFlag;
    into.winsByResign += from.winsByResign;
    into.lossesByResign += from.lossesByResign;
    into.comebackWins += from.comebackWins;
    from.openingStats.forEach(
        (o, c) => into.openingStats[o] = (into.openingStats[o] ?? 0) + c);
  }

  /// Lichess-style divider: endgame when few pieces remain, opening during
  /// the first 10 moves while most pieces are still on the board.
  static GamePhase _phaseOf(List<chess_lib.Piece?> board, int ply) {
    int majorsAndMinors = 0;
    for (final piece in board) {
      if (piece == null) continue;
      final t = piece.type;
      if (t != chess_lib.PieceType.PAWN && t != chess_lib.PieceType.KING) {
        majorsAndMinors++;
      }
    }
    if (majorsAndMinors <= 6) return GamePhase.endgame;
    if (ply < 20 && majorsAndMinors > 10) return GamePhase.opening;
    return GamePhase.middlegame;
  }

  static String _sanPieceType(String san) {
    if (san.startsWith('O')) return 'k';
    const letters = {'N': 'n', 'B': 'b', 'R': 'r', 'Q': 'q', 'K': 'k'};
    return letters[san[0]] ?? 'p';
  }

  /// Heatmap: counts how long each of the player's pieces stands on a square.
  static void _addOccupation(AnalysisStats stats, List<chess_lib.Piece?> board,
      chess_lib.Color color) {
    for (int i = 0; i < board.length; i++) {
      if ((i & 0x88) != 0) continue;
      final piece = board[i];
      if (piece == null || piece.color != color) continue;
      // The map is drawn from the player's side: games played as black are
      // rotated, otherwise both colours' home squares would blur together.
      final black = color == chess_lib.Color.BLACK;
      final rank = black ? 7 - (i >> 4) : i >> 4;
      final file = black ? 7 - (i & 15) : i & 15;
      stats.pieceStats[piece.type.name]!.heatmap[(7 - rank) * 8 + file]++;
    }
  }

  static Map<String, int> _countPieces(
      List<chess_lib.Piece?> board, chess_lib.Color color) {
    final counts = {'p': 0, 'n': 0, 'b': 0, 'r': 0, 'q': 0, 'k': 0};
    for (final piece in board) {
      if (piece != null && piece.color == color) {
        counts[piece.type.name] = counts[piece.type.name]! + 1;
      }
    }
    return counts;
  }

  static double _round(double v) => (v * 10000).roundToDouble() / 10000;
}
