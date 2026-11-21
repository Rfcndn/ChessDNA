import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/game_view.dart';
import '../request.dart';
import '../services/api_client.dart';
import '../services/game_repository.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import '../widgets/connect_dialog.dart';
import '../widgets/platform_icon.dart';
import 'game_replay_page.dart';

/// Home tab: connected accounts with ratings, the latest game, activity of
/// the last seven days and the daily puzzle.
class DashboardPage extends StatefulWidget {
  /// Source of the daily puzzle; replaced in tests.
  final LichessService? lichess;

  const DashboardPage({super.key, this.lichess});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final GameRepository _repo = GameRepository.instance;
  late final LichessService _lichess = widget.lichess ?? LichessService();

  Map<String, dynamic>? _dailyPuzzle;

  AppLocalizations get _l10n => AppLocalizations.of(context)!;
  String get _locale => Localizations.localeOf(context).toString();

  @override
  void initState() {
    super.initState();
    _fetchDailyPuzzle();
  }

  Future<void> _fetchDailyPuzzle() async {
    final puzzle = await _lichess.fetchDailyPuzzle();
    // Only keep a puzzle that has the parts the card and the board need.
    if (mounted &&
        puzzle != null &&
        puzzle['puzzle'] is Map &&
        puzzle['game'] is Map) {
      setState(() => _dailyPuzzle = puzzle);
    }
  }

  // ----------------------------------------------------------------- actions

  Future<void> _syncAll() async {
    if (_dailyPuzzle == null) _fetchDailyPuzzle();
    int added = 0;
    AppException? error;
    await Future.wait(GamePlatform.values
        .where((p) => _repo.of(p).isConnected)
        .map((p) async {
      try {
        added += await _repo.refresh(p);
      } on AppException catch (e) {
        error = e;
      }
    }));
    if (!mounted || !_repo.hasAnyAccount) return;
    if (error != null) {
      _showError(error!);
    } else {
      _showMessage(added > 0
          ? '$added ${_l10n.translate('new_games')}'
          : _l10n.translate('up_to_date'));
    }
  }

  Future<void> _disconnect(GamePlatform platform) async {
    await _repo.disconnect(platform);
    if (!mounted) return;
    _showMessage(_l10n
        .translate('account_disconnected')
        .replaceAll('{platform}', platform.label));
  }

  Future<void> _showConnectDialog(GamePlatform platform) => showDialog<void>(
        context: context,
        builder: (_) => ConnectDialog(
          platform: platform,
          onConnect: (username, onValidated) async {
            bool validated = false;
            try {
              await _repo.connect(platform, username, onValidated: () {
                validated = true;
                onValidated();
              });
            } on AppException catch (e) {
              // Before validation the dialog shows the error itself; after
              // it the dialog is gone, so report it here.
              if (!validated) rethrow;
              if (mounted) _showError(e);
            }
          },
        ),
      );

