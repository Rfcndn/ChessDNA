import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/analysis_stats.dart';
import '../models/player_data.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'app_ui.dart';
import 'chess_piece.dart';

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

  /// Counts are divided by how many of the piece an army starts with, the
  /// same way the card picks its piece.
  bool get normalized => this != _StatKind.bestMoves && !isMates;
}

class PlayerDetailSheet extends StatelessWidget {
  final PlayerData player;

  const PlayerDetailSheet({super.key, required this.player});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final stats = player.stats;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          player.username,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: stats == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  l10n.translate('no_detailed_stats'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            )
          : Column(
              children: [
                Container(
                  width: double.infinity,
                  color: AppColors.green,
                  padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
                  child: Text(
                    '${l10n.translate('analysed_games_count')}: ${player.gameCount}',
                    style: AppText.body(14, color: Colors.white),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        _boardGrid([
                          (index) => _buildStatCard(
                                context: context,
                                index: index,
                                title: l10n.translate('stat_gladiator'),
                                kind: _StatKind.gladiator,
                                stat: stats.gladiator,
                                valueLabel:
                                    '${stats.gladiator.captureCount} ${l10n.translate('captures_suffix')}',
                                sourceMap: stats.pieceStats,
                              ),
                          (index) => _buildStatCard(
                                context: context,
                                index: index,
                                title: l10n.translate('stat_victim'),
                                kind: _StatKind.victim,
                                stat: stats.victim,
                                valueLabel:
                                    '${stats.victim.victimCount} ${l10n.translate('deaths_suffix')}',
                                sourceMap: stats.pieceStats,
                              ),
                          (index) => _buildStatCard(
                                context: context,
                                index: index,
                                title: l10n.translate('stat_marathoner'),
                                kind: _StatKind.marathoner,
                                stat: stats.marathoner,
                                valueLabel:
                                    '${stats.marathoner.moveCount} ${l10n.translate('moves_suffix')}',
                                sourceMap: stats.pieceStats,
                              ),
                          (index) => _buildStatCard(
                                context: context,
                                index: index,
                                title: l10n.translate('stat_assassin'),
                                kind: _StatKind.assassin,
                                stat: stats.assassin,
                                valueLabel:
                                    '${stats.assassin.checkmateCount} ${l10n.translate('mates_suffix')}',
                                sourceMap: stats.pieceStats,
                              ),
                          (index) => _buildStatCard(
                                context: context,
                                index: index,
                                title: l10n.translate('stat_enemy'),
                                kind: _StatKind.enemy,
                                stat: stats.enemy,
                                valueLabel:
                                    '${stats.enemy.checkmateCount} ${l10n.translate('mated_by_suffix')}',
                                sourceMap: stats.enemyStats,
                              ),
                          (index) => _buildBoardCell(
                                index: index,
                                title: l10n.translate('stat_time_master'),
                                explanation:
                                    l10n.translate('stat_time_master_sub'),
                                mainText: _winRate(context, stats.winsByFlag,
                                    stats.lossesByFlag),
                                description: _wonLost(context, stats.winsByFlag,
                                    stats.lossesByFlag),
                              ),
                          (index) => _buildBoardCell(
                                index: index,
                                title: l10n.translate('stat_resignation'),
                                explanation:
                                    l10n.translate('stat_resignation_sub'),
                                mainText: _winRate(context, stats.winsByResign,
                                    stats.lossesByResign),
                                description: _wonLost(context,
                                    stats.winsByResign, stats.lossesByResign),
                              ),
                          (index) => _buildBoardCell(
                                index: index,
                                title: l10n.translate('stat_best_moves'),
                                explanation:
                                    l10n.translate('stat_best_moves_sub'),
                                mainText: stats.mostFrequentMove.key,
                                description:
                                    '${stats.mostFrequentMove.value} ${l10n.translate('times_suffix')}',
                                onTap: () => _showRanking(
                                  context,
                                  _StatKind.bestMoves,
                                  l10n.translate('stat_best_moves'),
                                  stats.pieceStats,
                                  showMoves: true,
                                ),
                              ),
                          (index) => _buildBoardCell(
                                index: index,
                                title: l10n.translate('stat_opening'),
                                explanation: l10n.translate('stat_opening_sub'),
                                mainText: _getTopOpening(context, stats),
                                description:
                                    _getTopOpeningCount(context, stats),
                                multiLineValue: true,
                              ),
                          (index) => _buildBoardCell(
                                index: index,
                                title: l10n.translate('stat_comeback'),
                                explanation:
                                    l10n.translate('stat_comeback_sub'),
                                mainText: '${stats.comebackWins}',
                                description: l10n.translate('from_losing'),
                              ),
                        ]),
                        SizedBox(height: MediaQuery.paddingOf(context).bottom),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  /// Two-column chessboard with equal-height rows and no gaps.
  Widget _boardGrid(List<Widget Function(int index)> builders) => Column(
        children: [
          for (int i = 0; i < builders.length; i += 2)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: builders[i](i)),
                  Expanded(
                    child: i + 1 < builders.length
                        ? builders[i + 1](i + 1)
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
        ],
      );

  /// Share of wins among games that ended this way, or a dash for none.
  String _winRate(BuildContext context, int w, int l) =>
      w + l == 0 ? '–' : _percent(context, w / (w + l) * 100);

  String _wonLost(BuildContext context, int w, int l) {
    final l10n = AppLocalizations.of(context)!;
    return '${l10n.translate('won_count').replaceAll('{n}', '$w')} · '
        '${l10n.translate('lost_count').replaceAll('{n}', '$l')}';
  }

  String _percent(BuildContext context, double value) =>
      NumberFormat.decimalPercentPattern(
              locale: Localizations.localeOf(context).toString(),
              decimalDigits: 0)
          .format(value / 100);

  Widget _buildBoardCell({
    required int index,
    required String title,
    required String mainText,
    required String description,
    String? explanation,
    String? pieceType,
    bool multiLineValue = false,
    VoidCallback? onTap,
  }) {
    final row = index ~/ 2;
    final col = index % 2;
    final isLight = (row + col).isEven;
    final bg = isLight ? AppColors.cream : AppColors.greenLight;
    final fg = isLight ? AppColors.textPrimary : Colors.white;

    final valueWidget = multiLineValue
        ? Text(
            mainText,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.display(27, color: fg),
          )
        : FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              mainText,
              style: AppText.display(27, color: fg),
            ),
          );

    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 150),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.md,
          pieceType == null ? AppSpacing.md : AppSpacing.sm,
          AppSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (pieceType != null)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: FittedLabel(
                        title, AppText.body(15, weight: 700, color: fg)),
                  ),
                  ChessPiece(pieceType, white: !isLight, size: 80),
                ],
              )
            else
              Text(
                title,
                style: AppText.body(15, weight: 700, color: fg),
              ),
            if (explanation != null)
              Text(explanation, style: AppText.body(14, color: fg)),
            const SizedBox(height: AppSpacing.sm),
            const Spacer(),
            valueWidget,
            if (description.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                description,
                style: AppText.body(14, color: fg),
              ),
            ],
          ],
        ),
      ),
    );

    if (onTap != null) {
      return Material(
        color: bg,
        child: InkWell(onTap: onTap, child: content),
      );
    }
    return ColoredBox(color: bg, child: content);
  }

  Widget _buildStatCard({
    required BuildContext context,
    required int index,
    required String title,
    required PieceStatDetail stat,
    required String valueLabel,
    required Map<String, PieceStatDetail> sourceMap,
    required _StatKind kind,
  }) {
    final l10n = AppLocalizations.of(context)!;
    final pieceName = _getPieceName(context, stat.pieceType);
    final int rawValue = kind.value(stat);
    final double perGame =
        player.gameCount > 0 ? rawValue / player.gameCount : 0.0;

    return _buildBoardCell(
      index: index,
      title: title,
      mainText: rawValue == 0 ? '–' : pieceName,
      description: rawValue == 0
          ? ''
          : '$valueLabel · ${l10n.translate('avg_prefix')}: ${perGame.toStringAsFixed(2)}',
      pieceType: rawValue == 0 ? null : stat.pieceType,
      onTap: () => _showRanking(context, kind, title, sourceMap,
          explanation: l10n.translate('stat_${kind.name}_sub')),
    );
  }

  void _showRanking(
    BuildContext context,
    _StatKind kind,
    String title,
    Map<String, PieceStatDetail> statsMap, {
    bool showMoves = false,
    String? explanation,
  }) {
    final l10n = AppLocalizations.of(context)!;
    final selector = kind.value;
    List<PieceStatDetail> sorted = statsMap.values.toList();

    if (kind.isMates) {
      sorted = sorted.where((s) => s.pieceType != 'k').toList();
    }

    sorted.sort((a, b) {
      double valA = selector(a).toDouble();
      double valB = selector(b).toDouble();

      if (kind.normalized) {
        valA /= (AnalysisStats.normFactors[a.pieceType] ?? 1);
        valB /= (AnalysisStats.normFactors[b.pieceType] ?? 1);
      }
      return valB.compareTo(valA);
    });

    int totalMates = 0;
    if (kind.isMates) {
      for (final s in sorted) {
        totalMates += selector(s);
      }
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xs),
                child: Text(
                  "$title ${l10n.translate('ranking_title_suffix')}",
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (explanation != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
                  child: Text(explanation,
                      style: Theme.of(context).textTheme.bodyMedium),
                ),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: List.generate(sorted.length, (index) {
                      final stat = sorted[index];
                      final String name =
                          _getPieceName(context, stat.pieceType);
                      final int val = selector(stat);

                      int normFactor =
                          AnalysisStats.normFactors[stat.pieceType] ?? 1;
                      if (!kind.normalized) {
                        normFactor = 1;
                      }
                      final double normalizedVal = val / normFactor;

                      final String detailText;
                      if (kind.isMates) {
                        final double percentage =
                            totalMates > 0 ? (val / totalMates) * 100 : 0.0;
                        detailText = _percent(context, percentage);
                      } else {
                        final double avg =
                            player.gameCount > 0 ? val / player.gameCount : 0.0;
                        detailText =
                            "${l10n.translate('avg_prefix')}: ${avg.toStringAsFixed(2)}";
                      }

                      String topMoveText = '';
                      List<Widget> moveDetails = [];

                      if (showMoves) {
                        final sortedMoves = stat.topMoves.entries.toList()
                          ..sort((a, b) => b.value.compareTo(a.value));

                        if (sortedMoves.isNotEmpty) {
                          final first = sortedMoves.first;
                          topMoveText =
                              "${l10n.translate('most_prefix')}: ${first.key} (${first.value})";

                          if (sortedMoves.length > 1) {
                            moveDetails = sortedMoves.skip(1).take(4).map((e) {
                              return Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '• ${e.key}',
                                        style: AppText.body(14,
                                            color: AppColors.textSecondary),
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.md),
                                    Text(
                                      '${e.value}',
                                      style: AppText.body(14,
                                          color: AppColors.textMuted),
                                    ),
                                  ],
                                ),
                              );
                            }).toList();
                          }
                        }
                      }

                      final rowBg = stripe(index);
                      return ExpansionTile(
                        backgroundColor: rowBg,
                        collapsedBackgroundColor: rowBg,
                        shape: const Border(),
                        collapsedShape: const Border(),
                        tilePadding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.lg, vertical: AppSpacing.xs),
                        childrenPadding: const EdgeInsets.fromLTRB(
                            AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
                        leading:
                            ChessPiece(stat.pieceType, white: true, size: 40),
                        title: Text(name, style: AppText.body(17, weight: 700)),
                        subtitle: topMoveText.isEmpty
                            ? null
                            : Text(
                                topMoveText,
                                style: AppText.body(13,
                                    color: AppColors.textSecondary),
                              ),
                        trailing: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 136),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    Text(
                                      kind.normalized
                                          ? normalizedVal.toStringAsFixed(1)
                                          : '$val',
                                      style: AppText.display(24),
                                    ),
                                    if (kind.normalized) ...[
                                      const SizedBox(width: 4),
                                      Text(
                                        '($val)',
                                        style: AppText.body(12,
                                            color: AppColors.textSecondary),
                                      ),
                                    ],
                                  ],
                                ),
                                Text(
                                  detailText,
                                  style: AppText.body(12,
                                      color: AppColors.textSecondary),
                                ),
                              ],
                            ),
                          ),
                        ),
                        children: [
                          if (moveDetails.isNotEmpty) ...[
                            const Divider(color: AppColors.outline),
                            ...moveDetails,
                          ],
                          const SizedBox(height: AppSpacing.sm),
                          _buildHeatmap(context, stat),
                        ],
                      );
                    }),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _getPieceName(BuildContext context, String type) {
    final l10n = AppLocalizations.of(context)!;
    switch (type) {
      case 'p':
        return l10n.translate('pawn');
      case 'n':
        return l10n.translate('knight');
      case 'b':
        return l10n.translate('bishop');
      case 'r':
        return l10n.translate('rook');
      case 'q':
        return l10n.translate('queen');
      case 'k':
        return l10n.translate('king');
      default:
        return type.toUpperCase();
    }
  }

  String _getTopOpening(BuildContext context, AnalysisStats stats) {
    if (stats.openingStats.isEmpty) {
      return AppLocalizations.of(context)!.translate('none');
    }
    final sorted = stats.openingStats.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sorted.first.key;
  }

  String _getTopOpeningCount(BuildContext context, AnalysisStats stats) {
    if (stats.openingStats.isEmpty) return '';
    final sorted = stats.openingStats.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return '${sorted.first.value} ${AppLocalizations.of(context)!.translate('games_suffix')}';
  }

  Widget _buildHeatmap(BuildContext context, PieceStatDetail stat) {
    int maxFreq = 0;
    for (final f in stat.heatmap) {
      if (f > maxFreq) maxFreq = f;
    }
    if (maxFreq == 0) return const SizedBox.shrink();

    return Column(
      children: [
        Text(
          AppLocalizations.of(context)!.translate('activity_heatmap'),
          textAlign: TextAlign.center,
          style: AppText.body(13, color: AppColors.textSecondary),
        ),
        const SizedBox(height: AppSpacing.sm),
        AspectRatio(
          aspectRatio: 1.0,
          child: CustomPaint(
            painter: _HeatmapPainter(stat.heatmap, maxFreq),
          ),
        ),
      ],
    );
  }
}

class _HeatmapPainter extends CustomPainter {
  final List<int> heatmap;
  final int maxFreq;

  const _HeatmapPainter(this.heatmap, this.maxFreq);

  @override
  void paint(Canvas canvas, Size size) {
    const SquaresPainter(light: AppColors.cream, dark: AppColors.creamDark)
        .paint(canvas, size);
    final w = size.width / 8;
    final h = size.height / 8;
    final paint = Paint()..isAntiAlias = false;
    for (int row = 0; row < 8; row++) {
      for (int col = 0; col < 8; col++) {
        final boardIndex = (7 - row) * 8 + col;
        final freq = boardIndex < heatmap.length ? heatmap[boardIndex] : 0;
        if (freq <= 0) continue;
        // Square root keeps rarely visited squares visible next to home squares.
        paint.color = AppColors.green
            .withValues(alpha: 0.1 + 0.9 * math.sqrt(freq / maxFreq));
        canvas.drawRect(Rect.fromLTWH(col * w, row * h, w, h), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_HeatmapPainter old) =>
      old.maxFreq != maxFreq || old.heatmap != heatmap;
}
