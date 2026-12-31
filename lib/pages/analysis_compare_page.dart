import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/player_data.dart';
import '../models/piece_strength_data.dart';
import '../services/storage_service.dart';
import '../request.dart';
import '../services/api_client.dart';
import '../calculation.dart';
import '../widgets/chess_piece.dart';
import '../widgets/player_detail_sheet.dart';
import '../l10n/app_localizations.dart';
import '../services/game_repository.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import '../widgets/style_board.dart';
import '../services/device_analysis.dart';

/// Analysed Lichess games read per player. Differences between pieces only
/// stand out from chance over a couple of hundred games.
const int _defaultGames = 200;

class AnalysisComparePage extends StatefulWidget {
  /// Replaced in tests.
  final EvaluatePosition? evaluate;
  final LichessService? lichess;
  final StorageService? storage;

  const AnalysisComparePage(
      {super.key, this.lichess, this.storage, this.evaluate});

  @override
  State<AnalysisComparePage> createState() => _AnalysisComparePageState();
}

class _AnalysisComparePageState extends State<AnalysisComparePage> {
  final List<PlayerData> _players = [];
  late final StorageService _storageService =
      widget.storage ?? StorageService();
  late final LichessService _service = widget.lichess ?? LichessService();
  final ChessCalculation _chessCalculation = ChessCalculation();

  String? _loadingStatus;

  /// Share of the on-device analysis done (0-1); null for other work.
  double? _progress;
  EngineEvaluator? _engine;

  /// Key of the Chess.com account whose saved analysis was looked up.
  String? _chessComShown;
  List<PlayerData> _savedPlayers = [];
  bool _showAbsolute = false;

  /// The listed player on the board as Black, by name. White is the first
  /// one listed; without a choice the second is Black.
  String? _rivalName;

  final GameRepository _repo = GameRepository.instance;

  /// Lichess username the automatic analysis already ran for.
  String? _autoTriedFor;
  bool _savedLoaded = false;

  /// Why the automatic analysis of the connected account produced nothing:
  /// no analysed games, or a network problem that can be retried.
  AppException? _autoError;

  @override
  void initState() {
    super.initState();
    _repo.addListener(_maybeAutoLoad);
    _loadSavedPlayers().then((_) {
      _savedLoaded = true;
      _maybeAutoLoad();
    });
  }

  @override
  void dispose() {
    _repo.removeListener(_maybeAutoLoad);
    _engine?.stop();
    super.dispose();
  }

  /// Name a player is listed and saved under. Lichess names stand alone;
  /// the same name on Chess.com is a different account.
  static String _keyFor(GamePlatform platform, String username) =>
      platform == GamePlatform.lichess
          ? username
          : '$username (${platform.label})';

  bool _isListed(String key) =>
      _players.any((p) => p.username.toLowerCase() == key.toLowerCase());

  /// Chess.com has no analysis to fetch, but one made on this device earlier
  /// is shown again.
  void _maybeShowChessCom() {
    final username = _repo.of(GamePlatform.chessCom).username;
    final key =
        username == null ? null : _keyFor(GamePlatform.chessCom, username);
    if (key == _chessComShown || _loadingStatus != null) return;
    final previous = _chessComShown;
    _chessComShown = key;
    if (previous != null) {
      setState(() => _players.removeWhere((p) => p.username == previous));
    }
    final saved = _savedPlayers.where(
        (p) => p.username == key && p.version == PlayerData.currentVersion);
    if (key != null && saved.isNotEmpty) _addFromSaved(saved.first);
  }

