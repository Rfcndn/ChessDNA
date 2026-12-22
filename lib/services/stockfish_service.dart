import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine_state.dart';

/// One `info` line from the engine, from the side to move's perspective.
class EngineInfo {
  final int depth;
  final int? cp;
  final int? mate;
  final String? bestMove;

  const EngineInfo({required this.depth, this.cp, this.mate, this.bestMove});
}

/// Receives results for the analyses started by its owner.
class EngineListener {
  final void Function(int requestId, EngineInfo info) onInfo;
  final void Function(int requestId, String bestMove) onBestMove;

  /// Called when another owner takes the engine over.
  final VoidCallback? onLost;

  const EngineListener(
      {required this.onInfo, required this.onBestMove, this.onLost});
}

/// Shared Stockfish process. One search runs at a time; starting a new one
/// stops the previous search and discards its remaining output, so results
/// can never be credited to the wrong position.
class StockfishService {
  static final StockfishService _instance = StockfishService._internal();
  factory StockfishService() => _instance;
  StockfishService._internal();

  Stockfish? _stockfish;
  StreamSubscription? _subscription;
  Completer<void>? _readyCompleter;

  Object? _owner;
  EngineListener? _listener;

  bool _searching = false;
  int _requestId = 0;

  /// Number of `bestmove` lines still expected from stopped searches; info
  /// lines are ignored until they have all arrived.
  int _pendingStops = 0;

  bool get isReady => _readyCompleter?.isCompleted ?? false;

  /// Starts the engine if needed; false when it did not come up.
  Future<bool> init() async {
    if (isReady && _stockfish != null) return true;
    if (_readyCompleter != null && !_readyCompleter!.isCompleted) {
      await _readyCompleter!.future;
      return isReady;
    }

    final completer = Completer<void>();
    _readyCompleter = completer;
    try {
      _stockfish ??= Stockfish();
    } catch (e) {
      if (kDebugMode) debugPrint('[Stockfish] start failed: $e');
      _readyCompleter = null;
      completer.complete();
      return false;
    }
    _subscription ??= _stockfish!.stdout.listen(_parseOutput);

    // Wait for the native engine to leave the "starting" state.
    for (int i = 0;
        i < 100 && _stockfish!.state.value == StockfishState.starting;
        i++) {
      await Future.delayed(const Duration(milliseconds: 50));
    }

    _send('uci');
    _send('setoption name Hash value 16');
    _send('isready');

    try {
      await completer.future.timeout(const Duration(seconds: 20));
    } catch (e) {
      if (kDebugMode) debugPrint('[Stockfish] init failed: $e');
      // Forget the attempt so the next init() retries instead of waiting on
      // a completer that will never finish, and release anyone waiting now.
      if (identical(_readyCompleter, completer)) _readyCompleter = null;
      if (!completer.isCompleted) completer.complete();
    }
    return isReady;
  }

  /// Makes [owner] the receiver of engine output. Any search started by a
  /// previous owner is stopped.
  void attach(Object owner, EngineListener listener) {
    final previous = _owner == owner ? null : _listener;
    if (_owner != owner) stop();
    _owner = owner;
    _listener = listener;
    previous?.onLost?.call();
  }

  /// Releases the engine if [owner] still holds it.
  void detach(Object owner) {
    if (_owner != owner) return;
    stop();
    _owner = null;
    _listener = null;
  }

  /// Starts analysing [fen] and returns the request id that its results will
  /// carry.
  int analyze(String fen, {int depth = 15}) {
    if (fen.split(' ').length < 4) return -1;
    stop();
    _requestId++;
    if (_send('position fen $fen') && _send('go depth $depth')) {
      _searching = true;
    }
    return _requestId;
  }

  void stop() {
    if (!_searching) return;
    _searching = false;
    // Only a delivered stop produces the bestmove line we need to swallow.
    if (_send('stop')) _pendingStops++;
  }

  bool _send(String command) {
    final engine = _stockfish;
    if (engine == null) return false;
    try {
      engine.stdin = command;
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('[Stockfish] send "$command" failed: $e');
      return false;
    }
  }

  Future<void> dispose() async {
    _send('quit');
    await _subscription?.cancel();
    _subscription = null;
    _stockfish?.dispose();
    _stockfish = null;
    _readyCompleter = null;
    _searching = false;
    _pendingStops = 0;
  }

  void _parseOutput(String line) {
    if (line == 'readyok') {
      if (_readyCompleter != null && !_readyCompleter!.isCompleted) {
        _readyCompleter!.complete();
      }
      return;
    }

    if (line.startsWith('bestmove')) {
      if (_pendingStops > 0) {
        _pendingStops--;
        return;
      }
      _searching = false;
      final parts = line.split(' ');
      if (parts.length > 1) _listener?.onBestMove(_requestId, parts[1]);
      return;
    }

    if (_pendingStops > 0 ||
        !line.startsWith('info') ||
        !line.contains(' score ')) {
      return;
    }

    final parts = line.split(' ');
    int? valueAfter(String key) {
      final i = parts.indexOf(key);
      return i != -1 && i + 1 < parts.length
          ? int.tryParse(parts[i + 1])
          : null;
    }

    // "score cp 23" or "score mate -3"; ignore lowerbound/upperbound lines.
    if (parts.contains('lowerbound') || parts.contains('upperbound')) return;
    final scoreIdx = parts.indexOf('score');
    if (scoreIdx == -1 || scoreIdx + 2 >= parts.length) return;
    final kind = parts[scoreIdx + 1];
    final value = int.tryParse(parts[scoreIdx + 2]);
    if (value == null) return;

    final pvIdx = parts.indexOf('pv');
    _listener?.onInfo(
      _requestId,
      EngineInfo(
        depth: valueAfter('depth') ?? 0,
        cp: kind == 'cp' ? value : null,
        mate: kind == 'mate' ? value : null,
        bestMove:
            pvIdx != -1 && pvIdx + 1 < parts.length ? parts[pvIdx + 1] : null,
      ),
    );
  }
}
