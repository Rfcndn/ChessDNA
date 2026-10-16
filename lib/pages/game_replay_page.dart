import 'dart:async';
import 'package:flutter/material.dart';
import 'package:chess/chess.dart' as chess_lib;
import 'package:chess_vectors_flutter/chess_vectors_flutter.dart';
import 'dart:math' as math;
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

class _GameReplayPageState extends State<GameReplayPage> {
  late chess_lib.Chess _chess;
  List<String> _movesSan = [];
  List<dynamic> _analysis = [];
  List<dynamic> _clocks = [];
  int _currentMoveIndex = -1;
  bool _isWhiteOrientation = true;

  // Stockfish
  final StockfishService _stockfishService = StockfishService();
  bool _isLiveAnalysis = false;
  double? _liveEvalCp; // Centipawns from engine
  int? _liveMate; // Mate in X from engine
  int? _bestMoveFrom;
  int? _bestMoveTo;

  // Batch Analysis
  final List<String> _fens = []; // Precomputed FENs for every move
  final List<int> _analysisQueue = [];
  final Map<int, Map<String, dynamic>> _cachedAnalysis =
      {}; // {index: {cp: val, mate: val, ...}}
  int? _currentBatchIndex;

  Timer? _debounceTimer;

  final List<PieceDisplayState> _animatedPieces = [];

  // Puzzle State
  final List<String> _puzzleSolution = [];
  int _currentPuzzleIndex = 0;
  bool _isPuzzleSolved = false;
  late bool _isPuzzleMode;

  final Map<int, Color> _moveColors = {};

  // Interaction State
  int? _selectedSquare;
  List<int> _legalMoves = [];

  @override
  void initState() {
    super.initState();
    _initGame();
    _initStockfish();
    _loadLocalAnalysis();
  }

  Future<void> _loadLocalAnalysis() async {
    final id = widget.gameData['id']?.toString();
    if (id != null) {
      final cached = await StorageService().getGameAnalysis(id);
      if (mounted && cached.isNotEmpty) {
        setState(() {
          _cachedAnalysis.addAll(cached);
        });
      }
    }
  }

