import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/player_data.dart';
import '../models/piece_strength_data.dart';
import '../services/storage_service.dart';
import '../request.dart';
import '../services/api_client.dart';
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

  Future<void> _showAddPlayerDialog() async {
    final request = await showDialog<(String, int)>(
      context: context,
      builder: (_) => const _AddPlayerDialog(),
    );
    if (request != null) _analyzePlayer(request.$1, count: request.$2);
  }

  Future<void> _analyzePlayer(String username, {int count = 50}) async {
    final l10n = AppLocalizations.of(context)!;
    if (_loadingStatus != null) return; // one analysis at a time
    if (_players.length >= 5) {
      _showError(l10n.translate('max_players_error'));
      return;
    }
    if (_players
        .any((p) => p.username.toLowerCase() == username.toLowerCase())) {
      _showError(l10n.translate('player_exists_error'));
      return;
    }

    setState(() {
      _loadingStatus =
          "$username: ${l10n.translate('scanning_games')} ($count)...";
    });

    try {
      final rawGames = await _service.fetchGamesForAnalysis(
          username: username, count: count, onlyAnalysed: true);
      if (!mounted) return;

      final processedGames =
          _chessCalculation.processGames(rawGames, username);
      if (processedGames.isEmpty) {
        throw const AppException(AppErrorCode.noGames);
      }

      setState(() {
        _loadingStatus =
            "${processedGames.length} ${l10n.translate('processing_games')}";
      });

      final result =
          await compute(ChessValueCalculator.calculate, processedGames);
      if (!mounted) return;

      final newPlayer = PlayerData(
        username: username,
        strengthData: PieceStrengthData(result.strengthValues,
            result.absoluteValues, result.sampleCounts),
        stats: result.stats,
        coachInsight: result.coachInsight,
        color: _getAvailableColor(),
        gameCount: processedGames.length,
        displayName: username,
      );

      setState(() => _players.add(newPlayer));
      await _storageService.saveToFavorites(newPlayer);
      await _loadSavedPlayers();
    } on AppException catch (e) {
      _showError(l10n.translate(e.l10nKey));
    } finally {
      if (mounted) setState(() => _loadingStatus = null);
    }
  }

  void _addFromSaved(PlayerData data) {
    if (_players.length >= 5) {
      _showError(AppLocalizations.of(context)!.translate('max_players_error'));
      return;
    }
    if (_players.any(
        (p) => p.username.toLowerCase() == data.username.toLowerCase())) {
      return;
    }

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
          coachInsight: data.coachInsight,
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
                    onPressed:
                        _loadingStatus == null ? _showAddPlayerDialog : null,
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

/// Asks for a Lichess username and how many analysed games to use.
class _AddPlayerDialog extends StatefulWidget {
  const _AddPlayerDialog();

  @override
  State<_AddPlayerDialog> createState() => _AddPlayerDialogState();
}

class _AddPlayerDialogState extends State<_AddPlayerDialog> {
  final TextEditingController _user = TextEditingController();
  final TextEditingController _count = TextEditingController(text: '50');

  @override
  void dispose() {
    _user.dispose();
    _count.dispose();
    super.dispose();
  }

  void _submit() {
    final username = _user.text.trim();
    if (username.isEmpty) return;
    final count = (int.tryParse(_count.text) ?? 50).clamp(10, 250);
    Navigator.pop(context, (username, count));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    InputDecoration field(String label) => InputDecoration(
          labelText: label,
          labelStyle: TextStyle(color: Colors.grey[400]),
        );

    return AlertDialog(
      backgroundColor: const Color(0xFF1E1E1E),
      title: Text(l10n.translate('add_player_lichess'),
          style: const TextStyle(color: Colors.white)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l10n.translate('only_lichess_dialog'),
              style: const TextStyle(color: Colors.grey, fontSize: 12)),
          const SizedBox(height: 12),
          TextField(
            controller: _user,
            autofocus: true,
            autocorrect: false,
            style: const TextStyle(color: Colors.white),
            decoration: field(l10n.translate('lichess_username')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _count,
            keyboardType: TextInputType.number,
            onSubmitted: (_) => _submit(),
            style: const TextStyle(color: Colors.white),
            decoration: field(l10n.translate('game_count_hint')),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.translate('cancel'))),
        ElevatedButton(
          onPressed: _submit,
          style:
              ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00E5FF)),
          child: Text(l10n.translate('add'),
              style: const TextStyle(color: Colors.black)),
        )
      ],
    );
  }
}
