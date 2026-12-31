import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../dna/style_matcher.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'chess_piece.dart';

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

  static const double width = 360;
  static const double _padding = 18;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final top = result.matches.first;
    final others = result.matches.skip(1).take(2).toList();

    return SizedBox(
      width: width,
      child: AspectRatio(
        aspectRatio: 4 / 5,
        // The card must not follow the system font size, or it overflows.
        child: MediaQuery.withNoTextScaling(
          child: ColoredBox(
            color: AppColors.green,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(_padding, 13, _padding, 0),
                  child: Row(children: [
                    Text('ChessDNA',
                        style: AppText.display(22, color: AppColors.onGreen)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(account,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: AppText.body(14,
                              weight: 500, color: AppColors.onGreen)),
                    ),
                  ]),
                ),
                // Fills what the parts below leave: two lines for a long
                // style name, one for a short one.
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: _padding),
                    child: _fitted(
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                            maxWidth: width - 2 * _padding),
                        child: Text(
                            l10n.translate('style_${result.style.name}'),
                            maxLines: 2,
                            style: AppText.display(68,
                                weight: 900,
                                height: 0.88,
                                color: AppColors.onGreen)),
                      ),
                    ),
                  ),
                ),
                _versus(l10n, top.gm.name),
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: _padding, vertical: 9),
                  child: Row(children: [
                    Text(formatSimilarity(context, top.similarity),
                        style: AppText.display(70,
                            weight: 900,
                            height: 0.95,
                            color: AppColors.yellow)),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l10n.translate('similarity'),
                              style:
                                  AppText.body(14, color: AppColors.onGreen)),
                          for (final m in others) _other(context, m),
                        ],
                      ),
                    ),
                  ]),
                ),
                Container(
                  color: AppColors.yellow,
                  padding: const EdgeInsets.fromLTRB(_padding, 8, _padding, 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _fitted(Text(l10n.translate('share_question'),
                          maxLines: 1, style: AppText.display(23))),
                      Text(l10n.translate('share_footer'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.body(13, weight: 600)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Shrinks a long name instead of cutting it.
  Widget _fitted(Widget child) => FittedBox(
      fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: child);

  /// Four squares: the player's pawn next to the grandmaster's.
  Widget _versus(AppLocalizations l10n, String gm) {
    const size = width / 4;
    Widget square(bool dark, Widget child) => Container(
        width: size,
        height: size,
        color: dark ? AppColors.greenLight : AppColors.cream,
        alignment: Alignment.center,
        child: child);
    Widget name(String text, Color color) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          // A long name takes one line per word.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(text.replaceAll(' ', '\n'),
                textAlign: TextAlign.center,
                style: AppText.display(25, height: 1, color: color)),
          ),
        );
    return Row(children: [
      square(false, name(l10n.translate('share_me'), AppColors.textPrimary)),
      square(true, const ChessPiece('p', white: true, size: 84)),
      square(false, const ChessPiece('p', white: false, size: 84)),
      square(true, name(gm, AppColors.onGreen)),
    ]);
  }

  Widget _other(BuildContext context, GmMatch m) => Row(children: [
        Expanded(
          child: Text(m.gm.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.body(16, weight: 700, color: AppColors.onGreen)),
        ),
        const SizedBox(width: 8),
        Text(formatSimilarity(context, m.similarity),
            style: AppText.body(16, weight: 700, color: AppColors.onGreen)),
      ]);
}
