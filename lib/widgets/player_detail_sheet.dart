import 'package:intl/intl.dart';
import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../models/player_data.dart';
import '../models/analysis_stats.dart';
import '../l10n/app_localizations.dart';
import 'coach_card.dart';

/// Which counter a stat card ranks pieces by.
enum _StatKind {
  gladiator,
  victim,
  marathoner,
  assassin,
  enemy,
  bestMoves;

  int value(PieceStatDetail s) {
    switch (this) {
      case _StatKind.gladiator:
        return s.captureCount;
      case _StatKind.victim:
        return s.victimCount;
      case _StatKind.marathoner:
        return s.moveCount;
      case _StatKind.assassin:
      case _StatKind.enemy:
        return s.checkmateCount;
      case _StatKind.bestMoves:
        return s.topMoves.isEmpty
            ? 0
            : s.topMoves.values.reduce((a, b) => a > b ? a : b);
    }
  }

  /// Kings can't deliver mate; mates are shown as shares, not averages.
  bool get isMates => this == _StatKind.assassin || this == _StatKind.enemy;

  /// Counts are divided by how many of the piece an army starts with.
  bool get normalized => this != _StatKind.bestMoves;
}

class PlayerDetailSheet extends StatelessWidget {
  final PlayerData player;

  const PlayerDetailSheet({super.key, required this.player});

  @override
  Widget build(BuildContext context) {
    // If no stats, show placeholder
    if (player.stats == null) {
      return Container(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: Text(
              AppLocalizations.of(context)!.translate('no_detailed_stats'),
              style: const TextStyle(color: Colors.white)),
        ),
      );
    }

    final stats = player.stats!;

    // Get Top Performers
    final gladiator = stats.gladiator;
    final victim = stats.victim;
    final marathoner = stats.marathoner;
    final assassin = stats.assassin;

