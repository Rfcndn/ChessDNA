import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'request.dart';
import 'services/storage_service.dart';
import 'pages/game_list_page.dart';
import 'services/chess_com_service.dart';
import 'services/stockfish_service.dart';
import 'pages/game_replay_page.dart';
import 'pages/analysis_compare_page.dart';
import 'theme/app_theme.dart';
import 'theme/app_colors.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'l10n/app_localizations.dart';
import 'widgets/ai_coach_card.dart';
import 'calculation.dart';
import 'models/analysis_stats.dart';
import 'package:flutter/foundation.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Initialize Stockfish early as a singleton
  StockfishService().init();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chess Analysis',
      theme: AppTheme.darkTheme,
      home: const AnalysisHomePage(),
      supportedLocales: const [
        Locale('en', 'US'),
        Locale('tr', 'TR'),
      ],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      localeResolutionCallback: (locale, supportedLocales) {
        if (locale != null) {
          for (var supportedLocale in supportedLocales) {
            if (supportedLocale.languageCode == locale.languageCode) {
              return supportedLocale;
            }
          }
        }
        return supportedLocales.first; // Default to English
      },
    );
  }
}

class AnalysisHomePage extends StatefulWidget {
  const AnalysisHomePage({super.key});

  @override
  State<AnalysisHomePage> createState() => _AnalysisHomePageState();
}

class _AnalysisHomePageState extends State<AnalysisHomePage> {
  // final TextEditingController _usernameController = TextEditingController(); // Unused

  final StorageService _storageService = StorageService();

  // Cache for saved players - Moved to Analysis page
  // List<PlayerData> _savedPlayers = [];

  // My Profile
  // String? _ownerUsername; // Legacy/Lichess

  // New Profile State
  // New Profile State
  String? _lichessUser;
  String? _chessComUser;
  bool _isLichessLoading = false;
  bool _isChessComLoading = false;

  // Latest Game
  Map<String, dynamic>? _latestGame;
  String? _latestGameSource;
  // bool _isLatestGameLoading = false; // Unused

  // bool _showAbsolute = false; // Unused in main.dart now

  // Dashboard Stats
  Map<String, dynamic>? _lichessStats;
  Map<String, dynamic>? _chessComStats;
  Map<String, dynamic>? _dailyPuzzle;
  CoachInsight? _coachInsight;
  List<Map<String, dynamic>> _lastGamesLichess = [];
  List<Map<String, dynamic>> _lastGamesChessCom = [];

  // Service & Calculator
  final LichessService _service = LichessService();
  final ChessComService _chessComService = ChessComService();
  final ChessCalculation _calculation = ChessCalculation();

  // Navigation
  int _selectedIndex = 0; // 0: Radar Analysis, 1: Game Replay

  @override
  void initState() {
    super.initState();
    _loadSavedData();
    _fetchDailyPuzzle();
  }

  Future<void> _fetchDailyPuzzle() async {
    final puzzle = await _service.fetchDailyPuzzle();
    if (mounted && puzzle != null) {
      setState(() => _dailyPuzzle = puzzle);
    }
  }

  Future<void> _loadSavedData() async {
    final lichessUser = await _storageService.getLichessProfile();
    final chessComUser = await _storageService.getChessComProfile();

    setState(() {
      _lichessUser = lichessUser;
      _chessComUser = chessComUser;
    });

    // Load Cached Games & Refresh
    if (lichessUser != null) await _connectLichess(lichessUser, useCache: true);
    if (chessComUser != null) {
      await _connectChessCom(chessComUser, useCache: true);
    }

    // Auto-Sync
    _syncGames();

    // Initial Insight
    _calculateCoachInsight();
  }

  Future<void> _calculateCoachInsight() async {
    List<Map<String, dynamic>> allGames = [];
    String? targetUser;

    if (_lichessUser != null && _lastGamesLichess.isNotEmpty) {
      allGames = _lastGamesLichess;
      targetUser = _lichessUser;
    } else if (_chessComUser != null && _lastGamesChessCom.isNotEmpty) {
      allGames = _lastGamesChessCom;
      targetUser = _chessComUser;
    }

    if (allGames.isEmpty || targetUser == null) return;

    try {
      final processed = _calculation.processGames(allGames, targetUser);
      // Ensure we only use analysed games for Lichess if possible,
      // but processGames handles filtering internally too.
      final result = await compute(ChessValueCalculator.calculate, processed);
      if (mounted) {
        setState(() {
          _coachInsight = result.coachInsight;
        });
      }
    } catch (e) {
      debugPrint("Coach calculation error: $e");
    }
  }

