import 'dart:math' as math;

import '../calculation.dart';

/// Lichess's three kinds of errors, by the drop in the mover's win chance.
enum MoveQuality {
  inaccuracy('?!'),
  mistake('?'),
  blunder('??');

  /// Chess annotation for the move.
  final String symbol;
  const MoveQuality(this.symbol);

  static MoveQuality? fromDrop(double drop) => drop >= 15
      ? blunder
      : drop >= 10
          ? mistake
          : drop >= 5
              ? inaccuracy
              : null;
}

/// Accuracy and errors of one side.
class SideReport {
  /// 0-100.
  final double accuracy;
  final Map<MoveQuality, int> counts;
  const SideReport(this.accuracy, this.counts);

  int count(MoveQuality q) => counts[q] ?? 0;
}

/// Summary of an analysed game.
class GameReport {
  final SideReport white;
  final SideReport black;
  const GameReport(this.white, this.black);
}

/// White's win chance (0-100) for an evaluation map with `eval`/`mate`, as
/// stored by the engine cache or sent by Lichess; null when it has neither.
double? winChanceOf(dynamic entry) {
  if (entry is! Map) return null;
  final mate = entry['mate'];
  final cp = entry['eval'];
  if (mate is num) {
    // "Mate 0" is a delivered mate; its winner is kept in the sign of eval.
    final whiteWins = mate > 0 || (mate == 0 && cp is num && cp > 0);
    return WinChance.fromCp(
        whiteWins ? WinChance.cpCeiling : -WinChance.cpCeiling);
  }
  return cp is num ? WinChance.fromCp(cp.round()) : null;
}

/// Judges every move whose position before and after is evaluated.
/// [evals] maps the move index to the evaluation after it (-1 = start).
Map<int, MoveQuality> judgeMoves(Map<int, dynamic> evals, int moveCount,
    {bool whiteStarts = true}) {
  final result = <int, MoveQuality>{};
  for (int i = 0; i < moveCount; i++) {
    final before =
        winChanceOf(evals[i - 1]) ?? (i == 0 ? WinChance.fromCp(15) : null);
    final after = winChanceOf(evals[i]);
    if (before == null || after == null) continue;
    final whiteMoved = i.isEven == whiteStarts;
    final quality =
        MoveQuality.fromDrop(whiteMoved ? before - after : after - before);
    if (quality != null) result[i] = quality;
  }
  return result;
}

/// Builds the report once every move is evaluated, otherwise returns null.
/// Accuracy follows Lichess: the mean of a volatility-weighted average and
/// the harmonic mean of the move accuracies.
GameReport? buildReport(Map<int, dynamic> evals, int moveCount,
    {bool whiteStarts = true, bool endsInMate = false}) {
  if (moveCount < 2) return null;
  final wins = <double>[winChanceOf(evals[-1]) ?? WinChance.fromCp(15)];
  for (int i = 0; i < moveCount; i++) {
    var win = winChanceOf(evals[i]);
    if (win == null && i == moveCount - 1 && endsInMate) {
      // Lichess sends no evaluation for the mated position.
      final whiteMoved = i.isEven == whiteStarts;
      win = WinChance.fromCp(
          whiteMoved ? WinChance.cpCeiling : -WinChance.cpCeiling);
    }
    if (win == null) return null;
    wins.add(win);
  }

  final size = (moveCount ~/ 10).clamp(2, 8);
  final windows = <List<double>>[
    for (int i = 0; i < math.min(size, wins.length) - 2; i++)
      wins.sublist(0, math.min(size, wins.length)),
    for (int i = 0; i + size <= wins.length; i++) wins.sublist(i, i + size),
  ];

  final quality = judgeMoves(evals, moveCount, whiteStarts: whiteStarts);
  SideReport side(bool white) {
    double weighted = 0, weights = 0, inverse = 0;
    int n = 0;
    final counts = <MoveQuality, int>{};
    for (int i = 0; i < moveCount; i++) {
      if ((i.isEven == whiteStarts) != white) continue;
      final before = white ? wins[i] : 100 - wins[i];
      final after = white ? wins[i + 1] : 100 - wins[i + 1];
      final accuracy = WinChance.moveAccuracy(before, after);
      final weight =
          _deviation(windows[math.min(i, windows.length - 1)]).clamp(0.5, 12.0);
      weighted += accuracy * weight;
      weights += weight;
      inverse += 1 / math.max(1.0, accuracy);
      n++;
      final q = quality[i];
      if (q != null) counts[q] = (counts[q] ?? 0) + 1;
    }
    final accuracy = n == 0 ? 0.0 : (weighted / weights + n / inverse) / 2;
    return SideReport(accuracy, counts);
  }

  return GameReport(side(true), side(false));
}

double _deviation(List<double> values) {
  final mean = values.reduce((a, b) => a + b) / values.length;
  final variance =
      values.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) /
          values.length;
  return math.sqrt(variance);
}
