import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'dart:math' as math;
import '../l10n/app_localizations.dart';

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
              style: const TextStyle(color: Colors.white54, fontSize: 12)));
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
          val = m > 0 ? 10.0 : -10.0;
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
      spots.add(FlSpot(idx.toDouble() + 1,
          val)); // +1 to make 1-based x-axis usually nicer? Or 0-based.
      // Let's use 0-based move index. x=0 is first move.
      // Actually standard: x axis is ply (half-move).
    }

    // Override spots usage to be strictly linear based on 0..totalMoves
    // The simplified version above just plots what we have.

    if (spots.isEmpty) return const SizedBox();

    // Calculate dynamic gradient stops based on actual data range
    double minY = spots.map((s) => s.y).reduce(math.min);
    double maxY = spots.map((s) => s.y).reduce(math.max);

    // Default: white (positive)
    List<Color> gradientColors = [Colors.white, Colors.white];
    List<double> gradientStops = [0.0, 1.0];

    if (maxY <= 0) {
      // All negative -> all black
      gradientColors = [Colors.black, Colors.black];
    } else if (minY >= 0) {
      // All positive -> all white
      gradientColors = [Colors.white, Colors.white];
    } else {
      // Crossing zero
      // Drawing top-to-bottom (maxY to minY).
      // Zero is at (maxY - 0) / (maxY - minY)
      double zeroStop = maxY / (maxY - minY);
      // Clamp for safety
      zeroStop = zeroStop.clamp(0.0, 1.0);

      gradientColors = [Colors.white, Colors.white, Colors.black, Colors.black];
      gradientStops = [0.0, zeroStop, zeroStop, 1.0];
    }

    return Container(
      padding: const EdgeInsets.only(top: 16, bottom: 4, left: 8, right: 16),
      width: double.infinity,
      height: 100, // Compact height
      child: LineChart(
        LineChartData(
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: 2.0,
            getDrawingHorizontalLine: (value) {
              return FlLine(
                color: value == 0 ? Colors.white30 : Colors.white10,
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
                  onMoveSelected(spot.x.toInt() - 1); // Reverse offset if any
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
                        strokeColor: Colors.blue,
                      );
                    }),
                  );
                }).toList();
              },
              touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (touchedSpot) => Colors.black87,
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
                spots: spots
                    .map((s) => FlSpot(s.x - 1, s.y))
                    .toList(), // Re-adjust x to be 0-based
                isCurved: true,
                curveSmoothness: 0.2, // Slight curve
                gradient: LinearGradient(
                  colors: gradientColors,
                  stops: gradientStops,
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                barWidth: 2,
                isStrokeCapRound: true,
                dotData: const FlDotData(show: false),
                belowBarData: BarAreaData(
                  show: true,
                  color: Colors.white.withValues(alpha: 0.2),
                  cutOffY: 0.0,
                  applyCutOffY: true,
                ),
                aboveBarData: BarAreaData(
                  show: true,
                  color: Colors.black.withValues(alpha: 0.5),
                  cutOffY: 0.0,
                  applyCutOffY: true,
                )),
          ],
          extraLinesData: ExtraLinesData(verticalLines: [
            VerticalLine(
              x: currentMoveIndex.toDouble(),
              color: Colors.white,
              strokeWidth: 1,
              dashArray: [4, 4],
            )
          ]),
        ),
        duration: Duration
            .zero, // Disable animation to prevent flickering on move update
      ),
    );
  }
}
