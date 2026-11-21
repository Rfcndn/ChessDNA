import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart';

import 'l10n/app_localizations.dart';
import 'models/game_view.dart';
import 'pages/about_page.dart';
import 'pages/dna_page.dart';
import 'pages/game_list_page.dart';
import 'pages/game_replay_page.dart';
import 'request.dart';
import 'services/api_client.dart';
import 'services/game_repository.dart';
import 'services/stockfish_service.dart';
import 'theme/app_colors.dart';
import 'theme/app_theme.dart';
import 'widgets/platform_icon.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  StockfishService().init();
  GameRepository.instance.init();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ChessDNA',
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
          for (final supported in supportedLocales) {
            if (supported.languageCode == locale.languageCode) return supported;
          }
        }
        return supportedLocales.first;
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
  final GameRepository _repo = GameRepository.instance;
  final LichessService _lichess = LichessService();

  Map<String, dynamic>? _dailyPuzzle;
  int _selectedIndex = 0;

  AppLocalizations get _l10n => AppLocalizations.of(context)!;

  @override
  void initState() {
    super.initState();
    _fetchDailyPuzzle();
  }

  Future<void> _fetchDailyPuzzle() async {
    final puzzle = await _lichess.fetchDailyPuzzle();
    if (mounted && puzzle != null) setState(() => _dailyPuzzle = puzzle);
  }

  // ----------------------------------------------------------------- actions

  Future<void> _syncAll() async {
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
    if (!mounted) return;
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

  Future<void> _showLoginDialog(GamePlatform platform) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _LoginDialog(
        platform: platform,
        onConnect: (username) => _repo.connect(platform, username),
      ),
    );
  }

  void _showError(AppException e) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_l10n.translate(e.l10nKey)),
        backgroundColor: Colors.redAccent));
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // ---------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('ChessDNA',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: _l10n.translate('about_title'),
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const AboutPage())),
          ),
        ],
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
            label: _l10n.translate('dashboard'),
          ),
          BottomNavigationBarItem(
            icon: const Icon(Icons.videogame_asset),
            label: _l10n.translate('games'),
          ),
          BottomNavigationBarItem(
            icon: const Icon(Icons.analytics),
            label: _l10n.translate('analysis'),
          ),
        ],
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          ListenableBuilder(
            listenable: _repo,
            builder: (context, _) => _buildDashboard(),
          ),
          const GameListPage(),
          const DnaPage(),
        ],
      ),
    );
  }

  Widget _sectionTitle(String key) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(_l10n.translate(key),
            style: const TextStyle(
                fontSize: 18,
                color: Colors.white,
                fontWeight: FontWeight.bold)),
      );

  Widget _buildDashboard() {
    final latest = _repo.latestGame;
    final hasGames = GamePlatform.values.any((p) => _repo.of(p).games.isNotEmpty);

    return RefreshIndicator(
      color: AppColors.primary,
      backgroundColor: AppColors.surface,
      onRefresh: _syncAll,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionTitle('accounts_scores'),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _buildAccountCard(GamePlatform.lichess)),
                const SizedBox(width: 12),
                Expanded(child: _buildAccountCard(GamePlatform.chessCom)),
              ],
            ),
            const SizedBox(height: 30),
            if (latest != null) ...[
              _sectionTitle('latest_game'),
              _buildLatestGameCard(latest.game, latest.platform),
              const SizedBox(height: 30),
            ],
            if (hasGames) ...[
              _sectionTitle('weekly_activity'),
              _buildActivityChart(),
              const SizedBox(height: 30),
            ],
            if (_dailyPuzzle != null) ...[
              _buildDailyPuzzleCard(),
              const SizedBox(height: 20),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildActivityChart() {
    final locale = Localizations.localeOf(context).toString();
    final dayFormat = DateFormat.E(locale);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          for (final day in _repo.weeklyActivity)
            Tooltip(
              message:
                  '${_l10n.translate('games_count').replaceAll('{n}', '${day.games}')}\n${_formatDuration(day.seconds)}',
              triggerMode: TooltipTriggerMode.tap,
              preferBelow: false,
              child: Column(
                children: [
                  Container(
                    width: 24,
                    height: 60,
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      width: 12,
                      height: day.games == 0
                          ? 0
                          : (day.games * 5).clamp(4, 60).toDouble(),
                      decoration: BoxDecoration(
                          color: day.games > 0
                              ? AppColors.primary
                              : Colors.white10,
                          borderRadius: BorderRadius.circular(4)),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(dayFormat.format(day.day),
                      style: const TextStyle(color: Colors.grey, fontSize: 10)),
                ],
              ),
            ),
        ],
      ),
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

  Widget _buildDailyPuzzleCard() {
    final puzzle = _dailyPuzzle!['puzzle'];
    final game = _dailyPuzzle!['game'];
    final rating = puzzle['rating'];
    final themes = (puzzle['themes'] as List?)?.take(2).map((t) {
          final s = t.toString().replaceAllMapped(
              RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}');
          return s.isNotEmpty ? '${s[0].toUpperCase()}${s.substring(1)}' : '';
        }).join(', ') ??
        '';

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
                Text(_l10n.translate('daily_puzzle'),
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
                  child: Text('${_l10n.translate('rating')}: $rating',
                      style: const TextStyle(
                          color: Colors.black,
                          fontWeight: FontWeight.bold,
                          fontSize: 11)),
                )
              ],
            ),
            const SizedBox(height: 8),
            Text('${_l10n.translate('themes')}: $themes',
                style: TextStyle(color: Colors.grey[400], fontSize: 12)),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.push(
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
                                    'user': {
                                      'name': _l10n.translate('daily_puzzle')
                                    }
                                  },
                                  'black': {
                                    'user': const {'name': 'Lichess'},
                                    'rating': rating
                                  }
                                }
                              },
                              currentUsername: _l10n.translate('daily_puzzle'),
                            ))),
                style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orangeAccent,
                    foregroundColor: Colors.black),
                child: Text(_l10n.translate('solve_try')),
              ),
            )
          ],
        ));
  }

  Widget _buildAccountCard(GamePlatform platform) {
    final state = _repo.of(platform);
    final username = state.username;
    final isConnected = username != null;
    final color =
        platform == GamePlatform.lichess ? Colors.white : AppColors.chessCom;
    final displayColor = isConnected ? color : Colors.grey;

    return InkWell(
      onTap: isConnected ? null : () => _showLoginDialog(platform),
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
                PlatformIcon(platform, size: 24, color: displayColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(platform.label,
                            maxLines: 1,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 15)),
                      ),
                      if (isConnected)
                        Text(username,
                            overflow: TextOverflow.ellipsis,
                            style:
                                TextStyle(color: displayColor, fontSize: 13)),
                    ],
                  ),
                ),
                if (state.loading)
                  const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                else if (isConnected)
                  _accountMenu(platform),
              ],
            ),
            if (isConnected && state.profile != null) ...[
              const SizedBox(height: 12),
              _buildRatingRow(state.profile!, platform),
            ] else if (!isConnected) ...[
              const SizedBox(height: 8),
              Text(_l10n.translate('connect_touch'),
                  style: const TextStyle(color: Colors.grey, fontSize: 11))
            ]
          ],
        ),
      ),
    );
  }

  Widget _accountMenu(GamePlatform platform) {
    PopupMenuItem<String> item(String value, IconData icon, Color color) =>
        PopupMenuItem(
          value: value,
          child: Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 8),
              Text(_l10n.translate(value),
                  style: TextStyle(
                      color: color == Colors.white70 ? Colors.white : color,
                      fontSize: 13)),
            ],
          ),
        );

    return PopupMenuButton<String>(
      position: PopupMenuPosition.under,
      offset: const Offset(0, 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.1), width: 1),
      ),
      icon: const Icon(Icons.more_vert, color: Colors.grey, size: 20),
      color: const Color(0xFF1A1A1A),
      elevation: 8,
      onSelected: (value) {
        switch (value) {
          case 'refresh':
            _repo.refresh(platform).catchError((Object e) {
              if (e is AppException && mounted) _showError(e);
              return 0;
            });
          case 'change_account':
            _showLoginDialog(platform);
          case 'disconnect':
            _disconnect(platform);
        }
      },
      itemBuilder: (context) => [
        item('refresh', Icons.refresh, Colors.white70),
        item('change_account', Icons.swap_horiz, Colors.white70),
        const PopupMenuDivider(),
        item('disconnect', Icons.link_off, Colors.redAccent),
      ],
    );
  }

  Widget _buildRatingRow(Map<String, dynamic> stats, GamePlatform platform) {
    int? rating(String speed) => platform == GamePlatform.lichess
        ? (stats['perfs']?[speed]?['rating'] as num?)?.toInt()
        : (stats['chess_$speed']?['last']?['rating'] as num?)?.toInt();

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        _ratingBadge('blitz', rating('blitz'), Colors.yellowAccent),
        _ratingBadge('rapid', rating('rapid'), Colors.greenAccent),
        _ratingBadge('bullet', rating('bullet'), Colors.orangeAccent),
      ],
    );
  }

  Widget _ratingBadge(String speed, int? rating, Color color) {
    if (rating == null) return const SizedBox();
    return Column(
      children: [
        Icon(GameView.speedIcon(speed), color: color, size: 18),
        const SizedBox(height: 4),
        Text('$rating',
            style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 14)),
        Text(GameView.speedLabel(speed, _l10n),
            style:
                TextStyle(color: color.withValues(alpha: 0.7), fontSize: 10)),
      ],
    );
  }

  Widget _buildLatestGameCard(
      Map<String, dynamic> game, GamePlatform platform) {
    final view = GameView(game);
    final username = _repo.of(platform).username ?? '';
    final isUserWhite = view.isWhite(username);
    final opponentColor = isUserWhite ? 'black' : 'white';
    final opponentRating = view.rating(opponentColor);
    final outcome = view.outcome(username);
    final resultColor = GameView.outcomeColor(outcome);
    final date = DateFormat.yMd(Localizations.localeOf(context).toString())
        .format(view.createdAt);

    return InkWell(
      onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) =>
                  GameReplayPage(gameData: game, currentUsername: username))),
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
            Container(
              padding: const EdgeInsets.all(10),
              decoration: const BoxDecoration(
                  shape: BoxShape.circle, color: Colors.black26),
              child:
                  const Icon(Icons.play_arrow, color: Colors.white, size: 24),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Flexible(
                      child: Text(
                          'vs ${view.name(opponentColor, _l10n)}${opponentRating != null ? ' ($opponentRating)' : ''}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 16)),
                    ),
                    const SizedBox(width: 8),
                    PlatformIcon(platform),
                  ]),
                  const SizedBox(height: 4),
                  Row(children: [
                    Icon(GameView.speedIcon(view.speed),
                        color: Colors.grey, size: 14),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                          '${platform.label} • $date • ${GameView.speedLabel(view.speed, _l10n)}',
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
              child: Text(GameView.outcomeLabel(outcome, _l10n),
                  style: TextStyle(
                      color: resultColor, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Username prompt. Connects from inside the dialog so a wrong username can
/// be corrected without typing it again.
class _LoginDialog extends StatefulWidget {
  final GamePlatform platform;
  final Future<void> Function(String username) onConnect;
  const _LoginDialog({required this.platform, required this.onConnect});

  @override
  State<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final username = _controller.text.trim();
    if (username.isEmpty || _busy) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onConnect(username);
      if (mounted) Navigator.pop(context);
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.translate(e.l10nKey);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      backgroundColor: const Color(0xFF1E1E1E),
      title: Text(
          l10n
              .translate('connect_title')
              .replaceAll('{platform}', widget.platform.label),
          style: const TextStyle(color: Colors.white)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.translate('connect_hint'),
              style: const TextStyle(color: Colors.grey, fontSize: 13)),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            autocorrect: false,
            enabled: !_busy,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: l10n.translate('username_hint'),
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: Text(l10n.translate('cancel'))),
        ElevatedButton(
          onPressed: _busy ? null : _submit,
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.black))
              : Text(l10n.translate('connect'),
                  style: const TextStyle(color: Colors.black)),
        )
      ],
    );
  }
}
