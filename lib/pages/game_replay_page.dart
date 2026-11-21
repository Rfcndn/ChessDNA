import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:chess/chess.dart' as chess_lib;
import 'package:chess_vectors_flutter/chess_vectors_flutter.dart';
import 'dart:math' as math;
import '../calculation.dart';
import '../services/stockfish_service.dart';
import '../services/storage_service.dart';
import '../widgets/evaluation_chart.dart';
import '../theme/app_colors.dart';
import '../l10n/app_localizations.dart';

class GameReplayPage extends StatefulWidget {
  final Map<String, dynamic> gameData;
  final String currentUsername;

  const GameReplayPage({
    super.key,
    required this.gameData,
    required this.currentUsername,
  });

  @override
  State<GameReplayPage> createState() => _GameReplayPageState();
}

class PieceDisplayState {
  final String id;
  String type;
  final bool isWhite;
  int rank;
  int file;

  PieceDisplayState({
    required this.id,
    required this.type,
    required this.isWhite,
    required this.rank,
    required this.file,
  });
}

/// Live engine output for the position on the board, white-relative.
class _LiveEval {
  final double? cp;
  final int? mate;
  final String? bestMove;
  final int depth;

  const _LiveEval({this.cp, this.mate, this.bestMove, this.depth = 0});

  factory _LiveEval.fromCache(Map<String, dynamic> data) => _LiveEval(
        cp: (data['eval'] as num?)?.toDouble(),
        mate: data['mate'] as int?,
        bestMove: data['bestMove'] as String?,
        depth: data['depth'] as int? ?? 0,
      );
}

/// Replays [moves] from [fen] off the UI thread; stops at the first move
/// that cannot be played. Returns the FEN after each move and the move's
/// from/to squares (e.g. "e2", "e4").
List<(String, String, String)> _computeFens((String, List<String>) args) {
  final (fen, moves) = args;
  final chess = chess_lib.Chess.fromFEN(fen);
  final result = <(String, String, String)>[];
  for (final move in moves) {
    bool ok;
    try {
      ok = chess.move(move);
    } catch (_) {
      ok = false;
    }
    if (!ok) break;
    final last = chess.history.last.move;
    result.add((chess.fen, last.fromAlgebraic, last.toAlgebraic));
  }
  return result;
}

