import 'dart:math' as math;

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
import '../widgets/chess_piece.dart';
import '../widgets/record_bar.dart';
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
  final GameRepository _repo = GameRepository.instance;

  /// null = all connected accounts.
  GamePlatform? _platform;
  String _category = 'all';
  GameOutcome? _outcome;

  /// true = games played as White, false = as Black.
  bool? _asWhite;
  String _query = '';
  final TextEditingController _search = TextEditingController();

  // The merged, filtered list is rebuilt only when its inputs change.
  List<Object?>? _cacheKey;
  List<_Entry> _entries = const [];
  Record _record = Record();

  bool get _hasSheetFilter => _outcome != null || _asWhite != null;
  bool get _filtered =>
      _hasSheetFilter || _query.isNotEmpty || _category != 'all';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clearFilters() => setState(() {
        _search.clear();
        _query = '';
        _category = 'all';
        _outcome = null;
        _asWhite = null;
      });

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
      _outcome,
      _asWhite,
      _query,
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
    final matches = <_Entry>[
      for (final p in platforms)
        for (final g in _repo.of(p).games)
          if (_matches(g, _repo.of(p).username!)) (game: g, platform: p),
    ];
    // A search looks through everything that is loaded.
    final entries = _query.isEmpty
        ? matches.where((e) => _time(e.game) >= cutoff).toList()
        : matches;
    if (platforms.length > 1) {
      entries.sort((a, b) => _time(b.game).compareTo(_time(a.game)));
    }
    _cacheKey = key;
    _record = Record();
    for (final e in matches) {
      _record.add(GameView(e.game).outcome(_repo.of(e.platform).username!));
    }
    return _entries = entries;
  }

  bool _matches(Map<String, dynamic> game, String username) {
    if (!GameStats.matchesSpeed(game, _category)) return false;
    final view = GameView(game);
    if (_outcome != null && view.outcome(username) != _outcome) return false;
    final isWhite = view.isWhite(username);
    if (_asWhite != null && isWhite != _asWhite) return false;
    if (_query.isEmpty) return true;
    final opponent = view.rawName(isWhite ? 'black' : 'white') ?? '';
    return _fold(opponent).contains(_query) ||
        _fold(view.openingName ?? '').contains(_query);
  }

  /// Lower case, with the Turkish dotted and dotless i treated as one letter:
  /// a Turkish keyboard writes "İtalian" at the start of a search.
  static String _fold(String s) =>
      s.replaceAll('İ', 'i').toLowerCase().replaceAll('ı', 'i');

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
    if (mounted) showErrorSnackBar(context, _l10n.translate(e.l10nKey));
  }

  Future<void> _showFilterSheet() => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => StatefulBuilder(builder: (context, setSheetState) {
          void update(VoidCallback change) {
            setState(change);
            setSheetState(() {});
          }

          Widget group(String titleKey, List<Widget> chips) => Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_l10n.translate(titleKey),
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(spacing: 2, runSpacing: 2, children: chips),
                  ],
                ),
              );

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  group('filter_result', [
                    for (final o in const [
                      GameOutcome.win,
                      GameOutcome.draw,
                      GameOutcome.loss
                    ])
                      AppChip(
                        selected: _outcome == o,
                        label: GameView.outcomeLabel(o, _l10n),
                        onTap: () =>
                            update(() => _outcome = _outcome == o ? null : o),
                      ),
                  ]),
                  group('filter_color', [
                    for (final white in const [true, false])
                      AppChip(
                        selected: _asWhite == white,
                        label: _l10n
                            .translate(white ? 'player_white' : 'player_black'),
                        onTap: () => update(
                            () => _asWhite = _asWhite == white ? null : white),
                      ),
                  ]),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(_l10n.translate('close')),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _repo,
      builder: (context, _) {
        final connected = _connected;
        if (connected.isEmpty) {
          return ConnectPrompt(
            message: _l10n.translate('connect_games_hint'),
          );
        }
        return Column(
          children: [
            _buildSearch(),
            GameFilterBar(
              connected: connected,
              platform: connected.contains(_platform) ? _platform : null,
              onPlatform: (p) => setState(() => _platform = p),
              speed: _category,
              onSpeed: (c) => setState(() => _category = c),
              more: [
                Tooltip(
                  message: _l10n.translate('filters'),
                  child: Semantics(
                    button: true,
                    child: InkWell(
                      onTap: _showFilterSheet,
                      child: FilterCell(
                          label: _sheetFilterLabel, active: _hasSheetFilter),
                    ),
                  ),
                ),
              ],
            ),
            Expanded(child: _buildContent()),
          ],
        );
      },
    );
  }

  /// What the filter sheet is set to, e.g. "Lost" or "Lost, White".
  String get _sheetFilterLabel => _hasSheetFilter
      ? [
          if (_outcome != null) GameView.outcomeLabel(_outcome!, _l10n),
          if (_asWhite != null)
            _l10n.translate(_asWhite! ? 'player_white' : 'player_black'),
        ].join(', ')
      : _l10n.translate('filter_short');

  Widget _buildSearch() => TextField(
        controller: _search,
        autocorrect: false,
        textInputAction: TextInputAction.search,
        onChanged: (v) => setState(() => _query = _fold(v.trim())),
        // Unfocusing the scope would remember the field, and the keyboard
        // would come back after returning from another page.
        onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
        style: Theme.of(context).textTheme.bodyLarge,
        decoration: InputDecoration(
          fillColor: AppColors.background,
          hintText: _l10n.translate('search_games'),
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          prefixIcon: const Padding(
            padding: EdgeInsets.only(left: 6),
            child: Icon(Icons.search_sharp,
                size: 24, color: AppColors.textPrimary),
          ),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  tooltip: _l10n.translate('filter_clear'),
                  icon: const Icon(Icons.close_sharp, size: 22),
                  onPressed: () => setState(() {
                    _search.clear();
                    _query = '';
                  }),
                ),
        ),
      );

  /// Full-height message that still supports pull-to-refresh.
  Widget _buildMessage(IconData icon, String text, {VoidCallback? onRetry}) {
    return RefreshIndicator(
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
    if (entries.isEmpty) {
      final loading = platforms.any((p) => _repo.of(p).loadingMore);
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: AppSpacing.xl),
          children: [
            EmptyState(
              icon: Icons.filter_list_off,
              title: _l10n.translate('stats_no_match'),
              message: canLoadMore && !loading
                  ? _l10n.translate('filter_more_hint')
                  : null,
              actionLabel: _filtered ? _l10n.translate('filter_clear') : null,
              onAction: _clearFilters,
            ),
            _buildLoadMore(canLoadMore),
          ],
        ),
      );
    }

    final items = _withDays(entries);
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        itemCount: items.length + 2,
        itemBuilder: (context, i) {
          if (i == 0) return _buildSummary();
          final index = i - 1;
          if (index == items.length) return _buildLoadMore(canLoadMore);
          return switch (items[index]) {
            (:final DateTime day, :final int games) => _buildDay(day, games),
            (:final _Entry entry, :final int row) => _GameRow(
                key: ValueKey('${entry.platform.name}:${entry.game['id']}'),
                game: entry.game,
                username: _repo.of(entry.platform).username!,
                // Only worth saying with games of both.
                platform: _shown.length > 1 ? entry.platform : null,
                row: row,
              ),
            _ => const SizedBox.shrink(),
          };
        },
      ),
    );
  }

  /// The games with a heading before each day; the row number within the day
  /// sets a game's stripe.
  static List<Object> _withDays(List<_Entry> entries) {
    final items = <Object>[];
    DateTime? day;
    int heading = 0, row = 0;
    void close() {
      if (day != null) items[heading] = (day: day, games: row);
    }

    for (final entry in entries) {
      final at = GameView(entry.game).createdAt;
      final date = DateTime(at.year, at.month, at.day);
      if (date != day) {
        close();
        day = date;
        heading = items.length;
        row = 0;
        items.add((day: date, games: 0));
      }
      items.add((entry: entry, row: row++));
    }
    close();
    return items;
  }

  Widget _buildDay(DateTime day, int games) {
    final now = DateTime.now();
    final locale = Localizations.localeOf(context).toString();
    final ago = DateTime(now.year, now.month, now.day).difference(day).inHours;
    final name = ago < 12
        ? _l10n.translate('today')
        : ago < 36
            ? _l10n.translate('yesterday')
            : (day.year == now.year
                    ? DateFormat.MMMMd(locale)
                    : DateFormat.yMMMMd(locale))
                .format(day);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(child: Text(name, style: text.titleMedium)),
          Text(_l10n.translate('games_count').replaceAll('{n}', '$games'),
              style: text.bodySmall),
        ],
      ),
    );
  }

  /// Results of the games in the list, whatever the filters are.
  Widget _buildSummary() => Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text(_l10n.record(_record),
                    style: AppText.body(14, weight: 600)),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(_l10n.percent(_record.score), style: AppText.display(29)),
            ]),
            const SizedBox(height: 7),
            RecordBar(_record),
          ],
        ),
      );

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
                icon: const Icon(Icons.expand_more_sharp),
                label: Text(_l10n.translate('load_older_games')),
              ),
      ),
    );
  }
}

