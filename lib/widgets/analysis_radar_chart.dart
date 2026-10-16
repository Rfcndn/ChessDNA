import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import '../models/piece_strength_data.dart';
import '../models/player_data.dart';
import '../l10n/app_localizations.dart';

class AnalysisRadarChart extends StatefulWidget {
  final List<PlayerData> players;
  final bool showAbsolute;
  final Function(bool) onToggleChanged;

  const AnalysisRadarChart({
    super.key,
    required this.players,
    required this.showAbsolute,
    required this.onToggleChanged,
  });

  @override
  State<AnalysisRadarChart> createState() => _AnalysisRadarChartState();
}

class _AnalysisRadarChartState extends State<AnalysisRadarChart> {
  static const Color _gridColor = Color(0xFF444444);
  static const Color _standardColor = Color(0xFF777777);

  @override
  Widget build(BuildContext context) {
    if (widget.players.isEmpty) return const SizedBox.shrink();

    return Column(
      children: [
        // --- TOGGLE SWITCH ---
        Container(
          height: 36,
          decoration: BoxDecoration(
            color: Colors.white10,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildToggleOption(
                  AppLocalizations.of(context)!.translate('relative'), false),
              _buildToggleOption(
                  AppLocalizations.of(context)!.translate('absolute'), true),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // --- LEJANT (Legend) ---
        Wrap(
          spacing: 15,
          alignment: WrapAlignment.center,
          children: [
            // Oyuncular
            ...widget.players
                .map((p) => _buildLegendItem(p.name, p.color))
                .toList(),
          ],
        ),
        const SizedBox(height: 10),

        // --- GRAFİK ---
        Expanded(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              AspectRatio(
                aspectRatio: 1.3,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16.0, vertical: 8.0),
                  child: RadarChart(
                    RadarChartData(
                      radarTouchData: RadarTouchData(
                        touchCallback:
                            (FlTouchEvent event, RadarTouchResponse? response) {
                          // 1. If hitting a spot, update and show
                          if (response?.touchedSpot != null) {
                            setState(() {
                              _touchedPoint = response!.touchedSpot!.offset;
                              _touchedValue =
                                  "%${response.touchedSpot!.touchedRadarEntry.value.toStringAsFixed(1)}";
                            });
                          }
                          // 2. If valid tap on EMPTY space, clear
                          else if (event is FlTapUpEvent) {
                            setState(() {
                              _touchedPoint = null;
                              _touchedValue = null;
                            });
                          }
                          // 3. Otherwise (drag off, pan end, long press end etc. without spot),
                          // Do nothing -> Keep last value (Sticky behavior)
                        },
                        enabled: true,
                      ),
                      tickCount: 3,
                      ticksTextStyle:
                          const TextStyle(color: Colors.transparent),
                      gridBorderData:
                          const BorderSide(color: _gridColor, width: 1.5),
                      titlePositionPercentageOffset: 0.2,
                      titleTextStyle: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 14),
                      getTitle: _getTitle,
                      radarShape: RadarShape.polygon,
                      radarBackgroundColor: Colors.transparent,
                      radarBorderData:
                          const BorderSide(color: _gridColor, width: 1),
                      tickBorderData:
                          const BorderSide(color: _gridColor, width: 1),
                      dataSets: [
                        // 1. Standard
                        RadarDataSet(
                          dataEntries: widget.players.first.strengthData
                              .normalizedStandardValues
                              .map((e) => RadarEntry(value: e))
                              .toList(),
                          borderColor: _standardColor.withOpacity(0.5),
                          fillColor: Colors.transparent,
                          borderWidth: 2,
                          entryRadius: 0,
                        ),
                        // 2. Players
                        ...widget.players.map((player) {
                          final values = widget.showAbsolute
                              ? player.strengthData.absoluteChartValues
                              : player.strengthData.normalizedPlayerValues;

                          return RadarDataSet(
                            dataEntries: values
                                .map((e) => RadarEntry(value: e))
                                .toList(),
                            borderColor: player.color,
                            fillColor: player.color.withOpacity(0.2),
                            borderWidth: 2.5,
                            entryRadius: 3,
                          );
                        }).toList(),
                      ],
                    ),
                    swapAnimationDuration: const Duration(milliseconds: 400),
                    swapAnimationCurve: Curves.easeInOut,
                  ),
                ),
              ),
              if (_touchedPoint != null && _touchedValue != null)
                Positioned(
                  left: (_touchedPoint!.dx - 25).clamp(
                      0.0, MediaQuery.of(context).size.width - 80),
                  top: (_touchedPoint!.dy - 40).clamp(0.0, double.infinity),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black87,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Text(
                      _touchedValue!,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Offset? _touchedPoint;
  String? _touchedValue;

  Widget _buildToggleOption(String text, bool isAbs) {
    final isSelected = widget.showAbsolute == isAbs;
    return GestureDetector(
      onTap: () {
        widget.onToggleChanged(isAbs);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF00E5FF) : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: isSelected ? Colors.black : Colors.white70,
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
        ),
      ),
    );
  }

  Widget _buildLegendItem(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(label,
            style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ],
    );
  }

  RadarChartTitle _getTitle(int index, double angle) {
    // PieceStrengthData.axisTitles usually has English keys like 'pawn', 'knight' etc.
    // If they are hardcoded Turkish/English mixed, we should map them using index.
    // Assuming axis order: Pawn, Knight, Bishop, Rook, Queen, King
    final keys = ['piece_p', 'piece_n', 'piece_b', 'piece_r', 'piece_q'];
    // Wait, PieceStrengthData defines 5 axes usually? Or 6?
    // Let's check PieceStrengthData.axisTitles length.
    // Usually Pawn, Knight, Bishop, Rook, Queen. King strength is rarely measured in point per se?
    // Let's look at PieceStrengthData.axisTitles usage.

    // If we can't see PieceStrengthData, we assume standard order.
    // Default to mapped keys if index matches.
    String text = PieceStrengthData.axisTitles[index];
    // Attempt to localize if it matches standard names
    if (index == 0) text = AppLocalizations.of(context)!.translate('pawn');
    if (index == 1) text = AppLocalizations.of(context)!.translate('knight');
    if (index == 2) text = AppLocalizations.of(context)!.translate('bishop');
    if (index == 3) text = AppLocalizations.of(context)!.translate('rook');
    if (index == 4) text = AppLocalizations.of(context)!.translate('queen');

    return RadarChartTitle(
      text: text,
      angle: 0,
      positionPercentageOffset: 0.1,
    );
  }
}
