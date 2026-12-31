import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../dna/style_dna_service.dart';
import '../dna/style_matcher.dart';
import '../l10n/app_localizations.dart';
import '../models/final_position.dart';
import '../models/game_stats.dart';
import '../models/game_view.dart';
import '../services/api_client.dart';
import '../services/game_repository.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import '../widgets/chess_piece.dart';
import '../widgets/connect_dialog.dart';
import '../widgets/connect_prompt.dart';
import '../widgets/style_share_card.dart';
import 'game_replay_page.dart';

/// Home tab: how the latest game ended, the ratings of the connected accounts,
/// the playstyle and the last seven days.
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
          onRefresh: _syncAll,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            children: [
              if (!_repo.hasAnyAccount)
                ..._welcome()
              else ...[
                if (latest != null) _latestGame(latest.game, latest.platform),
                for (final (i, p) in GamePlatform.values.indexed)
                  _account(p, i),
                if (_connectedWithGames.isNotEmpty) _styleBand(),
                if (hasGames) _activity(),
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

  /// The first screen: a game just begun, the question the app answers and
  /// the way in.
  List<Widget> _welcome() => [
        const PositionBoard(
          fen: 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2',
          marked: ['e4', 'e5'],
        ),
        Container(
          color: AppColors.green,
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, 14, AppSpacing.lg, AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_l10n.translate('welcome_title'),
                  style: AppText.display(46,
                      weight: 900, height: 0.94, color: AppColors.onGreen)),
              const SizedBox(height: 10),
              Text(_l10n.translate('welcome_body'),
                  style: AppText.body(16, color: AppColors.onGreen)),
            ],
          ),
        ),
        if (GamePlatform.values.any((p) => _repo.of(p).loading))
          const LinearProgressIndicator(minHeight: 3),
        const ConnectBands(),
      ];

  // ------------------------------------------------------------ latest game

  Map<String, dynamic>? _positionOf;
  FinalPosition? _position;

  /// How the latest game ended, on a board seen from the user's side.
  Widget _latestGame(Map<String, dynamic> game, GamePlatform platform) {
    final view = GameView(game);
    final username = _repo.of(platform).username ?? '';
    final isWhite = view.isWhite(username);
    final opponentColor = isWhite ? 'black' : 'white';
    final opponentRating = view.rating(opponentColor);
    final outcome = view.outcome(username);
    if (!identical(_positionOf, game)) {
      _positionOf = game;
      _position = FinalPosition.of(game);
    }
    final position = _position;

    final String title;
    if (position == null) {
      title = GameView.outcomeLabel(outcome, _l10n);
    } else {
      final move = position.isMate
          ? _l10n
              .translate('last_move_mate')
              .replaceAll('{move}', position.move)
          : position.move;
      title = _l10n
          .translate('last_move_${outcome.name}')
          .replaceAll('{move}', move);
    }

    return Column(children: [
      if (position != null)
        InkWell(
          onTap: () => _openGame(game, username),
          child: PositionBoard(
            fen: position.fen,
            marked: [position.from, position.to],
            focus: position.to,
            rows: 5,
            flipped: !isWhite,
            label: _l10n.translate('final_position'),
          ),
        ),
      Band(
        title: title,
        subtitle: [
          view.name(opponentColor, _l10n),
          if (opponentRating != null) '$opponentRating',
          GameView.speedLabel(view.speed, _l10n),
          _dayName(view.createdAt),
        ].join(' · '),
        onTap: () => _openGame(game, username),
      ),
    ]);
  }

  String _dayName(DateTime time) {
    final now = DateTime.now();
    final days = DateTime(now.year, now.month, now.day)
        .difference(DateTime(time.year, time.month, time.day))
        .inHours;
    if (days < 12) return _l10n.translate('today');
    if (days < 36) return _l10n.translate('yesterday');
    return DateFormat.MMMd(_locale).format(time);
  }

  // --------------------------------------------------------------- accounts

  /// One account as a row of squares: its name with the menu, then the three
  /// ratings.
  Widget _account(GamePlatform platform, int row) {
    final state = _repo.of(platform);
    if (state.username == null) {
      return Column(children: [
        if (state.loading) const LinearProgressIndicator(minHeight: 3),
        Band(
          title: _l10n
              .translate('connect_title')
              .replaceAll('{platform}', platform.label),
          titleSize: 22,
          color: AppColors.surface,
          onTap:
              state.loading ? null : () => showConnectDialog(context, platform),
        ),
      ]);
    }
    return Column(children: [
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: _accountSquare(platform, row.isOdd)),
          for (final (i, speed) in const ['bullet', 'blitz', 'rapid'].indexed)
            Expanded(
              child: _ratingSquare(speed,
                  _rating(state.profile, platform, speed), (row + i + 1).isOdd),
            ),
        ]),
      ),
      if (state.error != null && !state.loading)
        Band(
          title: _l10n.translate('retry'),
          subtitle:
              '${platform.label} · ${_l10n.translate(state.error!.l10nKey)}',
          titleSize: 22,
          onTap: () => _refresh(platform),
        ),
    ]);
  }

  Widget _accountSquare(GamePlatform platform, bool dark) {
    final state = _repo.of(platform);
    final color = dark ? AppColors.onGreen : AppColors.textPrimary;
    PopupMenuItem<String> item(String value, IconData icon,
            [Color color = AppColors.textPrimary]) =>
        PopupMenuItem(
          value: value,
          child: Row(children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(width: AppSpacing.md),
            Flexible(
                child: Text(_l10n.translate(value),
                    style: AppText.body(16, color: color))),
          ]),
        );

    return Material(
      color: dark ? AppColors.greenLight : AppColors.cream,
      child: PopupMenuButton<String>(
        tooltip: platform.label,
        enabled: !state.loading,
        position: PopupMenuPosition.under,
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
          item('refresh', Icons.refresh_sharp),
          item('change_account', Icons.swap_horiz_sharp),
          item('disconnect', Icons.link_off_sharp, AppColors.error),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(platform.label,
                    style: AppText.display(21, color: color)),
              ),
              Text(state.profile?['username']?.toString() ?? state.username!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body(12, weight: 500, color: color)),
              SizedBox(
                height: 20,
                child: state.loading
                    ? Center(
                        child: SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: color)))
                    : Icon(Icons.more_horiz_sharp, size: 20, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }

  int? _rating(
      Map<String, dynamic>? profile, GamePlatform platform, String speed) {
    if (platform == GamePlatform.lichess) {
      final perf = profile?['perfs']?[speed];
      // Lichess reports a default 1500 for time controls never played.
      if (perf is! Map || (perf['games'] as num? ?? 0) == 0) return null;
      return (perf['rating'] as num?)?.toInt();
    }
    return (profile?['chess_$speed']?['last']?['rating'] as num?)?.toInt();
  }

  Widget _ratingSquare(String speed, int? rating, bool dark) {
    final color = dark ? AppColors.onGreen : AppColors.textPrimary;
    return MergeSemantics(
      child: Container(
        constraints: const BoxConstraints(minHeight: 84),
        color: dark ? AppColors.greenLight : AppColors.cream,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(rating?.toString() ?? '–',
                  style: AppText.display(33, height: 1, color: color)),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(GameView.speedLabel(speed, _l10n),
                  style: AppText.body(14, weight: 600, color: color)),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ style

  /// The playstyle in one line; leads to the DNA tab. Absent until there are
  /// enough games.
  Widget _styleBand() {
    return FutureBuilder<StyleResult?>(
      future: StyleDnaService.instance.analyzeCached([
        for (final p in GamePlatform.values)
          if (_repo.of(p).isConnected)
            (username: _repo.of(p).username!, games: _repo.of(p).games),
      ]),
      builder: (context, snap) {
        final result = snap.data;
        if (result == null) return const SizedBox.shrink();
        final closest = result.matches.firstOrNull;
        return Band(
          color: AppColors.green,
          leading:
              ChessPiece(stylePieces[result.style]!, white: true, size: 54),
          title: _l10n.translate('style_${result.style.name}'),
          titleSize: 30,
          subtitle: closest == null
              ? null
              : _l10n
                  .translate('plays_like')
                  .replaceAll('{gm}', closest.gm.name)
                  .replaceAll('{percent}',
                      formatSimilarity(context, closest.similarity)),
          onTap: widget.onOpenDna,
        );
      },
    );
  }

  // --------------------------------------------------------------- activity

  Widget _activity() {
    final text = Theme.of(context).textTheme;
    final days = _repo.weeklyActivity;
    final total = days.fold<int>(0, (sum, d) => sum + d.games);
    final seconds = days.fold<int>(0, (sum, d) => sum + d.seconds);
    final wins = days.fold<int>(0, (sum, d) => sum + d.record.wins);
    final peak = days.fold<int>(1, (m, d) => d.games > m ? d.games : m);
    final dayFormat = DateFormat.E(_locale);

    return InkWell(
      onTap: widget.onOpenStats,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            _l10n.translate('weekly_activity'),
            trailing: total == 0
                ? null
                : Text(_formatDuration(seconds),
                    textAlign: TextAlign.end, style: text.bodySmall),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: total == 0
                ? Text(_l10n.translate('no_recent_games'),
                    style: text.bodyMedium)
                : Text(
                    _l10n
                        .translate('week_record')
                        .replaceAll('{n}', '$total')
                        .replaceAll('{w}', '$wins'),
                    style: text.bodyMedium),
          ),
          if (total > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final (i, d) in days.indexed)
                    Expanded(
                      child: Column(children: [
                        _dayStack(d.record, peak),
                        const SizedBox(height: 5),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(dayFormat.format(d.day),
                              style: text.labelSmall
                                  // Today stands out.
                                  ?.weight(i == days.length - 1 ? 800 : 500)),
                        ),
                      ]),
                    ),
                ],
              ),
            ),
          if (widget.onOpenStats != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.md, AppSpacing.md, AppSpacing.lg),
              child: Row(children: [
                Expanded(
                  child: Text(_l10n.translate('see_stats'),
                      style: text.titleSmall),
                ),
                const Icon(Icons.chevron_right_sharp, size: 26),
              ]),
            ),
        ],
      ),
    );
  }

  /// A day's games as stacked blocks, wins at the bottom. One block is one
  /// game as long as the busiest day has room for that.
  Widget _dayStack(Record record, int peak) {
    const height = 78.0, gap = 3.0;
    final block = (height / peak - gap).clamp(1.0, 14.0);
    final single = height / peak - gap >= 5;
    Widget bar(Color color, double h) =>
        Container(width: 26, height: h, color: color);
    final parts = [
      (record.losses, AppColors.error),
      (record.draws, AppColors.drawn),
      (record.wins, AppColors.success),
    ];
    return Column(children: [
      for (final (count, color) in parts)
        if (single)
          for (int i = 0; i < count; i++)
            Padding(
                padding: const EdgeInsets.only(top: gap),
                child: bar(color, block))
        else if (count > 0)
          bar(color, height * count / peak),
      if (record.total == 0) bar(AppColors.surfaceHigh, 3),
    ]);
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
}
