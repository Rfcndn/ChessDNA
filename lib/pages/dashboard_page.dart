import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../dna/style_dna_service.dart';
import '../dna/style_matcher.dart';
import '../l10n/app_localizations.dart';
import '../models/game_stats.dart';
import '../models/game_view.dart';
import '../services/api_client.dart';
import '../services/game_repository.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import '../widgets/connect_dialog.dart';
import '../widgets/platform_icon.dart';
import '../widgets/style_share_card.dart';
import 'game_replay_page.dart';

/// Home tab: connected accounts with ratings, the latest game, activity of
/// the last seven days.
class DashboardPage extends StatefulWidget {
  final VoidCallback? onOpenStats;
  final VoidCallback? onOpenDna;

  const DashboardPage({super.key, this.onOpenStats, this.onOpenDna});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final GameRepository _repo = GameRepository.instance;

  AppLocalizations get _l10n => AppLocalizations.of(context)!;
  String get _locale => Localizations.localeOf(context).toString();

  // ----------------------------------------------------------------- actions

  Future<void> _syncAll() async {
    int added = 0;
    AppException? error;
    await Future.wait(GamePlatform.values
        .where((p) => _repo.of(p).isConnected)
        .map((p) async {
      try {
        // Not `added += await ...`: that reads `added` before the wait.
        final fresh = await _repo.refresh(p);
        added += fresh;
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

  Future<void> _refresh(GamePlatform platform) async {
    try {
      final added = await _repo.refresh(platform);
      if (!mounted) return;
      _showMessage(added > 0
          ? '$added ${_l10n.translate('new_games')}'
          : _l10n.translate('up_to_date'));
    } on AppException catch (e) {
      if (mounted) _showError(e);
    }
  }

  Future<void> _disconnect(GamePlatform platform) async {
    String text(String key) =>
        _l10n.translate(key).replaceAll('{platform}', platform.label);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(text('disconnect_title')),
        content: Text(text('disconnect_body')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(text('cancel'))),
          TextButton(
              style: TextButton.styleFrom(foregroundColor: AppColors.error),
              onPressed: () => Navigator.pop(context, true),
              child: Text(text('disconnect'))),
        ],
      ),
    );
    if (confirmed != true) return;
    await _repo.disconnect(platform);
    if (!mounted) return;
    _showMessage(_l10n
        .translate('account_disconnected')
        .replaceAll('{platform}', platform.label));
  }

  void _showError(AppException e) =>
      showErrorSnackBar(context, _l10n.translate(e.l10nKey));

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
              _buildAccounts(),
              if (_connectedWithGames.isNotEmpty) _buildDnaTeaser(),
              if (latest != null) ...[
                const SizedBox(height: AppSpacing.xl),
                SectionHeader(_l10n.translate('latest_game')),
                _buildLatestGameCard(latest.game, latest.platform),
              ],
              if (hasGames) ...[
                const SizedBox(height: AppSpacing.xl),
                _buildActivity(),
              ],
            ],
          ),
        );
      },
    );
  }

  List<GamePlatform> get _connectedWithGames => GamePlatform.values
      .where((p) => _repo.of(p).isConnected && _repo.of(p).games.isNotEmpty)
      .toList();

  /// Side by side, or one above the other when the cards would get too
  /// narrow for three ratings.
  Widget _buildAccounts() => LayoutBuilder(builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        if (constraints.maxWidth / scale < 310) {
          return Column(children: [
            for (final p in GamePlatform.values) ...[
              if (p != GamePlatform.values.first)
                const SizedBox(height: AppSpacing.md),
              IntrinsicHeight(child: _buildAccountCard(p)),
            ],
          ]);
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _buildAccountCard(GamePlatform.lichess)),
              const SizedBox(width: AppSpacing.md),
              Expanded(child: _buildAccountCard(GamePlatform.chessCom)),
            ],
          ),
        );
      });

  /// The playstyle in one line; leads to the DNA tab. Absent until there are
  /// enough games.
  Widget _buildDnaTeaser() {
    final text = Theme.of(context).textTheme;
    return FutureBuilder<StyleResult?>(
      future: StyleDnaService.instance.analyzeCached([
        for (final p in GamePlatform.values)
          if (_repo.of(p).isConnected)
            (username: _repo.of(p).username!, games: _repo.of(p).games),
      ]),
      builder: (context, snap) {
        final result = snap.data;
        if (result == null) return const SizedBox.shrink();
        final color = styleColors[result.style]!;
        final closest = result.matches.firstOrNull;
        return Padding(
          padding: const EdgeInsets.only(top: AppSpacing.md),
          child: AppCard(
            onTap: widget.onOpenDna,
            color: Color.alphaBlend(
                color.withValues(alpha: 0.08), AppColors.surface),
            borderColor: color.withValues(alpha: 0.4),
            child: Row(children: [
              Icon(styleIcons[result.style], color: color, size: 32),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_l10n.translate('style_your_style'),
                        style: text.bodySmall),
                    Text(_l10n.translate('style_${result.style.name}'),
                        style: text.titleMedium?.copyWith(color: color)),
                    if (closest != null)
                      Text(
                          _l10n.translate('closest_to').replaceAll('{gm}',
                              '${closest.gm.name} (${formatSimilarity(context, closest.similarity)})'),
                          style: text.bodySmall),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.textMuted),
            ]),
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
        onTap:
            state.loading ? null : () => showConnectDialog(context, platform),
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
                Text(state.profile?['username']?.toString() ?? username,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleMedium),
                const SizedBox(height: AppSpacing.md),
                _buildRatingRow(state.profile, platform),
                if (state.error != null && !state.loading)
                  InkWell(
                    onTap: () => _refresh(platform),
                    child: Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.md),
                      child: Row(children: [
                        const Icon(Icons.cloud_off,
                            size: 16, color: AppColors.warning),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(_l10n.translate('retry'),
                              style: text.bodySmall
                                  ?.copyWith(color: AppColors.warning)),
                        ),
                      ]),
                    ),
                  ),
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
              _refresh(platform);
            case 'change_account':
              showConnectDialog(context, platform);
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
    final week = Record();
    for (final d in days) {
      week
        ..wins += d.record.wins
        ..draws += d.record.draws
        ..losses += d.record.losses;
    }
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
          onTap: widget.onOpenStats,
          child: total == 0
              ? Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Text(_l10n.translate('no_recent_games'),
                      style: text.bodyMedium
                          ?.copyWith(color: AppColors.textSecondary)),
                )
              : Column(children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (int i = 0; i < days.length; i++)
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(days[i].games > 0 ? '${days[i].games}' : '',
                                  maxLines: 1,
                                  style: text.labelSmall?.copyWith(
                                      fontFeatures: AppTheme.tabular)),
                              const SizedBox(height: 4),
                              _dayBar(
                                  days[i].record,
                                  days[i].games == 0
                                      ? 3
                                      : math.max(
                                          6, barHeight * days[i].games / peak)),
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
                  const SizedBox(height: AppSpacing.md),
                  Row(children: [
                    Expanded(
                      child: Text(_l10n.record(week), style: text.bodySmall),
                    ),
                    if (widget.onOpenStats != null) ...[
                      Expanded(
                        child: Text(_l10n.translate('see_stats'),
                            textAlign: TextAlign.end,
                            style: text.labelLarge
                                ?.copyWith(color: AppColors.primary)),
                      ),
                      const Icon(Icons.chevron_right,
                          size: 18, color: AppColors.primary),
                    ],
                  ]),
                ]),
        ),
      ],
    );
  }

  /// A day's games stacked by result: wins at the bottom.
  Widget _dayBar(Record record, double height) => ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          width: 14,
          height: height,
          child: record.total == 0
              ? const ColoredBox(color: AppColors.outline)
              : Column(children: [
                  for (final (count, color) in [
                    (record.losses, AppColors.error),
                    (record.draws, AppColors.textMuted),
                    (record.wins, AppColors.success),
                  ])
                    if (count > 0)
                      Expanded(
                          flex: count,
                          child: ColoredBox(
                              color: color, child: const SizedBox.expand())),
                ]),
        ),
      );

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
}
