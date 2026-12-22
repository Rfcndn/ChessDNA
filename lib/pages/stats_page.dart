import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/game_stats.dart';
import '../models/game_view.dart';
import '../services/api_client.dart';
import '../services/game_repository.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import '../widgets/connect_prompt.dart';
import '../widgets/platform_icon.dart';
import '../widgets/record_bar.dart';
import 'game_replay_page.dart';

/// Stats tab: results, rating history and openings over the loaded games.
class StatsPage extends StatefulWidget {
  const StatsPage({super.key});

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  static const _speeds = ['all', 'bullet', 'blitz', 'rapid', 'classical'];
  static const _periods = [0, 30, 90];

  /// Openings listed before "show more".
  static const _openingsShown = 5;

  final GameRepository _repo = GameRepository.instance;

  GamePlatform? _platform;
  String _speed = 'all';

  /// Days to look back; 0 = every loaded game.
  int _days = 0;
  bool _whiteOpenings = true;
  bool _allOpenings = false;
  int _series = 0;

  List<Object?>? _cacheKey;
  GameStats _stats = GameStats();

  AppLocalizations get _l10n => AppLocalizations.of(context)!;
  TextTheme get _text => Theme.of(context).textTheme;

  /// Recomputed only when the games or a filter changed.
  GameStats _statsFor(List<GamePlatform> platforms) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final key = <Object?>[
      _speed,
      _days,
      today,
      for (final p in platforms) ...[p, _repo.of(p).games],
    ];
    final cached = _cacheKey;
    if (cached != null &&
        cached.length == key.length &&
        Iterable.generate(key.length).every(
            (i) => identical(cached[i], key[i]) || cached[i] == key[i])) {
      return _stats;
    }
    _cacheKey = key;
    return _stats = GameStats.compute(
      [
        for (final p in platforms)
          (
            source: p.name,
            username: _repo.of(p).username!,
            games: _repo.of(p).games
          ),
      ],
      speed: _speed,
      since: _days == 0 ? null : today.subtract(Duration(days: _days)),
    );
  }

  Future<void> _loadMore(List<GamePlatform> platforms) async {
    try {
      await Future.wait(platforms.where(_repo.canLoadMore).map(_repo.loadMore));
    } on AppException catch (e) {
      if (!mounted) return;
      showErrorSnackBar(context, _l10n.translate(e.l10nKey));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _repo,
      builder: (context, _) {
        final connected =
            GamePlatform.values.where((p) => _repo.of(p).isConnected).toList();
        if (connected.isEmpty) {
          return ConnectPrompt(
              icon: Icons.bar_chart_rounded,
              message: _l10n.translate('stats_connect_hint'));
        }
        final platforms =
            connected.contains(_platform) ? [_platform!] : connected;
        return Column(children: [
          GameFilterBar(
            connected: connected,
            platform: connected.contains(_platform) ? _platform : null,
            onPlatform: (p) => setState(() => _platform = p),
            speeds: _speeds,
            speed: _speed,
            onSpeed: (s) => setState(() => _speed = s),
          ),
          Expanded(child: _content(platforms)),
        ]);
      },
    );
  }

  Widget _content(List<GamePlatform> platforms) {
    final states = platforms.map(_repo.of);
    if (states.every((s) => s.games.isEmpty)) {
      if (states.any((s) => s.loading)) {
        return const Center(child: CircularProgressIndicator());
      }
      final error =
          states.map((s) => s.error).whereType<AppException>().firstOrNull;
      return EmptyState(
        icon: error == null ? Icons.inbox_outlined : Icons.cloud_off,
        title: _l10n.translate(error?.l10nKey ?? 'no_games'),
        actionLabel: _l10n.translate('retry'),
        onAction: () {
          for (final p in platforms) {
            _repo.refresh(p).catchError((_) => 0);
          }
        },
      );
    }

    final stats = _statsFor(platforms);
    const gap = SizedBox(height: AppSpacing.xl);
    return ListView(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, AppSpacing.xl),
      children: [
        _periodSelector(),
        const SizedBox(height: AppSpacing.lg),
        if (stats.overall.total == 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
            child: EmptyState(
                icon: Icons.filter_list_off,
                title: _l10n.translate('stats_no_match')),
          )
        else ...[
          _overview(stats),
          if (stats.ratings.isNotEmpty) ...[gap, _ratings(stats)],
          if (stats.whiteOpenings.isNotEmpty ||
              stats.blackOpenings.isNotEmpty) ...[gap, _openings(stats)],
          gap,
          _recordTable('stats_opponents', [
            for (final s in OpponentStrength.values)
              ('strength_${s.name}', null, stats.byStrength[s]!),
          ]),
          if (_speed == 'all' && stats.bySpeed.length > 1) ...[
            gap,
            _recordTable('stats_speeds', [
              for (final s
                  in stats.bySpeed.entries.toList()
                    ..sort((a, b) => b.value.total.compareTo(a.value.total)))
                ('speed_${s.key}', GameView.speedIcon(s.key), s.value),
            ]),
          ],
          gap,
          _recordTable('stats_day', [
            (
              'day_morning',
              Icons.wb_twilight_rounded,
              stats.byDayPart[DayPart.morning]!
            ),
            (
              'day_afternoon',
              Icons.wb_sunny_outlined,
              stats.byDayPart[DayPart.afternoon]!
            ),
            (
              'day_evening',
              Icons.nights_stay_outlined,
              stats.byDayPart[DayPart.evening]!
            ),
            (
              'day_night',
              Icons.bedtime_outlined,
              stats.byDayPart[DayPart.night]!
            ),
          ]),
          gap,
          _endings(stats),
          if (stats.bestWin != null) ...[gap, _bestWin(stats)],
        ],
        if (platforms.any(_repo.canLoadMore)) ...[
          const SizedBox(height: AppSpacing.lg),
          _loadMoreButton(platforms),
        ],
      ],
    );
  }

  Widget _loadMoreButton(List<GamePlatform> platforms) {
    final loading = platforms.any((p) => _repo.of(p).loadingMore);
    return Column(children: [
      Text(_l10n.translate('stats_loaded_hint'),
          textAlign: TextAlign.center, style: _text.bodySmall),
      TextButton.icon(
        onPressed: loading ? null : () => _loadMore(platforms),
        icon: loading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.expand_more_rounded),
        label: Text(_l10n.translate('load_older_games')),
      ),
    ]);
  }

  Widget _periodSelector() => SizedBox(
        width: double.infinity,
        child: SegmentedButton<int>(
          showSelectedIcon: false,
          segments: [
            for (final d in _periods)
              ButtonSegment(
                  value: d,
                  label: Text(
                      d == 0
                          ? _l10n.translate('period_all')
                          : _l10n
                              .translate('period_days')
                              .replaceAll('{n}', '$d'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis)),
          ],
          selected: {_days},
          onSelectionChanged: (s) => setState(() => _days = s.first),
        ),
      );

  // --------------------------------------------------------------- overview

  Widget _overview(GameStats stats) {
    final r = stats.overall;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_l10n.translate('stats_score'),
                        style: _text.bodySmall),
                    Text(_l10n.percent(r.score),
                        style: _text.headlineSmall?.copyWith(
                            fontSize: 34, fontFeatures: AppTheme.tabular)),
                  ],
                ),
              ),
              Expanded(
                  child: Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                    _l10n
                        .translate('games_count')
                        .replaceAll('{n}', '${r.total}'),
                    textAlign: TextAlign.end,
                    style: _text.bodyMedium
                        ?.copyWith(color: AppColors.textSecondary)),
              )),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          RecordBar(r, height: 10),
          const SizedBox(height: AppSpacing.sm),
          Text(_l10n.record(r), style: _text.bodySmall),
          const Divider(height: AppSpacing.xl * 1.4),
          Row(children: [
            Expanded(
                child: _colorCell('player_white', Colors.white, stats.asWhite)),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
                child: _colorCell('player_black', Colors.black, stats.asBlack)),
          ]),
          const Divider(height: AppSpacing.xl * 1.4),
          Row(children: [
            Expanded(
                child: _figure('stats_streak_now', _streakText(stats),
                    color: GameView.outcomeColor(
                        stats.currentOutcome ?? GameOutcome.draw))),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
                child: _figure(
                    'stats_streak_best', _l10n.wins(stats.longestWinStreak))),
          ]),
        ],
      ),
    );
  }

  String _streakText(GameStats stats) {
    final n = '${stats.currentStreak}';
    return _l10n
        .translate(switch (stats.currentOutcome) {
          GameOutcome.win => 'won_count',
          GameOutcome.loss => 'lost_count',
          _ => 'draw_count',
        })
        .replaceAll('{n}', n);
  }

  Widget _figure(String key, String value, {Color? color}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_l10n.translate(key), style: _text.bodySmall),
          const SizedBox(height: 2),
          Text(value, style: _text.titleMedium?.copyWith(color: color)),
        ],
      );

  Widget _colorCell(String key, Color color, Record r) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.textMuted)),
            ),
            const SizedBox(width: 6),
            Expanded(
                child: Text(_l10n.translate(key),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _text.bodySmall)),
            Text(r.total == 0 ? '–' : _l10n.percent(r.score),
                style:
                    _text.titleSmall?.copyWith(fontFeatures: AppTheme.tabular)),
          ]),
          const SizedBox(height: 6),
          RecordBar(r, height: 6),
        ],
      );

  // ---------------------------------------------------------------- ratings

  Widget _ratings(GameStats stats) {
    final index = _series < stats.ratings.length ? _series : 0;
    final series = stats.ratings[index];
    final change = series.change;
    final color = change >= 0 ? AppColors.success : AppColors.error;

    // Half the points of a long history are invisible on a phone.
    final step = math.max(1, series.points.length ~/ 150);
    final spots = [
      for (int i = 0; i < series.points.length; i++)
        if (i % step == 0 || i == series.points.length - 1)
          FlSpot(i.toDouble(), series.points[i].rating.toDouble()),
    ];
    final values = spots.map((s) => s.y);
    final low = values.reduce(math.min), high = values.reduce(math.max);
    final pad = math.max(10.0, (high - low) * 0.12);
    final locale = Localizations.localeOf(context).toString();
    final date = DateFormat.yMMMd(locale);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(_l10n.translate('stats_rating')),
        if (stats.ratings.length > 1)
          SizedBox(
            height: AppChip.rowHeight,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (int i = 0; i < stats.ratings.length; i++)
                AppChip(
                  selected: i == index,
                  label: GameView.speedLabel(stats.ratings[i].speed, _l10n),
                  leading: PlatformIcon(
                      GamePlatform.values.byName(stats.ratings[i].source),
                      size: 15,
                      color: i == index ? Colors.black : null),
                  onTap: () => setState(() => _series = i),
                ),
            ]),
          ),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text('${series.points.last.rating}',
                      style: _text.headlineSmall
                          ?.copyWith(fontFeatures: AppTheme.tabular)),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(change > 0 ? '+$change' : '$change',
                        style: _text.titleSmall?.copyWith(
                            color:
                                change == 0 ? AppColors.textSecondary : color)),
                  ),
                  Expanded(
                    child: Text(
                        '${_l10n.translate('stats_peak')} ${series.peak}',
                        textAlign: TextAlign.end,
                        style: _text.bodySmall),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              SizedBox(
                height: 130,
                child: LineChart(
                  LineChartData(
                    minY: low - pad,
                    maxY: high + pad,
                    gridData: const FlGridData(show: false),
                    borderData: FlBorderData(show: false),
                    titlesData: const FlTitlesData(show: false),
                    lineTouchData: LineTouchData(
                      touchTooltipData: LineTouchTooltipData(
                        fitInsideHorizontally: true,
                        fitInsideVertically: true,
                        getTooltipColor: (_) => AppColors.background,
                        getTooltipItems: (touched) => [
                          for (final t in touched)
                            LineTooltipItem(
                              '${t.y.round()}\n',
                              const TextStyle(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w700),
                              children: [
                                TextSpan(
                                    text: date.format(
                                        series.points[t.x.round()].time),
                                    style: const TextStyle(
                                        color: AppColors.textSecondary,
                                        fontWeight: FontWeight.w400,
                                        fontSize: 12)),
                              ],
                            ),
                        ],
                      ),
                    ),
                    lineBarsData: [
                      LineChartBarData(
                        spots: spots,
                        color: AppColors.primary,
                        barWidth: 2,
                        dotData: const FlDotData(show: false),
                        belowBarData: BarAreaData(
                          show: true,
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              AppColors.primary.withValues(alpha: 0.25),
                              AppColors.primary.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  duration: Duration.zero,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(children: [
                Expanded(
                    child: Text(date.format(series.points.first.time),
                        style: _text.labelSmall)),
                Expanded(
                  child: Text(date.format(series.points.last.time),
                      textAlign: TextAlign.end, style: _text.labelSmall),
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }

  // --------------------------------------------------------------- openings

  Widget _openings(GameStats stats) {
    final all = _whiteOpenings ? stats.whiteOpenings : stats.blackOpenings;
    final shown = _allOpenings ? all : all.take(_openingsShown).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(_l10n.translate('stats_openings')),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                  value: true,
                  label: Text(_l10n.translate('stats_as_white'),
                      maxLines: 1, overflow: TextOverflow.ellipsis)),
              ButtonSegment(
                  value: false,
                  label: Text(_l10n.translate('stats_as_black'),
                      maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
            selected: {_whiteOpenings},
            onSelectionChanged: (s) => setState(() {
              _whiteOpenings = s.first;
              _allOpenings = false;
            }),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppCard(
          child: Column(children: [
            if (shown.isEmpty)
              Text(_l10n.translate('no_games'), style: _text.bodySmall),
            for (final o in shown)
              _recordRow(o.name, null, o.record, first: o == shown.first),
            if (all.length > _openingsShown)
              TextButton(
                onPressed: () => setState(() => _allOpenings = !_allOpenings),
                child: Text(_allOpenings
                    ? _l10n.translate('show_less')
                    : '${_l10n.translate('show_all')} (${all.length})'),
              ),
          ]),
        ),
      ],
    );
  }

  // ------------------------------------------------------------------ tables

  Widget _recordTable(String titleKey, List<(String, IconData?, Record)> rows) {
    final used = rows.where((r) => r.$3.total > 0).toList();
    if (used.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(_l10n.translate(titleKey)),
        AppCard(
          child: Column(children: [
            for (final (key, icon, record) in used)
              _recordRow(_l10n.translate(key), icon, record,
                  first: key == used.first.$1),
          ]),
        ),
      ],
    );
  }

  Widget _recordRow(String label, IconData? icon, Record record,
      {required bool first}) {
    return Padding(
      padding: EdgeInsets.only(top: first ? 0 : AppSpacing.lg),
      child: Column(children: [
        Row(children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: AppColors.textSecondary),
            const SizedBox(width: AppSpacing.sm),
          ],
          Expanded(
              flex: 2,
              child: Text(label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: _text.titleSmall)),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
                _l10n
                    .translate('games_count')
                    .replaceAll('{n}', '${record.total}'),
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _text.bodySmall),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 52),
            child: Text(_l10n.percent(record.score),
                textAlign: TextAlign.end,
                maxLines: 1,
                style:
                    _text.titleSmall?.copyWith(fontFeatures: AppTheme.tabular)),
          ),
        ]),
        const SizedBox(height: 6),
        RecordBar(record, height: 6),
      ]),
    );
  }

  Widget _endings(GameStats stats) {
    Widget column(String titleKey, Map<GameEnding, int> endings, Color color) {
      final total = endings.values.fold<int>(0, (a, b) => a + b);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_l10n.translate(titleKey),
              style: _text.titleSmall?.copyWith(color: color)),
          const SizedBox(height: AppSpacing.sm),
          for (final e in GameEnding.values)
            if ((endings[e] ?? 0) > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  Expanded(
                      child: Text(_l10n.translate('ending_${e.name}'),
                          style: _text.bodySmall)),
                  Text(_l10n.percent(endings[e]! / total),
                      style: _text.titleSmall
                          ?.copyWith(fontFeatures: AppTheme.tabular)),
                ]),
              ),
          if (total == 0) Text('–', style: _text.bodySmall),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(_l10n.translate('stats_endings')),
        AppCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                  child: column(
                      'ending_wins', stats.winEndings, AppColors.success)),
              const SizedBox(width: AppSpacing.xl),
              Expanded(
                  child: column(
                      'ending_losses', stats.lossEndings, AppColors.error)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bestWin(GameStats stats) {
    final best = stats.bestWin!;
    final platform = GamePlatform.values.byName(best.source);
    final username = _repo.of(platform).username!;
    final view = GameView(best.game);
    final opponent = view.isWhite(username) ? 'black' : 'white';
    final locale = Localizations.localeOf(context).toString();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(_l10n.translate('stats_best_win')),
        AppCard(
          onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => GameReplayPage(
                      gameData: best.game, currentUsername: username))),
          child: Row(children: [
            const Icon(Icons.emoji_events_outlined,
                color: AppColors.warning, size: 28),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(view.name(opponent, _l10n),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _text.titleMedium),
                  const SizedBox(height: 2),
                  Text(
                      '${GameView.speedLabel(view.speed, _l10n)} · '
                      '${DateFormat.yMMMd(locale).format(view.createdAt)}',
                      style: _text.bodySmall),
                ],
              ),
            ),
            Text('${best.rating}',
                style:
                    _text.titleLarge?.copyWith(fontFeatures: AppTheme.tabular)),
            const Icon(Icons.chevron_right, color: AppColors.textMuted),
          ]),
        ),
      ],
    );
  }
}