  Future<void> _saveAnalysis() async {
    final id = widget.gameData['id']?.toString();
    if (id != null && _cachedAnalysis.isNotEmpty) {
      await StorageService().saveGameAnalysis(id, _cachedAnalysis);
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _analysisQueue.clear();
    _saveAnalysis(); // Try to save on exit
    _stockfishService.stop();
    _stockfishService.onEvaluationUpdate = null;
    _stockfishService.onAnalysisComplete = null;
    super.dispose();
  }

  int _movesAnalyzedSinceSave = 0;

  Future<void> _initStockfish() async {
    try {
      await _stockfishService.init();
    } catch (e) {
      // print("Stockfish init failed: $e");
    }

    _stockfishService.onEvaluationUpdate = (eval, bestMove, mate) {
      if (!mounted) return;

      double? finalEval;
      int? finalMate;

      if (_currentBatchIndex != null) {
        // Normalize to White-Relative
        finalEval = eval;
        finalMate = mate;

        // Check turn in FEN
        // FEN structure: "rnbqk... b KQ..." (b is 2nd token)
        String fen = "";
        if (_currentBatchIndex == -1) {
          if (widget.gameData['startFen'] != null) {
            fen = widget.gameData['startFen'];
          } else {
            fen = chess_lib.Chess().fen; // default start
          }
        } else if (_currentBatchIndex! >= 0 &&
            _currentBatchIndex! < _fens.length) {
          fen = _fens[_currentBatchIndex!];
        }

        if (fen.isNotEmpty) {
          final parts = fen.split(' ');
          if (parts.length > 1 && parts[1] == 'b') {
            // It was Black's turn, so Stockfish gave Black-relative score.
            // Convert to White-relative.
            finalEval = -eval;
            if (mate != null) finalMate = -mate;
          }
        }

        // Final check before updating cache
        if (mounted && _currentBatchIndex != null) {
          _cachedAnalysis[_currentBatchIndex!] = {
            'eval': finalEval,
            'mate': finalMate,
            'bestMove': bestMove
          };

          // Incremental Save
          _movesAnalyzedSinceSave++;
          if (_movesAnalyzedSinceSave >= 3) {
            _saveAnalysis();
            _movesAnalyzedSinceSave = 0;
          }

          // Re-classify this move and the NEXT move (since its baseline changed)
          _classifyMove(_currentBatchIndex);
          if (_currentBatchIndex! + 1 < _fens.length) {
            // If we just analyzed move N, move N+1's judgment depends on N's eval.
            _classifyMove(_currentBatchIndex! + 1);
          }
        }
      }

      if (_currentBatchIndex == _currentMoveIndex && _isLiveAnalysis) {
        // Pass White-Relative evaluation to UI
        if (finalEval != null) {
          _updateLiveUi(finalEval, bestMove, finalMate);
        }
      }
    };

    _stockfishService.onAnalysisComplete = (bestMove) {
      if (!mounted) return;
      _currentBatchIndex = null;
      _processNextBatch();
    };

    // Auto-start analysis if live is on (or just to be ready)
    if (_isLiveAnalysis) {
      _analyzeCurrentPosition();
    }
  }

  void _processNextBatch() {
    if (!mounted) return;
    if (_analysisQueue.isEmpty) return;

    final nextIndex = _analysisQueue.first;

    // Preemption: If busy with something else, stop it.
    // This will eventually trigger onAnalysisComplete which calls _processNextBatch again.
    if (_currentBatchIndex != null) {
      if (_currentBatchIndex != nextIndex) {
        _stockfishService.stop();
      }
      return;
    }

    final idx = _analysisQueue.removeAt(0);
    _currentBatchIndex = idx;

    String fen = "";
    if (idx == -1) {
      if (widget.gameData['startFen'] != null) {
        fen = widget.gameData['startFen'];
      } else {
        fen = chess_lib.Chess().fen; // default start
      }
    } else if (idx >= 0 && idx < _fens.length) {
      fen = _fens[idx];
    }

    if (fen.isNotEmpty) {
      // Analyze with depth 15 for reasonable speed/quality
      _stockfishService.analyze(fen, depth: 15);
    } else {
      _currentBatchIndex = null;
      _processNextBatch(); // Skip invalid
    }
  }

  void _initGame() {
    _chess = chess_lib.Chess();

    // Parse Moves
    final String movesStr = widget.gameData['moves'] ?? '';
    if (movesStr.isNotEmpty) {
      _movesSan = movesStr
          .replaceAll(RegExp(r'\d+\.+\s*'), '')
          .split(RegExp(r'\s+'))
          .where((m) => m.isNotEmpty)
          .toList();
    }

    _fens.clear();

    // Create temp chess for replay
    final tempChess = chess_lib.Chess.fromFEN(_chess.fen);

    // NOTE: If startFen matches puzzle start, we need to ensure we don't double init?
    // User might pass movesStr as SOLUTION moves.
    // If it's a game replay, movesStr is full history.
    // If it's a puzzle, movesStr might be empty initially or just solution.
    // For now we assume replay logic holds.

    for (final move in _movesSan) {
      try {
        tempChess.move(move);
        _fens.add(tempChess.fen);
      } catch (e) {
        // print("Move parse error: $move");
      }
    }

    if (widget.gameData['analysis'] != null) {
      _analysis = widget.gameData['analysis'];
      _precomputeMoveColors();
    }

    if (widget.gameData['clocks'] != null &&
        widget.gameData['clocks'] is List) {
      _clocks = widget.gameData['clocks'];
    }

    _isPuzzleMode = widget.gameData['solution'] != null;
    if (_isPuzzleMode) {
      _puzzleSolution.clear();
      _puzzleSolution.addAll(List<String>.from(widget.gameData['solution']));
      _isWhiteOrientation = _chess.turn == chess_lib.Color.WHITE;
    } else {
      final whiteUserName =
          widget.gameData['players']?['white']?['user']?['name'];
      if (whiteUserName != null) {
        _isWhiteOrientation = whiteUserName.toString().trim().toLowerCase() ==
            widget.currentUsername.trim().toLowerCase();
      }
    }

    // Handle Puzzle Initial Ply (Fast Forward)
    bool usedReplay = false;
    if (widget.gameData['initialPly'] != null) {
      final int initialPly =
          widget.gameData['initialPly']; // 0-based index of move just played?
      // User says "1 move after". So we play up to inclusive?
      // Try playing initialPly moves.
      // If initialPly=40. i < 40 -> 0..39.
      // If we need one more: 0..40. -> i <= initialPly.

      for (int i = 0; i <= initialPly && i < _movesSan.length; i++) {
        _chess.move(_movesSan[i]);
      }
      _currentMoveIndex = initialPly; // Index of last move played
      usedReplay = true;
    }

    // Support Start FEN (if not replayed)
    if (!usedReplay && widget.gameData['startFen'] != null) {
      _chess.load(widget.gameData['startFen']);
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
      setState(() {
        _selectedSquare = null;
        _legalMoves = [];
        _currentMoveIndex--;
        String targetFen;
        if (_currentMoveIndex == -1) {
          // Start
          // How to get start FEN?
          // We need caching startFen logic.
          if (widget.gameData['startFen'] != null) {
            targetFen = widget.gameData['startFen'];
          } else {
            targetFen = chess_lib.Chess().fen; // Default start
          }
        } else {
          targetFen = _fens[_currentMoveIndex];
        }

        _chess.load(targetFen);
        _initializeAnimatedPieces();
      });
      _analyzeCurrentPosition();
    }
  }

  // Interaction Logic
  void _onSquareTap(int index) {
    if (_isLiveAnalysis) return;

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

  void _makeUserMove(int from, int to) {
    final fromAlg = _indexToAlgebraic(from);
    final toAlg = _indexToAlgebraic(to);

    // Try move
    // Note: promotion defaults to queen for simple tap
    final moveMap = {'from': fromAlg, 'to': toAlg, 'promotion': 'q'};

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
        }
        _fens.add(newFen);
        _movesSan.add("${moveMap['from']}${moveMap['to']}");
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

        _checkPuzzleMove(userMoveUci);
      }
    }
  }

  void _checkPuzzleMove(String userMoveUci) async {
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
        await Future.delayed(const Duration(milliseconds: 2000));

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
    if (!_isPuzzleMode || _isPuzzleSolved) return;
    if (_currentPuzzleIndex < _puzzleSolution.length) {
      final moveStr = _puzzleSolution[_currentPuzzleIndex];
      // User's turn to move. Play it for them?
      // The prompt says "Sonraki hamleyi göster tuşuna basıldığında doğru hamle oynanacak".
      // Yes.

      final from = moveStr.substring(0, 2);
      final to = moveStr.substring(2, 4);

      _makeUserMove(_algebraicToIndex(from), _algebraicToIndex(to));
    }
  }

  void _showFullSolution() async {
    if (!_isPuzzleMode || _isPuzzleSolved) return;

    while (_currentPuzzleIndex < _puzzleSolution.length && mounted) {
      final moveStr = _puzzleSolution[_currentPuzzleIndex];

      final from = moveStr.substring(0, 2);
      final to = moveStr.substring(2, 4);

      // We use _makeUserMove to trigger the full loop (checkPuzzleMove -> opponent response)?
      // No, _makeUserMove is for USER turns.
      // Puzzle solution alternates User, Opponent, User, Opponent.
      // _puzzleSolution list contains ALL moves in sequence?
      // Yes, Lichess solutions are full sequences starting from the first move users should make.

      // If it is user turn (even index in solution typically if starting from 0? No relative to current state)
      // Actually `checkPuzzleMove` handles the flow.
      // We just need to play the User move. The Opponent move is auto-played by `checkPuzzleMove`.

      // So we just play the user move!
      // But we need to wait for the opponent move to finish before playing next user move.

      _makeUserMove(_algebraicToIndex(from), _algebraicToIndex(to));

      // Loop wait?
      // _makeUserMove -> _checkPuzzleMove -> (if not solved) plays Opponent Move with 2000ms delay.
      // So we need to wait enough time for that to happen + another 2s delay.
      await Future.delayed(const Duration(milliseconds: 4000));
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

  // Expects White-Relative Eval
  void _updateLiveUi(double whiteRelativeEval, String? bestMove, int? mate) {
    // If the UI wants to show "Relative to Player", we might flip here.
    // But standard chess UIs (Lichess/Chess.com) usually show:
    // + = White winning
    // - = Black winning
    // regardless of whose turn it is.
    // So we just use whiteRelativeEval directly.

    int? fromIdx;
    int? toIdx;
    if (bestMove != null && bestMove.length >= 4) {
      final fromSq = bestMove.substring(0, 2);
      final toSq = bestMove.substring(2, 4);
      fromIdx = _algebraicToIndex(fromSq);
      toIdx = _algebraicToIndex(toSq);
    }

    setState(() {
      _liveEvalCp = whiteRelativeEval;
      _liveMate =
          mate; // Mate is also White-Relative usually (+M3 = White mates in 3)
      _bestMoveFrom = fromIdx;
      _bestMoveTo = toIdx;
    });

    _classifyMove();
  }

  // Note: I truncated _classifyMove for the rewrite response to fit.
  // But wait, "Write to file" replaces the whole file.
  // I must include EVERYTHING.

  void _analyzeCurrentPosition() {
    if (!_isLiveAnalysis) return;
    _debounceTimer?.cancel();

    if (_cachedAnalysis.containsKey(_currentMoveIndex)) {
      final data = _cachedAnalysis[_currentMoveIndex]!;
      _updateLiveUi(data['eval'] ?? 0.0, data['bestMove'], data['mate']);
      return;
    }

    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;

      // Don't reset UI if we have cache, because we might just be verifying
      if (!_cachedAnalysis.containsKey(_currentMoveIndex)) {
        setState(() {
          _liveEvalCp = null;
          _liveMate = null;
          _bestMoveFrom = null;
          _bestMoveTo = null;
        });
      }

      // Priority Queue Logic
      // 1. Current Move
      _analysisQueue.remove(_currentMoveIndex);
      _analysisQueue.insert(0, _currentMoveIndex);

      // 2. Immediate Neighbors (Prev/Next)
      if (_currentMoveIndex - 1 >= -1) {
        _analysisQueue.remove(_currentMoveIndex - 1);
        _analysisQueue.insert(1, _currentMoveIndex - 1);
      }
      if (_currentMoveIndex + 1 < _fens.length) {
        _analysisQueue.remove(_currentMoveIndex + 1);
        _analysisQueue.insert(2, _currentMoveIndex + 1);
      }

      // 3. If Live Analysis is ON, ensure whole game is queued
      if (_isLiveAnalysis) {
        for (int i = 0; i < _fens.length; i++) {
          if (!_cachedAnalysis.containsKey(i) && !_analysisQueue.contains(i)) {
            _analysisQueue.add(i);
          }
        }
      }

      _processNextBatch();
    });
  }

  // Classification Constants (White-Relative)
  void _classifyMove([int? index]) {
    final targetIndex = index ?? _currentMoveIndex;
    if (!_cachedAnalysis.containsKey(targetIndex)) return;

    // We need current eval and previous eval to judge the move just made.
    // If targetIndex is 0 (1st move), prev is -1 (start pos).
    final int prevIndex = targetIndex - 1;
    if (!_cachedAnalysis.containsKey(prevIndex)) return;

    final currData = _cachedAnalysis[targetIndex]!;
    final prevData = _cachedAnalysis[prevIndex]!;

    if (currData['eval'] == null || prevData['eval'] == null) return;

    double currEval = currData['eval']; // White Relative
    double prevEval = prevData['eval']; // White Relative

    // Who made the move leading to targetIndex?
    // Move 0 (1. e4) was made by White.
    // Move 1 (1... e5) was made by Black.
    bool whiteMoved = targetIndex % 2 == 0;

    // Calculate Eval Delta relative to side who moved
    double delta = 0;
    if (whiteMoved) {
      // White wants Eval to go UP. If it goes DOWN, that's bad.
      // Loss = Prev - Curr. (e.g. +1.0 -> -0.5. Loss = 1.5)
      delta = prevEval - currEval;
    } else {
      // Black wants Eval to go DOWN (Negative). If it goes UP, that's bad.
      // Loss = Curr - Prev. (e.g. -0.5 -> +1.0. Loss = 1.5)
      delta = currEval - prevEval;
    }

    // Thresholds (Centipawns)
    // 50 = 0.5 pawn (Inaccuracy/Small Error) -> Orange
    // 200 = 2.0 pawns (Blunder/Big Error) -> Red

    Color? color;
    if (delta > 200) {
      color = Colors.redAccent.withValues(alpha: 0.8); // Blunder
    } else if (delta > 50) {
      color = Colors.orangeAccent.withValues(alpha: 0.8); // Mistake/Inaccuracy
    }

    // Only update state if color changed or if new color found
    if (color != null) {
      // Only call setState if we are updating strict UI state for *current* view or globally
      // Since map is just a map, we can update it directly.
      // But to reflect changes we might need setState?
      // Actually _moveColors is used in build.
      // If we are in background, we shouldn't necessarily trigger rebuild for every move unless current?
      // But we want to see indicators appear.
      if (mounted) {
        setState(() {
          _moveColors[targetIndex] = color!;
        });
      }
    } else if (_moveColors.containsKey(targetIndex) && delta <= 50) {
      // Clear if no longer error (e.g. re-analysis changed verdict)
      if (mounted) {
        setState(() {
          _moveColors.remove(targetIndex);
        });
      }
    }
  }

  void _toggleLiveAnalysis() {
    setState(() {
      _isLiveAnalysis = !_isLiveAnalysis;
      if (_isLiveAnalysis) {
        _analyzeCurrentPosition();
      }
    });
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
    String evalText = "0.0";
    double evalValue = 0.5;
    bool isLoading = false;

    if (_isLiveAnalysis) {
      if (_liveMate != null) {
        evalText = "M${_liveMate!.abs()}";
        evalValue = _liveMate! > 0 ? 1.0 : 0.0;
      } else if (_liveEvalCp != null) {
        double score = _liveEvalCp! / 100.0;
        evalText = score > 0
            ? "+${score.toStringAsFixed(1)}"
            : score.toStringAsFixed(1);
        const double k = 0.004;
        evalValue = 1.0 / (1.0 + math.exp(-k * _liveEvalCp!));
      } else {
        if (_currentMoveIndex == -1) {
          // Default to 0.0 for start position to avoid stuck loading state
          evalText = "0.0";
          evalValue = 0.5;
          isLoading = false;
        } else {
          isLoading = true;
        }
      }
    } else {
      // PREFER CACHED LOCAL ANALYSIS IF UNAVAILABLE
      if (_cachedAnalysis.containsKey(_currentMoveIndex)) {
        final data = _cachedAnalysis[_currentMoveIndex]!;
        if (data['mate'] != null) {
          int mate = data['mate'];
          evalText = "M${mate.abs()}";
          evalValue = mate > 0 ? 1.0 : 0.0;
        } else if (data['eval'] != null) {
          double cp = data['eval'];
          final double score = cp / 100.0;
          evalText = score > 0
              ? "+${score.toStringAsFixed(1)}"
              : score.toStringAsFixed(1);
          const double k = 0.004;
          evalValue = 1.0 / (1.0 + math.exp(-k * cp));
        }
      }
      // Fallback to Server Analysis
      else if (_currentMoveIndex >= 0 && _currentMoveIndex < _analysis.length) {
        final item = _analysis[_currentMoveIndex];
        if (item is Map) {
          if (item.containsKey('mate')) {
            final mate = item['mate'];
            evalText = "M${mate.abs()}";
            evalValue = mate > 0 ? 1.0 : 0.0;
          } else if (item.containsKey('eval')) {
            final cp = item['eval'];
            final double score = cp / 100.0;
            evalText = score > 0
                ? "+${score.toStringAsFixed(1)}"
                : score.toStringAsFixed(1);
            const double k = 0.004;
            evalValue = 1.0 / (1.0 + math.exp(-k * cp));
          }
        }
      }
    }

    final whiteName =
        widget.gameData['players']['white']['user']['name'] ?? 'White';
    final blackName = widget.gameData['players']['black']['user']['name'] ??
        'Black'; // Fixed typo 'Blacxk'

    final topPlayerName = _isWhiteOrientation ? blackName : whiteName;
    final bottomPlayerName = _isWhiteOrientation ? whiteName : blackName;
    final topPlayerRating = _isWhiteOrientation
        ? widget.gameData['players']['black']['rating']
        : widget.gameData['players']['white']['rating'];
    final bottomPlayerRating = _isWhiteOrientation
        ? widget.gameData['players']['white']['rating']
        : widget.gameData['players']['black']['rating'];

    final topClock = _getClock(!_isWhiteOrientation);
    final bottomClock = _getClock(_isWhiteOrientation);

    int? fromIndex;
    int? toIndex;
    Color? highlightColor;

    if (_currentMoveIndex >= 0 && _chess.history.isNotEmpty) {
      final lastMove = _chess.history.last;
      fromIndex = _algebraicToIndex(lastMove.move.fromAlgebraic);
      toIndex = _algebraicToIndex(lastMove.move.toAlgebraic);

      if (_moveColors.containsKey(_currentMoveIndex)) {
        highlightColor = _moveColors[_currentMoveIndex];
      } else {
        highlightColor = Colors.yellow.withValues(alpha: 0.25);
      }
    }

    int? bestFrom;
    int? bestTo;

    if (_isLiveAnalysis) {
      bestFrom = _bestMoveFrom;
      bestTo = _bestMoveTo;
    } else if (_cachedAnalysis.containsKey(_currentMoveIndex)) {
      final data = _cachedAnalysis[_currentMoveIndex]!;
      final bm = data['bestMove'];
      if (bm != null && bm.length >= 4) {
        bestFrom = _algebraicToIndex(bm.substring(0, 2));
        bestTo = _algebraicToIndex(bm.substring(2, 4));
      }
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
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildEvalBar(evalValue, evalText, isLoading),
                    const SizedBox(width: 8),
                    Expanded(
                        child: AspectRatio(
                      aspectRatio: 1.0,
                      child: _buildBoard(
                          fromIndex, toIndex, highlightColor, bestFrom, bestTo),
                    )),
                  ],
                ),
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
                            // Clamp index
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

  Widget _buildEvalBar(double whiteWinChance, String evalText, bool isLoading) {
    const whiteColor = Colors.white;
    final blackColor = Colors.grey[800]!;

    return SizedBox(
      width: 24,
      // Use available width minus padding (16 each side) and eval bar's own width (24) and gap (8)
      height: MediaQuery.of(context).size.width - 32 - 24 - 8,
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
      Color? highlightColor, int? bestFrom, int? bestTo) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10),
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
                } else if (bestFrom != null &&
                    (actualIndex == bestFrom || actualIndex == bestTo)) {
                  cellColor = Colors.greenAccent.withValues(alpha: 0.5);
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

            // Layer 2: Coordinates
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

            // Layer 3: Animated Pieces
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
            }).toList(),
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
              const SizedBox(width: 8),
              Text("($rating)",
                  style: const TextStyle(color: Colors.grey, fontSize: 14)),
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
