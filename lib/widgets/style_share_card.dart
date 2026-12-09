import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../dna/style_matcher.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_colors.dart';

const Map<PlayStyle, IconData> styleIcons = {
  PlayStyle.aggressive: Icons.local_fire_department,
  PlayStyle.positional: Icons.account_tree,
  PlayStyle.defensive: Icons.shield,
  PlayStyle.universal: Icons.all_inclusive,
  PlayStyle.endgame: Icons.flag_circle,
};

const Map<PlayStyle, Color> styleColors = {
  PlayStyle.aggressive: Colors.deepOrangeAccent,
  PlayStyle.positional: Colors.lightBlueAccent,
  PlayStyle.defensive: Colors.tealAccent,
  PlayStyle.universal: Colors.purpleAccent,
  PlayStyle.endgame: Colors.amberAccent,
};

/// "34%" / "%34", as the locale writes it.
String formatSimilarity(BuildContext context, double similarity) =>
    NumberFormat.percentPattern(Localizations.localeOf(context).toString())
        .format(similarity.round() / 100);

/// The picture a player shares: their style and the grandmasters they play
/// like. Self-contained (own background, fixed 4:5 shape, no buttons) so it
/// looks the same in a screenshot and in the exported image.
class StyleShareCard extends StatelessWidget {
  final StyleResult result;

  /// Username(s) the result belongs to.
  final String account;

  const StyleShareCard(
      {super.key, required this.result, required this.account});

  static const double width = 340;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final color = styleColors[result.style]!;
    final top = result.matches.first;
    final others = result.matches.skip(1).take(2).toList();

    return SizedBox(
      width: width,
      child: AspectRatio(
        aspectRatio: 4 / 5,
        // The card must not follow the system font size, or it overflows.
        child: MediaQuery.withNoTextScaling(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: color.withValues(alpha: 0.45)),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                      color.withValues(alpha: 0.22), AppColors.surface),
                  AppColors.background,
                  Color.alphaBlend(AppColors.primary.withValues(alpha: 0.10),
                      AppColors.background),
                ],
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _brandRow(),
                  const Spacer(flex: 3),
                  Text(l10n.translate('share_my_style'), style: _label),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(styleIcons[result.style], color: color, size: 26),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _fitted(
                          Text(l10n.translate('style_${result.style.name}'),
                              maxLines: 1,
                              style: TextStyle(
                                  color: color,
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(flex: 3),
                  Text(l10n.translate('share_closest_gm'), style: _label),
                  const SizedBox(height: 2),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: _fitted(
                          Text(top.gm.name,
                              maxLines: 1,
                              style: const TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 30,
                                  height: 1.15,
                                  fontWeight: FontWeight.w800)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(formatSimilarity(context, top.similarity),
                          style: const TextStyle(
                              color: AppColors.primary,
                              fontSize: 44,
                              height: 1,
                              fontWeight: FontWeight.w900)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: top.similarity / 100,
                      minHeight: 6,
                      backgroundColor: AppColors.surfaceHigh,
                      color: AppColors.primary,
                    ),
                  ),
                  const Spacer(flex: 2),
                  for (int i = 0; i < others.length; i++)
                    _otherRow(context, i + 2, others[i]),
                  const Spacer(flex: 3),
                  Container(height: 1, color: AppColors.outline),
                  const SizedBox(height: 12),
                  Text(l10n.translate('share_question'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(l10n.translate('share_footer'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: AppColors.textSecondary, fontSize: 11)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const TextStyle _label = TextStyle(
      color: AppColors.textSecondary,
      fontSize: 12,
      letterSpacing: 0.4,
      fontWeight: FontWeight.w600);

  /// Shrinks a long name instead of cutting it.
  Widget _fitted(Widget child) => FittedBox(
      fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: child);

  Widget _brandRow() {
    return Row(
      children: [
        Image.asset('assets/icon.png', width: 26, height: 26),
        const SizedBox(width: 8),
        const Text.rich(
          TextSpan(
            text: 'Chess',
            children: [
              TextSpan(text: 'DNA', style: TextStyle(color: AppColors.primary))
            ],
          ),
          style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w800),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(account,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }

  Widget _otherRow(BuildContext context, int rank, GmMatch m) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
                color: AppColors.surfaceHigh, shape: BoxShape.circle),
            child: Text('$rank',
                style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(m.gm.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600)),
          ),
          const SizedBox(width: 10),
          Text(formatSimilarity(context, m.similarity),
              style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
