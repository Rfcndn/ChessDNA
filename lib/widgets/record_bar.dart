import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/game_stats.dart';
import '../theme/app_colors.dart';

/// Wins, draws and losses as one stacked bar.
class RecordBar extends StatelessWidget {
  final Record record;
  final double height;

  const RecordBar(this.record, {super.key, this.height = 8});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    Widget part(int count, Color color) =>
        Expanded(flex: count, child: ColoredBox(color: color));

    return Semantics(
      label: l10n.record(record),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: SizedBox(
          height: height,
          child: record.total == 0
              ? const ColoredBox(
                  color: AppColors.surfaceHigh, child: SizedBox.expand())
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (record.wins > 0) part(record.wins, AppColors.success),
                    if (record.draws > 0)
                      part(record.draws, AppColors.textMuted),
                    if (record.losses > 0) part(record.losses, AppColors.error),
                  ],
                ),
        ),
      ),
    );
  }
}
