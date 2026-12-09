import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_colors.dart';

class EvaluationChart extends StatelessWidget {
  final Map<int, dynamic> analysisData;
  final int totalMoves;
  final int currentMoveIndex;
  final Function(int) onMoveSelected;

  const EvaluationChart({
    super.key,
    required this.analysisData,
    required this.totalMoves,
    required this.currentMoveIndex,
    required this.onMoveSelected,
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

    // Convert analysis to spots
    // Move 0 = Start. (Usually we index moves 0..N-1).
    // Let's assume index 0 is first move played.
    // If analysis has index -1 (start pos), we can incude it?
    // Let's stick to 0..totalMoves-1 for simplicity or map keys directly.

    // Sort keys to ensure order
    final sortedKeys = analysisData.keys.toList()..sort();

    for (var idx in sortedKeys) {
      if (idx < -1) continue; // Skip weird indices
      final data = analysisData[idx];
      double val = 0.0;

      if (data is Map) {
        if (data['mate'] != null) {
          final int m = data['mate'];
          // Cap mate at +/- 10.0 equivalent
          // "Mate 0" (delivered mate) keeps its winner in eval.
          final whiteWins =
              m > 0 || (m == 0 && ((data['eval'] as num?) ?? 0) > 0);
          val = whiteWins ? 10.0 : -10.0;
        } else if (data['eval'] != null) {
          // Cp to Pawn units
          val = (data['eval'] as num).toDouble() / 100.0;
        }
      } else {
        // Assuming raw cp?
        // val = 0.0;
      }

      // Clamp for visual sanity
      val = val.clamp(-6.0, 6.0);
      // x is the move index: the evaluation after that move was played.
      spots.add(FlSpot(idx.toDouble(), val));
    }

    // Override spots usage to be strictly linear based on 0..totalMoves
    // The simplified version above just plots what we have.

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
          maxX: totalMoves.toDouble(),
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
                dotData: const FlDotData(show: false),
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
