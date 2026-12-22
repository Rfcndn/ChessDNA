import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:chess/chess.dart' as chess_lib;
import 'package:chess_vectors_flutter/chess_vectors_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:math' as math;
import '../calculation.dart';
import '../services/stockfish_service.dart';
import '../services/storage_service.dart';
import '../widgets/evaluation_chart.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../l10n/app_localizations.dart';
import '../models/game_export.dart';
import '../models/game_report.dart';
import '../models/game_view.dart';
import '../models/variation.dart';
import '../services/app_settings.dart';
import '../widgets/app_ui.dart';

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

  /// Pieces created so far; numbers their ids.
  int _pieceCount = 0;

  /// Errors by move index: from the engine where it has judged the move,
  /// otherwise from Lichess.
  final Map<int, MoveQuality> _quality = {};
  final Map<int, MoveQuality> _serverQuality = {};

  /// Accuracy of both sides, once every position is evaluated.
  GameReport? _report;

  /// Steps through the game while playing.
  Timer? _autoplay;

  // Interaction State
  int? _selectedSquare;
  List<int> _legalMoves = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initGame();
    _loadLocalAnalysis();
  }

  /// The engine must not keep searching while the app is in the background.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _analyzeCurrentPosition();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (_autoplay != null) setState(_stopAutoplay);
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
      _completeMate();
      _judge();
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
    _autoplay?.cancel();
    _analysisQueue.clear();
    _stockfishService.detach(_engineOwner);
    _saveAnalysis();
    _live.dispose();
    _moveStrip.dispose();
    super.dispose();
  }

  /// Starts the engine for this page; it runs only once somebody asks for an
  /// analysis.
  Future<void> _startEngine() async {
    final ready = await _stockfishService.init();
    if (!mounted || !_isLiveAnalysis) return;
    if (!ready) {
      setState(() => _isLiveAnalysis = false);
      showErrorSnackBar(
          context, AppLocalizations.of(context)!.translate('engine_failed'));
      return;
    }
    _stockfishService.attach(
      _engineOwner,
      EngineListener(onInfo: _onEngineInfo, onBestMove: _onEngineBestMove),
    );
    _analyzeCurrentPosition();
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
        // At mate or stalemate the engine answers "bestmove (none)".
        'bestMove':
            live.bestMove ?? (_uciMove.hasMatch(bestMove) ? bestMove : null),
        'depth': live.depth,
      };
      setState(() {
        _cachedAnalysis[index] = entry;
        if (!Variation.isKey(index)) _judge();
      });
      if (index == _posKey && _isLiveAnalysis) {
        _live.value = _LiveEval.fromCache(entry);
      }
      _scheduleSave();
    }
    _processNextBatch();
  }

  static final RegExp _uciMove = RegExp(r'^[a-h][1-8][a-h][1-8][qrbn]?$');

  /// Stand-in evaluation for a delivered mate, where "mate 0" has no sign.
  static const double _matedCp = 10000;

  _LiveEval _toWhiteRelative(EngineInfo info, String fen) {
    final sign = _whiteToMove(fen) ? 1 : -1;
    if (info.mate == 0) {
      // The side to move is checkmated; the winner is kept in the sign of cp.
      return _LiveEval(cp: -sign * _matedCp, mate: 0, depth: info.depth);
    }
    return _LiveEval(
      cp: info.cp == null ? null : (info.cp! * sign).toDouble(),
      mate: info.mate == null ? null : info.mate! * sign,
      bestMove: info.bestMove,
      depth: info.depth,
    );
  }

  void _processNextBatch() {
    if (!mounted || !_isLiveAnalysis || !_stockfishService.isReady) return;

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

    // Lichess "from position" games carry initialFen.
    _baseFen = widget.gameData['initialFen'] ?? chess_lib.Chess().fen;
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

    final analysis = widget.gameData['analysis'];
    if (analysis is List && analysis.isNotEmpty) {
      _analysis = List.of(analysis);
      _completeMate();
      _readServerJudgments();
    }
    _judge();

    if (widget.gameData['clocks'] != null &&
        widget.gameData['clocks'] is List) {
      _clocks = widget.gameData['clocks'];
    }

    // The user sits at the bottom; White does in somebody else's game.
    final view = GameView(widget.gameData);
    _isWhiteOrientation = view.isWhite(widget.currentUsername) ||
        view.rawName('black')?.trim().toLowerCase() !=
            widget.currentUsername.trim().toLowerCase();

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
        // A new piece: promoted, or the first time the board is set up.
        t['matchedID'] = '${key}_${_pieceCount++}';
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

  bool get _whiteStarts => _whiteToMove(_baseFen);
  bool _isWhiteMove(int index) => index.isEven == _whiteStarts;

  /// Lichess sends no evaluation for a mated position; without one the last
  /// move would look like it threw the game away.
  void _completeMate() {
    final winner = widget.gameData['winner'];
    if (widget.gameData['status'] != 'mate' || winner == null) return;
    final last = _movesSan.length - 1;
    final mated = <String, dynamic>{
      'mate': 0,
      'eval': winner == 'white' ? _matedCp : -_matedCp,
    };
    if (last < 0) return;
    if (_analysis.isNotEmpty && _analysis.length == last) {
      _analysis.add(mated);
    } else if (_analysis.length > last) {
      _analysis[last] = mated;
    }
    if (_cachedAnalysis.containsKey(last)) _cachedAnalysis[last] = mated;
  }

  void _readServerJudgments() {
    for (int i = 0; i < _analysis.length; i++) {
      final item = _analysis[i];
      final judgment = item is Map ? item['judgment'] : null;
      if (judgment is! Map) continue;
      final quality = MoveQuality.values
          .asNameMap()[judgment['name'].toString().toLowerCase()];
      if (quality != null) _serverQuality[i] = quality;
    }
  }

  /// Refreshes [_quality] and [_report] after new evaluations.
  void _judge() {
    final local = judgeMoves(_cachedAnalysis, _movesSan.length,
        whiteStarts: _whiteStarts);
    _quality.clear();
    for (int i = 0; i < _movesSan.length; i++) {
      final judgedHere =
          _cachedAnalysis.containsKey(i) && _cachedAnalysis.containsKey(i - 1);
      final quality = judgedHere ? local[i] : _serverQuality[i];
      if (quality != null) _quality[i] = quality;
    }

    // One source for the whole game: the two engines do not agree closely
    // enough to be mixed.
    final endsInMate = widget.gameData['status'] == 'mate';
    GameReport? report(Map<int, dynamic> evals) =>
        buildReport(evals, _movesSan.length,
            whiteStarts: _whiteStarts, endsInMate: endsInMate);
    _report = report(_cachedAnalysis) ?? report(_analysis.asMap());
  }

  /// The move that should have been played instead of move [index].
  String? _betterMove(int index) {
    final fen = _fenAt(index - 1);
    if (fen == null) return null;
    final server = index < _analysis.length ? _analysis[index] : null;
    final best = _cachedAnalysis[index - 1]?['bestMove'] ??
        (server is Map ? server['best'] : null);
    final san = uciToSan(fen, best?.toString());
    return san == _movesSan[index] ? null : san;
  }

  /// "12. Nf3" or "12… Nf6"
  String _moveLabel(int index) {
    final ply = index + (_whiteStarts ? 0 : 1);
    return '${ply ~/ 2 + 1}${ply.isEven ? '.' : '…'} ${_movesSan[index]}';
  }

  /// Index of the next error after the current move, wrapping around.
  int? get _nextMistake {
    if (_quality.isEmpty) return null;
    final sorted = _quality.keys.toList()..sort();
    return sorted.firstWhere((i) => i > _currentMoveIndex,
        orElse: () => sorted.first);
  }

  void _toggleAutoplay() {
    if (_autoplay != null) {
      setState(_stopAutoplay);
      return;
    }
    setState(() {
      _autoplay = Timer.periodic(const Duration(milliseconds: 1200), (_) {
        if (_inVariation || _currentMoveIndex >= _movesSan.length - 1) {
          setState(_stopAutoplay);
        } else {
          _nextMove();
        }
      });
    });
    // From the end it starts over.
    if (_currentMoveIndex >= _movesSan.length - 1) {
      _goTo(-1, stop: false);
    } else {
      _nextMove();
    }
  }

  void _stopAutoplay() {
    _autoplay?.cancel();
    _autoplay = null;
  }

  Future<void> _copy(String content) async {
    await Clipboard.setData(ClipboardData(text: content));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(AppLocalizations.of(context)!.translate('copied'))));
  }

  Future<void> _openOnline(String url) async {
    bool ok;
    try {
      ok =
          await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!ok && mounted) {
      showErrorSnackBar(
          context, AppLocalizations.of(context)!.translate('open_failed'));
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
    if (!_fensReady) return;

    final piece = _chess.get(_indexToAlgebraic(index));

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

  /// Plays a move on the board as the next move of a side line. Returns
  /// false when the move was not made.
  Future<bool> _makeUserMove(int from, int to) async {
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
      final choice = await _askPromotion(_chess.turn == chess_lib.Color.WHITE);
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
      setState(() {
        final changedFrom = _variation
            .add(fen: _chess.fen, san: san, squares: (fromAlg, toAlg));
        _dropVariationAnalysis(changedFrom);
        _selectedSquare = null;
        _legalMoves = [];
        _initializeAnimatedPieces(); // Sync UI
      });

      _analyzeCurrentPosition();
    }
    return res;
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
    final rank = int.tryParse(rankChar);
    if (rank == null || rank < 1 || rank > 8 || file < 0 || file > 7) {
      return -1;
    }
    // rank 8 -> row 0. rank 1 -> row 7.
    // index = (8-rank)*8 + file
    return ((8 - rank) * 8) + file;
  }

  /// Time left on a side's clock at the current move.
  String _getClock(bool forWhite) {
    // The side's own last move up to here.
    int index = _currentMoveIndex;
    while (index >= 0 && _isWhiteMove(index) != forWhite) {
      index--;
    }
    num? centis;
    if (index >= 0) {
      // Some games end without a clock for the last move.
      while (index >= _clocks.length) {
        index -= 2;
      }
      if (index >= 0) centis = _clocks[index] as num?;
    }
    if (index < 0 && _clocks.isNotEmpty) {
      final clock = widget.gameData['clock'];
      final initial = clock is Map ? clock['initial'] : null;
      if (initial is num) {
        centis = initial * 100;
      } else {
        // Before its first move: the time left after it is close enough.
        final first = _isWhiteMove(0) == forWhite ? 0 : 1;
        if (first < _clocks.length) centis = _clocks[first] as num?;
      }
    }
    if (centis == null) return '–:–';
    final seconds = centis ~/ 100;
    String two(int n) => n.toString().padLeft(2, '0');
    final hours = seconds ~/ 3600;
    return hours > 0
        ? '$hours:${two(seconds ~/ 60 % 60)}:${two(seconds % 60)}'
        : '${seconds ~/ 60}:${two(seconds % 60)}';
  }

  void _showLiveFromCacheOrClear() {
    final cached = _cachedAnalysis[_posKey];
    _live.value = cached == null ? null : _LiveEval.fromCache(cached);
  }

  void _analyzeCurrentPosition() {
    if (!_isLiveAnalysis || !_fensReady || !_stockfishService.isReady) return;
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

  void _toggleLiveAnalysis() {
    setState(() => _isLiveAnalysis = !_isLiveAnalysis);
    if (_isLiveAnalysis) {
      _startEngine();
    } else {
      _pauseEngine();
      _live.value = null;
    }
  }

  /// Text and white share (0-1) for the evaluation bar.
  (String, double) _evalDisplay(double? cp, int? mate) {
    if (mate != null) {
      final whiteWins = mate > 0 || (mate == 0 && (cp ?? 0) > 0);
      return (mate == 0 ? '#' : 'M${mate.abs()}', whiteWins ? 1.0 : 0.0);
    }
    if (cp == null) return ('0.0', 0.5);
    final score = cp / 100.0;
    final text =
        score > 0 ? '+${score.toStringAsFixed(1)}' : score.toStringAsFixed(1);
    return (text, WinChance.fromCp(cp.round()) / 100);
  }

  String _playerName(String color) =>
      GameView(widget.gameData).name(color, AppLocalizations.of(context)!);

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
    // comes from the precomputed squares; a move just played, from history.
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
      final quality = _inVariation ? null : _quality[_currentMoveIndex];
      highlightColor = quality == null
          ? Colors.yellow.withValues(alpha: 0.25)
          : qualityColor(quality).withValues(alpha: 0.7);
    }

    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.translate('game_review')),
        actions: [
          IconButton(
            tooltip: l10n.translate('live_analysis'),
            isSelected: _isLiveAnalysis,
            onPressed: _toggleLiveAnalysis,
            style: IconButton.styleFrom(
              backgroundColor: _isLiveAnalysis
                  ? AppColors.primary.withValues(alpha: 0.18)
                  : null,
              foregroundColor:
                  _isLiveAnalysis ? AppColors.primary : AppColors.textPrimary,
            ),
            icon: const Icon(Icons.memory),
          ),
          IconButton(
            tooltip: l10n.translate('flip_board'),
            onPressed: () =>
                setState(() => _isWhiteOrientation = !_isWhiteOrientation),
            icon: const Icon(Icons.swap_vert_rounded),
          ),
          _buildMenu(l10n),
        ],
      ),
      // Everything fits on one screen: the board takes the space that the
      // fixed rows around it leave free.
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: _ScrollWhenShort(
            minHeight: 560,
            child: Column(
              children: [
                _buildResultBanner(),
                const SizedBox(height: AppSpacing.sm),
                _buildPlayerInfo(topPlayerName, topPlayerRating,
                    !_isWhiteOrientation, topClock),
                const SizedBox(height: AppSpacing.sm),
                Expanded(
                  child: LayoutBuilder(builder: (context, constraints) {
                    const barWidth = 22.0;
                    const gap = 6.0;
                    final boardSize = math.max(
                        0.0,
                        math.min(constraints.maxWidth - barWidth - gap,
                            constraints.maxHeight));
                    return Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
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
                          const SizedBox(width: gap),
                          SizedBox(
                            width: boardSize,
                            height: boardSize,
                            // Swipe to step through the moves.
                            child: GestureDetector(
                              onHorizontalDragEnd: (details) {
                                final v = details.primaryVelocity ?? 0;
                                if (v.abs() < 150) return;
                                setState(_stopAutoplay);
                                v < 0 ? _nextMove() : _prevMove();
                              },
                              child: RepaintBoundary(
                                child: _buildBoard(
                                    fromIndex, toIndex, highlightColor),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
                const SizedBox(height: AppSpacing.sm),
                _buildPlayerInfo(bottomPlayerName, bottomPlayerRating,
                    _isWhiteOrientation, bottomClock),
                const SizedBox(height: AppSpacing.sm),
                _buildAnalysis(l10n),
                const SizedBox(height: AppSpacing.sm),
                _variation.isEmpty ? _buildMoveStrip() : _buildVariationStrip(),
                const SizedBox(height: AppSpacing.sm),
                _buildControls(l10n),
                const SizedBox(height: AppSpacing.sm),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The evaluation chart, or the button that produces it.
  Widget _buildAnalysis(AppLocalizations l10n) {
    if (_analysis.isEmpty && _cachedAnalysis.isEmpty) {
      return SizedBox(
        height: 44,
        width: double.infinity,
        child: _isLiveAnalysis
            ? const Center(child: LinearProgressIndicator(minHeight: 3))
            : OutlinedButton.icon(
                onPressed: _movesSan.isEmpty ? null : _toggleLiveAnalysis,
                icon: const Icon(Icons.memory, size: 18),
                label: Text(l10n.translate('analyse_game')),
              ),
      );
    }
    final done = _cachedAnalysis.keys.where((k) => !Variation.isKey(k)).length;
    final total = _fens.length + 1;
    return SizedBox(
      width: double.infinity,
      height: 64,
      child: Stack(children: [
        Positioned.fill(
          child: EvaluationChart(
            // Engine results override the server analysis.
            analysisData: {..._analysis.asMap(), ..._cachedAnalysis},
            totalMoves: _movesSan.length,
            currentMoveIndex: _currentMoveIndex,
            onMoveSelected: _goTo,
            quality: _quality,
          ),
        ),
        // How much of the game the engine has gone through.
        if (_isLiveAnalysis && done < total)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: LinearProgressIndicator(
                value: done / total,
                minHeight: 3,
                backgroundColor: Colors.transparent),
          ),
      ]),
    );
  }

  Widget _buildMenu(AppLocalizations l10n) {
    final url = gameUrl(widget.gameData, asBlack: !_isWhiteOrientation);
    PopupMenuItem<VoidCallback> item(
            IconData icon, String label, VoidCallback action) =>
        PopupMenuItem(
          value: action,
          child: Row(children: [
            Icon(icon, size: 20, color: AppColors.textPrimary),
            const SizedBox(width: AppSpacing.md),
            Flexible(child: Text(label)),
          ]),
        );
    return PopupMenuButton<VoidCallback>(
      tooltip: l10n.translate('more_actions'),
      position: PopupMenuPosition.under,
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        if (_report != null)
          item(Icons.assessment_outlined, l10n.translate('report_title'),
              _showReport),
        item(Icons.copy_rounded, l10n.translate('copy_pgn'),
            () => _copy(buildPgn(widget.gameData, _movesSan))),
        item(Icons.grid_on_rounded, l10n.translate('copy_fen'), () {
          final fen = _fenAt(_posKey);
          if (fen != null) _copy(fen);
        }),
        if (url != null)
          item(
              Icons.open_in_new_rounded,
              l10n.translate('open_on').replaceAll('{platform}',
                  url.contains('lichess.org') ? 'Lichess' : 'Chess.com'),
              () => _openOnline(url)),
      ],
    );
  }

  /// Accuracy and errors of both players, with a way to every error.
  void _showReport() {
    final report = _report;
    if (report == null) return;
    final l10n = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    final errors = _quality.keys.toList()..sort();
    int count(bool white, MoveQuality q) => errors
        .where((i) => _isWhiteMove(i) == white && _quality[i] == q)
        .length;

    Widget cell(String value, {Color? color}) => Expanded(
          flex: 2,
          child: Text(value,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.titleSmall
                  ?.copyWith(color: color, fontFeatures: AppTheme.tabular)),
        );
    Widget row(String label, String white, String black, {Color? color}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Expanded(flex: 3, child: Text(label, style: text.bodyMedium)),
            cell(white, color: color),
            cell(black, color: color),
          ]),
        );

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        builder: (_, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xl),
          children: [
            Text(l10n.translate('report_title'), style: text.titleLarge),
            const SizedBox(height: AppSpacing.md),
            row('', _playerName('white'), _playerName('black')),
            row(
                l10n.translate('accuracy'),
                l10n.percent(report.white.accuracy / 100),
                l10n.percent(report.black.accuracy / 100),
                color: AppColors.primary),
            for (final q in MoveQuality.values.reversed)
              row('${l10n.translate('quality_${q.name}')} ${q.symbol}',
                  '${count(true, q)}', '${count(false, q)}',
                  color: qualityColor(q)),
            const Divider(height: AppSpacing.xl),
            Text(
                l10n.translate(
                    errors.isEmpty ? 'report_clean' : 'report_errors'),
                style: text.bodySmall),
            for (final i in errors)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: SizedBox(
                  width: 28,
                  child: Text(_quality[i]!.symbol,
                      style: text.titleMedium
                          ?.copyWith(color: qualityColor(_quality[i]!))),
                ),
                title: Text(_moveLabel(i), style: text.titleSmall),
                subtitle: Text(
                    [
                      l10n.translate('quality_${_quality[i]!.name}'),
                      if (_betterMove(i) case final better?)
                        l10n
                            .translate('better_was')
                            .replaceAll('{move}', better),
                    ].join(' · '),
                    style: text.bodySmall),
                onTap: () {
                  Navigator.pop(sheet);
                  _goTo(i);
                },
              ),
          ],
        ),
      ),
    );
  }

  /// Jumps to the position after move [index] of the game (-1 = start
  /// position), leaving any side line.
  void _goTo(int index, {bool stop = true}) {
    if (stop && _autoplay != null) setState(_stopAutoplay);
    if (!_fensReady || _movesSan.isEmpty) return;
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
    // Ply of the line's first move, counted from White's first.
    final firstPly = _currentMoveIndex + 1 + (_whiteStarts ? 0 : 1);
    return SizedBox(
      height: 40,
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

  /// The move the strip was last centred on.
  int? _stripIndex;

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
    // Only when the move changes: rebuilds from the running analysis must
    // not pull the strip back while the user scrolls it.
    if (_stripIndex != _currentMoveIndex) {
      _stripIndex = _currentMoveIndex;
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _scrollMoveStripToCurrent());
    }
    return SizedBox(
      height: 40,
      child: ListView.builder(
        controller: _moveStrip,
        scrollDirection: Axis.horizontal,
        itemExtent: _moveChipWidth,
        itemCount: _movesSan.length,
        itemBuilder: (context, i) {
          final selected = i == _currentMoveIndex;
          final white = _isWhiteMove(i);
          final label = white || i == 0 ? _moveLabel(i) : _movesSan[i];
          final quality = _quality[i];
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
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text.rich(
                            TextSpan(text: label, children: [
                              if (quality != null)
                                TextSpan(
                                    text: quality.symbol,
                                    style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: selected
                                            ? Colors.black
                                            : qualityColor(quality))),
                            ]),
                            maxLines: 1,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: selected
                                    ? Colors.black
                                    : white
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
    // With a side line on the board the arrows walk through it.
    final hasLine = !_variation.isEmpty;
    final atStart = !_inVariation && _currentMoveIndex < 0;
    final atEnd = hasLine
        ? !_variation.canStepForward
        : _currentMoveIndex >= _movesSan.length - 1;
    final mistake = _nextMistake;
    // Stepping by hand ends the playback.
    VoidCallback manual(VoidCallback step) => () {
          setState(_stopAutoplay);
          step();
        };
    Widget button(IconData icon, String tooltipKey, VoidCallback? onPressed,
            {Color color = AppColors.textPrimary}) =>
        Expanded(
          child: IconButton(
            onPressed: onPressed,
            tooltip: l10n.translate(tooltipKey),
            icon: Icon(icon),
            iconSize: 28,
            color: color,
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
              atStart ? null : manual(_prevMove)),
          button(
              _autoplay == null
                  ? Icons.play_arrow_rounded
                  : Icons.pause_rounded,
              _autoplay == null ? 'play' : 'pause',
              hasLine || _movesSan.isEmpty ? null : _toggleAutoplay),
          button(Icons.chevron_right_rounded, 'move_next',
              atEnd ? null : manual(_nextMove)),
          button(
              Icons.last_page_rounded,
              'move_last',
              atEnd
                  ? null
                  : hasLine
                      ? () => _goToVariationMove(_variation.length - 1)
                      : () => _goTo(_movesSan.length - 1)),
          if (mistake != null)
            button(Icons.report_gmailerrorred_rounded, 'next_mistake',
                () => _goTo(mistake),
                color: AppColors.warning),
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

  Color get _lightSquare => AppSettings.instance.board.light;
  Color get _darkSquare => AppSettings.instance.board.dark;

  /// "e4, White Knight" for screen readers.
  String _squareLabel(int index) {
    final l10n = AppLocalizations.of(context)!;
    final square = _indexToAlgebraic(index);
    final piece = _chess.get(square);
    if (piece == null) return square;
    final color = piece.color == chess_lib.Color.WHITE ? 'white' : 'black';
    return '$square, ${l10n.translate('player_$color')} '
        '${l10n.translate('piece_${piece.type.name}')}';
  }

  static final Color _legalHint = Colors.black.withValues(alpha: 0.35);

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
                }
                final legal = _legalMoves.contains(actualIndex);
                final occupied =
                    _chess.get(_indexToAlgebraic(actualIndex)) != null;

                return Semantics(
                  label: _squareLabel(actualIndex),
                  button: true,
                  selected: _selectedSquare == actualIndex,
                  child: GestureDetector(
                    onTap: () => _onSquareTap(actualIndex),
                    child: ColoredBox(
                      color: cellColor == null
                          ? baseColor
                          : Color.alphaBlend(cellColor, baseColor),
                      // Where the selected piece can go: a dot, or a ring
                      // around a piece it can take.
                      child: legal
                          ? Center(
                              child: Container(
                                width: squareSize * (occupied ? 0.94 : 0.3),
                                height: squareSize * (occupied ? 0.94 : 0.3),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: occupied ? null : _legalHint,
                                  border: occupied
                                      ? Border.all(
                                          color: _legalHint,
                                          width: squareSize * 0.08)
                                      : null,
                                ),
                              ),
                            )
                          : null,
                    ),
                  ),
                );
              },
            ),

            // Layer 2: Animated Pieces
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

            // Layer 3: Engine best move, only while live analysis is on.
            Positioned.fill(
              child: IgnorePointer(
                child: ValueListenableBuilder<_LiveEval?>(
                  valueListenable: _live,
                  builder: (context, live, _) {
                    final move = _isLiveAnalysis ? live?.bestMove : null;
                    if (move == null || !_uciMove.hasMatch(move)) {
                      return const SizedBox.shrink();
                    }
                    Offset center(String square) {
                      final (row, col) = _screenCell(_algebraicToIndex(square));
                      return Offset(
                          (col + 0.5) * squareSize, (row + 0.5) * squareSize);
                    }

                    return CustomPaint(
                      painter: _ArrowPainter(center(move.substring(0, 2)),
                          center(move.substring(2, 4)), squareSize),
                    );
                  },
                ),
              ),
            ),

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
        if (_report case final report?) ...[
          const SizedBox(width: AppSpacing.sm),
          Tooltip(
            message: AppLocalizations.of(context)!.translate('accuracy'),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: _showReport,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.gps_fixed,
                      size: 14, color: AppColors.primary),
                  const SizedBox(width: 4),
                  Text(
                      AppLocalizations.of(context)!.percent(
                          (isWhite ? report.white : report.black).accuracy /
                              100),
                      style: text.titleSmall?.copyWith(
                          color: AppColors.primary,
                          fontFeatures: AppTheme.tabular)),
                ]),
              ),
            ),
          ),
        ],
        // Correspondence games have no clock.
        if (_clocks.isNotEmpty) ...[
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

    // Under the result: the error just played, otherwise the opening.
    final opening = GameView(widget.gameData).openingName;
    final quality = _inVariation ? null : _quality[_currentMoveIndex];
    String? comment;
    if (quality != null) {
      final better = _betterMove(_currentMoveIndex);
      comment = [
        '${_moveLabel(_currentMoveIndex)}${quality.symbol} '
            '${l10n.translate('quality_${quality.name}')}',
        if (better != null)
          l10n.translate('better_was').replaceAll('{move}', better),
      ].join(' · ');
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 12),
      decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppSpacing.radiusSmall)),
      child: Column(children: [
        Row(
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
        if (opening != null || _quality.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(comment ?? opening ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight:
                        comment == null ? FontWeight.w400 : FontWeight.w600,
                    color: quality == null
                        ? AppColors.textSecondary
                        : qualityColor(quality))),
          ),
      ]),
    );
  }
}

