import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/player_data.dart';
import '../models/piece_strength_data.dart';
// import '../models/analysis_stats.dart'; // Removed unused
import '../services/storage_service.dart';
import '../request.dart';
import '../calculation.dart';
import '../widgets/analysis_radar_chart.dart';
import '../widgets/player_detail_sheet.dart';
import '../l10n/app_localizations.dart';

class AnalysisComparePage extends StatefulWidget {
  const AnalysisComparePage({super.key});

  @override
  State<AnalysisComparePage> createState() => _AnalysisComparePageState();
}

class _AnalysisComparePageState extends State<AnalysisComparePage> {
  final List<PlayerData> _players = [];
  final StorageService _storageService = StorageService();
  final LichessService _service = LichessService();
  final ChessCalculation _chessCalculation = ChessCalculation();

  String? _loadingStatus;
  List<PlayerData> _savedPlayers = [];
  bool _showAbsolute = false;

  @override
  void initState() {
    super.initState();
    _loadSavedPlayers();
  }

  Future<void> _loadSavedPlayers() async {
    final saved = await _storageService.getSaved();
    if (mounted) {
      setState(() {
        _savedPlayers = saved;
      });
    }
  }

  void _showAddPlayerDialog() {
    final TextEditingController userCtrl = TextEditingController();
    final TextEditingController countCtrl = TextEditingController(text: "50");

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: Text(
            AppLocalizations.of(context)!.translate('add_player_lichess'),
            style: const TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              AppLocalizations.of(context)!.translate('only_lichess_dialog'),
              style: const TextStyle(color: Colors.grey, fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: userCtrl,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText:
                    AppLocalizations.of(context)!.translate('lichess_username'),
                hintStyle: TextStyle(color: Colors.grey[600]),
                enabledBorder: const UnderlineInputBorder(
                    borderSide: BorderSide(color: Colors.grey)),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: countCtrl,
              keyboardType: TextInputType.number,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText:
                    AppLocalizations.of(context)!.translate('game_count_hint'),
                labelText:
                    AppLocalizations.of(context)!.translate('game_count_label'),
                labelStyle: TextStyle(color: Colors.grey[400]),
                hintStyle: TextStyle(color: Colors.grey[600]),
                enabledBorder: const UnderlineInputBorder(
                    borderSide: BorderSide(color: Colors.grey)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(AppLocalizations.of(context)!.translate('cancel'))),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              if (userCtrl.text.isNotEmpty) {
                int count = int.tryParse(countCtrl.text) ?? 50;
                if (count > 250) count = 250;
                if (count < 10) count = 10;
                _analyzePlayer(userCtrl.text.trim(), count: count);
              }
            },
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00E5FF)),
            child: Text(AppLocalizations.of(context)!.translate('add'),
                style: const TextStyle(color: Colors.black)),
          )
        ],
      ),
    );
  }

  Future<void> _analyzePlayer(String username, {int count = 50}) async {
    if (_players.length >= 5) {
      _showError(AppLocalizations.of(context)!.translate('max_players_error'));
      return;
    }
    if (_players
        .any((p) => p.username.toLowerCase() == username.toLowerCase())) {
      _showError(
          AppLocalizations.of(context)!.translate('player_exists_error'));
      return;
    }

    setState(() {
      _loadingStatus =
          "$username: ${AppLocalizations.of(context)!.translate('scanning_games')} ($count)...";
    });

    try {
      // 1. Fetch RAW games from Lichess (fetching more to find analyzed ones)
      // Lichess 'analysed' filter might not be reliable via API or we want to filter manually.
      // fetchGamesForAnalysis fetches games. We will process them.

      final rawGames = await _service.fetchGamesForAnalysis(
          username: username, count: count, onlyAnalysed: true);

      if (rawGames.isEmpty) {
        throw Exception(
            AppLocalizations.of(context)!.translate('no_games_error'));
      }

      // 2. Filter for Analyzed Games ONLY (API should handle this, but keeping check is safe)
      final analyzedGames = rawGames;

      setState(() {
        _loadingStatus =
            "${analyzedGames.length} ${AppLocalizations.of(context)!.translate('processing_games')}";
      });

      // 3. Process
      final processedGames =
          _chessCalculation.processGames(analyzedGames, username);
      if (processedGames.isEmpty) {
        throw Exception(
            AppLocalizations.of(context)!.translate('no_games_error'));
      }

      // 4. Calculate
      final result =
          await compute(ChessValueCalculator.calculate, processedGames);

      // 5. Add
      final newPlayer = PlayerData(
        username: username,
        strengthData:
            PieceStrengthData(result.strengthValues, result.absoluteValues,
                result.sampleCounts),
        stats: result.stats,
        color: _getAvailableColor(),
        gameCount: processedGames.length,
        displayName: username,
      );

      setState(() {
        _players.add(newPlayer);
      });
    } catch (e) {
      _showError(
          "${AppLocalizations.of(context)!.translate('load_error')}: $e");
    } finally {
      setState(() => _loadingStatus = null);
    }
  }

  void _addFromSaved(PlayerData data) {
    if (_players.length >= 5) {
      _showError(AppLocalizations.of(context)!.translate('max_players_error'));
      return;
    }
    if (_players.any((p) => p.username == data.username)) return;

    setState(() {
      // Re-assign color to match current slot
      // We can't easily change final fields, so we copy.
      // Or just allow original color? Better to assign unique color for chart clarity.
      // PlayerData is immutable mostly. Let's create new.

      final newColor = _getAvailableColor();

      final newPlayer = PlayerData(
          username: data.username,
          strengthData: data.strengthData,
          stats: data.stats,
          color: newColor,
          gameCount: data.gameCount,
          displayName: data.displayName,
          timestamp: data.timestamp);

      _players.add(newPlayer);
    });
  }

  Color _getAvailableColor() {
    final usedColors = _players.map((p) => p.color.toARGB32()).toSet();
    final candidates = [
      Colors.cyanAccent,
      Colors.purpleAccent,
      Colors.orangeAccent,
      Colors.greenAccent,
      Colors.pinkAccent,
      Colors.yellowAccent,
    ];

    for (var c in candidates) {
      if (!usedColors.contains(c.toARGB32())) return c;
    }
    return Colors.white;
  }

  void _showSavedPlayersSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.all(16),
          height: MediaQuery.of(context).size.height * 0.6,
          child: Column(
            children: [
              Text(AppLocalizations.of(context)!.translate('saved_profiles'),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              Expanded(
                  child: _savedPlayers.isEmpty
                      ? Center(
                          child: Text(
                              AppLocalizations.of(context)!
                                  .translate('no_saved_profiles'),
                              style: const TextStyle(color: Colors.grey)))
                      : ListView.builder(
                          itemCount: _savedPlayers.length,
                          itemBuilder: (ctx, index) {
                            final p = _savedPlayers[index];
                            return ListTile(
                              leading: Icon(Icons.person, color: p.color),
                              title: Text(p.name,
                                  style: const TextStyle(color: Colors.white)),
                              subtitle: Text(
                                  DateFormat('dd.MM.yyyy').format(p.timestamp),
                                  style: const TextStyle(color: Colors.grey)),
                              trailing: IconButton(
                                icon: const Icon(Icons.add_circle,
                                    color: Color(0xFF00E5FF)),
                                onPressed: () {
                                  _addFromSaved(p);
                                  Navigator.pop(ctx);
                                },
                              ),
                            );
                          },
                        ))
            ],
          ),
        );
      },
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.redAccent),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Header
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                  AppLocalizations.of(context)!
                      .translate('power_analysis_compare'),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold)),
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.favorite, color: Colors.pinkAccent),
                    onPressed: _showSavedPlayersSheet,
                    tooltip: AppLocalizations.of(context)!.translate('saved'),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add, color: Color(0xFF00E5FF)),
                    onPressed: _showAddPlayerDialog,
                    tooltip:
                        AppLocalizations.of(context)!.translate('add_player'),
                  ),
                ],
              )
            ],
          ),
        ),

        if (_loadingStatus != null)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: LinearProgressIndicator(
                backgroundColor: Colors.white10, color: Color(0xFF00E5FF)),
          ),
        if (_loadingStatus != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(_loadingStatus!,
                style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 12)),
          ),

        // Chart
        if (_players.isNotEmpty)
          SizedBox(
            height: MediaQuery.of(context).size.height * 0.35,
            child: AnalysisRadarChart(
              players: _players,
              showAbsolute: _showAbsolute,
              onToggleChanged: (val) => setState(() => _showAbsolute = val),
            ),
          )
        else
          Expanded(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.radar, size: 64, color: Colors.white10),
                  const SizedBox(height: 16),
                  Text(
                      AppLocalizations.of(context)!
                          .translate('add_player_hint'),
                      style: const TextStyle(color: Colors.grey)),
                  Text(
                      AppLocalizations.of(context)!
                          .translate('only_lichess_hint'),
                      style: const TextStyle(color: Colors.grey, fontSize: 10)),
                ],
              ),
            ),
          ),

        // List
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _players.length,
            itemBuilder: (context, index) {
              final player = _players[index];
              return _buildPlayerCard(player);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildPlayerCard(PlayerData player) {
    // Reusing similar design but simplified
    final dateStr = DateFormat('dd.MM HH:mm').format(player.timestamp);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: player.color.withValues(alpha: 0.5)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(
                  backgroundColor: player.color,
                  radius: 16,
                  child:
                      const Icon(Icons.person, color: Colors.black, size: 20)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(player.name,
                        style: TextStyle(
                            color: player.color,
                            fontWeight: FontWeight.bold,
                            fontSize: 16)),
                    Text(
                        "${AppLocalizations.of(context)!.translate('games_prefix')}: ${player.gameCount} | $dateStr",
                        style:
                            TextStyle(color: Colors.grey[400], fontSize: 11)),
                  ],
                ),
              ),
              IconButton(
                  onPressed: () {
                    showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (_) => PlayerDetailSheet(player: player));
                  },
                  icon: const Icon(Icons.info_outline, color: Colors.white60)),
              IconButton(
                  onPressed: () {
                    setState(() => _players.remove(player));
                  },
                  icon: const Icon(Icons.close, color: Colors.redAccent)),
            ],
          ),
          if (player.stats != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 44, top: 4),
                child: InkWell(
                    onTap: () {
                      showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          backgroundColor: Colors.transparent,
                          builder: (_) => PlayerDetailSheet(player: player));
                    },
                    child: Text(
                        AppLocalizations.of(context)!.translate('details_link'),
                        style: TextStyle(
                            color: player.color,
                            fontSize: 12,
                            decoration: TextDecoration.underline))),
              ),
            )
        ],
      ),
    );
  }
}
