import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/game_stats.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Wins, draws and losses as one stacked bar.
class RecordBar extends StatelessWidget {
  final Record record;
  final double height;

  /// Writes the counts into the bar, which has to be tall enough.
  final bool numbers;

  const RecordBar(this.record,
      {super.key, this.height = 10, this.numbers = false});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final parts = [
      (record.wins, AppColors.success, Colors.white),
      (record.draws, AppColors.drawn, AppColors.textPrimary),
      (record.losses, AppColors.error, Colors.white),
    ].where((p) => p.$1 > 0);

    return Semantics(
      label: l10n.record(record),
      excludeSemantics: true,
      child: SizedBox(
        height: height,
        child: record.total == 0
            ? const ColoredBox(
                color: AppColors.surfaceHigh, child: SizedBox.expand())
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (count, color, text) in parts)
                    Expanded(
                      flex: count,
                      child: ColoredBox(
                        color: color,
                        child: numbers
                            ? Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text('$count',
                                      textScaler: TextScaler.noScaling,
                                      style: AppText.display(25, color: text)),
                                ),
                              )
                            : null,
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
