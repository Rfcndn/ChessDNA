import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/game_view.dart';
import '../services/api_client.dart';
import '../services/game_repository.dart';
import '../theme/app_colors.dart';
import '../widgets/platform_icon.dart';
import 'game_replay_page.dart';

class GameListPage extends StatefulWidget {
  const GameListPage({super.key});

  @override
  State<GameListPage> createState() => _GameListPageState();
}

class _GameListPageState extends State<GameListPage> {
  static const _categories = ['all', 'bullet', 'blitz', 'rapid', 'classical'];

  final GameRepository _repo = GameRepository.instance;
  GamePlatform _platform = GamePlatform.lichess;
  bool _platformPicked = false;
  String _category = 'all';

  // Filtering is cached per (games list, category) instead of per build.
  List<Map<String, dynamic>>? _filterSource;
  String? _filterCategory;
  List<Map<String, dynamic>> _filtered = const [];

  AppLocalizations get _l10n => AppLocalizations.of(context)!;

  List<Map<String, dynamic>> _filteredGames(List<Map<String, dynamic>> games) {
    if (!identical(games, _filterSource) || _category != _filterCategory) {
      _filterSource = games;
      _filterCategory = _category;
      _filtered = _category == 'all'
          ? games
          : games.where((g) {
              final speed = GameView(g).speed;
              return speed == _category ||
                  (speed == 'daily' && _category == 'classical');
            }).toList();
    }
    return _filtered;
  }