/// A translucent arrow from one square's centre to another's.
class _ArrowPainter extends CustomPainter {
  final Offset from;
  final Offset to;
  final double squareSize;

  const _ArrowPainter(this.from, this.to, this.squareSize);

  @override
  void paint(Canvas canvas, Size size) {
    final delta = to - from;
    final direction = delta / delta.distance;
    final normal = Offset(-direction.dy, direction.dx);
    final head = squareSize * 0.38;
    final half = squareSize * 0.075;
    final neck = to - direction * head;
    final path = Path()
      ..addPolygon([
        from + normal * half,
        neck + normal * half,
        neck + normal * (head * 0.55),
        to,
        neck - normal * (head * 0.55),
        neck - normal * half,
        from - normal * half,
      ], true);
    canvas.drawPath(
        path, Paint()..color = const Color(0xFF15803D).withValues(alpha: 0.75));
  }

  @override
  bool shouldRepaint(_ArrowPainter old) =>
      old.from != from || old.to != to || old.squareSize != squareSize;
}

/// Gives [child] at least [minHeight] and scrolls when the window is shorter
/// (split screen, or a tablet that ignores the portrait lock), so the board
/// never collapses to nothing.
class _ScrollWhenShort extends StatelessWidget {
  final double minHeight;
  final Widget child;

  const _ScrollWhenShort({required this.minHeight, required this.child});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxHeight >= minHeight) return child;
      return SingleChildScrollView(
        child: SizedBox(height: minHeight, child: child),
      );
    });
  }
}