  void _showError(AppException e) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_l10n.translate(e.l10nKey),
            style: const TextStyle(color: Colors.black)),
        backgroundColor: AppColors.error));
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _openGame(Map<String, dynamic> game, String username) {
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) =>
                GameReplayPage(gameData: game, currentUsername: username)));
  }

  // ---------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _repo,
      builder: (context, _) {
        final latest = _repo.latestGame;
        final hasGames =
            GamePlatform.values.any((p) => _repo.of(p).games.isNotEmpty);

        return RefreshIndicator(
          color: AppColors.primary,
          backgroundColor: AppColors.surfaceHigh,
          onRefresh: _syncAll,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.xl),
            children: [
              if (!_repo.hasAnyAccount) ...[
                _buildWelcome(),
                const SizedBox(height: AppSpacing.xl),
              ],
              SectionHeader(_l10n.translate('accounts_scores')),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _buildAccountCard(GamePlatform.lichess)),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(child: _buildAccountCard(GamePlatform.chessCom)),
                  ],
                ),
              ),
              if (latest != null) ...[
                const SizedBox(height: AppSpacing.xl),
                SectionHeader(_l10n.translate('latest_game')),
                _buildLatestGameCard(latest.game, latest.platform),
              ],
              if (hasGames) ...[
                const SizedBox(height: AppSpacing.xl),
                _buildActivity(),
              ],
              if (_dailyPuzzle != null) ...[
                const SizedBox(height: AppSpacing.xl),
                _buildDailyPuzzleCard(),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildWelcome() {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.sm),
        Text(_l10n.translate('welcome_title'), style: text.headlineSmall),
        const SizedBox(height: AppSpacing.sm),
        Text(_l10n.translate('welcome_body'),
            style: text.bodyLarge
                ?.copyWith(color: AppColors.textSecondary, height: 1.4)),
      ],
    );
  }

  // --------------------------------------------------------------- accounts

  Widget _buildAccountCard(GamePlatform platform) {
    final state = _repo.of(platform);
    final username = state.username;
    final text = Theme.of(context).textTheme;

    if (username == null) {
      return AppCard(
        onTap: state.loading ? null : () => _showConnectDialog(platform),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              PlatformIcon(platform, size: 22, color: AppColors.textSecondary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(platform.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleSmall),
              ),
            ]),
            const SizedBox(height: AppSpacing.lg),
            const Spacer(),
            if (state.loading)
              const LinearProgressIndicator(minHeight: 2)
            else
              Row(children: [
                const Icon(Icons.add_circle_outline,
                    size: 18, color: AppColors.primary),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(_l10n.translate('connect'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          text.labelLarge?.copyWith(color: AppColors.primary)),
                ),
              ]),
          ],
        ),
      );
    }

    return AppCard(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.md, AppSpacing.xs, AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            PlatformIcon(platform, size: 22),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(platform.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall),
            ),
            if (state.loading)
              const Padding(
                padding: EdgeInsets.all(14),
                child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else
              _accountMenu(platform),
          ]),
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(username,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleMedium),
                const SizedBox(height: AppSpacing.md),
                _buildRatingRow(state.profile, platform),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _accountMenu(GamePlatform platform) {
    PopupMenuItem<String> item(String value, IconData icon,
            [Color color = AppColors.textPrimary]) =>
        PopupMenuItem(
          value: value,
          child: Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: AppSpacing.md),
              Text(_l10n.translate(value), style: TextStyle(color: color)),
            ],
          ),
        );

    return SizedBox(
      width: 44,
      height: 44,
      child: PopupMenuButton<String>(
        padding: EdgeInsets.zero,
        position: PopupMenuPosition.under,
        icon: const Icon(Icons.more_vert,
            color: AppColors.textSecondary, size: 20),
        onSelected: (value) {
          switch (value) {
            case 'refresh':
              _repo.refresh(platform).catchError((Object e) {
                if (e is AppException && mounted) _showError(e);
                return 0;
              });
            case 'change_account':
              _showConnectDialog(platform);
            case 'disconnect':
              _disconnect(platform);
          }
        },
        itemBuilder: (context) => [
          item('refresh', Icons.refresh),
          item('change_account', Icons.swap_horiz),
          const PopupMenuDivider(),
          item('disconnect', Icons.link_off, AppColors.error),
        ],
      ),
    );
  }

  Widget _buildRatingRow(Map<String, dynamic>? stats, GamePlatform platform) {
    int? rating(String speed) {
      if (platform == GamePlatform.lichess) {
        final perf = stats?['perfs']?[speed];
        // Lichess reports a default 1500 for time controls never played.
        if (perf is! Map || (perf['games'] as num? ?? 0) == 0) return null;
        return (perf['rating'] as num?)?.toInt();
      }
      return (stats?['chess_$speed']?['last']?['rating'] as num?)?.toInt();
    }

    return Row(
      children: [
        for (final speed in const ['bullet', 'blitz', 'rapid'])
          Expanded(child: _ratingCell(speed, rating(speed))),
      ],
    );
  }

  Widget _ratingCell(String speed, int? rating) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(rating?.toString() ?? '–',
                maxLines: 1,
                style: text.titleMedium?.copyWith(
                    fontFeatures: AppTheme.tabular,
                    color: rating == null ? AppColors.textMuted : null)),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(GameView.speedLabel(speed, _l10n),
                maxLines: 1, style: text.labelSmall),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ latest game

  Widget _buildLatestGameCard(
      Map<String, dynamic> game, GamePlatform platform) {
    final text = Theme.of(context).textTheme;
    final view = GameView(game);
    final username = _repo.of(platform).username ?? '';
    final opponentColor = view.isWhite(username) ? 'black' : 'white';
    final opponentRating = view.rating(opponentColor);
    final outcome = view.outcome(username);
    final meta = [
      GameView.speedLabel(view.speed, _l10n),
      if (opponentRating != null) '$opponentRating',
      DateFormat.MMMd(_locale).format(view.createdAt),
    ].join(' · ');

    return AppCard(
      onTap: () => _openGame(game, username),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.primary.withValues(alpha: 0.14)),
            child: const Icon(Icons.play_arrow_rounded,
                color: AppColors.primary, size: 28),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(view.name(opponentColor, _l10n),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleMedium),
                const SizedBox(height: 2),
                Row(children: [
                  PlatformIcon(platform, size: 13),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall),
                  ),
                ]),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          OutcomeBadge(
              outcome: outcome, label: GameView.outcomeLabel(outcome, _l10n)),
        ],
      ),
    );
  }

  // --------------------------------------------------------------- activity

  Widget _buildActivity() {
    final text = Theme.of(context).textTheme;
    final days = _repo.weeklyActivity;
    final total = days.fold<int>(0, (sum, d) => sum + d.games);
    final seconds = days.fold<int>(0, (sum, d) => sum + d.seconds);
    final peak = days.fold<int>(1, (m, d) => math.max(m, d.games));
    final dayFormat = DateFormat.E(_locale);
    const barHeight = 72.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          _l10n.translate('weekly_activity'),
          trailing: total == 0
              ? null
              : Text(
                  '${_l10n.translate('games_count').replaceAll('{n}', '$total')} · ${_formatDuration(seconds)}',
                  style: text.bodySmall),
        ),
        AppCard(
          child: total == 0
              ? Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Text(_l10n.translate('no_recent_games'),
                      style: text.bodyMedium
                          ?.copyWith(color: AppColors.textSecondary)),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (int i = 0; i < days.length; i++)
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(days[i].games > 0 ? '${days[i].games}' : '',
                                maxLines: 1,
                                style: text.labelSmall
                                    ?.copyWith(fontFeatures: AppTheme.tabular)),
                            const SizedBox(height: 4),
                            Container(
                              width: 14,
                              height: days[i].games == 0
                                  ? 3
                                  : math.max(
                                      6, barHeight * days[i].games / peak),
                              decoration: BoxDecoration(
                                color: days[i].games > 0
                                    ? AppColors.primary
                                    : AppColors.outline,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(dayFormat.format(days[i].day),
                                  maxLines: 1,
                                  style: text.labelSmall?.copyWith(
                                      // Today stands out.
                                      color: i == days.length - 1
                                          ? AppColors.textPrimary
                                          : null)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  String _formatDuration(int seconds) {
    final mins = seconds ~/ 60;
    final hours = mins ~/ 60;
    return hours > 0
        ? _l10n
            .translate('duration_hm')
            .replaceAll('{h}', '$hours')
            .replaceAll('{m}', '${mins % 60}')
        : _l10n.translate('duration_m').replaceAll('{m}', '$mins');
  }

  // ----------------------------------------------------------- daily puzzle

  Widget _buildDailyPuzzleCard() {
    final text = Theme.of(context).textTheme;
    final Map puzzle = _dailyPuzzle!['puzzle'];
    final Map game = _dailyPuzzle!['game'];
    final rating = puzzle['rating'];
    // Known themes are translated; unknown ones are dropped rather than
    // shown as raw identifiers.
    final themes = (puzzle['themes'] as List? ?? const [])
        .map((t) {
          final key = 'theme_$t';
          final label = _l10n.translate(key);
          return label == key ? null : label;
        })
        .whereType<String>()
        .take(2)
        .join(', ');
    final subtitle = [
      if (rating != null) '${_l10n.translate('rating')} $rating',
      if (themes.isNotEmpty) themes,
    ].join(' · ');

    return AppCard(
      onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => GameReplayPage(
                    gameData: {
                      'id': puzzle['id'],
                      'moves': game['pgn'],
                      'initialPly': puzzle['initialPly'],
                      'solution': puzzle['solution'],
                      'startFen': game['fen'],
                      'players': {
                        'white': {
                          'user': {'name': _l10n.translate('daily_puzzle')}
                        },
                        'black': {
                          'user': const {'name': 'Lichess'},
                          'rating': rating
                        }
                      }
                    },
                    currentUsername: _l10n.translate('daily_puzzle'),
                  ))),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.warning.withValues(alpha: 0.14)),
            child: const Icon(Icons.extension_rounded,
                color: AppColors.warning, size: 24),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_l10n.translate('daily_puzzle'), style: text.titleMedium),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall),
                ],
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.textSecondary),
        ],
      ),
    );
  }
}
