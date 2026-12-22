import 'package:flutter/material.dart';

import '../dna/style_features.dart';
import '../dna/style_matcher.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'style_share_card.dart';

/// The user's 12 style parameters next to those of one grandmaster.
class GmCompareSheet extends StatelessWidget {
  final StyleResult result;
  final GmMatch match;

  const GmCompareSheet({super.key, required this.result, required this.match});

  static Future<void> show(
          BuildContext context, StyleResult result, GmMatch match) =>
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.85,
          maxChildSize: 0.95,
          builder: (_, controller) => PrimaryScrollController(
            controller: controller,
            child: GmCompareSheet(result: result, match: match),
          ),
        ),
      );

  static const Color _gmColor = AppColors.accent;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    final gm = match.percentiles;
    final order = List.generate(styleFeatureNames.length, (i) => i)
      ..sort((a, b) => (result.percentiles[a] - gm[a])
          .abs()
          .compareTo((result.percentiles[b] - gm[b]).abs()));

    return ListView(
      primary: true,
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xl),
      children: [
        Text(match.gm.name, style: text.headlineSmall),
        const SizedBox(height: 4),
        Row(children: [
          Icon(styleIcons[match.gm.style],
              size: 16, color: styleColors[match.gm.style]),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
                '${l10n.translate('style_${match.gm.style.name}')} · '
                '${l10n.translate('similarity')} ${formatSimilarity(context, match.similarity)}',
                style: text.bodyMedium
                    ?.copyWith(color: styleColors[match.gm.style])),
          ),
        ]),
        const SizedBox(height: AppSpacing.lg),
        Wrap(spacing: AppSpacing.lg, runSpacing: AppSpacing.xs, children: [
          _legend(context, AppColors.primary, l10n.translate('you')),
          _legend(context, _gmColor, match.gm.name),
        ]),
        const SizedBox(height: AppSpacing.sm),
        Text(l10n.translate('gm_compare_hint'), style: text.bodySmall),
        const SizedBox(height: AppSpacing.md),
        for (final i in order)
          _row(context, styleFeatureNames[i], result.percentiles[i], gm[i]),
      ],
    );
  }

  Widget _legend(BuildContext context, Color color, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label, style: Theme.of(context).textTheme.titleSmall),
        ],
      );

  Widget _row(BuildContext context, String feature, double mine, double gm) {
    final l10n = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    final a = (mine * 100).round();
    final b = (gm * 100).round();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
                child: Text(l10n.translate('feat_$feature'),
                    style: text.titleSmall)),
            Text('$a',
                style: text.titleSmall?.copyWith(
                    color: AppColors.primary, fontFeatures: AppTheme.tabular)),
            Text('  ·  ', style: text.bodySmall),
            Text('$b',
                style: text.titleSmall?.copyWith(
                    color: _gmColor, fontFeatures: AppTheme.tabular)),
          ]),
          const SizedBox(height: 8),
          SizedBox(
            height: 14,
            child: LayoutBuilder(builder: (context, constraints) {
              final span = constraints.maxWidth - 14;
              Widget dot(double value, Color color) => Positioned(
                    left: span * value,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border:
                              Border.all(color: AppColors.surface, width: 2)),
                    ),
                  );
              final low = mine < gm ? mine : gm;
              return Stack(alignment: Alignment.centerLeft, children: [
                Container(
                    height: 4,
                    decoration: BoxDecoration(
                        color: AppColors.surfaceHigh,
                        borderRadius: BorderRadius.circular(2))),
                Positioned(
                  left: 7 + span * low,
                  width: span * (mine - gm).abs(),
                  child: Container(height: 4, color: AppColors.textMuted),
                ),
                dot(gm, _gmColor),
                dot(mine, AppColors.primary),
              ]);
            }),
          ),
        ],
      ),
    );
  }
}
