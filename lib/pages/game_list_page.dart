import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/game_view.dart';
import '../services/api_client.dart';
import '../services/game_repository.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import '../widgets/platform_icon.dart';
import 'game_replay_page.dart';

typedef _Entry = ({Map<String, dynamic> game, GamePlatform platform});

/// Games tab: the games of every connected account in one list, newest
/// first, filterable by platform and time control.
class GameListPage extends StatefulWidget {
  const GameListPage({super.key});

  @override
  State<GameListPage> createState() => _GameListPageState();
}

class _GameListPageState extends State<GameListPage> {
  static const _categories = ['all', 'bullet', 'blitz', 'rapid', 'classical'];

  final GameRepository _repo = GameRepository.instance;

  /// null = all connected accounts.
  GamePlatform? _platform;
  String _category = 'all';

  // The merged, filtered list is rebuilt only when its inputs change.
  List<Object?>? _cacheKey;
  List<_Entry> _entries = const [];

  AppLocalizations get _l10n => AppLocalizations.of(context)!;

  List<GamePlatform> get _connected =>
      GamePlatform.values.where((p) => _repo.of(p).isConnected).toList();

  /// The platforms the list currently shows.
  List<GamePlatform> get _shown {
    final connected = _connected;
    return _platform != null && connected.contains(_platform)
        ? [_platform!]
        : connected;
  }

  static int _time(Map<String, dynamic> game) =>
      (game['createdAt'] as num?)?.toInt() ?? 0;

  /// When several accounts are merged, a platform that still has older games
  /// to load only covers the time back to its oldest loaded game. Showing
  /// other platforms' games from before that point would leave silent gaps,
  /// so the merged list stops there until more is loaded.
  int _mergeCutoff(List<GamePlatform> platforms) {
    int cutoff = 0;
    if (platforms.length < 2) return cutoff;
    for (final p in platforms) {
      final games = _repo.of(p).games;
      if (games.isNotEmpty && _repo.canLoadMore(p)) {
        cutoff = math.max(cutoff, _time(games.last));
      }
    }
    return cutoff;
  }

  List<_Entry> _visibleEntries() {
    final platforms = _shown;
    final key = <Object?>[
      _category,
      for (final p in platforms) ...[p, _repo.of(p).games],
    ];
    final cached = _cacheKey;
    if (cached != null &&
        cached.length == key.length &&
        Iterable.generate(key.length).every(
            (i) => identical(cached[i], key[i]) || cached[i] == key[i])) {
      return _entries;
    }

    final cutoff = _mergeCutoff(platforms);
    final entries = <_Entry>[
      for (final p in platforms)
        for (final g in _repo.of(p).games)
          if (_time(g) >= cutoff && _matchesCategory(g)) (game: g, platform: p),
    ];
    if (platforms.length > 1) {
      entries.sort((a, b) => _time(b.game).compareTo(_time(a.game)));
    }
    _cacheKey = key;
    return _entries = entries;
  }

  bool _matchesCategory(Map<String, dynamic> game) {
    if (_category == 'all') return true;
    final speed = GameView(game).speed;
    return speed == _category || (speed == 'daily' && _category == 'classical');
  }

  /// The platforms "load older games" should fetch from: the single shown
  /// one, or in the merged list those that currently limit how far back it
  /// reaches.
  List<GamePlatform> _loadMoreTargets() {
    final platforms = _shown.where(_repo.canLoadMore).toList();
    if (_shown.length < 2) return platforms;
    final cutoff = _mergeCutoff(_shown);
    return platforms
        .where((p) => _time(_repo.of(p).games.last) >= cutoff)
        .toList();
  }

