import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../request.dart';
import '../services/chess_com_service.dart';
import '../services/storage_service.dart';
import 'game_replay_page.dart';
import '../theme/app_colors.dart';
import '../l10n/app_localizations.dart';

class GameListPage extends StatefulWidget {
  final String? lichessUser;
  final String? chessComUser;

  const GameListPage({super.key, this.lichessUser, this.chessComUser});

  @override
  State<GameListPage> createState() => _GameListPageState();
}

class _GameListPageState extends State<GameListPage> {
  final LichessService _lichessService = LichessService();
  final ChessComService _chessComService = ChessComService();
  final StorageService _storageService = StorageService();

  List<Map<String, dynamic>> _games = [];
  bool _isLoading = false;
  bool _isFetchingMore = false;
  String? _errorMessage;
  String? _effectiveUser; // User currently being fetched

  // 'lichess' or 'chesscom'
  String _gameSource = 'lichess';
  String _selectedCategory = 'all';

  @override
  void initState() {
    super.initState();
    _loadUserAndGames();
  }

  @override
  void didUpdateWidget(GameListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lichessUser != widget.lichessUser ||
        oldWidget.chessComUser != widget.chessComUser) {
      // Clear old user's games immediately to prevent stale list display
      setState(() {
        _games = [];
        _effectiveUser = null;
        _errorMessage = null;
      });
      _loadUserAndGames();
    }
  }

  Future<void> _loadUserAndGames({
    bool forceRefresh = false,
    bool loadMore = false,
  }) async {
    final user =
        _gameSource == 'lichess' ? widget.lichessUser : widget.chessComUser;

    if (user == null) {
      if (mounted) {
        setState(() {
          _errorMessage =
              "${_gameSource == 'lichess' ? 'Lichess' : 'Chess.com'} ${AppLocalizations.of(context)!.translate('profile_not_connected')}";
          _games = [];
        });
      }
      return;
    }

    setState(() {
      _effectiveUser = user;
      if (_games.isEmpty) {
        _isLoading = true;
      } else if (loadMore) {
        _isFetchingMore = true;
      }
      _errorMessage = null;
    });

    try {
      List<Map<String, dynamic>> games = [];
      String cacheKey = _gameSource == 'lichess' ? 'Lichess' : 'Chess.com';

      // 1. Try Cache First (if not forced and not loading more)
      if (!forceRefresh && !loadMore) {
        final cached = await _storageService.getCachedGames(cacheKey, user);
        if (cached.isNotEmpty && mounted) {
          setState(() {
            _games = cached;
            _isLoading = false;
          });
          return;
        }
      }

      if (_gameSource == 'lichess') {
        final fetchResult = await _lichessService.fetchGamesForAnalysis(
          username: user,
          count: loadMore ? 100 : 20,
          onlyAnalysed: false,
          until: loadMore ? _games.last['createdAt'] : null,
        );

        if (loadMore) {
          games = [..._games, ...fetchResult];
        } else {
          int lastTime = 0;
          if (_games.isNotEmpty) {
            lastTime = _games.first['createdAt'] ?? 0;
          }
          final newGames = fetchResult
              .where((g) => (g['createdAt'] ?? 0) > lastTime)
              .toList();

          if (newGames.isNotEmpty) {
            games = [...newGames, ..._games];
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    "${newGames.length} ${AppLocalizations.of(context)!.translate('new_games')}",
                  ),
                  backgroundColor: Colors.green,
                ),
              );
            }
          } else {
            games = _games;
            if (forceRefresh && mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    AppLocalizations.of(context)!.translate('up_to_date'),
                  ),
                  backgroundColor: Colors.blueGrey,
                ),
              );
            }
          }
        }
      } else {
        if (loadMore) {
          final oldestTime = _games.last['createdAt'] ?? 0;
          final moreGames = await _chessComService.fetchGames(
            username: user,
            count: 100,
            until: oldestTime,
          );
          games = [..._games, ...moreGames];
        } else {
          int lastTime = 0;
          if (_games.isNotEmpty) {
            lastTime = _games.first['createdAt'] ?? 0;
          }

          final freshGames = await _chessComService.fetchGames(
            username: user,
            count: 20,
          );

          final newGames = freshGames
              .where((g) => (g['createdAt'] ?? 0) > lastTime)
              .toList();

          if (newGames.isNotEmpty) {
            games = [...newGames, ..._games];
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    "${newGames.length} ${AppLocalizations.of(context)!.translate('new_games')}",
                  ),
                  backgroundColor: Colors.green,
                ),
              );
            }
          } else {
            games = _games;
            if (forceRefresh && mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    AppLocalizations.of(context)!.translate('up_to_date'),
                  ),
                  backgroundColor: Colors.blueGrey,
                ),
              );
            }
          }
        }
      }

      // 3. Update Cache & State
      if (games.isNotEmpty) {
        games.sort(
          (a, b) => (b['createdAt'] as int).compareTo(a['createdAt'] as int),
        );

        final ids = <String>{};
        final distinctGames = <Map<String, dynamic>>[];
        for (var g in games) {
          final id = g['id'].toString();
          if (!ids.contains(id)) {
            ids.add(id);
            distinctGames.add(g);
          }
        }
        games = distinctGames;

        await _storageService.saveCachedGames(cacheKey, user, games);
      }

      if (mounted) {
        setState(() {
          _games = games;
          _isLoading = false;
          _isFetchingMore = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isFetchingMore = false;
          if (_games.isEmpty) {
            _errorMessage = "Oyunlar yüklenemedi: $e";
          } else {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text("Yenileme hatası: $e")));
          }
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_effectiveUser == null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.person_off, size: 60, color: Colors.grey),
            const SizedBox(height: 16),
            Text(
              AppLocalizations.of(context)!.translate('profile_not_selected'),
              style: const TextStyle(color: Colors.white),
            ),
            Text(
              AppLocalizations.of(context)!.translate('please_select_profile'),
              style: const TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: _buildSourceButton("Lichess", "lichess", Icons.bolt),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildSourceButton(
                  "Chess.com",
                  "chesscom",
                  Icons.public,
                ),
              ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              _buildCategoryChip(
                AppLocalizations.of(context)!.translate('all_categories'),
                "all",
              ),
              const SizedBox(width: 8),
              _buildCategoryChip("Bullet", "bullet"),
              const SizedBox(width: 8),
              _buildCategoryChip("Blitz", "blitz"),
              const SizedBox(width: 8),
              _buildCategoryChip("Rapid", "rapid"),
              const SizedBox(width: 8),
              _buildCategoryChip(
                AppLocalizations.of(context)!.translate('classical'),
                "classical",
              ),
            ],
          ),
        ),
        Expanded(child: _buildContent()),
      ],
    );
  }

  Widget _buildCategoryChip(String label, String value) {
    final bool isSelected = _selectedCategory == value;
    IconData? icon;
    if (value == 'bullet') icon = Icons.rocket_launch;
    if (value == 'blitz') icon = Icons.flash_on;
    if (value == 'rapid') icon = Icons.timer;
    if (value == 'classical') icon = Icons.hourglass_bottom;

    return ChoiceChip(
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: 16,
              color: isSelected ? Colors.black : Colors.white70,
            ),
            const SizedBox(width: 4),
          ],
          Text(label),
        ],
      ),
      selected: isSelected,
      onSelected: (bool selected) {
        if (selected) {
          setState(() {
            _selectedCategory = value;
          });
        }
      },
      selectedColor: AppColors.primary,
      backgroundColor: AppColors.surfaceLight,
      labelStyle: TextStyle(
        color: isSelected ? Colors.black : Colors.white70,
        fontWeight: FontWeight.bold,
      ),
    );
  }

  Widget _buildContent() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 60, color: Colors.redAccent),
            const SizedBox(height: 16),
            Text(
              _errorMessage!,
              style: const TextStyle(color: Colors.white),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => _loadUserAndGames(forceRefresh: true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
              ),
              child: Text(
                AppLocalizations.of(context)!.translate('retry'),
                style: const TextStyle(color: Colors.black),
              ),
            ),
          ],
        ),
      );
    }

    final filteredGames = _games.where((game) {
      if (_selectedCategory == 'all') return true;
      final perf = (game['perf'] ?? '').toString().toLowerCase();
      return perf == _selectedCategory ||
          (perf == 'daily' && _selectedCategory == 'classical');
    }).toList();

    if (filteredGames.isEmpty) {
      if (_games.isEmpty) {
        final msg = _gameSource == 'lichess'
            ? AppLocalizations.of(context)!.translate('no_games_lichess')
            : AppLocalizations.of(context)!.translate('no_games_chesscom');
        return Center(
          child: Text(msg, style: const TextStyle(color: Colors.white)),
        );
      } else {
        return Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.filter_list_off, size: 48, color: Colors.grey),
              const SizedBox(height: 12),
              Text(
                "${AppLocalizations.of(context)!.translate('no_games_category')} ($_selectedCategory).",
                style: const TextStyle(color: Colors.white70),
              ),
            ],
          ),
        );
      }
    }

    return RefreshIndicator(
      color: AppColors.primary,
      backgroundColor: AppColors.surface,
      onRefresh: () => _loadUserAndGames(forceRefresh: true),
      child: ListView.builder(
        itemCount: filteredGames.length + 1,
        padding: const EdgeInsets.all(16),
        itemBuilder: (context, index) {
          if (index == filteredGames.length) {
            return _buildLoadMoreButton();
          }
          final game = filteredGames[index];
          final whiteUser = game['players']['white']['user'];
          final blackUser = game['players']['black']['user'];

          final whiteName =
              (whiteUser != null ? whiteUser['name'] : 'Anon/AI').toString();
          final blackName =
              (blackUser != null ? blackUser['name'] : 'Anon/AI').toString();

          final cleanUser = _effectiveUser!.trim().toLowerCase();
          final cleanWhite = whiteName.trim().toLowerCase();

          final bool isWhite =
              (cleanWhite == cleanUser || whiteName == _effectiveUser);

          final opponent = isWhite ? blackName : whiteName;
          final myColor = isWhite ? Colors.white : Colors.black;
          final opponentColor = isWhite ? Colors.black : Colors.white;

          final createdAt = DateTime.fromMillisecondsSinceEpoch(
            game['createdAt'],
          );
          final dateStr = DateFormat('dd.MM.yyyy HH:mm').format(createdAt);

          String resultText = AppLocalizations.of(context)!.translate('draw');
          Color resultColor = Colors.grey;
          if (game['winner'] != null) {
            String w = game['winner'].toString().toLowerCase();
            if (w == (isWhite ? 'white' : 'black')) {
              resultText = AppLocalizations.of(context)!.translate('win');
              resultColor = Colors.greenAccent;
            } else if (w == (isWhite ? 'black' : 'white')) {
              resultText = AppLocalizations.of(context)!.translate('loss');
              resultColor = Colors.redAccent;
            }
          }

          String perf = game['perf'] ??
              (_gameSource == 'chesscom'
                  ? (game['rated'] ? 'Rated' : 'Casual')
                  : '?');

          return Card(
            color: AppColors.surfaceLight,
            margin: const EdgeInsets.only(bottom: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            child: InkWell(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => GameReplayPage(
                      gameData: game,
                      currentUsername: _effectiveUser!,
                    ),
                  ),
                );
              },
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
                        color: myColor,
                        border: Border.all(color: Colors.white24, width: 2),
                      ),
                      child: Icon(
                        Icons.person,
                        color: opponentColor == Colors.white
                            ? Colors.black
                            : Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  "vs $opponent",
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              _getPlatformIcon(_gameSource),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(
                                _getSpeedIcon(perf),
                                color: Colors.grey,
                                size: 12,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                "$dateStr • $perf",
                                style: const TextStyle(
                                  color: Colors.grey,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          resultText,
                          style: TextStyle(
                            color: resultColor,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          perf,
                          style: const TextStyle(
                            color: Colors.white38,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSourceButton(String label, String value, IconData icon) {
    final bool isSelected = _gameSource == value;
    Color buttonColor = Colors.white10;
    Color iconColor = Colors.white70;
    Color textColor = Colors.white70;

    if (isSelected) {
      if (value == 'lichess') {
        buttonColor = Colors.blueGrey;
        iconColor = Colors.white;
        textColor = Colors.white;
      } else if (value == 'chesscom') {
        buttonColor = AppColors.chessCom;
        iconColor = Colors.white;
        textColor = Colors.white;
      } else {
        buttonColor = AppColors.primary;
        iconColor = Colors.black;
        textColor = Colors.black;
      }
    }

    Widget iconWidget = Icon(icon, color: iconColor);
    if (value == 'lichess') {
      iconWidget = ColorFiltered(colorFilter: ColorFilter.mode(isSelected ? Colors.white : Colors.white70, BlendMode.srcIn), child: const Text("♞", style: TextStyle(fontSize: 20, height: 1.0)));
    } else if (value == 'chesscom') {
      iconWidget = ColorFiltered(colorFilter: ColorFilter.mode(iconColor, BlendMode.srcIn), child: const Text("♟", style: TextStyle(fontSize: 20, height: 1.0)));
    }

    return InkWell(
      onTap: () {
        if (_gameSource != value) {
          setState(() {
            _gameSource = value;
            _loadUserAndGames();
          });
        }
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: buttonColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? Colors.transparent : Colors.white10,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            iconWidget,
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadMoreButton() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20.0),
      child: Center(
        child: _isFetchingMore
            ? Column(
                children: [
                  const CircularProgressIndicator(color: AppColors.primary),
                  const SizedBox(height: 8),
                  Text(
                    AppLocalizations.of(context)!.translate('fetching_games'),
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                ],
              )
            : ElevatedButton.icon(
                onPressed: () => _loadUserAndGames(loadMore: true),
                icon: const Icon(Icons.download, size: 18),
                label: Text(
                  AppLocalizations.of(context)!.translate('load_older_games'),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.surfaceLight,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                ),
              ),
      ),
    );
  }

  IconData _getSpeedIcon(String speed) {
    final s = speed.toLowerCase();
    if (s.contains('bullet')) return Icons.rocket_launch;
    if (s.contains('blitz')) return Icons.flash_on;
    if (s.contains('rapid')) return Icons.timer;
    if (s.contains('classical')) return Icons.hourglass_bottom;
    return Icons.help_outline;
  }

  Widget _getPlatformIcon(String source) {
    if (source.toLowerCase().contains('lichess')) {
      return const ColorFiltered(colorFilter: ColorFilter.mode(Colors.white, BlendMode.srcIn), child: Text("♞", style: TextStyle(fontSize: 16, height: 1.0)));
    } else {
      return const ColorFiltered(colorFilter: ColorFilter.mode(AppColors.chessCom, BlendMode.srcIn), child: Text("♟", style: TextStyle(fontSize: 16, height: 1.0)));
    }
  }
}