  Future<void> _syncGames() async {
    // 1. Lichess Sync
    if (_lichessUser != null && _lastGamesLichess.isNotEmpty) {
      try {
        final lastTime = _lastGamesLichess.first['createdAt'] ?? 0;
        final fresh = await _service.fetchGamesForAnalysis(
            username: _lichessUser!, count: 20);

        final newGames =
            fresh.where((g) => (g['createdAt'] ?? 0) > lastTime).toList();

        if (newGames.isNotEmpty) {
          setState(() {
            _lastGamesLichess.insertAll(0, newGames);
            _lastGamesLichess.sort((a, b) =>
                (b['createdAt'] as int).compareTo(a['createdAt'] as int));
            if (_lastGamesLichess.length > 100) {
              _lastGamesLichess = _lastGamesLichess.sublist(0, 100);
            }
          });

          await _storageService.saveCachedGames('Lichess', _lastGamesLichess);
          _updateLatestGame(_lastGamesLichess, "Lichess");

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(
                    "Lichess: ${newGames.length} ${AppLocalizations.of(context)!.translate('new_games')}"),
                backgroundColor: Colors.green));
          }
        }
      } catch (e) {
        debugPrint("Lichess sync error: $e");
      }
    }

    // 2. Chess.com Sync
    if (_chessComUser != null && _lastGamesChessCom.isNotEmpty) {
      try {
        final lastTime = _lastGamesChessCom.first['createdAt'] ?? 0;
        final fresh = await _chessComService.fetchGames(
            username: _chessComUser!, count: 20);

        final newGames =
            fresh.where((g) => (g['createdAt'] ?? 0) > lastTime).toList();

        if (newGames.isNotEmpty) {
          setState(() {
            _lastGamesChessCom.insertAll(0, newGames);
            _lastGamesChessCom.sort((a, b) =>
                (b['createdAt'] as int).compareTo(a['createdAt'] as int));
            if (_lastGamesChessCom.length > 100) {
              _lastGamesChessCom = _lastGamesChessCom.sublist(0, 100);
            }
          });

          await _storageService.saveCachedGames(
              'Chess.com', _lastGamesChessCom);
          _updateLatestGame(_lastGamesChessCom, "Chess.com");

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(
                    "Chess.com: ${newGames.length} ${AppLocalizations.of(context)!.translate('new_games')}"),
                backgroundColor: Colors.green));
          }
        }
      } catch (e) {
        debugPrint("Chess.com sync error: $e");
      }
    }
  }

  Future<void> _connectLichess(String username, {bool useCache = false}) async {
    setState(() {
      _isLichessLoading = true;
      _isLichessLoading = true;
    });

    try {
      // 1. Fetch Stats
      final stats = await _service.fetchUserProfile(username);
      if (stats != null) {
        setState(() => _lichessStats = stats);
        // Save profile immediately once valid stats are returned
        await _storageService.setLichessProfile(username);
        setState(() => _lichessUser = username);
      }

      // 2. Fetch Games
      List<Map<String, dynamic>> rawGames = [];

      if (useCache) {
        rawGames = await _storageService.getCachedGames('Lichess');
      }

      if (rawGames.isEmpty || !useCache) {
        rawGames = await _service.fetchGamesForAnalysis(
            username: username, count: 100);
        if (rawGames.isNotEmpty) {
          await _storageService.saveCachedGames('Lichess', rawGames);
        }
      }

      if (rawGames.isNotEmpty) {
        _updateLatestGame(rawGames, "Lichess");
        setState(() {
          _lastGamesLichess = rawGames;
        });
        _calculateCoachInsight();
      }
    } catch (e) {
      if (!useCache && mounted) {
        _showError(
            "${AppLocalizations.of(context)!.translate('load_error')}: $e");
      }
    } finally {
      setState(() {
        _isLichessLoading = false;
      });
    }
  }

  Future<void> _connectChessCom(String username,
      {bool useCache = false}) async {
    setState(() {
      _isChessComLoading = true;
      _isChessComLoading = true;
    });

    try {
      // 1. Fetch Stats
      final stats = await _chessComService.fetchUserStats(username);
      if (stats != null) {
        setState(() => _chessComStats = stats);
        // Save profile immediately once valid stats are returned
        await _storageService.setChessComProfile(username);
        setState(() => _chessComUser = username);
      }

      List<Map<String, dynamic>> rawGames = [];

      if (useCache) {
        rawGames = await _storageService.getCachedGames('Chess.com');
      }

      if (rawGames.isEmpty || !useCache) {
        rawGames =
            await _chessComService.fetchGames(username: username, count: 100);
        if (rawGames.isNotEmpty) {
          await _storageService.saveCachedGames('Chess.com', rawGames);
        }
      }

      if (rawGames.isNotEmpty) {
        _updateLatestGame(rawGames, "Chess.com");
        setState(() {
          _lastGamesChessCom = rawGames;
        });
        _calculateCoachInsight();
      }
    } catch (e) {
      if (!useCache) _showError("Chess.com Hatası: $e");
    } finally {
      setState(() {
        _isChessComLoading = false;
      });
    }
  }

  void _updateLatestGame(List<Map<String, dynamic>> games, String source) {
    if (games.isEmpty) return;

    // Simple approach: Take the first one (usually newest)
    final rawGame = games.first;

    // Validate timestamp vs current latest
    int newTime = 0;
    if (rawGame.containsKey('createdAt')) newTime = rawGame['createdAt'];
    if (rawGame.containsKey('end_time')) newTime = rawGame['end_time'];

    int oldTime = 0;
    if (_latestGame != null) {
      if (_latestGame!.containsKey('createdAt')) {
        oldTime = _latestGame!['createdAt'];
      }
      if (_latestGame!.containsKey('end_time')) {
        oldTime = _latestGame!['end_time'];
      }
    }

    if (newTime >= oldTime) {
      setState(() {
        _latestGame = rawGame;
        _latestGameSource = source;
      });
    }
  }

  void _showLoginDialog(String platform) {
    final TextEditingController textCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: Text(
            "$platform ${AppLocalizations.of(context)!.translate('login_title_suffix')}",
            style: const TextStyle(color: Colors.white)),
        content: TextField(
          controller: textCtrl,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: AppLocalizations.of(context)!.translate('username_hint'),
            hintStyle: TextStyle(color: Colors.grey[600]),
            enabledBorder: const UnderlineInputBorder(
                borderSide: BorderSide(color: Colors.grey)),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(AppLocalizations.of(context)!.translate('cancel'))),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              if (textCtrl.text.isNotEmpty) {
                if (platform == "Lichess") {
                  _connectLichess(textCtrl.text.trim());
                }
                if (platform == "Chess.com") {
                  _connectChessCom(textCtrl.text.trim());
                }
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            child: Text(AppLocalizations.of(context)!.translate('connect'),
                style: const TextStyle(color: Colors.black)),
          )
        ],
      ),
    );
  }

  Future<void> _disconnectProfile(String platform) async {
    setState(() {
      if (platform == "Lichess") {
        _lichessUser = null;
        _lichessStats = null;
        _lastGamesLichess = [];
        _storageService.clearLichessProfile();
      } else {
        _chessComUser = null;
        _chessComStats = null;
        _lastGamesChessCom = [];
        _storageService.clearChessComProfile();
      }
    });

    // Clear latest game if it belongs to the disconnected platform
    if (_latestGameSource == platform) {
      setState(() {
        _latestGame = null;
        _latestGameSource = null;
      });

      // Try to fallback to the other platform's latest game if available
      if (platform == "Lichess" && _lastGamesChessCom.isNotEmpty) {
        _updateLatestGame(_lastGamesChessCom, "Chess.com");
      } else if (platform == "Chess.com" && _lastGamesLichess.isNotEmpty) {
        _updateLatestGame(_lastGamesLichess, "Lichess");
      }
    }

    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            "$platform ${AppLocalizations.of(context)!.translate('disconnect')}")));
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.redAccent),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('ChessDNA',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: (index) => setState(() => _selectedIndex = index),
        backgroundColor: AppColors.surface,
        selectedItemColor: AppColors.primary,
        unselectedItemColor: Colors.grey,
        items: [
          BottomNavigationBarItem(
            icon: const Icon(Icons.dashboard),
            label: AppLocalizations.of(context)!.translate('dashboard'),
          ),
          BottomNavigationBarItem(
            icon: const Icon(Icons.videogame_asset),
            label: AppLocalizations.of(context)!.translate('games'),
          ),
          BottomNavigationBarItem(
            icon: const Icon(Icons.analytics),
            label: AppLocalizations.of(context)!.translate('analysis'),
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    return IndexedStack(
      index: _selectedIndex,
      children: [
        _buildDashboard(),
        GameListPage(lichessUser: _lichessUser, chessComUser: _chessComUser),
        const AnalysisComparePage(),
      ],
    );
  }

  Widget _buildDashboard() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. ACCOUNTS SECTION (Side-by-Side)
          Text(AppLocalizations.of(context)!.translate('accounts_scores'),
              style: const TextStyle(
                  fontSize: 18,
                  color: Colors.white,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _buildAccountCard(
                  title: "Lichess",
                  username: _lichessUser,
                  isLoading: _isLichessLoading,
                  onConnect: () => _showLoginDialog("Lichess"),
                  logoAsset: 'assets/lichess_logo.svg',
                  stats: _lichessStats,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildAccountCard(
                  title: "Chess.com",
                  username: _chessComUser,
                  isLoading: _isChessComLoading,
                  onConnect: () => _showLoginDialog("Chess.com"),
                  logoAsset: 'assets/chesscom_logo.svg',
                  stats: _chessComStats,
                  color: const Color(0xFF81B64C),
                ),
              ),
            ],
          ),

          const SizedBox(height: 30),

          // 1.5 AI COACH SECTION
          if (_coachInsight != null) ...[
            AICoachCard(insight: _coachInsight!),
            const SizedBox(height: 30),
          ],

          // 2. LATEST GAME SECTION
          if (_latestGame != null) ...[
            Text(AppLocalizations.of(context)!.translate('latest_game'),
                style: const TextStyle(
                    fontSize: 18,
                    color: Colors.white,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            _buildLatestGameCard(),
            const SizedBox(height: 30),
          ],

          // 3. ACTIVITY
          if (_lastGamesLichess.isNotEmpty ||
              _lastGamesChessCom.isNotEmpty) ...[
            Text(AppLocalizations.of(context)!.translate('weekly_activity'),
                style: const TextStyle(
                    fontSize: 18,
                    color: Colors.white,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            _buildActivityChart(),
            const SizedBox(height: 30),
          ],

          // 4. PUZZLE (Bottom)
          if (_dailyPuzzle != null) ...[
            _buildDailyPuzzleCard(),
            const SizedBox(height: 20),
          ],
        ],
      ),
    );
  }

  // Weekly Activity Chart
  Widget _buildActivityChart() {
    // Merge dates from both sources
    final Map<int, int> activity = {};
    // Helper to add
    void process(List<Map<String, dynamic>> games) {
      for (var g in games) {
        int ts = 0;
        if (g.containsKey('createdAt')) ts = g['createdAt'];
        if (g.containsKey('end_time')) ts = g['end_time'] * 1000;
        if (ts == 0) continue;

        final date = DateTime.fromMillisecondsSinceEpoch(ts);
        // Normalize to day (eliminate hours)
        final day =
            DateTime(date.year, date.month, date.day).millisecondsSinceEpoch;
        activity[day] = (activity[day] ?? 0) + 1;
      }
    }

    process(_lastGamesLichess);
    process(_lastGamesChessCom);

    // Get last 7 days keys
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    List<Widget> bars = [];

    for (int i = 6; i >= 0; i--) {
      final d = today.subtract(Duration(days: i));
      final ts = d.millisecondsSinceEpoch;
      final count = activity[ts] ?? 0;

      // Scale height (max 50px for 10 games)
      double h = (count * 5).toDouble();
      if (h > 60) h = 60;
      if (h < 4) h = 4;
      if (count == 0) h = 0;

      final color = count > 0 ? AppColors.primary : Colors.white10;
      final dayName = _getDayName(d.weekday);

      bars.add(Column(
        children: [
          Container(
            width: 24,
            height: 60,
            alignment: Alignment.bottomCenter,
            child: Container(
              width: 12,
              height: h,
              decoration: BoxDecoration(
                  color: color, borderRadius: BorderRadius.circular(4)),
            ),
          ),
          const SizedBox(height: 4),
          Text(dayName,
              style: const TextStyle(color: Colors.grey, fontSize: 10))
        ],
      ));
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: bars,
      ),
    );
  }

  String _getDayName(int weekday) {
    // 2024-01-01 is Monday. weekday 1=Mon.
    // DateFormat.E() gives Mon/Tue etc. localized.
    return DateFormat.E(Localizations.localeOf(context).toString())
        .format(DateTime(2024, 1, 1).add(Duration(days: weekday - 1)));
  }

  Widget _buildDailyPuzzleCard() {
    final puzzle = _dailyPuzzle!['puzzle'];
    final game = _dailyPuzzle!['game'];
    final id = puzzle['id'];
    final rating = puzzle['rating'];
    final themes = (puzzle['themes'] as List?)?.take(2).join(", ") ?? "";
    final fen = game['fen'];

    return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [
            Colors.orangeAccent.withValues(alpha: 0.1),
            Colors.deepOrange.withValues(alpha: 0.1)
          ]),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.extension, color: Colors.orangeAccent),
                const SizedBox(width: 8),
                Text(AppLocalizations.of(context)!.translate('daily_puzzle'),
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 16)),
                const Spacer(),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                      color: Colors.orangeAccent,
                      borderRadius: BorderRadius.circular(12)),
                  child: Text(
                      "${AppLocalizations.of(context)!.translate('rating')}: $rating",
                      style: const TextStyle(
                          color: Colors.black,
                          fontWeight: FontWeight.bold,
                          fontSize: 11)),
                )
              ],
            ),
            const SizedBox(height: 8),
            Text(
                "${AppLocalizations.of(context)!.translate('themes')}: $themes...",
                style: TextStyle(color: Colors.grey[400], fontSize: 12)),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  // Navigate to Replay Page with Puzzle setup could be cool
                  // Or just open link. For now let's reuse GameReplayPage if possible or Just SHOW it.
                  // Ideally: Launch URL or create custom Puzzle Page.
                  // MVP: SnackBar "Puzzle ID: $id"

                  // Let's try to open in Replay Page with FEN
                  Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => GameReplayPage(
                                gameData: {
                                  'id': id,
                                  'moves': game['pgn'],
                                  'initialPly': puzzle['initialPly'],
                                  'solution': puzzle['solution'],
                                  'startFen': fen,
                                  'players': {
                                    'white': const {
                                      'user': {'name': 'Puzzle'}
                                    },
                                    'black': {
                                      'user': const {'name': 'Lichess'},
                                      'rating': rating
                                    }
                                  }
                                },
                                currentUsername: 'Puzzle',
                              )));
                },
                style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orangeAccent,
                    foregroundColor: Colors.black),
                child:
                    Text(AppLocalizations.of(context)!.translate('solve_try')),
              ),
            )
          ],
        ));
  }

  Widget _buildAccountCard({
    required String title,
    required String? username,
    required bool isLoading,
    required VoidCallback onConnect,
    required String
        logoAsset, // We'll ignore this or use it as key, but use hardcoded icons/network for now
    required Map<String, dynamic>? stats,
    required Color color,
  }) {
    final isConnected = username != null;
    final displayColor = isConnected ? color : Colors.grey;

    return InkWell(
      onTap: isConnected ? null : onConnect,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surfaceLight,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: isConnected ? color : Colors.white10),
        ),
        child: Column(
          children: [
            Row(
              children: [
                if (title == "Lichess")
                  Image.network(
                    'https://raw.githubusercontent.com/lichess-org/lila/master/public/images/favicon-32-w.png',
                    width: 24,
                    height: 24,
                    color: isConnected ? null : Colors.grey,
                    errorBuilder: (_, __, ___) =>
                        Icon(Icons.nights_stay, color: displayColor, size: 24),
                  )
                else
                  Icon(Icons.extension, color: displayColor, size: 24),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 15)),
                      if (isConnected)
                        Text(username,
                            style:
                                TextStyle(color: displayColor, fontSize: 13)),
                    ],
                  ),
                ),
                if (isLoading)
                  const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                else if (isConnected)
                  PopupMenuButton<String>(
                    position: PopupMenuPosition.under,
                    offset: const Offset(0, 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.1), width: 1),
                    ),
                    icon: const Icon(Icons.more_vert,
                        color: Colors.grey, size: 20),
                    onSelected: (value) {
                      if (value == 'refresh') {
                        if (title == "Lichess") {
                          _connectLichess(username, useCache: false);
                        } else {
                          _connectChessCom(username, useCache: false);
                        }
                      } else if (value == 'change') {
                        _showLoginDialog(title);
                      } else if (value == 'disconnect') {
                        _disconnectProfile(title);
                      }
                    },
                    color: const Color(0xFF1A1A1A), // Solid dark background
                    elevation: 8,
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'refresh',
                        child: Row(
                          children: [
                            const Icon(Icons.refresh,
                                size: 18, color: Colors.white70),
                            const SizedBox(width: 8),
                            Text(
                                AppLocalizations.of(context)!
                                    .translate('refresh'),
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 13)),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'change',
                        child: Row(
                          children: [
                            const Icon(Icons.swap_horiz,
                                size: 18, color: Colors.white70),
                            const SizedBox(width: 8),
                            Text(
                                AppLocalizations.of(context)!
                                    .translate('change_account'),
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 13)),
                          ],
                        ),
                      ),
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'disconnect',
                        child: Row(
                          children: [
                            const Icon(Icons.link_off,
                                size: 18, color: Colors.redAccent),
                            const SizedBox(width: 8),
                            Text(
                                AppLocalizations.of(context)!
                                    .translate('disconnect'),
                                style: const TextStyle(
                                    color: Colors.redAccent, fontSize: 13)),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            if (isConnected && stats != null) ...[
              const SizedBox(height: 12),
              _buildRatingRow(stats, title == "Lichess"),
            ] else if (!isConnected) ...[
              const SizedBox(height: 8),
              Text(AppLocalizations.of(context)!.translate('connect_touch'),
                  style: const TextStyle(color: Colors.grey, fontSize: 11))
            ]
          ],
        ),
      ),
    );
  }

  Widget _buildRatingRow(Map<String, dynamic> stats, bool isLichess) {
    // Normalization
    int? blitz, rapid, bullet;

    if (isLichess) {
      // Lichess: perfs -> blitz -> rating
      blitz = stats['perfs']?['blitz']?['rating'];
      rapid = stats['perfs']?['rapid']?['rating'];
      bullet = stats['perfs']?['bullet']?['rating'];
    } else {
      // Chess.com: chess_blitz -> last -> rating
      blitz = stats['chess_blitz']?['last']?['rating'];
      rapid = stats['chess_rapid']?['last']?['rating'];
      bullet = stats['chess_bullet']?['last']?['rating'];
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        _ratingBadge("Blitz", blitz, Icons.flash_on, Colors.yellowAccent),
        _ratingBadge("Rapid", rapid, Icons.timer, Colors.greenAccent),
        _ratingBadge(
            "Bullet", bullet, Icons.rocket_launch, Colors.orangeAccent),
      ],
    );
  }

  Widget _ratingBadge(String label, int? rating, IconData icon, Color color) {
    if (rating == null) return const SizedBox();
    return Column(
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(height: 4),
        Text("$rating",
            style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 14)),
        Text(label,
            style:
                TextStyle(color: color.withValues(alpha: 0.7), fontSize: 10)),
      ],
    );
  }

  // To check if we are syncing manually
  bool _isManualSyncing = false;

  Future<void> _manualSync() async {
    setState(() => _isManualSyncing = true);
    await _syncGames();
    setState(() => _isManualSyncing = false);
  }

  Widget _buildLatestGameCard() {
    if (_latestGame == null) return const SizedBox();

    // Parse simplified data
    final game = _latestGame!;
    final source = _latestGameSource; // "Lichess" or "Chess.com"

    final players = game['players'];
    final white = players['white'];
    final black = players['black'];
    final whiteName = white['user']?['name'] ?? 'Anon';
    final blackName = black['user']?['name'] ?? 'Anon';
    final whiteRating = white['rating'] ?? '?';
    final blackRating = black['rating'] ?? '?';

    final speed = game['perf'] ?? game['speed'] ?? 'unknown';

    // Determine winner
    String result = AppLocalizations.of(context)!.translate('ongoing');
    final status = game['status'];
    final winner = game['winner'];

    Color resultColor = Colors.grey;
    if (winner == 'white') {
      result = AppLocalizations.of(context)!.translate('white_won');
      resultColor = Colors.greenAccent;
    } else if (winner == 'black') {
      result = AppLocalizations.of(context)!.translate('black_won');
      resultColor = Colors.redAccent;
    } else if (status == 'draw') {
      result = AppLocalizations.of(context)!.translate('draw');
    }

    // Orientation: User is White?
    bool isUserWhite = false;
    if (source == "Lichess" && _lichessUser != null) {
      isUserWhite = whiteName.toLowerCase() == _lichessUser!.toLowerCase();
    } else if (source == "Chess.com" && _chessComUser != null) {
      isUserWhite = whiteName.toLowerCase() == _chessComUser!.toLowerCase();
    }

    if (winner != null) {
      if ((winner == 'white' && isUserWhite) ||
          (winner == 'black' && !isUserWhite)) {
        result = AppLocalizations.of(context)!.translate('win');
        resultColor = Colors.greenAccent;
      } else if ((winner == 'white' && !isUserWhite) ||
          (winner == 'black' && isUserWhite)) {
        result = AppLocalizations.of(context)!.translate('loss');
        resultColor = Colors.redAccent;
      }
    }

    final opponent = isUserWhite ? blackName : whiteName;
    final opponentRating = isUserWhite ? blackRating : whiteRating;

    return InkWell(
      onTap: () {
        Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => GameReplayPage(
                      gameData: game,
                      currentUsername: isUserWhite ? whiteName : blackName,
                    )));
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [
            const Color(0xFF00E5FF).withValues(alpha: 0.15),
            Colors.purpleAccent.withValues(alpha: 0.15)
          ]),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white24),
        ),
        child: Row(
          children: [
            // Icon
            Container(
              padding: const EdgeInsets.all(10),
              decoration: const BoxDecoration(
                  shape: BoxShape.circle, color: Colors.black26),
              child:
                  const Icon(Icons.play_arrow, color: Colors.white, size: 24),
            ),
            const SizedBox(width: 16),
            // Details
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Flexible(
                      child: Text("vs $opponent ($opponentRating)",
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 16)),
                    ),
                    const SizedBox(width: 8),
                    _getPlatformIcon(source ?? 'Lichess'),
                  ]),
                  const SizedBox(height: 4),
                  Row(children: [
                    Icon(_getSpeedIcon(speed.toString()),
                        color: Colors.grey, size: 14),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                          "$source • ${DateTime.fromMillisecondsSinceEpoch(game['createdAt'] is int ? game['createdAt'] : 0).toString().split(' ')[0]} • $speed",
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.grey, fontSize: 12)),
                    ),
                  ]),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                  color: resultColor.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(20),
                  border:
                      Border.all(color: resultColor.withValues(alpha: 0.5))),
              child: Text(result,
                  style: TextStyle(
                      color: resultColor, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 12),
            _isManualSyncing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : InkWell(
                    onTap: _manualSync,
                    child: const Icon(Icons.refresh,
                        size: 20, color: Colors.white30),
                  ),
          ],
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
    if (source == 'Lichess') {
      return Image.network(
        'https://raw.githubusercontent.com/lichess-org/lila/master/public/images/favicon-32-w.png',
        width: 16,
        height: 16,
        errorBuilder: (_, __, ___) =>
            const Icon(Icons.nights_stay, size: 16, color: Colors.white),
      );
    } else {
      return const Icon(Icons.extension, size: 16, color: Colors.green);
    }
  }
}
