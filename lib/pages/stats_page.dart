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
import '../widgets/chess_piece.dart';
import '../widgets/connect_prompt.dart';
import '../widgets/record_bar.dart';
import 'game_replay_page.dart';

/// Stats tab: results, rating history and openings over the loaded games.
class StatsPage extends StatefulWidget {
  const StatsPage({super.key});

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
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
          return ConnectPrompt(message: _l10n.translate('stats_connect_hint'));
        }
        final platforms =
            connected.contains(_platform) ? [_platform!] : connected;
        return Column(children: [
          GameFilterBar(
            connected: connected,
            platform: connected.contains(_platform) ? _platform : null,
            onPlatform: (p) => setState(() => _platform = p),
            speed: _speed,
            onSpeed: (s) => setState(() => _speed = s),
            more: [
              MenuCell<int>(
                tooltip: _l10n.translate('stats_period'),
                options: [
                  for (final d in _periods)
                    (
                      d,
                      d == 0
                          ? _l10n.translate('period_all')
                          : _l10n
                              .translate('period_days')
                              .replaceAll('{n}', '$d')
                    ),
                ],
                selected: _days,
                onChanged: (d) => setState(() => _days = d),
              ),
            ],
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
    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      children: [
        if (stats.overall.total == 0)
          EmptyState(
              icon: Icons.filter_list_off_sharp,
              title: _l10n.translate('stats_no_match'))
        else ...[
          _overview(stats),
          if (stats.ratings.isNotEmpty) _ratings(stats),
          if (stats.whiteOpenings.isNotEmpty || stats.blackOpenings.isNotEmpty)
            _openings(stats),
          SectionHeader(_l10n.translate('stats_opponents')),
          for (final (i, s) in OpponentStrength.values
              .where((s) => stats.byStrength[s]!.total > 0)
              .indexed)
            _recordRow(
                i, _l10n.translate('strength_${s.name}'), stats.byStrength[s]!),
          if (_speed == 'all' && stats.bySpeed.length > 1) ...[
            SectionHeader(_l10n.translate('stats_speeds')),
            _recordSquares([
              for (final s
                  in stats.bySpeed.entries.toList()
                    ..sort((a, b) => b.value.total.compareTo(a.value.total)))
                (GameView.speedLabel(s.key, _l10n), null, s.value),
            ], darkFirst: false),
          ],
          SectionHeader(_l10n.translate('stats_day')),
          _recordSquares([
            for (final part in DayPart.values)
              (
                _l10n.translate('part_${part.name}'),
                _l10n.translate('day_${part.name}'),
                stats.byDayPart[part]!
              ),
          ], darkFirst: true),
          _endings(stats),
          if (stats.bestWin != null) _bestWin(stats),
        ],
        if (platforms.any(_repo.canLoadMore)) _loadMoreButton(platforms),
      ],
    );
  }

  Widget _loadMoreButton(List<GamePlatform> platforms) {
    final loading = platforms.any((p) => _repo.of(p).loadingMore);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 0),
      child: Column(children: [
        Text(_l10n.translate('stats_loaded_hint'),
            textAlign: TextAlign.center, style: _text.bodySmall),
        TextButton.icon(
          onPressed: loading ? null : () => _loadMore(platforms),
          icon: loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.expand_more_sharp),
          label: Text(_l10n.translate('load_older_games')),
        ),
      ]),
    );
  }

  String _games(int n) =>
      _l10n.translate('games_count').replaceAll('{n}', '$n');

  // --------------------------------------------------------------- overview

  Widget _overview(GameStats stats) {
    final r = stats.overall;
    // Tournament style: a draw is half a point.
    final whole = r.wins + r.draws ~/ 2;
    final points = r.draws.isEven
        ? '$whole'
        : whole == 0
            ? '½'
            : '$whole½';
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              flex: 5,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(_l10n.percent(r.score),
                    style: AppText.display(88, weight: 900, height: 1)),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              flex: 4,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                        _l10n
                            .translate('points_of')
                            .replaceAll('{points}', points)
                            .replaceAll('{n}', '${r.total}'),
                        textAlign: TextAlign.end,
                        style: AppText.display(25)),
                    Text(_l10n.translate('draw_half'),
                        textAlign: TextAlign.end, style: _text.bodySmall),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      RecordBar(r, height: 46, numbers: true),
      ExcludeSemantics(
        child: Padding(
          padding:
              const EdgeInsets.fromLTRB(AppSpacing.lg, 6, AppSpacing.lg, 14),
          child: Row(children: [
            for (final (i, (key, color)) in const [
              ('wins', AppColors.success),
              ('draws', AppColors.drawn),
              ('losses', AppColors.error)
            ].indexed)
              Expanded(
                child: Row(
                  mainAxisAlignment: const [
                    MainAxisAlignment.start,
                    MainAxisAlignment.center,
                    MainAxisAlignment.end
                  ][i],
                  children: [
                    Container(width: 10, height: 10, color: color),
                    const SizedBox(width: 6),
                    Flexible(
                      child: FittedLabel(_l10n.translate(key), _text.bodySmall),
                    ),
                  ],
                ),
              ),
          ]),
        ),
      ),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: _colorCell(true, stats.asWhite)),
          Expanded(child: _colorCell(false, stats.asBlack)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 14, AppSpacing.lg, 0),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _figure('stats_streak_now', _streakText(stats))),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
              child: _figure(
                  'stats_streak_best', _l10n.wins(stats.longestWinStreak))),
        ]),
      ),
    ]);
  }

  String _streakText(GameStats stats) => _l10n
      .translate(switch (stats.currentOutcome) {
        GameOutcome.win => 'won_count',
        GameOutcome.loss => 'lost_count',
        _ => 'draw_count',
      })
      .replaceAll('{n}', '${stats.currentStreak}');

  Widget _figure(String key, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: AppText.display(25)),
          Text(_l10n.translate(key), style: _text.bodySmall),
        ],
      );

  Widget _colorCell(bool white, Record r) {
    final color = white ? AppColors.textPrimary : AppColors.onGreen;
    return Container(
      color: white ? AppColors.cream : AppColors.greenLight,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
      child: Row(children: [
        ChessPiece('k', white: white, size: 62),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(r.total == 0 ? '–' : _l10n.percent(r.score),
                    style: AppText.display(38, height: 1, color: color)),
              ),
              FittedLabel(
                  _l10n.translate(white ? 'stats_as_white' : 'stats_as_black'),
                  AppText.body(15, weight: 600, color: color)),
            ],
          ),
        ),
      ]),
    );
  }

  // ---------------------------------------------------------------- ratings

  Widget _ratings(GameStats stats) {
    final index = _series < stats.ratings.length ? _series : 0;
    final series = stats.ratings[index];
    final change = series.change;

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
    final names = [
      for (final (i, r) in stats.ratings.indexed)
        (
          i,
          '${GamePlatform.values.byName(r.source).label} '
              '${GameView.speedLabel(r.speed, _l10n)}'
        ),
    ];
    void choose(int i) => setState(() => _series = i);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          _l10n.translate('stats_rating'),
          trailing: names.length == 1
              ? Text(names.single.$2,
                  textAlign: TextAlign.end, style: _text.bodySmall)
              : null,
        ),
        // More than three do not fit next to each other.
        if (names.length > 3)
          FilterRow([
            MenuCell<int>(
                tooltip: _l10n.translate('stats_rating'),
                options: names,
                selected: index,
                onChanged: choose)
          ])
        else if (names.length > 1)
          SquareTabs<int>(options: names, selected: index, onChanged: choose),
        Container(
          color: AppColors.cream,
          padding:
              const EdgeInsets.fromLTRB(AppSpacing.lg, 10, AppSpacing.lg, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('${series.points.last.rating}', style: AppText.display(38)),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                    change > 0
                        ? '+$change'
                        : change < 0
                            ? '\u2212${-change}'
                            : '0',
                    style: AppText.body(17,
                        weight: 700,
                        color: change < 0
                            ? AppColors.error
                            : AppColors.textPrimary)),
              ),
              Expanded(
                flex: 2,
                child: Text('${_l10n.translate('stats_peak')} ${series.peak}',
                    textAlign: TextAlign.end, style: _text.bodySmall),
              ),
            ],
          ),
        ),
        AspectRatio(
          aspectRatio: 2,
          child: CustomPaint(
            painter: const SquaresPainter(rows: 4, dark: AppColors.creamDark),
            child: LineChart(
              LineChartData(
                minY: low - pad,
                maxY: high + pad,
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                titlesData: const FlTitlesData(show: false),
                // Room for the mark at the end of the line.
                maxX: spots.last.x + math.max(1, spots.last.x) * 0.03,
                lineTouchData: LineTouchData(
                  getTouchedSpotIndicator: (_, indexes) => [
                    for (final _ in indexes)
                      const TouchedSpotIndicatorData(
                        FlLine(color: AppColors.textPrimary, strokeWidth: 1),
                        FlDotData(show: false),
                      ),
                  ],
                  touchTooltipData: LineTouchTooltipData(
                    fitInsideHorizontally: true,
                    fitInsideVertically: true,
                    tooltipRoundedRadius: 0,
                    getTooltipColor: (_) => AppColors.textPrimary,
                    getTooltipItems: (touched) => [
                      for (final t in touched)
                        LineTooltipItem(
                          '${t.y.round()}\n',
                          AppText.display(20, color: Colors.white),
                          children: [
                            TextSpan(
                                text: date
                                    .format(series.points[t.x.round()].time),
                                style: AppText.body(13, color: Colors.white)),
                          ],
                        ),
                    ],
                  ),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    color: AppColors.green,
                    barWidth: 3,
                    dotData: FlDotData(
                      checkToShowDot: (spot, bar) => spot == bar.spots.last,
                      getDotPainter: (_, __, ___, ____) => FlDotSquarePainter(
                          size: 12,
                          color: AppColors.yellow,
                          strokeWidth: 2,
                          strokeColor: AppColors.textPrimary),
                    ),
                  ),
                ],
              ),
              duration: Duration.zero,
            ),
          ),
        ),
        Padding(
          padding:
              const EdgeInsets.fromLTRB(AppSpacing.lg, 6, AppSpacing.lg, 0),
          child: Row(children: [
            Expanded(
                child: Text(date.format(series.points.first.time),
                    style: _text.bodySmall)),
            Expanded(
              child: Text(date.format(series.points.last.time),
                  textAlign: TextAlign.end, style: _text.bodySmall),
            ),
          ]),
        ),
      ],
    );
  }

  // --------------------------------------------------------------- openings

  Widget _openings(GameStats stats) {
    final all = _whiteOpenings ? stats.whiteOpenings : stats.blackOpenings;
    final shown = _allOpenings ? all : all.take(_openingsShown).toList();
    return Column(children: [
      SectionHeader(_l10n.translate('stats_openings')),
      SquareTabs<bool>(
        options: [
          (true, _l10n.translate('stats_as_white')),
          (false, _l10n.translate('stats_as_black')),
        ],
        selected: _whiteOpenings,
        onChanged: (v) => setState(() {
          _whiteOpenings = v;
          _allOpenings = false;
        }),
      ),
      if (shown.isEmpty)
        Container(
          width: double.infinity,
          color: AppColors.cream,
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Text(_l10n.translate('no_games'), style: _text.bodySmall),
        ),
      for (final (i, o) in shown.indexed) _recordRow(i, o.name, o.record),
      if (all.length > _openingsShown)
        TextButton(
          onPressed: () => setState(() => _allOpenings = !_allOpenings),
          child: Text(_allOpenings
              ? _l10n.translate('show_less')
              : '${_l10n.translate('show_all')} (${all.length})'),
        ),
    ]);
  }

  // ------------------------------------------------------------------ tables

  Widget _recordRow(int index, String label, Record record) => MergeSemantics(
        child: Container(
          color: stripe(index),
          padding:
              const EdgeInsets.fromLTRB(AppSpacing.lg, 9, AppSpacing.lg, 12),
          child: Column(children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                    child: Text(label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body(16, weight: 600, height: 1.2))),
                const SizedBox(width: AppSpacing.md),
                Text(_games(record.total), maxLines: 1, style: _text.bodySmall),
                const SizedBox(width: AppSpacing.md),
                Text(_l10n.percent(record.score),
                    maxLines: 1, style: AppText.display(25)),
              ],
            ),
            const SizedBox(height: 6),
            RecordBar(record),
          ]),
        ),
      );

  /// Records next to each other as squares: name, explanation, record.
  Widget _recordSquares(List<(String, String?, Record)> cells,
          {required bool darkFirst}) =>
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, (name, hint, record)) in cells.indexed)
            Expanded(
                child:
                    _recordSquare(name, hint, record, i.isEven == darkFirst)),
        ]),
      );

  Widget _recordSquare(String name, String? hint, Record record, bool dark) {
    final color = dark ? AppColors.onGreen : AppColors.textPrimary;
    Widget line(String text, TextStyle style) =>
        FittedBox(fit: BoxFit.scaleDown, child: Text(text, style: style));
    final cell = MergeSemantics(
      child: Container(
        color: dark ? AppColors.greenLight : AppColors.cream,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            line(record.total == 0 ? '–' : _l10n.percent(record.score),
                AppText.display(34, height: 1.05, color: color)),
            line(name, AppText.body(15, weight: 700, color: color)),
            line(_games(record.total), AppText.body(14, color: color)),
          ],
        ),
      ),
    );
    return hint == null ? cell : Tooltip(message: hint, child: cell);
  }

  Widget _endings(GameStats stats) {
    Widget column(String titleKey, Map<GameEnding, int> endings, Color color) {
      final total = endings.values.fold<int>(0, (a, b) => a + b);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_l10n.translate(titleKey), style: _text.titleSmall),
          const SizedBox(height: AppSpacing.sm),
          for (final e in GameEnding.values)
            if ((endings[e] ?? 0) > 0) ...[
              Row(children: [
                Expanded(
                    child: Text(_l10n.translate('ending_${e.name}'),
                        style: _text.bodyMedium)),
                Text(_l10n.percent(endings[e]! / total),
                    style: _text.titleSmall),
              ]),
              const SizedBox(height: 3),
              FractionallySizedBox(
                widthFactor: endings[e]! / total,
                child: SizedBox(height: 10, child: ColoredBox(color: color)),
              ),
              const SizedBox(height: 10),
            ],
          if (total == 0) Text('–', style: _text.bodySmall),
        ],
      );
    }

    return Column(children: [
      SectionHeader(_l10n.translate('stats_endings')),
      Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
                child:
                    column('ending_wins', stats.winEndings, AppColors.success)),
            const SizedBox(width: AppSpacing.xl),
            Expanded(
                child: column(
                    'ending_losses', stats.lossEndings, AppColors.error)),
          ],
        ),
      ),
    ]);
  }

  Widget _bestWin(GameStats stats) {
    final best = stats.bestWin!;
    final platform = GamePlatform.values.byName(best.source);
    final username = _repo.of(platform).username!;
    final view = GameView(best.game);
    final opponent = view.isWhite(username) ? 'black' : 'white';
    final locale = Localizations.localeOf(context).toString();
    return Band(
      title: '${_l10n.translate('stats_best_win')}: ${best.rating}',
      subtitle: '${view.name(opponent, _l10n)} · '
          '${GameView.speedLabel(view.speed, _l10n)} · '
          '${DateFormat.yMMMd(locale).format(view.createdAt)}',
      onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => GameReplayPage(
                  gameData: best.game, currentUsername: username))),
    );
  }
}
