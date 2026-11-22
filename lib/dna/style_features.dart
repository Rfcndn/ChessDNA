import 'dart:math' as math;

import 'package:chess/chess.dart' as chess_lib;

import '../calculation.dart' show sanTokens;

/// The 12 playstyle features, in vector order. Ported from the ChessDNA
/// research project (Yapay_Zeka_Projesi/backend/services/feature_extractor.py)
/// with two fixes: bishop mobility is measured after the bishop lands, and
/// games without a queen trade count the trade at the player's last move
/// (the original mixed plies and moves).
const List<String> styleFeatureNames = [
  'sharpness',
  'complexity',
  'prophylaxis',
  'center_character',
  'flank_bias',
  'bishop_bias',
  'queen_usage',
  'knight_outposts',
  'bishop_style',
  'rook_style',
  'opening_flexibility',
  'endgame_transition',
];

/// A game reduced to what the extractor needs.
class StyleGame {
  final List<String> san;
  final bool isWhite;
  final String? eco;

  const StyleGame({required this.san, required this.isWhite, this.eco});

  /// From the app's game map (Lichess or normalized Chess.com). Returns null
  /// for games from a custom position.
  static StyleGame? fromGameMap(Map<String, dynamic> game, String username) {
    if (game['initialFen'] != null) return null;
    final white = game['players']?['white']?['user']?['name']?.toString();
    final eco = game['opening']?['eco'] ?? game['eco'];
    return StyleGame(
      san: sanTokens(game['moves'] ?? ''),
      isWhite: white?.toLowerCase() == username.toLowerCase(),
      eco: eco?.toString(),
    );
  }
}

/// Raw style vector for a set of games.
class StyleFeatures {
  final List<double> values;
  final int gamesAnalyzed;

  const StyleFeatures(this.values, this.gamesAnalyzed);

  Map<String, double> toMap() =>
      {for (int i = 0; i < values.length; i++) styleFeatureNames[i]: values[i]};
}

/// Per-game counters, mirroring the Python `_analyze_single_game` stats.
class _GameStats {
  int totalMoves = 0;
  final List<int> tension = [];
  final List<int> complexity = [];
  int prophylaxis = 0;
  int openCenter = 0;
  int closedCenter = 0;
  int flankPushes = 0;
  int centerPushes = 0;
  final List<double> bnBias = [];
  int queenMoves = 0;
  final List<int> queenDistances = [];
  int knightMoves = 0;
  int knightOutposts = 0;
  int bishopMoves = 0;
  int bishopFianchetto = 0;
  final List<int> bishopMobility = [];
  int rookMoves = 0;
  int rookActive = 0;
  int? queensExchangedMove;
}

// Board helpers on a 64-square array, index = rank * 8 + file (a1 = 0).
const int _p = 1, _n = 2, _b = 3, _r = 4, _q = 5, _k = 6;

int _typeCode(chess_lib.PieceType t) {
  switch (t.name) {
    case 'p':
      return _p;
    case 'n':
      return _n;
    case 'b':
      return _b;
    case 'r':
      return _r;
    case 'q':
      return _q;
    default:
      return _k;
  }
}

/// Signed piece codes: positive white, negative black, 0 empty.
List<int> _snapshot(chess_lib.Chess chess) {
  final out = List<int>.filled(64, 0);
  final board = chess.board;
  for (int i = 0; i < 128; i++) {
    if ((i & 0x88) != 0) continue;
    final piece = board[i];
    if (piece == null) continue;
    final rank = 7 - (i >> 4);
    final file = i & 7;
    final code = _typeCode(piece.type);
    out[rank * 8 + file] = piece.color == chess_lib.Color.WHITE ? code : -code;
  }
  return out;
}

int _sq(String alg) => (alg.codeUnitAt(1) - 49) * 8 + (alg.codeUnitAt(0) - 97);

const _knightSteps = [
  [1, 2],
  [2, 1],
  [2, -1],
  [1, -2],
  [-1, -2],
  [-2, -1],
  [-2, 1],
  [-1, 2]
];
const _kingSteps = [
  [1, 0],
  [1, 1],
  [0, 1],
  [-1, 1],
  [-1, 0],
  [-1, -1],
  [0, -1],
  [1, -1]
];
const _diagonals = [
  [1, 1],
  [1, -1],
  [-1, 1],
  [-1, -1]
];
const _orthogonals = [
  [1, 0],
  [-1, 0],
  [0, 1],
  [0, -1]
];

