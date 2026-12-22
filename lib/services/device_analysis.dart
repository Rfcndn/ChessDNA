import 'dart:async';

import 'package:chess/chess.dart' as chess_lib;
import 'package:flutter/foundation.dart';

import '../calculation.dart';
import '../models/game_view.dart';
import 'stockfish_service.dart';

/// Evaluation of a position in the shape of a Lichess analysis node
/// (`eval` or `mate`, from White's side); null when it was interrupted.
typedef EvaluatePosition = Future<Map<String, dynamic>?> Function(String fen);

/// Gives games the engine analysis that Piece DNA reads, for accounts whose
/// platform has none: Chess.com, and Lichess games nobody had analysed.
class DeviceAnalysis {
  /// Newest games to go through.
  static const int maxGames = 10;

  /// Shorter games are over before they say anything about a piece.
  static const int _minPlies = 10;

  static List<Map<String, dynamic>> candidates(
          List<Map<String, dynamic>> games) =>
      games
          .where((g) =>
              (g['variant'] ?? 'standard') == 'standard' &&
              g['initialFen'] == null &&
              sanTokens(g['moves']?.toString() ?? '').length >= _minPlies)
          .take(maxGames)
          .toList();

  /// Returns copies of [games] with their `analysis` filled in, or null when
  /// [evaluate] was interrupted. [onProgress] gets the share done (0-1) and
  /// the number of the current game.
  static Future<List<Map<String, dynamic>>?> run(
    List<Map<String, dynamic>> games,
    EvaluatePosition evaluate, {
    void Function(double share, int game)? onProgress,
  }) async {
    final result = <Map<String, dynamic>>[];
    for (int i = 0; i < games.length; i++) {
      final game = games[i];
      onProgress?.call(i / games.length, i + 1);
      if (GameView(game).isAnalysed) {
        result.add(game);
        continue;
      }
      final fens = await compute(_fensAfterMoves, game['moves'].toString());
      final nodes = <Map<String, dynamic>>[];
      for (int ply = 0; ply < fens.length; ply++) {
        final node = await evaluate(fens[ply]);
        if (node == null) return null;
        nodes.add(node);
        onProgress?.call((i + (ply + 1) / fens.length) / games.length, i + 1);
      }
      result.add({...game, 'analysis': nodes});
    }
    return result;
  }
}

List<String> _fensAfterMoves(String moves) {
  final chess = chess_lib.Chess();
  final fens = <String>[];
  for (final san in sanTokens(moves)) {
    try {
      if (!chess.move(san)) break;
    } catch (_) {
      break;
    }
    fens.add(chess.fen);
  }
  return fens;
}

/// Evaluates positions one after another with the built-in engine. Another
/// user of the engine, such as the review screen, takes it over; the pending
/// evaluation then ends with null.
class EngineEvaluator {
  static const int _depth = 10;
  static const Duration _timeout = Duration(seconds: 20);

  final StockfishService _engine = StockfishService();
  Completer<Map<String, dynamic>?>? _pending;
  int _request = -1;
  EngineInfo? _info;
  bool _whiteToMove = true;
  bool _lost = false;

  /// False when the engine does not start, or was stopped before it did.
  Future<bool> start() async {
    if (!await _engine.init() || _lost) return false;
    _engine.attach(
      this,
      EngineListener(
        onInfo: (id, info) {
          if (id == _request) _info = info;
        },
        onBestMove: (id, _) {
          if (id == _request) _finish(_node());
        },
        onLost: stop,
      ),
    );
    return true;
  }

  Future<Map<String, dynamic>?> evaluate(String fen) {
    if (_lost) return Future.value();
    final completer = _pending = Completer<Map<String, dynamic>?>();
    _info = null;
    _whiteToMove = fen.split(' ')[1] == 'w';
    _request = _engine.analyze(fen, depth: _depth);
    return completer.future.timeout(_timeout, onTimeout: () => null);
  }

  /// Ends the pending evaluation and gives the engine back.
  void stop() {
    _lost = true;
    _engine.detach(this);
    _finish(null);
  }

  Map<String, dynamic>? _node() {
    final info = _info;
    if (info == null) return null;
    return analysisNode(info, whiteToMove: _whiteToMove);
  }

  void _finish(Map<String, dynamic>? node) {
    final pending = _pending;
    _pending = null;
    if (pending != null && !pending.isCompleted) pending.complete(node);
  }
}

/// Engine output as a Lichess-style node from White's side.
@visibleForTesting
Map<String, dynamic> analysisNode(EngineInfo info,
    {required bool whiteToMove}) {
  final sign = whiteToMove ? 1 : -1;
  final mate = info.mate;
  // "Mate 0": the side to move is mated, which has no sign of its own.
  if (mate == 0) return {'mate': -sign};
  if (mate != null) return {'mate': mate * sign};
  return {'eval': (info.cp ?? 0) * sign};
}