/// One game as a line of a tournament table: the result, the opponent and the
/// colour the user played.
class _GameRow extends StatelessWidget {
  final Map<String, dynamic> game;
  final String username;

  /// Null when all games come from one account.
  final GamePlatform? platform;
  final int row;

  const _GameRow({
    super.key,
    required this.game,
    required this.username,
    required this.platform,
    required this.row,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    final view = GameView(game);
    final isWhite = view.isWhite(username);
    final opponentColor = isWhite ? 'black' : 'white';
    final opponentRating = view.rating(opponentColor);
    final details = [
      if (platform != null) platform!.label,
      if (game['rated'] == false) l10n.translate('casual'),
      if (view.openingName != null) view.openingName!,
    ].join(' · ');

    return Material(
      color: stripe(row),
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                GameReplayPage(gameData: game, currentUsername: username),
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 66),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ResultSquare(view.outcome(username)),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Flexible(
                              child: Text(view.name(opponentColor, l10n),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: text.titleMedium),
                            ),
                            if (opponentRating != null) ...[
                              const SizedBox(width: 7),
                              Text('$opponentRating',
                                  maxLines: 1, style: text.bodySmall),
                            ],
                          ],
                        ),
                        if (details.isNotEmpty)
                          Text(details,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodySmall),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(GameView.speedLabel(view.speed, l10n),
                        style: AppText.body(14, weight: 700)),
                    Text(
                        DateFormat.Hm(
                                Localizations.localeOf(context).toString())
                            .format(view.createdAt),
                        style: text.bodySmall),
                  ],
                ),
                const SizedBox(width: 6),
                Center(
                  child: Tooltip(
                    message: l10n
                        .translate(isWhite ? 'player_white' : 'player_black'),
                    child: ChessPiece('p', white: isWhite, size: 34),
                  ),
                ),
                const SizedBox(width: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