/// Calls [hit] for every square attacked by the piece on [from].
void _forAttacks(List<int> board, int from, void Function(int) hit) {
  final code = board[from];
  if (code == 0) return;
  final type = code.abs();
  final white = code > 0;
  final f = from % 8, r = from ~/ 8;

  void step(List<List<int>> deltas) {
    for (final d in deltas) {
      final nf = f + d[0], nr = r + d[1];
      if (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) hit(nr * 8 + nf);
    }
  }

  void slide(List<List<int>> dirs) {
    for (final d in dirs) {
      var nf = f + d[0], nr = r + d[1];
      while (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
        final s = nr * 8 + nf;
        hit(s);
        if (board[s] != 0) break;
        nf += d[0];
        nr += d[1];
      }
    }
  }

  switch (type) {
    case _p:
      final dr = white ? 1 : -1;
      step([
        [1, dr],
        [-1, dr]
      ]);
    case _n:
      step(_knightSteps);
    case _b:
      slide(_diagonals);
    case _r:
      slide(_orthogonals);
    case _q:
      slide(_diagonals);
      slide(_orthogonals);
    case _k:
      step(_kingSteps);
  }
}

/// attacked[0] = squares attacked by white, attacked[1] = by black.
List<List<bool>> _attackMaps(List<int> board) {
  final maps = [List<bool>.filled(64, false), List<bool>.filled(64, false)];
  for (int s = 0; s < 64; s++) {
    final code = board[s];
    if (code == 0) continue;
    final map = maps[code > 0 ? 0 : 1];
    _forAttacks(board, s, (t) => map[t] = true);
  }
  return maps;
}

int _manhattan(int a, int b) => (a % 8 - b % 8).abs() + (a ~/ 8 - b ~/ 8).abs();

_GameStats? _analyzeGame(StyleGame game) {
  final chess = chess_lib.Chess();
  final stats = _GameStats();
  final me = game.isWhite ? 1 : -1;
  final myColor = game.isWhite ? chess_lib.Color.WHITE : chess_lib.Color.BLACK;
  int moveNumber = 0;
  bool queensExchanged = false;

  for (final san in game.san) {
    final before = _snapshot(chess);

    if (!queensExchanged && !before.any((c) => c.abs() == _q)) {
      queensExchanged = true;
      stats.queensExchangedMove = moveNumber;
    }

    final isMine = chess.turn == myColor;
    final inCheckBefore = isMine && chess.in_check;

    bool ok;
    try {
      ok = chess.move(san);
    } catch (_) {
      ok = false;
    }
    if (!ok) break;
    if (!isMine) continue;

    final move = chess.history.last.move;
    final from = _sq(move.fromAlgebraic);
    final to = _sq(move.toAlgebraic);
    final type = before[from].abs();

    moveNumber++;
    stats.totalMoves++;
    final isMiddlegame = moveNumber >= 12 && !queensExchanged;
    final isCapture = san.contains('x');
    final isCheck = san.contains('+') || san.contains('#');
    final toFile = to % 8;
    final toRank = to ~/ 8;

    if (!isCapture && !isCheck) {
      if (type == _k && !inCheckBefore) {
        stats.prophylaxis++;
      } else if (type == _p &&
          const [0, 1, 6, 7].contains(toFile) &&
          moveNumber > 10) {
        stats.prophylaxis++;
      }
    }

    if (type == _p && moveNumber > 10) {
      final fromFile = from % 8;
      if (const [0, 1, 6, 7].contains(fromFile)) {
        stats.flankPushes++;
      } else {
        stats.centerPushes++;
      }
    }

    if (type == _q) {
      stats.queenMoves++;
      final enemyKing = before.indexOf(-me * _k);
      if (enemyKing != -1) stats.queenDistances.add(_manhattan(to, enemyKing));
    }

    if (type == _n) {
      stats.knightMoves++;
      final validRank = game.isWhite
          ? (toRank >= 3 && toRank <= 5)
          : (toRank >= 2 && toRank <= 4);
      if (validRank) {
        // Protected by one of the player's pawns (before the move).
        final pawnRank = toRank - (game.isWhite ? 1 : -1);
        bool protectedByPawn = false;
        for (final df in const [-1, 1]) {
          final pf = toFile + df;
          if (pf >= 0 && pf < 8 && pawnRank >= 0 && pawnRank < 8) {
            if (before[pawnRank * 8 + pf] == me * _p) protectedByPawn = true;
          }
        }
        if (protectedByPawn) stats.knightOutposts++;
      }
    }

    if (type == _b) {
      stats.bishopMoves++;
      final fianchetto = game.isWhite ? const [9, 14] : const [49, 54];
      if (fianchetto.contains(to)) stats.bishopFianchetto++;
      if (isMiddlegame) {
        int mobility = 0;
        _forAttacks(_snapshot(chess), to, (_) => mobility++);
        stats.bishopMobility.add(mobility);
      }
    }

    if (type == _r) {
      stats.rookMoves++;
      bool ownPawnOnFile = false;
      for (int rank = 0; rank < 8; rank++) {
        if (before[rank * 8 + toFile] == me * _p) ownPawnOnFile = true;
      }
      final seventh = game.isWhite ? toRank == 6 : toRank == 1;
      if (!ownPawnOnFile || seventh) stats.rookActive++;
    }

    if (isMiddlegame) {
      final maps = _attackMaps(before);
      int tension = 0;
      int pieces = 0;
      int ownBishops = 0;
      int ownKnights = 0;
      for (int s = 0; s < 64; s++) {
        final c = before[s];
        if (c == 0) continue;
        if (maps[c > 0 ? 1 : 0][s]) tension++;
        final t = c.abs();
        if (t >= _n && t <= _q) pieces++;
        if (c == me * _b) ownBishops++;
        if (c == me * _n) ownKnights++;
      }
      stats.tension.add(tension);
      stats.complexity.add(pieces);

      final e4 = before[28], e5 = before[36], d4 = before[27], d5 = before[35];
      final locked = (e4.abs() == _p && e5.abs() == _p) ||
          (d4.abs() == _p && d5.abs() == _p);
      if (e4 == 0 && e5 == 0 && d4 == 0 && d5 == 0) {
        stats.openCenter++;
      } else if (locked) {
        stats.closedCenter++;
      }

      if (ownBishops + ownKnights > 0) {
        stats.bnBias.add(ownBishops / (ownBishops + ownKnights));
      }
    }
  }

  stats.queensExchangedMove ??= stats.totalMoves;
  return stats.totalMoves > 0 ? stats : null;
}

