import '../theme/app_colors.dart';
import 'package:intl/intl.dart';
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
  static const Color _gridColor = AppColors.outline;
  static const Color _standardColor = AppColors.textMuted;

  static const int _firstPlayerSet = 3;

  /// A value read off the old chart means nothing on the new one.
  @override
  void didUpdateWidget(AnalysisRadarChart old) {
    super.didUpdateWidget(old);
    if (old.showAbsolute != widget.showAbsolute || _shown != _signature()) {
      _touchedPoint = null;
      _touchedValue = null;
    }
  }

  /// The page changes its player list in place, so the old widget cannot be
  /// compared with the new one.
  String _signature() =>
      [for (final p in widget.players) '${p.username}${p.timestamp}'].join('|');
  String _shown = '';

  @override
  Widget build(BuildContext context) {
    _shown = _signature();
    if (widget.players.isEmpty) return const SizedBox.shrink();

    return Column(
      children: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
                value: false,
                label:
                    Text(AppLocalizations.of(context)!.translate('relative'))),
            ButtonSegment(
                value: true,
                label:
                    Text(AppLocalizations.of(context)!.translate('absolute'))),
          ],
          selected: {widget.showAbsolute},
          onSelectionChanged: (s) => widget.onToggleChanged(s.first),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
              AppLocalizations.of(context)!.translate(widget.showAbsolute
                  ? 'radar_absolute_hint'
                  : 'radar_relative_hint'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: 12, height: 1.3)),
        ),
        const SizedBox(height: 8),

        // The legend only matters when players are compared; a single
        // player is named on the card below the chart.
        if (widget.players.length > 1)
          Wrap(
            spacing: 15,
            alignment: WrapAlignment.center,
            children: [
              ...widget.players.map((p) => _buildLegendItem(
                  widget.showAbsolute && p.strengthData.rating != null
                      ? '${p.name} · ${p.strengthData.rating!.round()}'
                      : p.name,
                  p.color)),
            ],
          ),
        if (PieceStrengthData.axisOrder.any(_anyLowSample))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
                '* ${AppLocalizations.of(context)!.translate('low_sample')}',
                style:
                    const TextStyle(color: AppColors.textMuted, fontSize: 11)),
          ),
        const SizedBox(height: 10),

        SizedBox(
          height: 230,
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
                          // Data sets 0 and 1 are the invisible scale
                          // anchors, 2 is the reference ring.
                          if (response?.touchedSpot != null &&
                              response!.touchedSpot!.touchedDataSetIndex >=
                                  _firstPlayerSet) {
                            setState(() {
                              _touchedPoint = response.touchedSpot!.offset;
                              final spot = response.touchedSpot!;
                              final player = widget.players[
                                  spot.touchedDataSetIndex - _firstPlayerSet];
                              final piece = PieceStrengthData
                                  .axisOrder[spot.touchedRadarEntryIndex];
                              final name = AppLocalizations.of(context)!
                                  .translate(_pieceNameKeys[piece]!);
                              final label = widget.players.length > 1
                                  ? '${player.name} · $name'
                                  : name;
                              _touchedValue =
                                  '$label ${_valueText(player, piece)}';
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
                      tickCount: 4,
                      ticksTextStyle:
                          const TextStyle(color: Colors.transparent),
                      gridBorderData:
                          const BorderSide(color: _gridColor, width: 1.5),
                      titlePositionPercentageOffset: 0.2,
                      titleTextStyle: const TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          height: 1.25),
                      getTitle: _getTitle,
                      radarShape: RadarShape.polygon,
                      radarBackgroundColor: Colors.transparent,
                      radarBorderData:
                          const BorderSide(color: _gridColor, width: 1),
                      tickBorderData:
                          const BorderSide(color: _gridColor, width: 1),
                      dataSets: [
                        // 0. Invisible anchors: fl_chart scales between the
                        // smallest and largest value; pin the scale to 0..100.
                        for (final v in const [0.0, 100.0])
                          RadarDataSet(
                            dataEntries: List.filled(
                                PieceStrengthData.axisOrder.length,
                                RadarEntry(value: v)),
                            borderColor: Colors.transparent,
                            fillColor: Colors.transparent,
                            borderWidth: 0,
                            entryRadius: 0,
                          ),
                        // 1. Reference ring: the player's own average, or
                        // a rating of 1500.
                        RadarDataSet(
                          dataEntries: List.filled(
                              PieceStrengthData.axisOrder.length,
                              const RadarEntry(
                                  value: PieceStrengthData.chartReference)),
                          borderColor: _standardColor.withValues(alpha: 0.7),
                          fillColor: Colors.transparent,
                          borderWidth: 1.5,
                          entryRadius: 0,
                        ),
                        // 2. Players
                        ...widget.players.map((player) {
                          final values = player.strengthData
                              .chartValues(absolute: widget.showAbsolute);

                          return RadarDataSet(
                            dataEntries: values
                                .map((e) => RadarEntry(value: e))
                                .toList(),
                            borderColor: player.color,
                            fillColor: player.color.withValues(alpha: 0.2),
                            borderWidth: 2.5,
                            entryRadius: 3,
                          );
                        }),
                      ],
                    ),
                    duration: const Duration(milliseconds: 400),
                    curve: Curves.easeInOut,
                  ),
                ),
              ),
              if (_touchedPoint != null && _touchedValue != null)
                Positioned(
                  left: (_touchedPoint!.dx - 25)
                      .clamp(0.0, MediaQuery.of(context).size.width - 80),
                  top: (_touchedPoint!.dy - 40).clamp(0.0, double.infinity),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceHigh,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: AppColors.textMuted),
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
            style:
                const TextStyle(color: AppColors.textSecondary, fontSize: 12)),
      ],
    );
  }

  /// The number behind a corner: a rating, or points against the average.
  String _valueText(PlayerData player, String piece) {
    final data = player.strengthData;
    if (widget.showAbsolute) return data.level(piece)?.toString() ?? '\u2013';
    return _signed(data.deviation(piece));
  }

  String _signed(double value) {
    final text =
        NumberFormat.decimalPattern(Localizations.localeOf(context).toString())
            .format(double.parse(value.abs().toStringAsFixed(1)));
    final sign = value > 0.049
        ? '+'
        : value < -0.049
            ? '\u2212'
            : '';
    return '$sign$text';
  }

  static const Map<String, String> _pieceNameKeys = {
    'p': 'pawn',
    'n': 'knight',
    'b': 'bishop',
    'r': 'rook',
    'q': 'queen',
  };

  bool _anyLowSample(String piece) =>
      widget.players.any((p) => p.strengthData.isLowSample(piece));

  RadarChartTitle _getTitle(int index, double angle) {
    final piece = PieceStrengthData.axisOrder[index];
    // "*" marks pieces with too few moves to say anything.
    final low = _anyLowSample(piece);
    var text = AppLocalizations.of(context)!.translate(_pieceNameKeys[piece]!) +
        (low ? ' *' : '');
    if (widget.players.length == 1 && !low) {
      text += '\n${_valueText(widget.players.single, piece)}';
    }

    return RadarChartTitle(
      text: text,
      angle: 0,
      positionPercentageOffset: 0.1,
    );
  }
}
