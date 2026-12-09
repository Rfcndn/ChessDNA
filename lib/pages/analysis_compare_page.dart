import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/player_data.dart';
import '../models/piece_strength_data.dart';
import '../services/storage_service.dart';
import '../request.dart';
import '../services/api_client.dart';
import '../calculation.dart';
import '../widgets/analysis_radar_chart.dart';
import '../widgets/player_detail_sheet.dart';
import '../l10n/app_localizations.dart';
import '../services/game_repository.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';

class AnalysisComparePage extends StatefulWidget {
  /// Replaced in tests.
  final LichessService? lichess;
  final StorageService? storage;

  const AnalysisComparePage({super.key, this.lichess, this.storage});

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
  List<PlayerData> _savedPlayers = [];
  bool _showAbsolute = false;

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
    super.dispose();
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
    if (username == null || _players.isNotEmpty) return;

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
      {int count = 50, bool auto = false}) async {
    final l10n = AppLocalizations.of(context)!;
    if (_loadingStatus != null) return; // one analysis at a time
    if (_players.length >= 5) {
      _showError(l10n.translate('max_players_error'));
      return;
    }
    if (_players
        .any((p) => p.username.toLowerCase() == username.toLowerCase())) {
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

      final processedGames = _chessCalculation.processGames(rawGames, username);
      if (processedGames.isEmpty) {
        throw const AppException(AppErrorCode.noGames);
      }

      setState(() {
        _loadingStatus =
            "${processedGames.length} ${l10n.translate('processing_games')}";
      });

      final result =
          await compute(ChessValueCalculator.calculate, processedGames);
      if (!mounted) return;

      final newPlayer = PlayerData(
        username: username,
        strengthData: PieceStrengthData(
            result.strengthValues, result.absoluteValues, result.sampleCounts),
        stats: result.stats,
        color: _getAvailableColor(),
        gameCount: processedGames.length,
        displayName: username,
      );

      setState(() => _players.add(newPlayer));
      await _storageService.saveToFavorites(newPlayer);
      await _loadSavedPlayers();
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
    if (_players
        .any((p) => p.username.toLowerCase() == data.username.toLowerCase())) {
      return;
    }

    setState(() {
      // Re-assign color to match current slot
      // We can't easily change final fields, so we copy.
      // Or just allow original color? Better to assign unique color for chart clarity.
      // PlayerData is immutable mostly. Let's create new.

      final newColor = _getAvailableColor();

      final newPlayer = PlayerData(
          username: data.username,
          strengthData: data.strengthData,
          stats: data.stats,
          color: newColor,
          gameCount: data.gameCount,
          displayName: data.displayName,
          version: data.version,
          timestamp: data.timestamp);

      _players.add(newPlayer);
    });
  }

  Color _getAvailableColor() {
    final usedColors = _players.map((p) => p.color.toARGB32()).toSet();
    final candidates = [
      Colors.cyanAccent,
      Colors.purpleAccent,
      AppColors.warning,
      AppColors.success,
      Colors.pinkAccent,
      Colors.yellowAccent,
    ];

    for (var c in candidates) {
      if (!usedColors.contains(c.toARGB32())) return c;
    }
    return Colors.white;
  }

  void _showDetails(PlayerData player) {
    showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => PlayerDetailSheet(player: player));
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
                          icon: Icons.bookmark_border_rounded,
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
                                _addFromSaved(p);
                                Navigator.pop(ctx);
                              },
                              trailing: IconButton(
                                tooltip: l10n.translate('delete'),
                                icon: const Icon(Icons.delete_outline,
                                    color: AppColors.textSecondary),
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

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(message, style: const TextStyle(color: Colors.black)),
          backgroundColor: AppColors.error),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    final busy = _loadingStatus != null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xl),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(l10n.translate('power_analysis_compare'),
                  style: text.titleMedium),
            ),
            IconButton(
              icon: const Icon(Icons.bookmark_border_rounded),
              color: AppColors.textSecondary,
              onPressed: _showSavedPlayersSheet,
              tooltip: l10n.translate('saved'),
            ),
            IconButton(
              icon: const Icon(Icons.person_add_alt_1_rounded),
              color: AppColors.primary,
              disabledColor: AppColors.textMuted,
              onPressed: busy ? null : _showAddPlayerDialog,
              tooltip: l10n.translate('add_player'),
            ),
          ],
        ),
        Text(l10n.translate('piece_dna_intro'),
            style: text.bodySmall?.copyWith(height: 1.4)),
        const SizedBox(height: AppSpacing.lg),
        if (busy) ...[
          const LinearProgressIndicator(minHeight: 3),
          const SizedBox(height: AppSpacing.sm),
          Text(_loadingStatus!, style: text.bodySmall),
          const SizedBox(height: AppSpacing.lg),
        ],
        if (_players.isEmpty && !busy)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xl),
            child: EmptyState(
              icon: Icons.radar_rounded,
              title: l10n.translate(switch (_autoError?.code) {
                null => 'add_player_hint',
                AppErrorCode.noGames => 'piece_dna_no_analysis',
                _ => _autoError!.l10nKey,
              }),
              message: l10n.translate('only_lichess_hint'),
              actionLabel:
                  l10n.translate(_canRetryAuto ? 'retry' : 'add_player'),
              onAction: _canRetryAuto ? _retryAuto : _showAddPlayerDialog,
            ),
          ),
        if (_players.isNotEmpty) ...[
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: SizedBox(
              height: 320,
              child: AnalysisRadarChart(
                players: _players,
                showAbsolute: _showAbsolute,
                onToggleChanged: (val) => setState(() => _showAbsolute = val),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          for (final player in _players) ...[
            _buildPlayerCard(player),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
      ],
    );
  }

  Widget _buildPlayerCard(PlayerData player) {
    final l10n = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    final date = DateFormat.MMMd(Localizations.localeOf(context).toString())
        .format(player.timestamp);

    return AppCard(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.sm, AppSpacing.xs, AppSpacing.sm),
      onTap: player.stats == null ? null : () => _showDetails(player),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration:
                BoxDecoration(color: player.color, shape: BoxShape.circle),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(player.username,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleSmall?.copyWith(fontSize: 15)),
                const SizedBox(height: 2),
                Text(
                    '${l10n.translate('games_count').replaceAll('{n}', '${player.gameCount}')} · $date',
                    style: text.bodySmall),
              ],
            ),
          ),
          if (player.stats != null)
            Text(l10n.translate('details_link'),
                style: text.labelLarge?.copyWith(color: AppColors.primary)),
          IconButton(
            tooltip: l10n.translate('remove'),
            onPressed: () => setState(() => _players.remove(player)),
            icon: const Icon(Icons.close_rounded,
                color: AppColors.textSecondary, size: 20),
          ),
        ],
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
  final TextEditingController _count = TextEditingController(text: '50');

  @override
  void dispose() {
    _user.dispose();
    _count.dispose();
    super.dispose();
  }

  void _submit() {
    final username = _user.text.trim();
    if (username.isEmpty) return;
    final count = (int.tryParse(_count.text) ?? 50).clamp(10, 250);
    Navigator.pop(context, (username, count));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    const fieldStyle = TextStyle(color: AppColors.textPrimary);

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