    final text = Theme.of(context).textTheme;
    // The name and the close button stay in place; only the content scrolls.
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(player.username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleLarge),
                    const SizedBox(height: 2),
                    Text(
                        "${AppLocalizations.of(context)!.translate('analysed_games_count')}: ${player.gameCount}",
                        style: text.bodySmall),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded,
                    color: AppColors.textSecondary),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
            child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (player.coachInsight != null) ...[
                CoachCard(insight: player.coachInsight!),
                const SizedBox(height: 20),
              ],

              // Fun Stats Grid
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                // Taller cells when the system font is enlarged.
                childAspectRatio: 1.25 /
                    MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6),
                crossAxisSpacing: 16,
                mainAxisSpacing: 16,
                children: [
                  _buildStatCard(
                    context: context,
                    title: AppLocalizations.of(context)!
                        .translate('stat_gladiator'),
                    subtitle: AppLocalizations.of(context)!
                        .translate('stat_gladiator_sub'),
                    icon: Icons.api, // Sword-like
                    color: Colors.orangeAccent,
                    kind: _StatKind.gladiator,
                    stat: gladiator,
                    valueLabel:
                        "${gladiator.captureCount} ${AppLocalizations.of(context)!.translate('captures_suffix')}",
                    sourceMap: stats.pieceStats,
                  ),
                  _buildStatCard(
                    context: context,
                    title:
                        AppLocalizations.of(context)!.translate('stat_victim'),
                    subtitle: AppLocalizations.of(context)!
                        .translate('stat_victim_sub'),
                    icon: Icons.heart_broken,
                    color: Colors.redAccent,
                    kind: _StatKind.victim,
                    stat: victim,
                    valueLabel:
                        "${victim.victimCount} ${AppLocalizations.of(context)!.translate('deaths_suffix')}",
                    sourceMap: stats.pieceStats,
                  ),
                  _buildStatCard(
                    context: context,
                    title: AppLocalizations.of(context)!
                        .translate('stat_marathoner'),
                    subtitle: AppLocalizations.of(context)!
                        .translate('stat_marathoner_sub'),
                    icon: Icons.directions_run,
                    color: Colors.blueAccent,
                    kind: _StatKind.marathoner,
                    stat: marathoner,
                    valueLabel:
                        "${marathoner.moveCount} ${AppLocalizations.of(context)!.translate('moves_suffix')}",
                    sourceMap: stats.pieceStats,
                  ),
                  _buildStatCard(
                    context: context,
                    title: AppLocalizations.of(context)!
                        .translate('stat_assassin'),
                    subtitle: AppLocalizations.of(context)!
                        .translate('stat_assassin_sub'),
                    icon: Icons.gps_fixed, // Target
                    color: Colors.purpleAccent,
                    kind: _StatKind.assassin,
                    stat: assassin,
                    valueLabel:
                        "${assassin.checkmateCount} ${AppLocalizations.of(context)!.translate('mates_suffix')}",
                    sourceMap: stats.pieceStats,
                  ),
                  _buildStatCard(
                    context: context,
                    title:
                        AppLocalizations.of(context)!.translate('stat_enemy'),
                    subtitle: AppLocalizations.of(context)!
                        .translate('stat_enemy_sub'),
                    icon: Icons.warning_amber_rounded,
                    color: Colors.deepOrangeAccent,
                    kind: _StatKind.enemy,
                    stat: stats.enemy,
                    valueLabel:
                        "${stats.enemy.checkmateCount} ${AppLocalizations.of(context)!.translate('mated_by_suffix')}",
                    sourceMap: stats.enemyStats,
                  ),
                  _buildGenericStatCard(
                    title: AppLocalizations.of(context)!
                        .translate('stat_time_master'),
                    subtitle: AppLocalizations.of(context)!
                        .translate('stat_time_master_sub'),
                    icon: Icons.timer,
                    color: Colors.cyanAccent,
                    mainText:
                        "${stats.winsByFlag} ${AppLocalizations.of(context)!.translate('wins_short')} / ${stats.lossesByFlag} ${AppLocalizations.of(context)!.translate('losses_short')}",
                    footerText: _calcPercentage(
                        context, stats.winsByFlag, stats.lossesByFlag),
                  ),
                  _buildGenericStatCard(
                    title: AppLocalizations.of(context)!
                        .translate('stat_resignation'),
                    subtitle: AppLocalizations.of(context)!
                        .translate('stat_resignation_sub'),
                    icon: Icons.flag,
                    color: Colors.pinkAccent,
                    mainText:
                        "${stats.winsByResign} ${AppLocalizations.of(context)!.translate('wins_short')} / ${stats.lossesByResign} ${AppLocalizations.of(context)!.translate('losses_short')}",
                    footerText: _calcPercentage(
                        context, stats.winsByResign, stats.lossesByResign),
                  ),
                  _buildGenericStatCard(
                    title: AppLocalizations.of(context)!
                        .translate('stat_best_moves'),
                    subtitle: AppLocalizations.of(context)!
                        .translate('stat_best_moves_sub'),
                    icon: Icons.trending_up,
                    color: Colors.greenAccent,
                    mainText: stats.mostFrequentMove.key,
                    footerText:
                        "${stats.mostFrequentMove.value} ${AppLocalizations.of(context)!.translate('times_suffix')}",
                    onTap: () => _showRanking(
                        context,
                        _StatKind.bestMoves,
                        AppLocalizations.of(context)!
                            .translate('stat_best_moves'),
                        stats.pieceStats,
                        Colors.greenAccent,
                        Icons.trending_up,
                        showMoves: true),
                  ),
                  _buildGenericStatCard(
                    title:
                        AppLocalizations.of(context)!.translate('stat_opening'),
                    subtitle: AppLocalizations.of(context)!
                        .translate('stat_opening_sub'),
                    icon: Icons.book,
                    color: Colors.amberAccent,
                    mainText: _getTopOpening(context, stats),
                    footerText: _getTopOpeningCount(context, stats),
                  ),
                  _buildGenericStatCard(
                    title: AppLocalizations.of(context)!
                        .translate('stat_comeback'),
                    subtitle: AppLocalizations.of(context)!
                        .translate('stat_comeback_sub'),
                    icon: Icons.replay_circle_filled, // Comeback icon
                    color: Colors.tealAccent,
                    mainText:
                        "${stats.comebackWins} ${AppLocalizations.of(context)!.translate('wins_label')}",
                    footerText:
                        AppLocalizations.of(context)!.translate('from_losing'),
                  ),
                ],
              ),
              const SizedBox(height: 20),
            ],
          ),
        )),
      ]),
    );
  }

  String _calcPercentage(BuildContext context, int w, int l) {
    int total = w + l;
    if (total == 0) return AppLocalizations.of(context)!.translate('none');
    double rate = (w / total) * 100;
    return "${AppLocalizations.of(context)!.translate('win_rate_prefix')}: ${_percent(context, rate)}";
  }

  String _percent(BuildContext context, double value) =>
      NumberFormat.decimalPercentPattern(
              locale: Localizations.localeOf(context).toString(),
              decimalDigits: 1)
          .format(value / 100);

  Widget _buildGenericStatCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required String mainText,
    required String footerText,
    VoidCallback? onTap,
  }) {
    Widget card = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          Text(subtitle,
              style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.5), fontSize: 10)),
          const Spacer(),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              mainText,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
          ),
          Text(
            footerText,
            style: TextStyle(
                color: color.withValues(alpha: 0.8),
                fontSize: 10,
                fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );

    if (onTap != null) {
      return GestureDetector(onTap: onTap, child: card);
    }
    return card;
  }

  Widget _buildStatCard({
    required BuildContext context,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required PieceStatDetail stat,
    required String valueLabel,
    required Map<String, PieceStatDetail> sourceMap,
    required _StatKind kind,
  }) {
    String pieceName = _getPieceName(context, stat.pieceType);

    final int rawValue = kind.value(stat);
    double perGame = player.gameCount > 0 ? rawValue / player.gameCount : 0.0;

    return GestureDetector(
      onTap: () => _showRanking(context, kind, title, sourceMap, color, icon),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surfaceHigh,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.outline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Hero(
                    tag: "hero_$title",
                    child: Icon(icon, color: color, size: 20)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(Icons.list, color: color.withValues(alpha: 0.5), size: 16),
              ],
            ),
            Text(subtitle,
                style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.5), fontSize: 10)),
            const Spacer(),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                AppLocalizations.of(context)!.upper(pieceName),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
            ),
            Text(
              valueLabel,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
            Text(
              "${AppLocalizations.of(context)!.translate('avg_prefix')}: ${perGame.toStringAsFixed(2)}",
              style: TextStyle(
                  color: color.withValues(alpha: 0.8),
                  fontSize: 10,
                  fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }

  void _showRanking(BuildContext context, _StatKind kind, String title,
      Map<String, PieceStatDetail> statsMap, Color color, IconData icon,
      {bool showMoves = false}) {
    final selector = kind.value;
    // 1. Get all stats
    List<PieceStatDetail> sorted = statsMap.values.toList();

    // Filter King for Assassin and Enemy
    if (kind.isMates) {
      sorted = sorted.where((s) => s.pieceType != 'k').toList();
    }

    // Sort Logic
    sorted.sort((a, b) {
      double valA = selector(a).toDouble();
      double valB = selector(b).toDouble();

      if (kind.normalized) {
        valA /= (AnalysisStats.normFactors[a.pieceType] ?? 1);
        valB /= (AnalysisStats.normFactors[b.pieceType] ?? 1);
      }
      return valB.compareTo(valA);
    });

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF1E1E1E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Hero(
                tag: "hero_$title",
                child: Icon(icon, color: color, size: 48),
              ),
              const SizedBox(height: 16),
              Text(
                "$title ${AppLocalizations.of(context)!.translate('ranking_title_suffix')}",
                style: TextStyle(
                    color: color, fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: List.generate(sorted.length, (index) {
                      final stat = sorted[index];
                      final String name =
                          _getPieceName(context, stat.pieceType);
                      final int val = selector(stat);

                      // Normalization Logic
                      int normFactor =
                          AnalysisStats.normFactors[stat.pieceType] ?? 1;
                      if (!kind.normalized) {
                        normFactor = 1;
                      }
                      final double normalizedVal = val / normFactor;

                      // Detail Text (Avg or Percentage)
                      String detailText;
                      if (kind.isMates) {
                        // Show Percentage for Assassin and Enemy
                        // Calculate Total Mates first
                        int totalMates = 0;
                        for (var s in sorted) {
                          totalMates +=
                              selector(s); // selector is checkmateCount
                        }

                        double percentage =
                            totalMates > 0 ? (val / totalMates) * 100 : 0.0;
                        detailText = _percent(context, percentage);
                      } else {
                        // Standard Avg per game
                        final double avg =
                            player.gameCount > 0 ? val / player.gameCount : 0.0;
                        detailText =
                            "${AppLocalizations.of(context)!.translate('avg_prefix')}: ${avg.toStringAsFixed(2)}";
                      }

                      // Prepare Top Moves (Only if requested)
                      String topMoveText = "";
                      List<Widget> moveDetails = [];

                      if (showMoves) {
                        final sortedMoves = stat.topMoves.entries.toList()
                          ..sort((a, b) => b.value.compareTo(a.value));

                        if (sortedMoves.isNotEmpty) {
                          final first = sortedMoves.first;
                          topMoveText =
                              "${AppLocalizations.of(context)!.translate('most_prefix')}: ${first.key} (${first.value})";

                          if (sortedMoves.length > 1) {
                            moveDetails = sortedMoves.skip(1).take(4).map((e) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 4),
                                child: Row(
                                  children: [
                                    Text("• ${e.key}",
                                        style: const TextStyle(
                                            color: Colors.white70)),
                                    const Spacer(),
                                    Text("${e.value}",
                                        style: const TextStyle(
                                            color: Colors.white38)),
                                  ],
                                ),
                              );
                            }).toList();
                          }
                        }
                      } else {
                        // If not showing top moves list, maybe show basic top move in subtitle?
                        // Or just blank.
                      }

                      return ExpansionTile(
                        leading: CircleAvatar(
                          backgroundColor: color.withValues(alpha: 0.2),
                          child: Text(
                            _getPieceIcon(stat.pieceType),
                            style: TextStyle(color: color, fontSize: 24),
                          ),
                        ),
                        title: Text(name,
                            style: const TextStyle(color: Colors.white)),
                        subtitle: Text(
                          topMoveText,
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.3),
                              fontSize: 11),
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize
                              .min, // Important for ExpansionTile trailing
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  normalizedVal
                                      .toStringAsFixed(1), // Normalized
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  "($val)", // Raw count
                                  style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.5),
                                      fontSize: 12),
                                ),
                              ],
                            ),
                            Text(
                              detailText,
                              style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.5),
                                  fontSize: 10),
                            ),
                          ],
                        ),
                        children: [
                          if (moveDetails.isNotEmpty) ...[
                            const Divider(color: Colors.white10),
                            ...moveDetails,
                          ],
                          const SizedBox(height: 8),
                          _buildHeatmap(context, stat),
                          const SizedBox(height: 8),
                        ],
                      );
                    }),
                  ),
                ),
              ), // Flexible
              const SizedBox(height: 16),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(AppLocalizations.of(context)!.translate('close')),
              )
            ],
          ),
        ),
      ),
    );
  }

  String _getPieceName(BuildContext context, String type) {
    switch (type) {
      case 'p':
        return AppLocalizations.of(context)!.translate('pawn');
      case 'n':
        return AppLocalizations.of(context)!.translate('knight');
      case 'b':
        return AppLocalizations.of(context)!.translate('bishop');
      case 'r':
        return AppLocalizations.of(context)!.translate('rook');
      case 'q':
        return AppLocalizations.of(context)!.translate('queen');
      case 'k':
        return AppLocalizations.of(context)!.translate('king');
      default:
        return type.toUpperCase();
    }
  }

  String _getTopOpening(BuildContext context, AnalysisStats stats) {
    if (stats.openingStats.isEmpty) {
      return AppLocalizations.of(context)!.translate('none');
    }
    var sorted = stats.openingStats.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sorted.first.key;
  }

  String _getTopOpeningCount(BuildContext context, AnalysisStats stats) {
    if (stats.openingStats.isEmpty) return "";
    var sorted = stats.openingStats.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return "${sorted.first.value} ${AppLocalizations.of(context)!.translate('games_suffix')}";
  }

  Widget _buildHeatmap(BuildContext context, PieceStatDetail stat) {
    int maxFreq = 1;
    for (var f in stat.heatmap) {
      if (f > maxFreq) maxFreq = f;
    }

    if (maxFreq == 0) return const SizedBox();

    return Column(
      children: [
        Text(AppLocalizations.of(context)!.translate('activity_heatmap'),
            style: const TextStyle(color: Colors.white70, fontSize: 12)),
        const SizedBox(height: 8),
        AspectRatio(
          aspectRatio: 1.0,
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white30),
            ),
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 8),
              itemCount: 64,
              itemBuilder: (ctx, index) {
                // Map GridView (Top-Left 0) to Board Index (a1=0)
                int row = index ~/ 8;
                int col = index % 8;
                // Rank 8 (Top) is row 0. Rank index 7.
                // Board index for a8 = 56.
                // Formula: (7 - row) * 8 + col
                int boardIndex = (7 - row) * 8 + col;

                int freq = boardIndex < stat.heatmap.length
                    ? stat.heatmap[boardIndex]
                    : 0;

                // Boost visibility
                // Boost visibility
                // User requested: Enhance distinction between low values. Use Shades.
                Color heatColor = Colors.transparent;
                if (maxFreq > 0 && freq > 0) {
                  double ratio = freq / maxFreq;

                  // Multi-stage Gradient using Red Shades for maximum contrast
                  if (ratio <= 0.1) {
                    // 0..0.1 -> Very faint to light pink (Shade 50-100)
                    heatColor = Color.lerp(
                        Colors.red.shade50, Colors.red.shade100, ratio * 10)!;
                  } else if (ratio <= 0.4) {
                    // 0.1..0.4 -> Light pink to Medium Red (Shade 100-400)
                    heatColor = Color.lerp(Colors.red.shade100,
                        Colors.red.shade400, (ratio - 0.1) / 0.3)!;
                  } else {
                    // 0.4..1.0 -> Medium to Deep Red (Shade 400-900)
                    heatColor = Color.lerp(Colors.red.shade400,
                        Colors.red.shade900, (ratio - 0.4) / 0.6)!;
                  }
                }

                return Container(
                  decoration: BoxDecoration(
                    color: Colors.white, // Completely white squares
                    border:
                        Border.all(color: Colors.grey.withValues(alpha: 0.2)),
                  ),
                  child: Container(
                    color: heatColor,
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  String _getPieceIcon(String type) {
    switch (type.toLowerCase()) {
      case 'p':
        return '♙\uFE0E'; // White Pawn
      case 'n':
        return '♘\uFE0E'; // White Knight
      case 'b':
        return '♗\uFE0E'; // White Bishop
      case 'r':
        return '♖\uFE0E'; // White Rook
      case 'q':
        return '♕\uFE0E'; // White Queen
      case 'k':
        return '♔\uFE0E'; // White King
      default:
        return '?';
    }
  }
}
