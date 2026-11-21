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
import '../theme/app_theme.dart';
import '../l10n/app_localizations.dart';
import '../models/variation.dart';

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

  /// Side line played on the board from the game position at
  /// [_currentMoveIndex]. The game's own moves are never modified.
  final Variation _variation = Variation();

  bool get _inVariation => _variation.isActive;

  /// Key of the position on the board in the analysis cache: the game's
  /// move index, or a variation key while a side line is shown.
  int get _posKey =>
      _inVariation ? Variation.keyOf(_variation.cursor - 1) : _currentMoveIndex;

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
  final ScrollController _moveStrip = ScrollController();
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
    final gameOnly = {
      for (final e in _cachedAnalysis.entries)
        if (!Variation.isKey(e.key)) e.key: e.value,
    };
    if (id != null && gameOnly.isNotEmpty) {
      await StorageService().saveGameAnalysis(id, gameOnly);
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
    _moveStrip.dispose();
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
    if (Variation.isKey(index)) return _variation.fenAtKey(index);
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
        _runningIndex == _posKey &&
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
      if (index == _posKey && _isLiveAnalysis) {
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
          _moveColors[i] = AppColors.error.withValues(alpha: 0.8);
        } else if (name == 'mistake') {
          _moveColors[i] = Colors.deepOrangeAccent.withValues(alpha: 0.8);
        } else if (name == 'inaccuracy') {
          _moveColors[i] = Colors.orange.withValues(alpha: 0.6);
        }
      }
    }
  }

  /// Loads [fen] on the board and refreshes everything that depends on the
  /// position. Callers change [_currentMoveIndex] or [_variation] in [update].
  void _show(String fen, VoidCallback update) {
    setState(() {
      _selectedSquare = null;
      _legalMoves = [];
      update();
      _chess.load(fen);
      _initializeAnimatedPieces();
    });
    _analyzeCurrentPosition();
  }

  void _nextMove() {
    // A side line takes over the arrows while it has moves ahead.
    if (_inVariation || (!_variation.isEmpty && _variation.canStepForward)) {
      if (!_variation.canStepForward) return;
      final fen = _variation.fenAtKey(Variation.keyOf(_variation.cursor));
      if (fen != null) _show(fen, _variation.stepForward);
      return;
    }
    final fen = _fenAt(_currentMoveIndex + 1);
    if (_currentMoveIndex >= _movesSan.length - 1 || fen == null) return;
    _show(fen, () => _currentMoveIndex++);
  }

  void _prevMove() {
    if (_inVariation) {
      final fen = _variation.cursor > 1
          ? _variation.fenAtKey(Variation.keyOf(_variation.cursor - 2))
          : _fenAt(_currentMoveIndex);
      if (fen != null) _show(fen, _variation.stepBack);
      return;
    }
    if (_currentMoveIndex < 0) return;
    final fen = _fenAt(_currentMoveIndex - 1);
    if (fen == null) return; // positions still being computed
    // Leaving the branch point forgets the side line.
    _show(fen, () {
      _dropVariation();
      _currentMoveIndex--;
    });
  }

  /// Forgets the side line and its engine results. Must run inside setState.
  void _dropVariation() {
    _variation.clear();
    _dropVariationAnalysis(0);
  }

  /// Removes engine results of variation positions from [fromIndex] on.
  void _dropVariationAnalysis(int fromIndex) {
    bool stale(int key) =>
        Variation.isKey(key) && key <= Variation.keyOf(fromIndex);
    _cachedAnalysis.removeWhere((key, _) => stale(key));
    _analysisQueue.removeWhere(stale);
    if (_runningIndex != null && stale(_runningIndex!)) {
      _stockfishService.stop();
      _runningIndex = null;
      _runningInfo = null;
    }
  }

  /// Leaves the side line and shows the game position it started from.
  void _returnToGame() {
    final fen = _fenAt(_currentMoveIndex);
    if (fen == null) return;
    _show(fen, _dropVariation);
  }

  /// Shows the position after the side line's move [index].
  void _goToVariationMove(int index) {
    final fen = _variation.fenAtKey(Variation.keyOf(index));
    if (fen != null) _show(fen, () => _variation.goTo(index));
  }

  /// Asks which piece a pawn becomes. Returns 'q', 'r', 'b', 'n' or null
  /// when dismissed.
  Future<String?> _askPromotion(bool white) {
    return showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(AppLocalizations.of(context)!.translate('promote_to')),
        contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (final type in const ['q', 'r', 'b', 'n'])
                InkWell(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSmall),
                  onTap: () => Navigator.pop(context, type),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                        color: _darkSquare,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.radiusSmall)),
                    child: _getPieceWidgetByType(type, white, 48),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // Interaction Logic
  void _onSquareTap(int index) {
    // In a replayed game a move on the board starts or continues a side
    // line; the positions of the game must be known first.
    if (_puzzleBusy || (!_isPuzzleMode && !_fensReady)) return;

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

  /// Plays a move on the board: the next puzzle move, or a move of a side
  /// line in a replayed game. Returns false when the move was not made.
  Future<bool> _makeUserMove(int from, int to, {String? promotion}) async {
    final fromAlg = _indexToAlgebraic(from);
    final toAlg = _indexToAlgebraic(to);

    final candidates = _chess
        .generate_moves({'square': fromAlg})
        .where((m) => m.toAlgebraic == toAlg)
        .toList();
    if (candidates.isEmpty) return false;

    // Several candidates for one target square means a promotion.
    var move = candidates.first;
    if (candidates.length > 1) {
      final choice = promotion ??
          await _askPromotion(_chess.turn == chess_lib.Color.WHITE);
      if (choice == null || !mounted) {
        setState(() {
          _selectedSquare = null;
          _legalMoves = [];
        });
        return false;
      }
      move = candidates.firstWhere((m) => m.promotion?.name == choice,
          orElse: () => candidates.first);
    }

    final san = _chess.move_to_san(move);
    final res = _chess.move(move);

    if (res) {
      final userMoveUci = '$fromAlg$toAlg${move.promotion?.name ?? ''}';

      setState(() {
        if (!_isPuzzleMode) {
          final changedFrom = _variation
              .add(fen: _chess.fen, san: san, squares: (fromAlg, toAlg));
          _dropVariationAnalysis(changedFrom);
        }
        _selectedSquare = null;
        _legalMoves = [];
        _initializeAnimatedPieces(); // Sync UI
      });

      _analyzeCurrentPosition();

      if (_isPuzzleMode && !_isPuzzleSolved) {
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
            backgroundColor: AppColors.error,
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
    final cached = _cachedAnalysis[_posKey];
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
        if (_inVariation) _posKey,
        _currentMoveIndex,
        _currentMoveIndex - 1,
        _currentMoveIndex + 1,
      ].where((i) => _fenAt(i) != null).toList();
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
    if (Variation.isKey(index) || Variation.isKey(index - 1)) return;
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
      _moveColors[index] = AppColors.error.withValues(alpha: 0.8);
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
    final cachedEntry = _cachedAnalysis[_posKey];
    if (cachedEntry != null) {
      staticCp = (cachedEntry['eval'] as num?)?.toDouble();
      staticMate = cachedEntry['mate'] as int?;
    } else if (!_inVariation &&
        _currentMoveIndex >= 0 &&
        _currentMoveIndex < _analysis.length) {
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
    if (_inVariation) {
      lastMove = _variation.currentSquares;
    } else if (_chess.history.isNotEmpty) {
      final m = _chess.history.last.move;
      lastMove = (m.fromAlgebraic, m.toAlgebraic);
    } else if (_currentMoveIndex >= 0 &&
        _currentMoveIndex < _moveSquares.length) {
      lastMove = _moveSquares[_currentMoveIndex];
    }
    if (lastMove != null) {
      fromIndex = _algebraicToIndex(lastMove.$1);
      toIndex = _algebraicToIndex(lastMove.$2);
      highlightColor = (_inVariation ? null : _moveColors[_currentMoveIndex]) ??
          Colors.yellow.withValues(alpha: 0.25);
    }

    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(
        title: Text(
            l10n.translate(_isPuzzleMode ? 'daily_puzzle' : 'game_review')),
        actions: [
          if (!_isPuzzleMode)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.memory,
                    size: 18, color: AppColors.textSecondary),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 110),
                  child: Text(l10n.translate('live_analysis'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: AppColors.textSecondary, fontSize: 13)),
                ),
                const SizedBox(width: 4),
                Switch(
                  value: _isLiveAnalysis,
                  onChanged: (val) => _toggleLiveAnalysis(),
                ),
                const SizedBox(width: 8),
              ],
            ),
        ],
      ),
      // Everything fits on one screen: the board takes the space that the
      // fixed rows around it leave free.
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: Column(
            children: [
              if (!_isPuzzleMode) ...[
                _buildResultBanner(),
                const SizedBox(height: AppSpacing.sm),
                _buildPlayerInfo(topPlayerName, topPlayerRating,
                    !_isWhiteOrientation, topClock),
                const SizedBox(height: AppSpacing.sm),
              ],
              if (_isPuzzleMode) ...[
                _buildPuzzleBanner(l10n),
                const SizedBox(height: AppSpacing.sm),
              ],
              Expanded(
                child: LayoutBuilder(builder: (context, constraints) {
                  // A puzzle has no evaluation to show.
                  final barWidth = _isPuzzleMode ? 0.0 : 22.0;
                  final gap = _isPuzzleMode ? 0.0 : 6.0;
                  final boardSize = math.max(
                      0.0,
                      math.min(constraints.maxWidth - barWidth - gap,
                          constraints.maxHeight));
                  return Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!_isPuzzleMode)
                          ValueListenableBuilder<_LiveEval?>(
                            valueListenable: _live,
                            builder: (context, live, _) {
                              if (!_isLiveAnalysis) {
                                final (text, value) =
                                    _evalDisplay(staticCp, staticMate);
                                return _buildEvalBar(
                                    value, text, false, barWidth, boardSize);
                              }
                              final loading = live == null && _posKey != -1;
                              final (text, value) =
                                  _evalDisplay(live?.cp, live?.mate);
                              return _buildEvalBar(
                                  value, text, loading, barWidth, boardSize);
                            },
                          ),
                        SizedBox(width: gap),
                        SizedBox(
                          width: boardSize,
                          height: boardSize,
                          child: RepaintBoundary(
                            child:
                                _buildBoard(fromIndex, toIndex, highlightColor),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ),
              if (!_isPuzzleMode) ...[
                const SizedBox(height: AppSpacing.sm),
                _buildPlayerInfo(bottomPlayerName, bottomPlayerRating,
                    _isWhiteOrientation, bottomClock),
                const SizedBox(height: AppSpacing.sm),
                SizedBox(
                  width: double.infinity,
                  // Without data only a one-line hint is shown, which leaves
                  // more room for the board on small screens.
                  height:
                      _analysis.isEmpty && _cachedAnalysis.isEmpty ? 32 : 64,
                  child: EvaluationChart(
                    // Engine results override the server analysis.
                    analysisData: {..._analysis.asMap(), ..._cachedAnalysis},
                    totalMoves: _movesSan.length,
                    currentMoveIndex: _currentMoveIndex,
                    onMoveSelected: _goTo,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                _variation.isEmpty ? _buildMoveStrip() : _buildVariationStrip(),
              ],
              const SizedBox(height: AppSpacing.sm),
              _buildControls(l10n),
              const SizedBox(height: AppSpacing.sm),
            ],
          ),
        ),
      ),
    );
  }

  /// Tells the solver which side they play, then that the puzzle is solved.
  Widget _buildPuzzleBanner(AppLocalizations l10n) {
    final color = _isPuzzleSolved ? AppColors.success : AppColors.warning;
    final label = _isPuzzleSolved
        ? l10n.translate('puzzle_solved')
        : l10n.translate(_isWhiteOrientation
            ? 'puzzle_white_to_move'
            : 'puzzle_black_to_move');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 12),
      decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppSpacing.radiusSmall)),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
              _isPuzzleSolved
                  ? Icons.check_circle_outline
                  : Icons.extension_outlined,
              color: color,
              size: 18),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: color, fontSize: 14, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  /// Jumps to the position after move [index] of the game (-1 = start
  /// position), leaving any side line.
  void _goTo(int index) {
    if (_isPuzzleMode || !_fensReady || _movesSan.isEmpty) return;
    final target = index.clamp(-1, _movesSan.length - 1);
    final fen = _fenAt(target);
    if (fen == null || (target == _currentMoveIndex && _variation.isEmpty)) {
      return;
    }
    _show(fen, () {
      _dropVariation();
      _currentMoveIndex = target;
    });
  }

  /// The side line in place of the game's moves: a way back, then its moves
  /// in the accent colour so they cannot be mistaken for the game.
  Widget _buildVariationStrip() {
    final l10n = AppLocalizations.of(context)!;
    final firstPly = _currentMoveIndex + 1; // ply of the line's first move
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          Material(
            color: AppColors.surface,
            shape:
                const StadiumBorder(side: BorderSide(color: AppColors.outline)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _returnToGame,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.undo_rounded,
                        size: 16, color: AppColors.textPrimary),
                    const SizedBox(width: 6),
                    Text(l10n.translate('back_to_game'),
                        maxLines: 1,
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          for (int i = 0; i < _variation.length; i++)
            Builder(builder: (context) {
              final ply = firstPly + i;
              final number = ply ~/ 2 + 1;
              final san = _variation.sans[i];
              final label = ply.isEven
                  ? '$number. $san'
                  : i == 0
                      ? '$number… $san'
                      : san;
              final selected = i == _variation.cursor - 1;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Material(
                  color: selected
                      ? AppColors.accent
                      : AppColors.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _goToVariationMove(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Center(
                        child: Text(label,
                            maxLines: 1,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: selected
                                    ? Colors.black
                                    : AppColors.textPrimary)),
                      ),
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  static const double _moveChipWidth = 78;

  /// Keeps the current move centred in the move strip.
  void _scrollMoveStripToCurrent() {
    if (!_moveStrip.hasClients) return;
    final position = _moveStrip.position;
    final target = (_currentMoveIndex * _moveChipWidth -
            position.viewportDimension / 2 +
            _moveChipWidth / 2)
        .clamp(0.0, position.maxScrollExtent);
    _moveStrip.animateTo(target,
        duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }

  /// One horizontally scrolling line with every move; tap to jump.
  Widget _buildMoveStrip() {
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _scrollMoveStripToCurrent());
    return SizedBox(
      height: 36,
      child: ListView.builder(
        controller: _moveStrip,
        scrollDirection: Axis.horizontal,
        itemExtent: _moveChipWidth,
        itemCount: _movesSan.length,
        itemBuilder: (context, i) {
          final selected = i == _currentMoveIndex;
          final number = i ~/ 2 + 1;
          final label = i.isEven ? '$number. ${_movesSan[i]}' : _movesSan[i];
          final quality = _moveColors[i];
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Material(
              color: selected ? AppColors.primary : AppColors.surface,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _goTo(i),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (quality != null && !selected) ...[
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                            color: quality.withValues(alpha: 1),
                            shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(label,
                            maxLines: 1,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: selected
                                    ? Colors.black
                                    : i.isEven
                                        ? AppColors.textPrimary
                                        : AppColors.textSecondary)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildControls(AppLocalizations l10n) {
    if (_isPuzzleMode) {
      return Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _showNextMoveHint,
              icon: const Icon(Icons.lightbulb_outline),
              label: Text(l10n.translate('hint')),
              style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.outline),
                  minimumSize: const Size(0, 48)),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: FilledButton.icon(
              onPressed: _showFullSolution,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(l10n.translate('solution')),
            ),
          ),
        ],
      );
    }

    // With a side line on the board the arrows walk through it.
    final hasLine = !_variation.isEmpty;
    final atStart = !_inVariation && _currentMoveIndex < 0;
    final atEnd = hasLine
        ? !_variation.canStepForward
        : _currentMoveIndex >= _movesSan.length - 1;
    Widget button(IconData icon, String tooltipKey, VoidCallback? onPressed) =>
        Expanded(
          child: IconButton(
            onPressed: onPressed,
            tooltip: l10n.translate(tooltipKey),
            icon: Icon(icon),
            iconSize: 28,
            color: AppColors.textPrimary,
            disabledColor: AppColors.textMuted,
            constraints: const BoxConstraints(minHeight: 52),
          ),
        );

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radius),
        border: Border.all(color: AppColors.outline),
      ),
      child: Row(
        children: [
          button(Icons.first_page_rounded, 'move_first',
              atStart ? null : () => _goTo(-1)),
          button(Icons.chevron_left_rounded, 'move_prev',
              atStart ? null : _prevMove),
          button(Icons.chevron_right_rounded, 'move_next',
              atEnd ? null : _nextMove),
          button(
              Icons.last_page_rounded,
              'move_last',
              atEnd
                  ? null
                  : hasLine
                      ? () => _goToVariationMove(_variation.length - 1)
                      : () => _goTo(_movesSan.length - 1)),
        ],
      ),
    );
  }

  Widget _buildEvalBar(double whiteWinChance, String evalText, bool isLoading,
      double width, double height) {
    final whiteFlex = (whiteWinChance * 1000).round().clamp(0, 1000);
    final whiteOnTop = !_isWhiteOrientation;
    final whitePart = Expanded(
        flex: whiteFlex, child: Container(color: const Color(0xFFE8ECEF)));
    final blackPart = Expanded(
        flex: 1000 - whiteFlex,
        child: Container(color: const Color(0xFF2B3238)));

    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Stack(
          children: [
            Column(
                children: whiteOnTop
                    ? [whitePart, blackPart]
                    : [blackPart, whitePart]),
            // The number sits at the bottom, on a pill readable over either
            // colour.
            Positioned(
              left: 1,
              right: 1,
              bottom: 3,
              child: isLoading
                  ? const Center(
                      child: SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 2)))
                  : Container(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      decoration: BoxDecoration(
                          color: AppColors.background.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(4)),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(evalText,
                            maxLines: 1,
                            textScaler: TextScaler.noScaling,
                            style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 9,
                                fontWeight: FontWeight.w700)),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  static const Color _lightSquare = Color(0xFFE9EDF0);
  static const Color _darkSquare = Color(0xFF7D8F9C);

  Widget _buildBoard(
      int? highlightFrom, int? highlightTo, Color? highlightColor) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: LayoutBuilder(builder: (context, constraints) {
        final squareSize = constraints.maxWidth / 8;
        final coordStyle = TextStyle(
            fontSize: math.max(8, squareSize * 0.2),
            height: 1,
            fontWeight: FontWeight.w700);

        return Stack(
          children: [
            // Layer 1: Squares & Highlights
            GridView.builder(
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 8),
              itemCount: 64,
              itemBuilder: (context, index) {
                // Index 0 is a8; black orientation shows the board rotated.
                final actualIndex = _isWhiteOrientation ? index : 63 - index;
                final int rank = 7 - (actualIndex ~/ 8);
                final int file = actualIndex % 8;

                final Color baseColor =
                    (rank + file) % 2 != 0 ? _lightSquare : _darkSquare;

                Color? cellColor;
                if (actualIndex == highlightFrom ||
                    actualIndex == highlightTo) {
                  cellColor = highlightColor;
                }

                if (_selectedSquare == actualIndex) {
                  cellColor = AppColors.primary.withValues(alpha: 0.55);
                } else if (_legalMoves.contains(actualIndex)) {
                  final hint = AppColors.primary.withValues(alpha: 0.3);
                  cellColor = cellColor == null
                      ? hint
                      : Color.alphaBlend(hint, cellColor);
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

            // Layer 2: Engine best move, only while live analysis is on.
            ValueListenableBuilder<_LiveEval?>(
              valueListenable: _live,
              builder: (context, live, _) {
                final bm = _isLiveAnalysis ? live?.bestMove : null;
                if (bm == null || bm.length < 4) return const SizedBox.shrink();
                return Stack(
                  children: [
                    for (final square in [
                      bm.substring(0, 2),
                      bm.substring(2, 4)
                    ])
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
                                color:
                                    AppColors.success.withValues(alpha: 0.5)),
                          ),
                        );
                      }),
                  ],
                );
              },
            ),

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
                    child: Center(
                  child: _getPieceWidgetByType(
                      p.type, p.isWhite, squareSize * 0.88),
                )),
              );
            }),

            // Layer 4: Coordinates, above the pieces so they stay readable.
            // Ranks in the left column, files in the bottom row; each takes
            // the colour of the opposite square.
            for (int i = 0; i < 8; i++)
              Positioned(
                top: i * squareSize + 2,
                left: 2,
                child: IgnorePointer(
                  child: Text('${_isWhiteOrientation ? 8 - i : i + 1}',
                      textScaler: TextScaler.noScaling,
                      style: coordStyle.copyWith(
                          color: i.isEven ? _darkSquare : _lightSquare)),
                ),
              ),
            for (int i = 0; i < 8; i++)
              Positioned(
                bottom: 2,
                right: (7 - i) * squareSize + 2,
                child: IgnorePointer(
                  child: Text(
                      String.fromCharCode('a'.codeUnitAt(0) +
                          (_isWhiteOrientation ? i : 7 - i)),
                      textScaler: TextScaler.noScaling,
                      style: coordStyle.copyWith(
                          color: i.isEven ? _lightSquare : _darkSquare)),
                ),
              ),
          ],
        );
      }),
    );
  }

  Widget _buildPlayerInfo(
      String name, dynamic rating, bool isWhite, String time) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
              color: isWhite ? Colors.white : Colors.black,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.textMuted)),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleSmall?.copyWith(fontSize: 15)),
              ),
              if (rating != null) ...[
                const SizedBox(width: 6),
                Text('$rating',
                    maxLines: 1,
                    style: text.bodySmall
                        ?.copyWith(fontFeatures: AppTheme.tabular)),
              ],
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
              color: AppColors.surfaceHigh,
              borderRadius: BorderRadius.circular(8)),
          child: Text(time,
              maxLines: 1,
              style: text.titleSmall
                  ?.copyWith(fontSize: 15, fontFeatures: AppTheme.tabular)),
        ),
      ],
    );
  }

  /// One line: who won and how the game ended.
  Widget _buildResultBanner() {
    final l10n = AppLocalizations.of(context)!;
    final winner = widget.gameData['winner']?.toString().toLowerCase();
    final status = widget.gameData['status']?.toString().toLowerCase();
    if (winner == null && status == null) return const SizedBox.shrink();

    final whiteName = widget.gameData['players']?['white']?['user']?['name']
            ?.toString()
            .trim()
            .toLowerCase() ??
        '';
    final blackName = widget.gameData['players']?['black']?['user']?['name']
            ?.toString()
            .trim()
            .toLowerCase() ??
        '';
    final me = widget.currentUsername.trim().toLowerCase();
    final myColor = me == whiteName
        ? 'white'
        : me == blackName
            ? 'black'
            : null;

    final String result;
    final Color color;
    final IconData icon;
    if (winner == null || winner == 'draw') {
      result = l10n.translate('draw');
      color = AppColors.textSecondary;
      icon = Icons.handshake_outlined;
    } else if (myColor == null) {
      result = l10n.translate(winner == 'white' ? 'white_won' : 'black_won');
      color = AppColors.textPrimary;
      icon = Icons.emoji_events_outlined;
    } else if (winner == myColor) {
      result = l10n.translate('win');
      color = AppColors.success;
      icon = Icons.emoji_events_outlined;
    } else {
      result = l10n.translate('loss');
      color = AppColors.error;
      icon = Icons.close_rounded;
    }

    const details = {
      'mate': 'by_mate',
      'resign': 'by_resign',
      'outoftime': 'by_time',
      'timeout': 'by_abandon',
      'draw': 'by_agreement',
      'stalemate': 'by_stalemate',
    };
    final detailKey = details[status];
    final label =
        detailKey == null ? result : '$result · ${l10n.translate(detailKey)}';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 12),
      decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppSpacing.radiusSmall)),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: color, fontSize: 14, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