class _GameReplayPageState extends State<GameReplayPage>
    with WidgetsBindingObserver {
  static const int _analysisDepth = 15;

  late chess_lib.Chess _chess;
  late final String _baseFen;
  List<String> _movesSan = [];
  List<dynamic> _analysis = [];
  List<dynamic> _clocks = [];
  int _currentMoveIndex = -1;
  bool _isWhiteOrientation = true;

  // Stockfish
  final StockfishService _stockfishService = StockfishService();
  final Object _engineOwner = Object();
  bool _isLiveAnalysis = false;
  final ValueNotifier<_LiveEval?> _live = ValueNotifier(null);

  // Batch analysis: positions are analysed one at a time; only finished
  // searches are cached.
  final List<String> _fens = []; // FEN after every move
  final List<(String, String)> _moveSquares = []; // from/to of every move
  bool _fensReady = false;
  final List<int> _analysisQueue = [];
  final Map<int, Map<String, dynamic>> _cachedAnalysis = {};
  int? _runningIndex;
  int _runningRequest = -1;
  EngineInfo? _runningInfo;

  Timer? _debounceTimer;
  Timer? _saveTimer;

  final List<PieceDisplayState> _animatedPieces = [];

  // Puzzle State
  final List<String> _puzzleSolution = [];
  int _currentPuzzleIndex = 0;
  bool _isPuzzleSolved = false;
  late bool _isPuzzleMode;

  /// True while the puzzle plays the opponent's reply or takes back a wrong
  /// move; input is ignored so the solution index cannot get out of step.
  bool _puzzleBusy = false;

  final Map<int, Color> _moveColors = {};

  // Interaction State
  int? _selectedSquare;
  List<int> _legalMoves = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initGame();
    _initStockfish();
    _loadLocalAnalysis();
  }

  /// The engine must not keep searching while the app is in the background.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _analyzeCurrentPosition();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _pauseEngine();
    }
  }

  /// Stops the running search and forgets the queue; finished positions stay
  /// cached.
  void _pauseEngine() {
    _debounceTimer?.cancel();
    _analysisQueue.clear();
    _stockfishService.stop();
    _runningIndex = null;
    _runningInfo = null;
  }

  Future<void> _loadLocalAnalysis() async {
    final id = widget.gameData['id']?.toString();
    if (id == null) return;
    final cached = await StorageService().getGameAnalysis(id);
    if (!mounted || cached.isEmpty) return;
    setState(() {
      _cachedAnalysis.addAll(cached);
      for (final idx in cached.keys) {
        _classifyMove(idx);
      }
    });
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), _saveAnalysis);
  }

  Future<void> _saveAnalysis() async {
    final id = widget.gameData['id']?.toString();
    if (id != null && _cachedAnalysis.isNotEmpty) {
      await StorageService().saveGameAnalysis(id, _cachedAnalysis);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounceTimer?.cancel();
    _saveTimer?.cancel();
    _analysisQueue.clear();
    _stockfishService.detach(_engineOwner);
    _saveAnalysis();
    _live.dispose();
    super.dispose();
  }

  Future<void> _initStockfish() async {
    await _stockfishService.init();
    if (!mounted) return;
    _stockfishService.attach(
      _engineOwner,
      EngineListener(onInfo: _onEngineInfo, onBestMove: _onEngineBestMove),
    );
    if (_isLiveAnalysis) _analyzeCurrentPosition();
  }

  String? _fenAt(int index) {
    if (index == -1) return _baseFen;
    return index >= 0 && index < _fens.length ? _fens[index] : null;
  }

  bool _whiteToMove(String fen) => fen.split(' ')[1] == 'w';

  void _onEngineInfo(int requestId, EngineInfo info) {
    if (!mounted || requestId != _runningRequest || _runningIndex == null) {
      return;
    }
    _runningInfo = info;

    // Only push to the UI when the search gets deeper, not on every line.
    if (_isLiveAnalysis &&
        _runningIndex == _currentMoveIndex &&
        info.depth > (_live.value?.depth ?? -1)) {
      _live.value = _toWhiteRelative(info, _fenAt(_runningIndex!)!);
    }
  }

  void _onEngineBestMove(int requestId, String bestMove) {
    if (!mounted || requestId != _runningRequest || _runningIndex == null) {
      return;
    }
    final index = _runningIndex!;
    final info = _runningInfo;
    _runningIndex = null;
    _runningInfo = null;

    if (info != null) {
      final live = _toWhiteRelative(info, _fenAt(index)!);
      final entry = <String, dynamic>{
        'eval': live.cp,
        'mate': live.mate,
        'bestMove': live.bestMove ?? bestMove,
        'depth': live.depth,
      };
      setState(() {
        _cachedAnalysis[index] = entry;
        _classifyMove(index);
        _classifyMove(index + 1);
      });
      if (index == _currentMoveIndex && _isLiveAnalysis) {
        _live.value = _LiveEval.fromCache(entry);
      }
      _scheduleSave();
    }
    _processNextBatch();
  }

  _LiveEval _toWhiteRelative(EngineInfo info, String fen) {
    final sign = _whiteToMove(fen) ? 1 : -1;
    return _LiveEval(
      cp: info.cp == null ? null : (info.cp! * sign).toDouble(),
      mate: info.mate == null ? null : info.mate! * sign,
      bestMove: info.bestMove,
      depth: info.depth,
    );
  }

  void _processNextBatch() {
    if (!mounted || !_isLiveAnalysis) return;

    while (_analysisQueue.isNotEmpty) {
      final next = _analysisQueue.first;
      if (_runningIndex == next) return;

      _analysisQueue.removeAt(0);
      final fen = _fenAt(next);
      if (_cachedAnalysis.containsKey(next) || fen == null) continue;

      // Pre-empt the running search; it goes back to the end of the queue
      // because only finished searches are cached.
      final interrupted = _runningIndex;
      if (interrupted != null && !_analysisQueue.contains(interrupted)) {
        _analysisQueue.add(interrupted);
      }

      _runningIndex = next;
      _runningInfo = null;
      _runningRequest = _stockfishService.analyze(fen, depth: _analysisDepth);
      return;
    }
  }

  void _initGame() {
    final String movesStr = widget.gameData['moves'] ?? '';
    _movesSan = sanTokens(movesStr);

    // Lichess "from position" games carry initialFen; a puzzle without a move
    // list starts from its own position.
    final standardStart = chess_lib.Chess().fen;
    _baseFen = widget.gameData['initialFen'] ??
        (_movesSan.isEmpty ? widget.gameData['startFen'] : null) ??
        standardStart;
    _chess = chess_lib.Chess.fromFEN(_baseFen);

    compute(_computeFens, (_baseFen, _movesSan)).then((positions) {
      if (!mounted) return;
      setState(() {
        _fens
          ..clear()
          ..addAll(positions.map((p) => p.$1));
        _moveSquares
          ..clear()
          ..addAll(positions.map((p) => (p.$2, p.$3)));
        _fensReady = true;
      });
      if (_isLiveAnalysis) _analyzeCurrentPosition();
    });

    if (widget.gameData['analysis'] != null) {
      _analysis = widget.gameData['analysis'];
      _precomputeMoveColors();
    }

    if (widget.gameData['clocks'] != null &&
        widget.gameData['clocks'] is List) {
      _clocks = widget.gameData['clocks'];
    }

    _isPuzzleMode = widget.gameData['solution'] != null;
    if (!_isPuzzleMode) {
      final whiteUserName =
          widget.gameData['players']?['white']?['user']?['name'];
      if (whiteUserName != null) {
        _isWhiteOrientation = whiteUserName.toString().trim().toLowerCase() ==
            widget.currentUsername.trim().toLowerCase();
      }
    }

    // Puzzles fast-forward to the move before the puzzle starts.
    if (widget.gameData['initialPly'] != null) {
      final int initialPly = widget.gameData['initialPly'];
      for (int i = 0; i <= initialPly && i < _movesSan.length; i++) {
        _chess.move(_movesSan[i]);
      }
      _currentMoveIndex = initialPly;
    }

    if (_isPuzzleMode) {
      _puzzleSolution
        ..clear()
        ..addAll(List<String>.from(widget.gameData['solution']));
      _isWhiteOrientation = _chess.turn == chess_lib.Color.WHITE;
    }

    _initializeAnimatedPieces();
  }

  void _initializeAnimatedPieces() {
    // 1. Bucket old pieces by type/color
    // We want to reuse IDs for pieces that persist (same type/color)
    final Map<String, List<PieceDisplayState>> oldMap = {};
    for (var p in _animatedPieces) {
      String key = "${p.type}${p.isWhite}";
      oldMap.putIfAbsent(key, () => []).add(p);
    }

    // 2. Identify Target Pieces from the Board
    final List<Map<String, dynamic>> targetState = [];

    for (int i = 0; i < 64; i++) {
      final piece = _chess.get(_indexToAlgebraic(i));
      if (piece != null) {
        final rank = 7 - (i ~/ 8);
        final file = i % 8;
        final isWhite = piece.color == chess_lib.Color.WHITE;

        String charType = 'p';
        switch (piece.type) {
          case chess_lib.PieceType.PAWN:
            charType = 'p';
            break;
          case chess_lib.PieceType.KNIGHT:
            charType = 'n';
            break;
          case chess_lib.PieceType.BISHOP:
            charType = 'b';
            break;
          case chess_lib.PieceType.ROOK:
            charType = 'r';
            break;
          case chess_lib.PieceType.QUEEN:
            charType = 'q';
            break;
          case chess_lib.PieceType.KING:
            charType = 'k';
            break;
        }

        String key = "$charType$isWhite";
        targetState.add({
          'rank': rank,
          'file': file,
          'type': charType,
          'isWhite': isWhite,
          'key': key,
        });
      }
    }

    // 3. Match Targets to Old Pieces (Diffing)

    // Pass 1: Exact Matches (Same Position) -> Piece didn't move
    for (var t in targetState) {
      String key = t['key'];
      List<PieceDisplayState>? candidates = oldMap[key];

      if (candidates != null) {
        int idx = candidates
            .indexWhere((p) => p.rank == t['rank'] && p.file == t['file']);
        if (idx != -1) {
          // Exact Match
          t['matchedID'] = candidates[idx].id;
          candidates.removeAt(idx); // Consume
        }
      }
    }

    // Pass 2: Fuzzy Matches (Piece Moved) -> Reuse ID from remaining candidates of same type
    // This allows animations!
    for (var t in targetState) {
      if (t['matchedID'] != null) continue; // Already matched

      String key = t['key'];
      List<PieceDisplayState>? candidates = oldMap[key];

      if (candidates != null && candidates.isNotEmpty) {
        // Consume one available piece of same type (FIFO)
        t['matchedID'] = candidates.removeAt(0).id;
      } else {
        // New Piece (e.g. Promotion spawn, or fresh init)
        // Generate unique ID.
        // We can use a combination of type + random or timestamp
        t['matchedID'] =
            "${key}_${DateTime.now().microsecondsSinceEpoch}_${math.Random().nextInt(1000)}";
      }
    }

    // 4. Rebuild List
    _animatedPieces.clear();
    for (var t in targetState) {
      _addPiece(t['rank'], t['file'], t['type'], t['isWhite'], t['matchedID']);
    }
  }

  void _addPiece(int rank, int file, String type, bool isWhite, String id) {
    _animatedPieces.add(PieceDisplayState(
        id: id, type: type, isWhite: isWhite, rank: rank, file: file));
  }

  void _precomputeMoveColors() {
    for (int i = 0; i < _analysis.length; i++) {
      final item = _analysis[i];
      if (item is Map && item.containsKey('judgment')) {
        final judgment = item['judgment'];
        final String name = judgment['name'].toString().toLowerCase();

        if (name == 'blunder') {
          _moveColors[i] = Colors.redAccent.withValues(alpha: 0.8);
        } else if (name == 'mistake') {
          _moveColors[i] = Colors.deepOrangeAccent.withValues(alpha: 0.8);
        } else if (name == 'inaccuracy') {
          _moveColors[i] = Colors.orange.withValues(alpha: 0.6);
        }
      }
    }
  }

  void _nextMove() {
    if (_currentMoveIndex < _movesSan.length - 1) {
      setState(() {
        _selectedSquare = null;
        _legalMoves = [];
        final nextIdx = _currentMoveIndex + 1;
        final moveStr = _movesSan[nextIdx];
        _currentMoveIndex = nextIdx;

        // Ensure _chess is synced for next move?
        // Wait, current logic relies on replaying moves from start?
        // Or just one by one?
        // Existing logic used _chess.move(moveStr).
        // Since we might have INTERACTIVE moves now, mixing them is tricky.
        // Ideally: If user made a move interactivelly, we are "off-road" (variation).
        // But for strict Replay: we should probably reset to position at index.

        // Simple Fix: Sync to FEN at index?
        if (nextIdx < _fens.length) {
          _chess.load(_fens[nextIdx]);
          _initializeAnimatedPieces(); // Re-sync pieces completely
        } else {
          _chess.move(moveStr);
          // And animate... (copying animation logic is painful if we reset)
          // Let's stick to full re-sync for robustness now that we have puzzles.
          _initializeAnimatedPieces();
        }
      });
      _analyzeCurrentPosition();
    }
  }

  void _prevMove() {
    if (_currentMoveIndex >= 0) {
      final targetFen = _fenAt(_currentMoveIndex - 1);
      if (targetFen == null) return; // positions still being computed
      setState(() {
        _selectedSquare = null;
        _legalMoves = [];
        _currentMoveIndex--;
        _chess.load(targetFen);
        _initializeAnimatedPieces();
      });
      _analyzeCurrentPosition();
    }
  }

  // Interaction Logic
  void _onSquareTap(int index) {
    if (_isLiveAnalysis || _puzzleBusy || (!_isPuzzleMode && !_fensReady)) {
      return;
    }

    final piece = _chess.get(_indexToAlgebraic(index));
    // If it's not my turn, I can't move (unless local pass-and-play, assumed yes for puzzle)

    // 1. Move Attempt
    if (_selectedSquare != null && _legalMoves.contains(index)) {
      _makeUserMove(_selectedSquare!, index);
      return;
    }

    // 2. Select Piece
    if (piece != null && piece.color == _chess.turn) {
      setState(() {
        _selectedSquare = index;
        _legalMoves = _chess
            .generate_moves({'square': _indexToAlgebraic(index)}).map((m) {
          final int to0x88 = m.to;
          // Convert 0x88 to 0..63: (rank * 8) + file
          // rank = to0x88 >> 4, file = to0x88 & 15
          return (to0x88 >> 4) * 8 + (to0x88 & 15);
        }).toList();
      });
    } else {
      setState(() {
        _selectedSquare = null;
        _legalMoves = [];
      });
    }
  }

  /// Returns false when the move was not legal.
  Future<bool> _makeUserMove(int from, int to, {String? promotion}) async {
    final fromAlg = _indexToAlgebraic(from);
    final toAlg = _indexToAlgebraic(to);

    // Try move
    // Note: promotion defaults to queen for simple tap
    final moveMap = {'from': fromAlg, 'to': toAlg, 'promotion': promotion ?? 'q'};

    // We need to find if this move is legal first? generate_moves check?
    // _chess.move checks legality.

    final res = _chess.move(moveMap);

    if (res) {
      if (!_isPuzzleMode) {
        final newFen = _chess.fen;
        _currentMoveIndex++;
        if (_currentMoveIndex < _fens.length) {
          _fens.removeRange(_currentMoveIndex, _fens.length);
          _movesSan.removeRange(_currentMoveIndex, _movesSan.length);
          _moveSquares.removeRange(
              _currentMoveIndex.clamp(0, _moveSquares.length),
              _moveSquares.length);
        }
        _fens.add(newFen);
        _movesSan.add("${moveMap['from']}${moveMap['to']}");
        _moveSquares.add((moveMap['from']!, moveMap['to']!));
      }
      
      setState(() {
        _selectedSquare = null;
        _legalMoves = [];
        _initializeAnimatedPieces(); // Sync UI
      });

      _analyzeCurrentPosition();

      if (_isPuzzleMode && !_isPuzzleSolved) {
        String userMoveUci = "${moveMap['from']}${moveMap['to']}";
        final lastMove = _chess.history.last.move;
        if (lastMove.promotion != null) {
          userMoveUci += lastMove.promotion!.name.toLowerCase(); // 'q'
        }

        _puzzleBusy = true;
        try {
          await _checkPuzzleMove(userMoveUci);
        } finally {
          _puzzleBusy = false;
        }
      }
    }
    return res;
  }

  Future<void> _checkPuzzleMove(String userMoveUci) async {
    if (_puzzleSolution.isEmpty) return;

    // Expected Move
    final expected = _puzzleSolution[_currentPuzzleIndex];

    if (userMoveUci == expected) {
      // Correct
      setState(() {
        _currentPuzzleIndex++;
      });

      if (_currentPuzzleIndex >= _puzzleSolution.length) {
        setState(() {
          _isPuzzleSolved = true;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  AppLocalizations.of(context)!.translate('puzzle_solved')),
              backgroundColor: Colors.green),
        );
      } else {
        // Opponent Move (Auto)
        final opponentMove = _puzzleSolution[_currentPuzzleIndex];

        // Delay slightly for realism
        await Future.delayed(const Duration(milliseconds: 700));

        if (!mounted) return;

        // Make opponent move
        // move() accepts SAN or map. We have UCI string "e2e4".
        // chess.dart 'move' with string usually expects SAN.
        // We need to use valid input.
        // Try map with from/to
        final from = opponentMove.substring(0, 2);
        final to = opponentMove.substring(2, 4);
        String? promo;
        if (opponentMove.length > 4) promo = opponentMove.substring(4);

        setState(() {
          _chess.move({'from': from, 'to': to, 'promotion': promo ?? 'q'});
          _initializeAnimatedPieces();
          _currentPuzzleIndex++;
        });

        _analyzeCurrentPosition();
      }
    } else {
      // Incorrect
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content:
                Text(AppLocalizations.of(context)!.translate('wrong_move')),
            backgroundColor: Colors.redAccent,
            duration: const Duration(milliseconds: 800)),
      );

      // Undo after short delay
      await Future.delayed(const Duration(milliseconds: 600));
      if (mounted) {
        setState(() {
          _chess.undo();
          _initializeAnimatedPieces();
        });
      }
    }
  }

  void _showNextMoveHint() {
    if (!_isPuzzleMode || _isPuzzleSolved || _puzzleBusy) return;
    if (_currentPuzzleIndex < _puzzleSolution.length) {
      final moveStr = _puzzleSolution[_currentPuzzleIndex];
      // User's turn to move. Play it for them?
      // The prompt says "Sonraki hamleyi göster tuşuna basıldığında doğru hamle oynanacak".
      // Yes.

      final from = moveStr.substring(0, 2);
      final to = moveStr.substring(2, 4);

      _makeUserMove(_algebraicToIndex(from), _algebraicToIndex(to),
          promotion: moveStr.length > 4 ? moveStr[4] : null);
    }
  }

  /// Plays the rest of the solution; each user move waits for the opponent's
  /// reply before the next one.
  Future<void> _showFullSolution() async {
    if (!_isPuzzleMode || _isPuzzleSolved || _puzzleBusy) return;

    while (mounted &&
        !_isPuzzleSolved &&
        _currentPuzzleIndex < _puzzleSolution.length) {
      final moveStr = _puzzleSolution[_currentPuzzleIndex];
      final played = await _makeUserMove(
          _algebraicToIndex(moveStr.substring(0, 2)),
          _algebraicToIndex(moveStr.substring(2, 4)),
          promotion: moveStr.length > 4 ? moveStr[4] : null);
      if (!played) break;
      await Future.delayed(const Duration(milliseconds: 500));
    }
  }

  String _indexToAlgebraic(int index) {
    final rankVal = 8 - (index ~/ 8);
    final fileVal = index % 8;
    final fileChar = String.fromCharCode('a'.codeUnitAt(0) + fileVal);
    return "$fileChar$rankVal";
  }

  int _algebraicToIndex(String square) {
    if (square.length != 2) return -1;
    final fileChar = square[0];
    final rankChar = square[1];

    final file = fileChar.codeUnitAt(0) - 'a'.codeUnitAt(0);
    final rank = int.parse(rankChar);
    // rank 8 -> row 0. rank 1 -> row 7.
    // index = (8-rank)*8 + file
    return ((8 - rank) * 8) + file;
  }

  // --- Clock Logic ---
  String _getClock(bool forWhite) {
    if (_clocks.isEmpty) return "-:-";
    int targetIndex = -1;
    if (forWhite) {
      if (_currentMoveIndex >= 0) {
        if (_currentMoveIndex % 2 == 0) {
          targetIndex = _currentMoveIndex;
        } else {
          targetIndex = _currentMoveIndex - 1;
        }
      }
    } else {
      if (_currentMoveIndex >= 1) {
        if (_currentMoveIndex % 2 != 0) {
          targetIndex = _currentMoveIndex;
        } else {
          targetIndex = _currentMoveIndex - 1;
        }
      }
    }
    if (targetIndex < 0) {
      if (_clocks.isNotEmpty) {
        final val = _clocks.first;
        if (val is int) {
          final totalSeconds = val ~/ 100;
          final min = totalSeconds ~/ 60;
          final sec = totalSeconds % 60;
          return "$min:${sec.toString().padLeft(2, '0')}";
        }
      }
      return "-:-";
    }
    if (targetIndex >= _clocks.length) return "0:00";
    final val = _clocks[targetIndex];
    if (val is int) {
      final totalSeconds = val ~/ 100;
      final min = totalSeconds ~/ 60;
      final sec = totalSeconds % 60;
      return "$min:${sec.toString().padLeft(2, '0')}";
    }
    return "-:-";
  }

  void _showLiveFromCacheOrClear() {
    final cached = _cachedAnalysis[_currentMoveIndex];
    _live.value = cached == null ? null : _LiveEval.fromCache(cached);
  }

  void _analyzeCurrentPosition() {
    if (!_isLiveAnalysis || !_fensReady) return;
    _debounceTimer?.cancel();
    _showLiveFromCacheOrClear();

    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || !_isLiveAnalysis) return;

      // Priority: current position, its neighbours, then the rest of the game.
      final priority = [
        _currentMoveIndex,
        _currentMoveIndex - 1,
        _currentMoveIndex + 1,
      ].where((i) => i >= -1 && i < _fens.length).toList();
      _analysisQueue.removeWhere(priority.contains);
      _analysisQueue.insertAll(0, priority);
      for (int i = -1; i < _fens.length; i++) {
        if (!_cachedAnalysis.containsKey(i) && !_analysisQueue.contains(i)) {
          _analysisQueue.add(i);
        }
      }

      _processNextBatch();
    });
  }

  double _winChanceWhite(Map<String, dynamic> entry) {
    final mate = entry['mate'] as int?;
    if (mate != null) {
      return WinChance.fromCp(
          mate > 0 ? WinChance.cpCeiling : -WinChance.cpCeiling);
    }
    return WinChance.fromCp((entry['eval'] as num).round());
  }

  /// Colours the move that led to [index] from the drop in the mover's win
  /// chance, using Lichess's thresholds. Must be called inside setState.
  void _classifyMove(int index) {
    final curr = _cachedAnalysis[index];
    final prev = _cachedAnalysis[index - 1];
    final prevFen = _fenAt(index - 1);
    if (curr == null || prev == null || prevFen == null) return;
    if ((curr['eval'] == null && curr['mate'] == null) ||
        (prev['eval'] == null && prev['mate'] == null)) {
      return;
    }

    final before = _winChanceWhite(prev);
    final after = _winChanceWhite(curr);
    final drop = _whiteToMove(prevFen) ? before - after : after - before;

    if (drop >= 15) {
      _moveColors[index] = Colors.redAccent.withValues(alpha: 0.8);
    } else if (drop >= 10) {
      _moveColors[index] = Colors.deepOrangeAccent.withValues(alpha: 0.8);
    } else if (drop >= 5) {
      _moveColors[index] = Colors.orange.withValues(alpha: 0.6);
    } else {
      _moveColors.remove(index);
    }
  }

  void _toggleLiveAnalysis() {
    setState(() => _isLiveAnalysis = !_isLiveAnalysis);
    if (_isLiveAnalysis) {
      _analyzeCurrentPosition();
    } else {
      _pauseEngine();
      _live.value = null;
    }
  }

  /// Text and white share (0-1) for the evaluation bar.
  (String, double) _evalDisplay(double? cp, int? mate) {
    if (mate != null) return ('M${mate.abs()}', mate > 0 ? 1.0 : 0.0);
    if (cp == null) return ('0.0', 0.5);
    final score = cp / 100.0;
    final text =
        score > 0 ? '+${score.toStringAsFixed(1)}' : score.toStringAsFixed(1);
    return (text, WinChance.fromCp(cp.round()) / 100);
  }

  String _playerName(String color) {
    final player = widget.gameData['players']?[color];
    final name = player?['user']?['name'];
    if (name != null) return name.toString();
    final aiLevel = player?['aiLevel'];
    if (aiLevel != null) return 'Stockfish $aiLevel';
    return AppLocalizations.of(context)!.translate('player_$color');
  }

  /// Square index (0 = a8) -> (row, column) on screen.
  (int, int) _screenCell(int index) {
    final row = index ~/ 8;
    final col = index % 8;
    return _isWhiteOrientation ? (row, col) : (7 - row, 7 - col);
  }

  Widget _getPieceWidgetByType(String type, bool isWhite, double size) {
    if (isWhite) {
      switch (type) {
        case 'p':
          return WhitePawn(size: size);
        case 'n':
          return WhiteKnight(size: size);
        case 'b':
          return WhiteBishop(size: size);
        case 'r':
          return WhiteRook(size: size);
        case 'q':
          return WhiteQueen(size: size);
        case 'k':
          return WhiteKing(size: size);
      }
    } else {
      switch (type) {
        case 'p':
          return BlackPawn(size: size);
        case 'n':
          return BlackKnight(size: size);
        case 'b':
          return BlackBishop(size: size);
        case 'r':
          return BlackRook(size: size);
        case 'q':
          return BlackQueen(size: size);
        case 'k':
          return BlackKing(size: size);
      }
    }
    return SizedBox(width: size, height: size);
  }

  @override
  Widget build(BuildContext context) {
    // Evaluation shown when live analysis is off: engine cache first, then
    // the server analysis.
    double? staticCp;
    int? staticMate;
    String? staticBest;
    final cachedEntry = _cachedAnalysis[_currentMoveIndex];
    if (cachedEntry != null) {
      staticCp = (cachedEntry['eval'] as num?)?.toDouble();
      staticMate = cachedEntry['mate'] as int?;
      staticBest = cachedEntry['bestMove'] as String?;
    } else if (_currentMoveIndex >= 0 && _currentMoveIndex < _analysis.length) {
      final item = _analysis[_currentMoveIndex];
      if (item is Map) {
        staticMate = item['mate'] as int?;
        staticCp = (item['eval'] as num?)?.toDouble();
      }
    }

    final whiteName = _playerName('white');
    final blackName = _playerName('black');
    final topPlayerName = _isWhiteOrientation ? blackName : whiteName;
    final bottomPlayerName = _isWhiteOrientation ? whiteName : blackName;
    final players = widget.gameData['players'];
    final topPlayerRating =
        players?[_isWhiteOrientation ? 'black' : 'white']?['rating'];
    final bottomPlayerRating =
        players?[_isWhiteOrientation ? 'white' : 'black']?['rating'];

    final topClock = _getClock(!_isWhiteOrientation);
    final bottomClock = _getClock(_isWhiteOrientation);

    int? fromIndex;
    int? toIndex;
    Color? highlightColor;

    // Replay positions are loaded from FEN (no history), so the last move
    // comes from the precomputed squares; user/puzzle moves from history.
    (String, String)? lastMove;
    if (_chess.history.isNotEmpty) {
      final m = _chess.history.last.move;
      lastMove = (m.fromAlgebraic, m.toAlgebraic);
    } else if (_currentMoveIndex >= 0 &&
        _currentMoveIndex < _moveSquares.length) {
      lastMove = _moveSquares[_currentMoveIndex];
    }
    if (lastMove != null) {
      fromIndex = _algebraicToIndex(lastMove.$1);
      toIndex = _algebraicToIndex(lastMove.$2);
      highlightColor = _moveColors[_currentMoveIndex] ??
          Colors.yellow.withValues(alpha: 0.25);
    }

    return Scaffold(
        backgroundColor: AppColors.surface,
        appBar: AppBar(
          title: Text(AppLocalizations.of(context)!.translate('game_review'),
              style: const TextStyle(color: Colors.white)),
          iconTheme: const IconThemeData(color: Colors.white),
          backgroundColor: Colors.transparent,
          elevation: 0,
          actions: [
            if (!_isPuzzleMode)
              Row(
                children: [
                  Text(AppLocalizations.of(context)!.translate('live_analysis'),
                      style:
                          const TextStyle(color: Colors.white, fontSize: 12)),
                  Switch(
                    value: _isLiveAnalysis,
                    onChanged: (val) => _toggleLiveAnalysis(),
                    activeThumbColor: AppColors.primary,
                  )
                ],
              )
          ],
        ),
        body: Center(
            child: SingleChildScrollView(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (!_isPuzzleMode) ...[
                _buildResultBanner(),
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: _buildPlayerInfo(topPlayerName, topPlayerRating,
                      !_isWhiteOrientation, topClock),
                ),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0),
                child: LayoutBuilder(builder: (context, constraints) {
                  final boardSize = constraints.maxWidth - 24 - 8;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ValueListenableBuilder<_LiveEval?>(
                        valueListenable: _live,
                        builder: (context, live, _) {
                          if (!_isLiveAnalysis) {
                            final (text, value) =
                                _evalDisplay(staticCp, staticMate);
                            return _buildEvalBar(value, text, false, boardSize);
                          }
                          final loading = live == null && _currentMoveIndex != -1;
                          final (text, value) =
                              _evalDisplay(live?.cp, live?.mate);
                          return _buildEvalBar(value, text, loading, boardSize);
                        },
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: boardSize,
                        height: boardSize,
                        child: RepaintBoundary(
                          child: _buildBoard(
                              fromIndex, toIndex, highlightColor, staticBest),
                        ),
                      ),
                    ],
                  );
                }),
              ),
              if (!_isPuzzleMode)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                      width: double.infinity,
                      height: 100,
                      child: EvaluationChart(
                        analysisData: {
                          ...(_analysis.asMap()),
                          ..._cachedAnalysis
                        },
                        // _analysis is List, map keys are indices 0..N
                        // _cachedAnalysis is Map<int, Map>
                        // Merging them: prefer cached.
                        // Actually _analysis has different format?
                        // _analysis from server: List<dynamic> (maps).
                        // We need to normalize this input for the chart.
                        // The chart expects Map<int, dynamic> where value has 'eval' or 'mate'.
                        // _analysis[i] has 'eval'/'mate'. _cachedAnalysis[i] has same.
                        // So we can merge.
                        totalMoves: _movesSan.length,
                        currentMoveIndex: _currentMoveIndex,
                        onMoveSelected: (index) {
                          setState(() {
                            _selectedSquare = null;
                            _legalMoves = [];
                            if (_movesSan.isEmpty) return;
                            int target = index.clamp(0, _movesSan.length - 1);
                            _currentMoveIndex = target;

                            // Logic to load board state at this index
                            // Similar to _prevMove/_nextMove logic but jumping.
                            if (target >= 0 && target < _fens.length) {
                              _chess.load(_fens[target]);
                              _initializeAnimatedPieces();
                            }
                          });
                          _analyzeCurrentPosition();
                        },
                      )),
                ),
              if (!_isPuzzleMode)
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: _buildPlayerInfo(bottomPlayerName, bottomPlayerRating,
                      _isWhiteOrientation, bottomClock),
                ),
              Container(
                padding: const EdgeInsets.all(24),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    if (_isPuzzleMode) ...[
                      ElevatedButton.icon(
                        onPressed: _showNextMoveHint,
                        icon: const Icon(Icons.help_outline,
                            color: Colors.orangeAccent),
                        label: Text(
                            AppLocalizations.of(context)!.translate('hint'),
                            style: const TextStyle(color: Colors.white)),
                        style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white10),
                      ),
                      ElevatedButton.icon(
                        onPressed: _showFullSolution,
                        icon: const Icon(Icons.play_circle_fill,
                            color: Colors.greenAccent),
                        label: Text(
                            AppLocalizations.of(context)!.translate('solution'),
                            style: const TextStyle(color: Colors.white)),
                        style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white10),
                      ),
                    ] else ...[
                      IconButton(
                        onPressed: _prevMove,
                        icon: const Icon(Icons.arrow_back_ios,
                            color: Colors.white),
                        iconSize: 32,
                      ),
                      IconButton(
                        onPressed: _nextMove,
                        icon: const Icon(Icons.arrow_forward_ios,
                            color: Colors.white),
                        iconSize: 32,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        )));
  }

  Widget _buildEvalBar(
      double whiteWinChance, String evalText, bool isLoading, double height) {
    const whiteColor = Colors.white;
    final blackColor = Colors.grey[800]!;

    return SizedBox(
      width: 24,
      height: height,
      child: Column(
        children: [
          Expanded(
            flex: ((1.0 - whiteWinChance) * 100).toInt(),
            child: Container(
              decoration: BoxDecoration(
                  color: blackColor,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(4))),
            ),
          ),
          Expanded(
            flex: (whiteWinChance * 100).toInt(),
            child: Container(
              decoration: const BoxDecoration(
                  color: whiteColor,
                  borderRadius:
                      BorderRadius.vertical(bottom: Radius.circular(4))),
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: isLoading
                    ? const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor:
                              AlwaysStoppedAnimation<Color>(Colors.black),
                        ),
                      )
                    : Text(evalText,
                        style: const TextStyle(
                            color: Colors.black,
                            fontSize: 10,
                            fontWeight: FontWeight.bold)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBoard(int? highlightFrom, int? highlightTo,
      Color? highlightColor, String? staticBestMove) {
    return Container(
      decoration: BoxDecoration(
          border: Border.all(color: Colors.white10, width: 4),
          borderRadius: BorderRadius.circular(4)),
      child: LayoutBuilder(builder: (context, constraints) {
        final squareSize = constraints.maxWidth / 8;

        return Stack(
          children: [
            // Layer 1: Squares & Highlights
            GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 8),
              itemCount: 64,
              itemBuilder: (context, index) {
                int displayIndex = index;
                if (!_isWhiteOrientation) displayIndex = 63 - index;

                final int rank = 7 - (displayIndex ~/ 8);
                final int file = displayIndex % 8;

                final int actualIndex = displayIndex;
                if (!_isWhiteOrientation) {
                  // Black orientation: Top Left is h1 (63).
                  // Grid 0 -> h1 (63).
                  // Grid 63 -> a8 (0).
                  // My displayIndex calculation: 63 - index.
                  // Grid 0 -> 63. Grid 63 -> 0.
                  // So actualIndex = displayIndex is correct!
                }

                final Color baseColor = (rank + file) % 2 != 0
                    ? const Color(0xFFF0D9B5)
                    : const Color(0xFFB58863);

                Color? cellColor;
                if (actualIndex == highlightFrom ||
                    actualIndex == highlightTo) {
                  cellColor = highlightColor;
                }

                if (_selectedSquare == actualIndex) {
                  cellColor = Colors.green.withValues(alpha: 0.8);
                } else if (_legalMoves.contains(actualIndex)) {
                  if (cellColor != null) {
                    cellColor = Color.alphaBlend(
                        Colors.blue.withValues(alpha: 0.5), cellColor);
                  } else {
                    cellColor = Colors.blue.withValues(alpha: 0.5);
                  }
                }

                return GestureDetector(
                  onTap: () => _onSquareTap(actualIndex),
                  child: Container(
                    color: baseColor,
                    child:
                        cellColor != null ? Container(color: cellColor) : null,
                  ),
                );
              },
            ),

            // Layer 2: Engine best move
            ValueListenableBuilder<_LiveEval?>(
              valueListenable: _live,
              builder: (context, live, _) {
                final bm = _isLiveAnalysis ? live?.bestMove : staticBestMove;
                if (bm == null || bm.length < 4) return const SizedBox.shrink();
                return Stack(
                  children: [
                    for (final square in [bm.substring(0, 2), bm.substring(2, 4)])
                      Builder(builder: (context) {
                        final (row, col) =
                            _screenCell(_algebraicToIndex(square));
                        return Positioned(
                          top: row * squareSize,
                          left: col * squareSize,
                          width: squareSize,
                          height: squareSize,
                          child: IgnorePointer(
                            child: Container(
                                color: Colors.greenAccent
                                    .withValues(alpha: 0.45)),
                          ),
                        );
                      }),
                  ],
                );
              },
            ),

            // Layer 3: Coordinates
            ...List.generate(8, (i) {
              final rankVal = _isWhiteOrientation ? 8 - i : i + 1;
              return Positioned(
                top: i * squareSize + 2,
                left: 2,
                child: Text("$rankVal",
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey[800])),
              );
            }),
            ...List.generate(8, (i) {
              final fileChar = String.fromCharCode(
                  'a'.codeUnitAt(0) + (_isWhiteOrientation ? i : 7 - i));
              return Positioned(
                bottom: 2,
                left: i * squareSize + squareSize - 12,
                child: Text(fileChar,
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey[800])),
              );
            }),

            // Layer 4: Animated Pieces
            ..._animatedPieces.map((p) {
              double top, left;
              if (_isWhiteOrientation) {
                top = (7 - p.rank) * squareSize;
                left = p.file * squareSize;
              } else {
                left = (7 - p.file) * squareSize;
                top = p.rank * squareSize;
              }

              return AnimatedPositioned(
                key: ValueKey(p.id),
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeInOut,
                top: top,
                left: left,
                width: squareSize,
                height: squareSize,
                child: IgnorePointer(
                    child: _getPieceWidgetByType(
                        p.type, p.isWhite, squareSize * 0.85)),
              );
            }),
          ],
        );
      }),
    );
  }

  Widget _buildPlayerInfo(
      String name, dynamic rating, bool isWhite, String time) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                    color: isWhite ? Colors.white : Colors.black,
                    border: Border.all(color: Colors.grey),
                    borderRadius: BorderRadius.circular(4)),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 16)),
              ),
              if (rating != null) ...[
                const SizedBox(width: 8),
                Text("($rating)",
                    style: const TextStyle(color: Colors.grey, fontSize: 14)),
              ],
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
              color: Colors.grey[800],
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.white10)),
          child: Row(
            children: [
              const Icon(Icons.timer, color: Colors.white70, size: 16),
              const SizedBox(width: 6),
              Text(time,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'monospace',
                      fontSize: 16)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildResultBanner() {
    final winner = widget.gameData['winner'];
    final status = widget.gameData['status']; // e.g. mate, resign, outoftime

    if (winner == null && status == null) return const SizedBox.shrink();

    String resultText = AppLocalizations.of(context)!.translate('game_over');
    Color color = Colors.grey;
    IconData icon = Icons.info_outline;

    bool? isWhite;
    // Determine my color (reusing logic from GameListPage mostly)
    if (widget.gameData['players'] != null) {
      final whiteName =
          widget.gameData['players']['white']?['user']?['name']?.toString() ??
              '';
      final cleanWhite = whiteName.trim().toLowerCase();
      final cleanUser = widget.currentUsername.trim().toLowerCase();
      if (cleanWhite == cleanUser) {
        isWhite = true;
      } else {
        // Assume black if not white (simplification)
        isWhite = false;
      }
    }

    if (winner == null || winner == 'draw') {
      resultText = AppLocalizations.of(context)!.translate('draw');
      color = Colors.grey;
      icon = Icons.handshake;
    } else {
      final w = winner.toString().toLowerCase();
      if (isWhite != null) {
        if (w == (isWhite ? 'white' : 'black')) {
          resultText = AppLocalizations.of(context)!.translate('win');
          color = AppColors.success; // Green
          icon = Icons.emoji_events;
        } else {
          resultText = AppLocalizations.of(context)!.translate('loss');
          color = AppColors.error; // Red
          icon = Icons.close;
        }
      } else {
        // Unknown user color, just show who won
        resultText = w == 'white'
            ? AppLocalizations.of(context)!.translate('white_won')
            : AppLocalizations.of(context)!.translate('black_won');
        color = AppColors.success;
      }
    }

    // Detail text (status)
    String detail = "";
    if (status != null) {
      final s = status.toString().toLowerCase();
      if (s == 'mate') {
        detail = AppLocalizations.of(context)!.translate('by_mate');
      } else if (s == 'resign') {
        detail = AppLocalizations.of(context)!.translate('by_resign');
      } else if (s == 'outoftime' || s == 'timeout') {
        detail = AppLocalizations.of(context)!.translate('by_time');
      } else if (s == 'draw') {
        detail = AppLocalizations.of(context)!.translate('by_agreement');
      } else if (s == 'stalemate') {
        detail = AppLocalizations.of(context)!.translate('by_stalemate');
      }
      // Add more if needed
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      color: color.withValues(alpha: 0.15),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Text(
            "$resultText${detail.isNotEmpty ? ' • $detail' : ''}",
            style: TextStyle(color: color, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}