  Future<void> _refresh() async {
    int added = 0;
    AppException? error;
    await Future.wait(_shown.map((p) async {
      try {
        // Not `added += await ...`: that reads `added` before the wait.
        final fresh = await _repo.refresh(p);
        added += fresh;
      } on AppException catch (e) {
        error = e;
      }
    }));
    if (!mounted) return;
    if (error != null) {
      _showError(error!);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(added > 0
            ? '$added ${_l10n.translate('new_games')}'
            : _l10n.translate('up_to_date')),
      ));
    }
  }

  Future<void> _loadMore() async {
    try {
      await Future.wait(_loadMoreTargets().map(_repo.loadMore));
    } on AppException catch (e) {
      _showError(e);
    }
  }

  void _showError(AppException e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_l10n.translate(e.l10nKey),
            style: const TextStyle(color: Colors.black)),
        backgroundColor: AppColors.error));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _repo,
      builder: (context, _) {
        final connected = _connected;
        if (connected.isEmpty) {
          return EmptyState(
            icon: Icons.history_rounded,
            title: _l10n.translate('profile_not_selected'),
            message: _l10n.translate('please_select_profile'),
          );
        }
        return Column(
          children: [
            _buildFilters(connected),
            Expanded(child: _buildContent()),
          ],
        );
      },
    );
  }

  /// One scrolling row: platform choice (only with two accounts), then the
  /// time controls.
  Widget _buildFilters(List<GamePlatform> connected) {
    final selectedPlatform = connected.contains(_platform) ? _platform : null;
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
        children: [
          if (connected.length > 1) ...[
            for (final p in connected)
              AppChip(
                selected: selectedPlatform == p,
                label: p.label,
                leading: PlatformIcon(p,
                    size: 15,
                    color: selectedPlatform == p ? Colors.black : null),
                // Tapping the selected platform goes back to all accounts.
                onTap: () => setState(
                    () => _platform = selectedPlatform == p ? null : p),
              ),
            Container(
              width: 1,
              margin: const EdgeInsets.fromLTRB(4, 6, 12, 6),
              color: AppColors.outline,
            ),
          ],
          for (final c in _categories)
            AppChip(
              selected: _category == c,
              label: c == 'all'
                  ? _l10n.translate('all_categories')
                  : GameView.speedLabel(c, _l10n),
              onTap: () => setState(() => _category = c),
            ),
        ],
      ),
    );
  }

  /// Full-height message that still supports pull-to-refresh.
  Widget _buildMessage(IconData icon, String text, {VoidCallback? onRetry}) {
    return RefreshIndicator(
      color: AppColors.primary,
      backgroundColor: AppColors.surfaceHigh,
      onRefresh: _refresh,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: SizedBox(
            height: constraints.maxHeight,
            child: EmptyState(
              icon: icon,
              title: text,
              actionLabel: onRetry == null ? null : _l10n.translate('retry'),
              onAction: onRetry,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContent() {
    final platforms = _shown;
    final states = platforms.map(_repo.of).toList();
    final entries = _visibleEntries();

    if (states.every((s) => s.games.isEmpty)) {
      if (states.any((s) => s.loading)) {
        return const Center(child: CircularProgressIndicator());
      }
      final error = states
          .map((s) => s.error)
          .firstWhere((e) => e != null, orElse: () => null);
      if (error != null) {
        return _buildMessage(
            Icons.error_outline, _l10n.translate(error.l10nKey),
            onRetry: _refresh);
      }
      return _buildMessage(
          Icons.inbox_outlined,
          _l10n.translate(platforms.length > 1
              ? 'no_games'
              : platforms.single == GamePlatform.lichess
                  ? 'no_games_lichess'
                  : 'no_games_chesscom'));
    }

    final canLoadMore = _loadMoreTargets().isNotEmpty;
    if (entries.isEmpty && !canLoadMore) {
      return _buildMessage(Icons.filter_list_off,
          '${_l10n.translate('no_games_category')} (${GameView.speedLabel(_category, _l10n)}).');
    }

    final locale = Localizations.localeOf(context).toString();
    final sameYear = DateFormat.MMMd(locale).add_Hm();
    final otherYear = DateFormat.yMMMd(locale);
    final thisYear = DateTime.now().year;

    return RefreshIndicator(
      color: AppColors.primary,
      backgroundColor: AppColors.surfaceHigh,
      onRefresh: _refresh,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: entries.length + 1,
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, AppSpacing.xl),
        separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
        itemBuilder: (context, index) {
          if (index == entries.length) return _buildLoadMore(canLoadMore);
          final entry = entries[index];
          final date = GameView(entry.game).createdAt;
          return _GameCard(
            key: ValueKey('${entry.platform.name}:${entry.game['id']}'),
            game: entry.game,
            username: _repo.of(entry.platform).username!,
            platform: entry.platform,
            date: (date.year == thisYear ? sameYear : otherYear).format(date),
          );
        },
      ),
    );
  }

  Widget _buildLoadMore(bool canLoadMore) {
    if (!canLoadMore) return const SizedBox.shrink();
    final loading = _shown.any((p) => _repo.of(p).loadingMore);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Center(
        child: loading
            ? const Padding(
                padding: EdgeInsets.all(AppSpacing.md),
                child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2.5)),
              )
            : TextButton.icon(
                onPressed: _loadMore,
                icon: const Icon(Icons.expand_more_rounded),
                label: Text(_l10n.translate('load_older_games')),
              ),
      ),
    );
  }
}

class _GameCard extends StatelessWidget {
  final Map<String, dynamic> game;
  final String username;
  final GamePlatform platform;
  final String date;

  const _GameCard({
    super.key,
    required this.game,
    required this.username,
    required this.platform,
    required this.date,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    final view = GameView(game);
    final isWhite = view.isWhite(username);
    final opponentColor = isWhite ? 'black' : 'white';
    final opponentRating = view.rating(opponentColor);
    final outcome = view.outcome(username);
    final meta = [
      GameView.speedLabel(view.speed, l10n),
      if (game['rated'] == false) l10n.translate('casual'),
      date,
    ].join(' · ');

    return AppCard(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg, vertical: AppSpacing.md),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              GameReplayPage(gameData: game, currentUsername: username),
        ),
      ),
      child: Row(
        children: [
          // The colour the user played.
          Tooltip(
            message: l10n.translate(isWhite ? 'player_white' : 'player_black'),
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isWhite ? Colors.white : Colors.black,
                border: Border.all(color: AppColors.textMuted),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(view.name(opponentColor, l10n),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleSmall?.copyWith(fontSize: 15)),
                    ),
                    if (opponentRating != null) ...[
                      const SizedBox(width: 6),
                      Text('$opponentRating',
                          maxLines: 1,
                          style: text.bodySmall
                              ?.copyWith(fontFeatures: AppTheme.tabular)),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    PlatformIcon(platform, size: 12),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          OutcomeBadge(
              outcome: outcome, label: GameView.outcomeLabel(outcome, l10n)),
        ],
      ),
    );
  }
}
