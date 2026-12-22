import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../l10n/app_localizations.dart';
import '../models/game_report.dart';
import '../theme/app_colors.dart';

Color qualityColor(MoveQuality quality) => switch (quality) {
      MoveQuality.blunder => AppColors.error,
      MoveQuality.mistake => Colors.deepOrangeAccent,
      MoveQuality.inaccuracy => AppColors.warning,
    };

/// White's advantage over the game; tap to jump to a move.

class EvaluationChart extends StatelessWidget {
  final Map<int, dynamic> analysisData;
  final int totalMoves;
  final int currentMoveIndex;
  final Function(int) onMoveSelected;

  /// Errors to mark on the line, by move index.
  final Map<int, MoveQuality> quality;

  const EvaluationChart({
    super.key,
    required this.analysisData,
    required this.totalMoves,
    required this.currentMoveIndex,
    required this.onMoveSelected,
    this.quality = const {},
  });

  @override
  Widget build(BuildContext context) {
    if (analysisData.isEmpty) {
      return Center(
          child: Text(
              AppLocalizations.of(context)!.translate('waiting_analysis'),
              textAlign: TextAlign.center,
              style:
                  const TextStyle(color: AppColors.textMuted, fontSize: 12)));
    }

    final List<FlSpot> spots = [];

    for (final idx in analysisData.keys.toList()..sort()) {
      if (idx < -1) continue;
      final data = analysisData[idx];
      // A position without evaluation is left out rather than drawn as even.
      if (data is! Map) continue;
      final mate = data['mate'] as num?;
      final cp = data['eval'] as num?;
      final double pawns;
      if (mate != null) {
        // "Mate 0" (delivered mate) keeps its winner in eval.
        pawns = mate > 0 || (mate == 0 && (cp ?? 0) > 0) ? 6 : -6;
      } else if (cp != null) {
        pawns = (cp / 100).clamp(-6.0, 6.0).toDouble();
      } else {
        continue;
      }
      // x is the move index: the evaluation after that move was played.
      spots.add(FlSpot(idx.toDouble(), pawns));
    }

    if (spots.isEmpty) return const SizedBox();

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
          color: AppColors.surfaceHigh,
          borderRadius: BorderRadius.circular(10)),
      clipBehavior: Clip.antiAlias,
      child: LineChart(
        LineChartData(
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: 2.0,
            getDrawingHorizontalLine: (value) {
              return FlLine(
                color: value == 0 ? AppColors.textMuted : Colors.transparent,
                strokeWidth: value == 0 ? 1 : 1,
              );
            },
          ),
          titlesData: const FlTitlesData(
              show: false), // Hide axis labels for clean look
          borderData: FlBorderData(show: false),
          minX: 0,
          maxX: math.max(1, totalMoves - 1).toDouble(),
          minY: -6.0,
          maxY: 6.0,
          clipData: const FlClipData.all(),
          lineTouchData: LineTouchData(
              touchCallback:
                  (FlTouchEvent event, LineTouchResponse? touchResponse) {
                if (event is FlTapUpEvent &&
                    touchResponse != null &&
                    touchResponse.lineBarSpots != null &&
                    touchResponse.lineBarSpots!.isNotEmpty) {
                  final spot = touchResponse.lineBarSpots!.first;
                  onMoveSelected(spot.x.toInt());
                }
              },
              handleBuiltInTouches: true,
              getTouchedSpotIndicator:
                  (LineChartBarData barData, List<int> spotIndexes) {
                return spotIndexes.map((spotIndex) {
                  return TouchedSpotIndicatorData(
                    const FlLine(color: Colors.white, strokeWidth: 2),
                    FlDotData(getDotPainter: (spot, percent, barData, index) {
                      return FlDotCirclePainter(
                        radius: 4,
                        color: Colors.white,
                        strokeWidth: 2,
                        strokeColor: AppColors.primary,
                      );
                    }),
                  );
                }).toList();
              },
              touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (touchedSpot) => AppColors.background,
                  getTooltipItems: (List<LineBarSpot> touchedSpots) {
                    return touchedSpots.map((spot) {
                      return LineTooltipItem(
                        "${spot.y > 0 ? '+' : ''}${spot.y.toStringAsFixed(1)}",
                        const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold),
                      );
                    }).toList();
                  })),
          lineBarsData: [
            LineChartBarData(
                spots: spots,
                isCurved: true,
                curveSmoothness: 0.2, // Slight curve
                color: AppColors.textPrimary,
                barWidth: 1.5,
                isStrokeCapRound: true,
                dotData: FlDotData(
                  checkToShowDot: (spot, _) =>
                      quality.containsKey(spot.x.toInt()),
                  getDotPainter: (spot, _, __, ___) => FlDotCirclePainter(
                    radius: 2.5,
                    color: qualityColor(
                        quality[spot.x.toInt()] ?? MoveQuality.inaccuracy),
                    strokeWidth: 0,
                  ),
                ),
                belowBarData: BarAreaData(
                  show: true,
                  color: Colors.white.withValues(alpha: 0.28),
                  cutOffY: 0.0,
                  applyCutOffY: true,
                ),
                aboveBarData: BarAreaData(
                  show: true,
                  color: Colors.black.withValues(alpha: 0.45),
                  cutOffY: 0.0,
                  applyCutOffY: true,
                )),
          ],
          extraLinesData: ExtraLinesData(verticalLines: [
            VerticalLine(
              x: currentMoveIndex.toDouble(),
              color: AppColors.primary,
              strokeWidth: 2,
            )
          ]),
        ),
        duration: Duration
            .zero, // Disable animation to prevent flickering on move update
      ),
    );
  }
}