double _mean(Iterable<num> values, [double empty = 0.0]) {
  if (values.isEmpty) return empty;
  return values.fold<double>(0, (a, b) => a + b) / values.length;
}

/// Extracts the 12-feature style vector. Returns null when no game could be
/// analysed.
StyleFeatures? extractStyleFeatures(List<StyleGame> games) {
  final perGame = <_GameStats>[];
  final eco = <String, int>{};
  for (final g in games) {
    final stats = _analyzeGame(g);
    if (stats == null) continue;
    perGame.add(stats);
    if (g.eco != null && g.eco!.isNotEmpty) {
      eco[g.eco!] = (eco[g.eco!] ?? 0) + 1;
    }
  }
  if (perGame.isEmpty) return null;

  double ratioMean(
          int Function(_GameStats) num, int Function(_GameStats) den) =>
      _mean([
        for (final s in perGame)
          if (den(s) > 0) num(s) / den(s)
      ]);

  int sum(int Function(_GameStats) f) => perGame.fold(0, (a, s) => a + f(s));

  // f11: Shannon entropy of ECO codes, normalised.
  final totalEco = eco.values.fold(0, (a, b) => a + b);
  double entropy = 0;
  for (final c in eco.values) {
    final p = c / totalEco;
    entropy -= p * math.log(p);
  }
  final maxEntropy = eco.length > 1 ? math.log(eco.length) : 1.0;
  final openingFlexibility = entropy / maxEntropy;

  final open = sum((s) => s.openCenter);
  final closed = sum((s) => s.closedCenter);
  final flank = sum((s) => s.flankPushes);
  final center = sum((s) => s.centerPushes);

  final avgQueenDist = _mean(perGame.expand((s) => s.queenDistances), 7.0);
  final queenUsage = (ratioMean((s) => s.queenMoves, (s) => s.totalMoves) +
          math.max(0.0, 1.0 - avgQueenDist / 7.0)) /
      2.0;

  final bishopStyle =
      (ratioMean((s) => s.bishopFianchetto, (s) => s.bishopMoves) +
              _mean(perGame.expand((s) => s.bishopMobility)) / 13.0) /
          2.0;

  final avgExchange = _mean(perGame.map((s) => s.queensExchangedMove!), 80.0);

  final values = [
    _mean(perGame.expand((s) => s.tension)),
    _mean(perGame.expand((s) => s.complexity)) / 14.0,
    ratioMean((s) => s.prophylaxis, (s) => s.totalMoves),
    open + closed > 0 ? closed / (open + closed) : 0.5,
    flank + center > 0 ? flank / (flank + center) : 0.5,
    _mean(perGame.expand((s) => s.bnBias)),
    queenUsage,
    ratioMean((s) => s.knightOutposts, (s) => s.knightMoves),
    bishopStyle,
    ratioMean((s) => s.rookActive, (s) => s.rookMoves),
    openingFlexibility,
    math.max(0.0, 1.0 - avgExchange / 80.0),
  ].map((v) => v.isNaN ? 0.0 : v).toList();

  return StyleFeatures(values, perGame.length);
}
