import 'package:flutter/material.dart';

import '../dna/style_features.dart';
import '../dna/style_matcher.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/chess_piece.dart';
import '../widgets/style_board.dart';
import '../widgets/style_share_card.dart';

/// The user's 12 style parameters next to those of one grandmaster.
class GmComparePage extends StatelessWidget {
  final StyleResult result;
  final GmMatch match;

  const GmComparePage({super.key, required this.result, required this.match});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    final mine = result.percentiles, theirs = match.percentiles;
    final order = List.generate(styleFeatureNames.length, (i) => i)
      ..sort((a, b) =>
          (mine[b] - theirs[b]).abs().compareTo((mine[a] - theirs[a]).abs()));
    String withName(String key) =>
        l10n.translate(key).replaceAll('{gm}', match.gm.name);
    // The board takes the right half, in whole squares.
    final board = MediaQuery.sizeOf(context).width * 0.53;

    return Scaffold(
      appBar: AppBar(title: Text(withName('compare_title'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: AppSpacing.xl),
        children: [
          Container(
            color: AppColors.green,
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, 2, AppSpacing.lg, AppSpacing.md),
            child: Row(children: [
              for (final white in const [true, false])
                Container(
                  width: 78,
                  height: 78,
                  color: white ? AppColors.greenLight : AppColors.cream,
                  alignment: Alignment.center,
                  child: ChessPiece('p', white: white, size: 70),
                ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(formatSimilarity(context, match.similarity),
                          style: AppText.display(62,
                              weight: 900,
                              height: 0.95,
                              color: AppColors.yellow)),
                    ),
                    Text(l10n.translate('similarity'),
                        style: AppText.body(14, color: AppColors.onGreen)),
                  ],
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, 10, AppSpacing.lg, AppSpacing.md),
            child: Text(withName('compare_hint'), style: text.bodySmall),
          ),
          for (final (row, i) in order.indexed)
            _row(context, l10n, row, i, mine[i], theirs[i], board),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, AppLocalizations l10n, int row, int feature,
      double mine, double theirs, double board) {
    // A large system font makes the rows taller, and the squares with them.
    final height = 48 * MediaQuery.textScalerOf(context).scale(10) / 10;
    return MergeSemantics(
      child: SizedBox(
        height: height < 48 ? 48 : height,
        child: Row(children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: AppSpacing.lg, right: 6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                        l10n.translate('feat_${styleFeatureNames[feature]}'),
                        maxLines: 1,
                        style: AppText.body(16, weight: 700, height: 1.1)),
                  ),
                  Text('${(mine * 100).round()} · ${(theirs * 100).round()}',
                      style: AppText.body(14,
                          height: 1.2, color: AppColors.textSecondary)),
                ],
              ),
            ),
          ),
          HabitRow(
              index: row,
              mine: mine,
              theirs: theirs,
              width: board,
              height: height < 48 ? 48 : height),
        ]),
      ),
    );
  }
}