  /// Runs the built-in engine over the newest games of a connected account
  /// and shows the result like any other player.
  Future<void> _analyzeOnDevice(GamePlatform platform,
      {PlayerData? replace}) async {
    final l10n = AppLocalizations.of(context)!;
    final username = _repo.of(platform).username;
    if (_loadingStatus != null || username == null) return;
    if (replace == null && _players.length >= 5) {
      _showError(l10n.translate('max_players_error'));
      return;
    }
    final games = DeviceAnalysis.candidates(_repo.of(platform).games);
    if (games.isEmpty) {
      _showError(l10n.translate('error_noGames'));
      return;
    }
    String status(int game) => l10n
        .translate('device_scan_progress')
        .replaceAll('{i}', '$game')
        .replaceAll('{n}', '${games.length}');
    setState(() {
      _progress = 0;
      _loadingStatus = status(1);
    });

    try {
      var evaluate = widget.evaluate;
      if (evaluate == null) {
        final engine = _engine = EngineEvaluator();
        if (!await engine.start()) {
          if (mounted && !_scanCancelled) {
            _showError(l10n.translate('engine_failed'));
          }
          return;
        }
        evaluate = engine.evaluate;
      }
      final analysed =
          await DeviceAnalysis.run(games, evaluate, onProgress: (share, game) {
        if (!mounted) return;
        setState(() {
          _progress = share;
          _loadingStatus = status(game);
        });
      });
      if (!mounted) return;
      if (analysed == null) {
        if (!_scanCancelled) {
          _showError(l10n.translate('device_scan_interrupted'));
        }
        return;
      }
      await _addResult(analysed, username,
          key: _keyFor(platform, username), replace: replace);
    } on AppException catch (e) {
      if (mounted) _showError(l10n.translate(e.l10nKey));
    } finally {
      _engine?.stop();
      _engine = null;
      _scanCancelled = false;
      if (mounted) {
        setState(() {
          _loadingStatus = null;
          _progress = null;
        });
        _maybeAutoLoad();
      }
    }
  }

  bool _scanCancelled = false;

  void _cancelScan() {
    _scanCancelled = true;
    _engine?.stop();
  }

  /// Computes the statistics of [rawGames] and lists them as [key], in place
  /// of [replace] when given.
  Future<void> _addResult(List<Map<String, dynamic>> rawGames, String username,
      {required String key, PlayerData? replace}) async {
    final processed = _chessCalculation.processGames(rawGames, username);
    if (processed.isEmpty) throw const AppException(AppErrorCode.noGames);
    setState(() {
      _loadingStatus =
          '${processed.length} ${AppLocalizations.of(context)!.translate('processing_games')}';
    });
    final result = await compute(ChessValueCalculator.calculate, processed);
    if (!mounted) return;

    final player = PlayerData(
      username: key,
      strengthData: PieceStrengthData(result.deviations,
          sampleCounts: result.sampleCounts, rating: result.rating),
      stats: result.stats,
      gameCount: processed.length,
      displayName: key,
    );
    setState(() {
      final index = replace == null ? -1 : _players.indexOf(replace);
      index < 0 ? _players.add(player) : _players[index] = player;
    });
    await _storageService.saveToFavorites(player);
    await _loadSavedPlayers();
  }

  /// A Chess.com player can be analysed again only while that account is
  /// connected: its games come from the repository.
  bool _canReanalyze(PlayerData player) {
    if (!player.username.endsWith('(${GamePlatform.chessCom.label})')) {
      return true;
    }
    final connected = _repo.of(GamePlatform.chessCom).username;
    return connected != null &&
        player.username == _keyFor(GamePlatform.chessCom, connected);
  }

  void _reanalyze(PlayerData player) {
    final chessCom = _repo.of(GamePlatform.chessCom).username;
    if (chessCom != null &&
        player.username == _keyFor(GamePlatform.chessCom, chessCom)) {
      _analyzeOnDevice(GamePlatform.chessCom, replace: player);
    } else {
      _analyzePlayer(player.username, replace: player);
    }
  }

