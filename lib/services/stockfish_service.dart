import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine.dart';

class StockfishService {
  static final StockfishService _instance = StockfishService._internal();
  factory StockfishService() => _instance;
  StockfishService._internal();

  Stockfish? _stockfish;
  StreamSubscription? _subscription;
  bool _isDisposed = false;

  // Callback for analysis results
  Function(double eval, String? bestMove, int? mate)? onEvaluationUpdate;

  // Callback when analysis is finished (bestmove received)
  Function(String bestMove)? onAnalysisComplete;

  // Completer to wait for engine readiness
  Completer<void>? _readyCompleter;

  bool get isReady => _readyCompleter?.isCompleted ?? false;

  Future<void> init() async {
    // If already ready, return immediately
    if (isReady && _stockfish != null) {
      if (kDebugMode) debugPrint('[StockfishService] Already initialized and ready.');
      return;
    }

    // If initializing, wait for it
    if (_readyCompleter != null && !_readyCompleter!.isCompleted) {
      if (kDebugMode) debugPrint('[StockfishService] Already initializing, waiting...');
      await _readyCompleter!.future;
      return;
    }

    if (kDebugMode) debugPrint('[StockfishService] Initializing...');

    // Cleanup/Safe reset
    _isDisposed = false;
    _readyCompleter = Completer<void>();

    if (_stockfish == null) {
      _stockfish = Stockfish();

      // Listen to output
      _subscription = _stockfish!.stdout.listen((line) {
        if (_isDisposed) return;
        _parseOutput(line);
      });
    }

    // Polling for State: Ready or Starting
    // We wait until the engine is internally accessible
    // Polling for State: Ready or Starting
    // We compare strings to avoid import issues if StockfishState is not exported
    int retries = 0;
    while (_stockfish != null &&
        _stockfish!.state.value.toString() == 'StockfishState.starting') {
      await Future.delayed(const Duration(milliseconds: 50));
      retries++;
      if (_isDisposed) return;
      if (retries > 100) {
        // 5 seconds of just native spin up
        if (kDebugMode) debugPrint('[StockfishService] Native engine startup taking long...');
        break;
      }
    }

    // Send UCI
    _sendCommand('uci');

    // Wait specifically for 'readyok' which completes _readyCompleter
    // Timeout safety increased to 20 seconds
    try {
      if (kDebugMode) debugPrint('[StockfishService] Waiting for engine handshake...');

      // Delay 'isready' slightly to ensure 'uci' is processed
      Future.delayed(const Duration(milliseconds: 200), () {
        if (!_isDisposed) _sendCommand('isready');
      });

      await _readyCompleter!.future.timeout(const Duration(seconds: 20));
      if (kDebugMode) debugPrint('[StockfishService] Engine is ready for commands.');
    } catch (e) {
      if (kDebugMode) debugPrint('[StockfishService] Warning: Initialization timed out or failed: $e');
      // Do not dispose automatically, might be a temporary lag.
      // But _readyCompleter is failed.
      // Reset logic?
    }
  }

  void _sendCommand(String command) {
    if (_isDisposed || _stockfish == null) return;
    try {
      final stateStr = _stockfish!.state.value.toString().split('.').last;

      // Allow 'stop' and 'isready' even if busy/searching
      bool isEmergencyCommand =
          command.startsWith('stop') || command.startsWith('isready');

      if (stateStr == 'ready' ||
          stateStr == 'starting' ||
          stateStr == 'searching' ||
          isEmergencyCommand) {
        _stockfish!.stdin = '$command\n';
      } else {
        if (kDebugMode) {
          debugPrint(
              "[StockfishService] Engine state $stateStr prevents sending: $command");
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint("[StockfishService] Send Error: $e");
    }
  }

  Future<void> dispose() async {
    if (kDebugMode) debugPrint('[StockfishService] Disposing engine...');
    _isDisposed = true;
    _readyCompleter = null;

    try {
      _stockfish?.stdin = 'quit\n';
    } catch (_) {}

    if (_subscription != null) {
      await _subscription!.cancel();
      _subscription = null;
    }

    _stockfish?.dispose();
    _stockfish = null;
  }

  /// Starts analysis for a given FEN
  Future<void> analyze(String fen, {int depth = 15}) async {
    if (_isDisposed || _stockfish == null) return;

    // Basic FEN validation
    if (fen.split(' ').length < 4) {
      if (kDebugMode) debugPrint("[StockfishService] Invalid FEN blocked: $fen");
      return;
    }

    // Ensure hash is not too large for mobile/emulators
    _sendCommand('setoption name Hash value 16');

    _sendCommand('stop');
    // Give the engine a moment to stop current search
    await Future.delayed(const Duration(milliseconds: 50));

    if (_isDisposed) return;
    _sendCommand('position fen $fen');
    await Future.delayed(const Duration(milliseconds: 20));

    if (_isDisposed) return;
    _sendCommand('go depth $depth');
  }

  void stop() {
    _sendCommand('stop');
  }

  void _parseOutput(String line) {
    if (_isDisposed) return;

    if (line == 'readyok') {
      if (kDebugMode) debugPrint('[StockfishService] Received readyok');
      if (_readyCompleter != null && !_readyCompleter!.isCompleted) {
        _readyCompleter!.complete();
      }
    }

    // Example: info depth 10 seldepth 15 multipv 1 score cp 45 nodes 12000 ... pv e2e4 e7e5
    if (line.startsWith('info') && line.contains('score')) {
      // Parse Score
      double? cpValue;
      int? mateValue;

      if (line.contains('score cp')) {
        final parts = line.split(' ');
        final cpIndex = parts.indexOf('cp');
        if (cpIndex != -1 && cpIndex + 1 < parts.length) {
          cpValue = double.tryParse(parts[cpIndex + 1]);
        }
      } else if (line.contains('score mate')) {
        final parts = line.split(' ');
        final mateIndex = parts.indexOf('mate');
        if (mateIndex != -1 && mateIndex + 1 < parts.length) {
          mateValue = int.tryParse(parts[mateIndex + 1]);
        }
      }

      String? bestMove;
      // Parse PV (Principal Variation) for best move
      if (line.contains(" pv ")) {
        final parts = line.split(" pv ");
        if (parts.length > 1) {
          final moves = parts[1].trim().split(' ');
          if (moves.isNotEmpty) {
            bestMove = moves[0];
          }
        }
      }

      // Notify UI
      final callback = onEvaluationUpdate;
      if (callback != null) {
        // CP provided?
        if (cpValue != null) {
          callback(cpValue, bestMove, null);
        } else if (mateValue != null) {
          callback(0.0, bestMove, mateValue);
        }
      }
    } else if (line.startsWith('bestmove')) {
      // Example: bestmove e2e4 ponder c7c5
      final parts = line.split(' ');
      if (parts.length > 1) {
        String bm = parts[1];
        onAnalysisComplete?.call(bm);
      }
    }
  }
}