  Future<void> _refresh() async {
    try {
      final added = await _repo.refresh(_platform);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(added > 0
            ? '$added ${_l10n.translate('new_games')}'
            : _l10n.translate('up_to_date')),
      ));
    } on AppException catch (e) {
      _showError(e);
    }
  }

  Future<void> _loadMore() async {
    try {
      await _repo.loadMore(_platform);
    } on AppException catch (e) {
      _showError(e);
    }
  }

  void _showError(AppException e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_l10n.translate(e.l10nKey)),
        backgroundColor: Colors.redAccent));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _repo,
      builder: (context, _) {
        if (!_repo.hasAnyAccount) return _buildNoAccount();
        // Until the user picks a tab, show whichever platform is connected.
        if (!_platformPicked && !_repo.of(_platform).isConnected) {
          _platform = GamePlatform.values
              .firstWhere((p) => _repo.of(p).isConnected);
        }
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Expanded(child: _buildSourceButton(GamePlatform.lichess)),
                  const SizedBox(width: 12),
                  Expanded(child: _buildSourceButton(GamePlatform.chessCom)),
                ],
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                children: [
                  for (final c in _categories) ...[
                    _buildCategoryChip(c),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            Expanded(child: _buildContent()),
          ],
        );
      },
    );
  }

  Widget _buildNoAccount() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.person_off, size: 60, color: Colors.grey),
          const SizedBox(height: 16),
          Text(_l10n.translate('profile_not_selected'),
              style: const TextStyle(color: Colors.white)),
          Text(_l10n.translate('please_select_profile'),
              style: const TextStyle(color: Colors.grey, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _buildCategoryChip(String value) {
    final isSelected = _category == value;
    final label = value == 'all'
        ? _l10n.translate('all_categories')
        : GameView.speedLabel(value, _l10n);

    return ChoiceChip(
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (value != 'all') ...[
            Icon(GameView.speedIcon(value),
                size: 16, color: isSelected ? Colors.black : Colors.white70),
            const SizedBox(width: 4),
          ],
          Text(label),
        ],
      ),
      selected: isSelected,
      onSelected: (selected) {
        if (selected) setState(() => _category = value);
      },
      selectedColor: AppColors.primary,
      backgroundColor: AppColors.surfaceLight,
      labelStyle: TextStyle(
        color: isSelected ? Colors.black : Colors.white70,
        fontWeight: FontWeight.bold,
      ),
    );
  }

  Widget _buildMessage(IconData icon, String text, {VoidCallback? onRetry}) {
    // Scrollable so pull-to-refresh also works on empty and error states.
    return RefreshIndicator(
      color: AppColors.primary,
      backgroundColor: AppColors.surface,
      onRefresh: _refresh,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: SizedBox(
            height: constraints.maxHeight,
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 56, color: Colors.grey),
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text(text,
                        style: const TextStyle(color: Colors.white70),
                        textAlign: TextAlign.center),
                  ),
                  if (onRetry != null) ...[
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: onRetry,
                      style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary),
                      child: Text(_l10n.translate('retry'),
                          style: const TextStyle(color: Colors.black)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContent() {
    final state = _repo.of(_platform);

    if (!state.isConnected) {
      return _buildMessage(Icons.link_off,
          '${_platform.label} ${_l10n.translate('profile_not_connected')}');
    }
    if (state.games.isEmpty) {
      if (state.loading) {
        return const Center(
            child: CircularProgressIndicator(color: AppColors.primary));
      }
      if (state.error != null) {
        return _buildMessage(
            Icons.error_outline, _l10n.translate(state.error!.l10nKey),
            onRetry: _refresh);
      }
      return _buildMessage(
          Icons.inbox,
          _l10n.translate(_platform == GamePlatform.lichess
              ? 'no_games_lichess'
              : 'no_games_chesscom'));
    }

    final games = _filteredGames(state.games);
    if (games.isEmpty) {
      return _buildMessage(Icons.filter_list_off,
          '${_l10n.translate('no_games_category')} (${GameView.speedLabel(_category, _l10n)}).');
    }

    final dateFormat =
        DateFormat.yMd(Localizations.localeOf(context).toString()).add_Hm();
    final username = state.username!;

    return RefreshIndicator(
      color: AppColors.primary,
      backgroundColor: AppColors.surface,
      onRefresh: _refresh,
      child: ListView.builder(
        itemCount: games.length + 1,
        padding: const EdgeInsets.all(16),
        itemBuilder: (context, index) {
          if (index == games.length) return _buildLoadMoreButton();
          final game = games[index];
          return _GameCard(
            key: ValueKey(game['id']),
            game: game,
            username: username,
            platform: _platform,
            dateFormat: dateFormat,
          );
        },
      ),
    );
  }

  Widget _buildSourceButton(GamePlatform platform) {
    final isSelected = _platform == platform;
    final selectedColor =
        platform == GamePlatform.lichess ? Colors.blueGrey : AppColors.chessCom;
    final fg = isSelected ? Colors.white : Colors.white70;

    return InkWell(
      onTap: () {
        if (!isSelected) {
          setState(() {
            _platform = platform;
            _platformPicked = true;
          });
        }
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: isSelected ? selectedColor : Colors.white10,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
              color: isSelected ? Colors.transparent : Colors.white10),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            PlatformIcon(platform, size: 20, color: fg),
            const SizedBox(width: 8),
            Text(platform.label,
                style: TextStyle(color: fg, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadMoreButton() {
    final state = _repo.of(_platform);
    if (!_repo.canLoadMore(_platform)) return const SizedBox(height: 24);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20.0),
      child: Center(
        child: state.loadingMore
            ? Column(
                children: [
                  const CircularProgressIndicator(color: AppColors.primary),
                  const SizedBox(height: 8),
                  Text(_l10n.translate('fetching_games'),
                      style: const TextStyle(color: Colors.grey, fontSize: 12)),
                ],
              )
            : ElevatedButton.icon(
                onPressed: _loadMore,
                icon: const Icon(Icons.download, size: 18),
                label: Text(_l10n.translate('load_older_games'),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.surfaceLight,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                ),
              ),
      ),
    );
  }
}

class _GameCard extends StatelessWidget {
  final Map<String, dynamic> game;
  final String username;
  final GamePlatform platform;
  final DateFormat dateFormat;

  const _GameCard({
    super.key,
    required this.game,
    required this.username,
    required this.platform,
    required this.dateFormat,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final view = GameView(game);
    final isWhite = view.isWhite(username);
    final opponent = view.name(isWhite ? 'black' : 'white', l10n);
    final outcome = view.outcome(username);
    final speed = GameView.speedLabel(view.speed, l10n);

    return Card(
      color: AppColors.surfaceLight,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                GameReplayPage(gameData: game, currentUsername: username),
          ),
        ),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isWhite ? Colors.white : Colors.black,
                  border: Border.all(color: Colors.white24, width: 2),
                ),
                child: Icon(Icons.person,
                    color: isWhite ? Colors.black : Colors.white, size: 20),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('vs $opponent',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16)),
                        ),
                        const SizedBox(width: 8),
                        PlatformIcon(platform),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(GameView.speedIcon(view.speed),
                            color: Colors.grey, size: 12),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                              '${dateFormat.format(view.createdAt)} • $speed',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.grey, fontSize: 12)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(GameView.outcomeLabel(outcome, l10n),
                      style: TextStyle(
                          color: GameView.outcomeColor(outcome),
                          fontWeight: FontWeight.bold)),
                  Text(
                      l10n.translate(
                          game['rated'] == false ? 'casual' : 'rated'),
                      style:
                          const TextStyle(color: Colors.white38, fontSize: 10)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