  void _removePlayer(PlayerData player) {
    final index = _players.indexOf(player);
    setState(() => _players.remove(player));
    final l10n = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(l10n
            .translate('player_removed')
            .replaceAll('{name}', player.username)),
        // An action would otherwise keep the message until it is swiped away.
        persist: false,
        action: SnackBarAction(
          label: l10n.translate('undo'),
          onPressed: () {
            if (!mounted || _players.length >= 5) return;
            if (_isListed(player.username)) return;
            setState(
                () => _players.insert(index.clamp(0, _players.length), player));
          },
        ),
      ));
  }

  bool get _canRetryAuto =>
      _autoError != null && _autoError!.code != AppErrorCode.noGames;

  void _retryAuto() {
    // Any value that is not the username makes the next call run again.
    _autoTriedFor = '';
    _maybeAutoLoad();
  }

  /// Shows the connected Lichess account without asking for its name again:
  /// from a saved analysis when there is a recent one, otherwise by running
  /// the analysis. When the account changes or is disconnected, the player
  /// that was shown for the old account is removed.
  void _maybeAutoLoad() {
    final username = _repo.of(GamePlatform.lichess).username;
    if (!mounted || !_savedLoaded) return;
    _maybeShowChessCom();
    final key = username?.toLowerCase();
    if (_autoTriedFor == key) return;
    if (_loadingStatus != null) return; // retried when the analysis ends

    final previous = _autoTriedFor;
    _autoTriedFor = key;
    setState(() {
      _autoError = null;
      if (previous != null) {
        _players.removeWhere((p) => p.username.toLowerCase() == previous);
      }
    });
    if (username == null || _isListed(username)) return;

    final recent = _savedPlayers.where((p) =>
        p.username.toLowerCase() == key &&
        p.version == PlayerData.currentVersion &&
        DateTime.now().difference(p.timestamp) < const Duration(days: 7));
    if (recent.isNotEmpty) {
      _addFromSaved(recent.first);
    } else {
      _analyzePlayer(username, auto: true);
    }
  }

  Future<void> _loadSavedPlayers() async {
    final saved = await _storageService.getSaved();
    if (mounted) {
      setState(() {
        _savedPlayers = saved;
      });
    }
  }

  Future<void> _showAddPlayerDialog() async {
    final request = await showDialog<(String, int)>(
      context: context,
      builder: (_) => const _AddPlayerDialog(),
    );
    if (request != null) _analyzePlayer(request.$1, count: request.$2);
  }

  Future<void> _analyzePlayer(String username,
      {int count = _defaultGames,
      bool auto = false,
      PlayerData? replace}) async {
    final l10n = AppLocalizations.of(context)!;
    if (_loadingStatus != null) return; // one analysis at a time
    if (replace == null && _players.length >= 5) {
      _showError(l10n.translate('max_players_error'));
      return;
    }
    if (replace == null && _isListed(username)) {
      _showError(l10n.translate('player_exists_error'));
      return;
    }

    setState(() {
      _loadingStatus =
          "$username: ${l10n.translate('scanning_games')} ($count)...";
    });

    try {
      final rawGames = await _service.fetchGamesForAnalysis(
          username: username, count: count, onlyAnalysed: true);
      if (!mounted) return;

      await _addResult(rawGames, username, key: username, replace: replace);
      _autoError = null;
    } on AppException catch (e) {
      // An automatic run explains itself in the empty state instead of
      // interrupting with an error.
      if (auto) {
        if (mounted) setState(() => _autoError = e);
      } else if (mounted) {
        _showError(l10n.translate(e.l10nKey));
      }
    } finally {
      if (mounted) {
        setState(() => _loadingStatus = null);
        _maybeAutoLoad();
      }
    }
  }

  void _addFromSaved(PlayerData data) {
    if (_players.length >= 5) {
      _showError(AppLocalizations.of(context)!.translate('max_players_error'));
      return;
    }
    if (_isListed(data.username)) return;

    setState(() => _players.add(data));
  }

  void _showDetails(PlayerData player) => Navigator.push(context,
      MaterialPageRoute(builder: (_) => PlayerDetailSheet(player: player)));

  /// Results of an older version cannot be drawn next to new ones, so those
  /// are analysed again.
  void _openSaved(PlayerData player) {
    if (player.version == PlayerData.currentVersion) {
      _addFromSaved(player);
    } else if (_isListed(player.username)) {
      _showError(
          AppLocalizations.of(context)!.translate('player_exists_error'));
    } else if (!player.username.endsWith('(${GamePlatform.chessCom.label})')) {
      _analyzePlayer(player.username);
    } else if (_canReanalyze(player)) {
      _analyzeOnDevice(GamePlatform.chessCom);
    } else {
      _showError(AppLocalizations.of(context)!.translate('saved_outdated'));
    }
  }

  void _showSavedPlayersSheet() {
    final l10n = AppLocalizations.of(context)!;
    final dateFormat =
        DateFormat.yMMMd(Localizations.localeOf(context).toString());
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.sm),
                  child: Text(l10n.translate('saved_profiles'),
                      style: Theme.of(context).textTheme.titleLarge),
                ),
                Expanded(
                  child: _savedPlayers.isEmpty
                      ? EmptyState(
                          icon: Icons.bookmark_border_sharp,
                          title: l10n.translate('no_saved_profiles'))
                      : ListView.builder(
                          itemCount: _savedPlayers.length,
                          itemBuilder: (ctx, index) {
                            final p = _savedPlayers[index];
                            return ListTile(
                              contentPadding: const EdgeInsets.only(
                                  left: AppSpacing.xl, right: AppSpacing.sm),
                              title: Text(p.username,
                                  maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(
                                  '${l10n.translate('games_count').replaceAll('{n}', '${p.gameCount}')} · ${dateFormat.format(p.timestamp)}',
                                  style: Theme.of(context).textTheme.bodySmall),
                              onTap: () {
                                Navigator.pop(ctx);
                                _openSaved(p);
                              },
                              trailing: IconButton(
                                tooltip: l10n.translate('delete'),
                                icon: const Icon(Icons.delete_outline_sharp),
                                onPressed: () async {
                                  await _storageService.deleteFromSaved(p);
                                  await _loadSavedPlayers();
                                  setSheetState(() {});
                                },
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showError(String message) => showErrorSnackBar(context, message);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: _repo, builder: (context, _) => _buildPage(context));

  PlayerData? get _rival =>
      _players.skip(1).where((p) => p.username == _rivalName).firstOrNull ??
      _players.elementAtOrNull(1);

  Widget _buildPage(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    final busy = _loadingStatus != null;

    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      children: [
        _buildTitle(busy),
        if (busy) ...[
          LinearProgressIndicator(minHeight: 4, value: _progress),
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, AppSpacing.sm, AppSpacing.sm, AppSpacing.sm),
            child: Row(children: [
              Expanded(child: Text(_loadingStatus!, style: text.bodySmall)),
              if (_engine != null)
                TextButton(
                    onPressed: _cancelScan,
                    child: Text(l10n.translate('cancel'))),
            ]),
          ),
        ],
        if (_players.isEmpty && !busy)
          EmptyState(
            icon: Icons.person_search_sharp,
            title: l10n.translate(switch (_autoError?.code) {
              null => 'add_player_hint',
              AppErrorCode.noGames => 'piece_dna_no_analysis',
              _ => _autoError!.l10nKey,
            }),
            message: l10n.translate('only_lichess_hint'),
            actionLabel: l10n.translate(_canRetryAuto ? 'retry' : 'add_player'),
            onAction: _canRetryAuto ? _retryAuto : _showAddPlayerDialog,
          ),
        if (_players.isNotEmpty) ...[
          _buildBoard(),
          SquareTabs<bool>(
            options: [
              (false, l10n.translate('relative')),
              (true, l10n.translate('absolute')),
            ],
            selected: _showAbsolute,
            onChanged: (v) => setState(() => _showAbsolute = v),
          ),
          for (final (i, player) in _players.indexed) _buildPlayer(i, player),
        ],
        if (!busy)
          for (final p in GamePlatform.values)
            if (_repo.of(p).games.isNotEmpty &&
                !_isListed(_keyFor(p, _repo.of(p).username!)))
              _buildDeviceBand(p),
      ],
    );
  }

  /// The strongest and the weakest piece of the first player, and the ways to
  /// more players.
  Widget _buildTitle(bool busy) {
    final l10n = AppLocalizations.of(context)!;
    final player = _players.firstOrNull;
    final known = player == null
        ? const <String>[]
        : (PieceStrengthData.axisOrder
            .where((p) => !player.strengthData.isLowSample(p))
            .toList()
          ..sort((a, b) => player.strengthData
              .deviation(b)
              .compareTo(player.strengthData.deviation(a))));
    final ranked = known.length > 1;
    String named(String key, String piece) => l10n
        .translate(key)
        .replaceAll('{piece}', l10n.translate('piece_$piece'))
        .replaceAll('{name}', player!.username);

    return Container(
      color: AppColors.green,
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 8, AppSpacing.xs, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                      ranked
                          ? named('best_piece', known.first)
                          : l10n.translate('power_analysis_compare'),
                      style: AppText.display(38,
                          weight: 900, height: 1.05, color: AppColors.onGreen)),
                ),
                Text(
                    ranked
                        ? named('worst_piece', known.last)
                        : l10n.translate('piece_dna_intro'),
                    style: AppText.body(15, color: AppColors.onGreen)),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.bookmark_border_sharp),
            color: AppColors.onGreen,
            onPressed: _showSavedPlayersSheet,
            tooltip: l10n.translate('saved'),
          ),
          IconButton(
            icon: const Icon(Icons.person_add_alt_1_sharp),
            color: AppColors.onGreen,
            disabledColor: AppColors.onGreen.withValues(alpha: 0.4),
            onPressed: busy ? null : _showAddPlayerDialog,
            tooltip: l10n.translate('add_player'),
          ),
        ],
      ),
    );
  }

  /// The number behind a piece's place: a rating, or points against the
  /// player's average.
  String _valueText(PlayerData player, String piece) {
    final data = player.strengthData;
    if (_showAbsolute) return data.level(piece)?.toString() ?? '–';
    final value = data.deviation(piece);
    final text = NumberFormat('0.0', Localizations.localeOf(context).toString())
        .format(value.abs());
    return value > 0.049
        ? '+$text'
        : value < -0.049
            ? '\u2212$text'
            : text;
  }

  Widget _buildBoard() {
    final l10n = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    final white = _players.first, black = _rival;
    final shown = [white, if (black != null) black];
    List<double> places(PlayerData p) => [
          for (final v in p.strengthData.chartValues(absolute: _showAbsolute))
            v / 100
        ];
    bool low(String piece) =>
        shown.any((p) => p.strengthData.isLowSample(piece));

    // Beside each row of the board: the piece and its number(s).
    Widget label(String piece) => Expanded(
          child: MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        // "*" marks a piece with too few moves to say much.
                        '${l10n.translate('piece_$piece')}'
                        '${low(piece) ? ' *' : ''}',
                        style: AppText.display(18, height: 1.1)),
                    Text(shown.map((p) => _valueText(p, piece)).join(' · '),
                        style: AppText.body(14,
                            height: 1.15, color: AppColors.textSecondary)),
                  ],
                ),
              ),
            ),
          ),
        );

    final axis = _showAbsolute
        ? const ['300', '${PieceStrengthData.referenceRating}', '2700']
        : [
            l10n.translate('axis_weak'),
            l10n.translate('axis_average'),
            l10n.translate('axis_strong'),
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(builder: (context, constraints) {
          final labels = constraints.maxWidth * 0.2;
          final board = constraints.maxWidth - labels;
          return Column(children: [
            SizedBox(
              height: board * 5 / 8,
              child: Row(children: [
                SizedBox(
                  width: labels,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: PieceBoard.pieces.map(label).toList()),
                ),
                Expanded(
                  child: ExcludeSemantics(
                    child: PieceBoard(
                        mine: places(white),
                        theirs: black == null ? null : places(black)),
                  ),
                ),
              ]),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(labels, 5, 6, 0),
              child: Row(children: [
                for (final (i, name) in axis.indexed)
                  Expanded(
                    child: FittedLabel(name, AppText.body(13, weight: 600),
                        alignment: const [
                          Alignment.centerLeft,
                          Alignment.center,
                          Alignment.centerRight
                        ][i]),
                  ),
              ]),
            ),
          ]);
        }),
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 14),
          child: Text(
              [
                l10n.translate(_showAbsolute
                    ? 'radar_absolute_hint'
                    : 'radar_relative_hint'),
                if (PieceBoard.pieces.any(low))
                  '* ${l10n.translate('low_sample')}.',
              ].join(' '),
              style: text.bodySmall),
        ),
      ],
    );
  }

  /// Offers the built-in engine for an account without analysed games.
  Widget _buildDeviceBand(GamePlatform platform) {
    final l10n = AppLocalizations.of(context)!;
    final count = DeviceAnalysis.candidates(_repo.of(platform).games).length;
    if (count == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Band(
        title: l10n.translate('device_scan_title'),
        subtitle: '${_keyFor(platform, _repo.of(platform).username!)}. '
            '${l10n.translate('device_scan_body').replaceAll('{n}', '$count')}',
        onTap: () => _analyzeOnDevice(platform),
      ),
    );
  }

  Widget _buildPlayer(int index, PlayerData player) {
    final l10n = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    final date = DateFormat.MMMd(Localizations.localeOf(context).toString())
        .format(player.timestamp);
    final onBoard = index == 0 || identical(player, _rival);
    final rating = player.strengthData.rating;

    return Material(
      color: stripe(index),
      child: InkWell(
        onTap: !onBoard
            ? () => setState(() => _rivalName = player.username)
            : player.stats == null
                ? null
                : () => _showDetails(player),
        child: Padding(
          padding: const EdgeInsets.only(left: 10, top: 6, bottom: 6),
          child: Row(
            children: [
              SizedBox(
                width: 42,
                child: onBoard
                    ? ChessPiece('p', white: index == 0, size: 42)
                    // Not on the board; tapping puts this player there.
                    : Tooltip(
                        message: l10n.translate('compare_player'),
                        child: const Icon(Icons.swap_horiz_sharp, size: 26)),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(player.username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium),
                    Text(
                        [
                          if (_showAbsolute && rating != null)
                            '${rating.round()}',
                          l10n
                              .translate('games_count')
                              .replaceAll('{n}', '${player.gameCount}'),
                          date,
                        ].join(' · '),
                        style: text.bodySmall),
                  ],
                ),
              ),
              if (player.stats != null)
                TextButton(
                  style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(48, 48),
                      textStyle: AppText.body(15, weight: 700, color: null)
                          .copyWith(decoration: TextDecoration.underline)),
                  onPressed: () => _showDetails(player),
                  child: Text(l10n.translate('details_link')),
                ),
              IconButton(
                tooltip: l10n.translate('reanalyse'),
                onPressed: _loadingStatus != null || !_canReanalyze(player)
                    ? null
                    : () => _reanalyze(player),
                icon: const Icon(Icons.refresh_sharp, size: 22),
              ),
              IconButton(
                tooltip: l10n.translate('remove'),
                onPressed: () => _removePlayer(player),
                icon: const Icon(Icons.close_sharp, size: 22),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for a Lichess username and how many analysed games to use.
class _AddPlayerDialog extends StatefulWidget {
  const _AddPlayerDialog();

  @override
  State<_AddPlayerDialog> createState() => _AddPlayerDialogState();
}

class _AddPlayerDialogState extends State<_AddPlayerDialog> {
  final TextEditingController _user = TextEditingController();
  final TextEditingController _count =
      TextEditingController(text: '$_defaultGames');

  @override
  void dispose() {
    _user.dispose();
    _count.dispose();
    super.dispose();
  }

  void _submit() {
    final username = _user.text.trim();
    if (username.isEmpty) return;
    final count = (int.tryParse(_count.text) ?? _defaultGames).clamp(10, 250);
    Navigator.pop(context, (username, count));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final fieldStyle = Theme.of(context).textTheme.bodyLarge;

    return AlertDialog(
      title: Text(l10n.translate('add_player_lichess')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.translate('only_lichess_dialog')),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _user,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.next,
            style: fieldStyle,
            decoration:
                InputDecoration(labelText: l10n.translate('lichess_username')),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _count,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            style: fieldStyle,
            decoration:
                InputDecoration(labelText: l10n.translate('game_count_hint')),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.translate('cancel'))),
        FilledButton(onPressed: _submit, child: Text(l10n.translate('add'))),
      ],
    );
  }
}
