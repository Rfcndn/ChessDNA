import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/game_view.dart';
import '../services/game_repository.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// A message in the error colour.
void showErrorSnackBar(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: AppColors.error));

/// Rows below each other alternate between cream and white.
Color stripe(int index) =>
    index.isEven ? AppColors.surface : AppColors.background;

/// One line that gets smaller instead of being cut or broken inside a word.
class FittedLabel extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final Alignment alignment;

  const FittedLabel(this.text, this.style,
      {super.key, this.alignment = Alignment.centerLeft});

  @override
  Widget build(BuildContext context) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: Text(text, maxLines: 1, style: style));
}

/// Title above a part of a page, with an optional trailing widget.
class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const SectionHeader(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.md),
            // No more than it needs, so that the title keeps its words whole.
            ConstrainedBox(
              constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.4),
              child: trailing!,
            ),
          ],
        ],
      ),
    );
  }
}

/// A strip across the page with a title, what it is about and an arrow.
/// Yellow for the one thing to do next, green for a result to look into.
class Band extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final VoidCallback? onTap;
  final Color color;
  final double titleSize;

  const Band({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.onTap,
    this.color = AppColors.yellow,
    this.titleSize = 27,
  });

  @override
  Widget build(BuildContext context) {
    final foreground =
        color == AppColors.green ? AppColors.onGreen : AppColors.textPrimary;
    return Material(
      color: color,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 66),
          child: Padding(
            padding:
                const EdgeInsets.fromLTRB(AppSpacing.lg, 10, AppSpacing.md, 10),
            child: Row(children: [
              if (leading != null) ...[
                leading!,
                const SizedBox(width: AppSpacing.md),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.display(titleSize,
                            color: foreground, height: 1)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(subtitle!,
                          maxLines: 5,
                          overflow: TextOverflow.ellipsis,
                          style:
                              AppText.body(14, weight: 500, color: foreground)),
                    ],
                  ],
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: AppSpacing.sm),
                Icon(Icons.chevron_right_sharp, size: 32, color: foreground),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// A result as in a tournament table: 1, 0 or ½.
class ResultSquare extends StatelessWidget {
  final GameOutcome outcome;
  final double width;

  const ResultSquare(this.outcome, {super.key, this.width = 58});

  static Color color(GameOutcome outcome) => switch (outcome) {
        GameOutcome.win => AppColors.success,
        GameOutcome.loss => AppColors.error,
        GameOutcome.draw => AppColors.drawn,
      };

  @override
  Widget build(BuildContext context) => Semantics(
        label: GameView.outcomeLabel(outcome, AppLocalizations.of(context)!),
        excludeSemantics: true,
        child: Container(
          width: width,
          color: color(outcome),
          alignment: Alignment.center,
          child: Text(
              switch (outcome) {
                GameOutcome.win => '1',
                GameOutcome.loss => '0',
                GameOutcome.draw => '½',
              },
              textScaler: TextScaler.noScaling,
              style: AppText.display(36,
                  height: 1,
                  color: outcome == GameOutcome.draw
                      ? AppColors.textPrimary
                      : Colors.white)),
        ),
      );
}

/// Centered icon, message and optional action for empty or failed content.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
                width: 72,
                height: 72,
                color: AppColors.surface,
                child: Icon(icon, size: 36, color: AppColors.green)),
            const SizedBox(height: AppSpacing.lg),
            Text(title, textAlign: TextAlign.center, style: text.titleMedium),
            if (message != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(message!,
                  textAlign: TextAlign.center,
                  style: text.bodyMedium
                      ?.copyWith(color: AppColors.textSecondary)),
            ],
            if (actionLabel != null) ...[
              const SizedBox(height: AppSpacing.lg),
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

/// A choice among several in a sheet; green when selected.
class AppChip extends StatelessWidget {
  final bool selected;
  final String label;
  final VoidCallback onTap;

  const AppChip({
    super.key,
    required this.selected,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Semantics(
          selected: selected,
          child: Material(
            color: selected ? AppColors.green : AppColors.surface,
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 50, minWidth: 72),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Text(label,
                        textAlign: TextAlign.center,
                        style: AppText.body(16,
                            weight: 700,
                            color: selected
                                ? AppColors.onGreen
                                : AppColors.textPrimary)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Two or three views of the same thing side by side. The open one has the
/// colour of the page part below it.
class SquareTabs<T> extends StatelessWidget {
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;

  const SquareTabs({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (value, label) in options)
            Expanded(
              child: Semantics(
                button: true,
                selected: value == selected,
                child: Material(
                  color: value == selected
                      ? AppColors.cream
                      : AppColors.greenLight,
                  child: InkWell(
                    onTap: () => onChanged(value),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 4),
                          child: Text(label,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.body(16,
                                  weight: 700,
                                  height: 1.15,
                                  color: value == selected
                                      ? AppColors.textPrimary
                                      : AppColors.onGreen)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// A filter that opens a menu; shows what is chosen.
class MenuCell<T> extends StatelessWidget {
  final String tooltip;
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;

  const MenuCell({
    super.key,
    required this.tooltip,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final index = options.indexWhere((o) => o.$1 == selected);
    // By position: a menu cannot return a null value.
    return PopupMenuButton<int>(
      tooltip: tooltip,
      initialValue: index,
      position: PopupMenuPosition.under,
      onSelected: (i) => onChanged(options[i].$1),
      itemBuilder: (_) => [
        for (final (i, (_, label)) in options.indexed)
          PopupMenuItem(
            value: i,
            child: Text(label,
                style: AppText.body(16, weight: i == index ? 800 : 400)),
          ),
      ],
      child: FilterCell(label: options[index < 0 ? 0 : index].$2),
    );
  }
}

/// The look of one filter in [FilterRow].
class FilterCell extends StatelessWidget {
  final String label;

  /// Yellow while it narrows the list down in a way its label does not say.
  final bool active;

  const FilterCell({super.key, required this.label, this.active = false});

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 48),
        color: active ? AppColors.yellow : AppColors.surface,
        padding: const EdgeInsets.only(left: 12, right: 4),
        child: Row(children: [
          Expanded(
            child: FittedLabel(label, AppText.body(15, weight: 700)),
          ),
          const Icon(Icons.keyboard_arrow_down_sharp,
              size: 22, color: AppColors.textPrimary),
        ]),
      );
}

/// Filters side by side across the page.
class FilterRow extends StatelessWidget {
  final List<Widget> cells;
  const FilterRow(this.cells, {super.key});

  @override
  Widget build(BuildContext context) => Row(children: [
        for (final (i, cell) in cells.indexed) ...[
          if (i > 0) const SizedBox(width: 2),
          Expanded(child: cell),
        ],
      ]);
}

/// The filters every list of games has: the account (only with two of them)
/// and the time control, followed by what a page adds.
class GameFilterBar extends StatelessWidget {
  static const List<String> speeds = [
    'all',
    'bullet',
    'blitz',
    'rapid',
    'classical'
  ];

  final List<GamePlatform> connected;

  /// null = all connected accounts.
  final GamePlatform? platform;
  final ValueChanged<GamePlatform?> onPlatform;
  final String speed;
  final ValueChanged<String> onSpeed;
  final List<Widget> more;

  const GameFilterBar({
    super.key,
    required this.connected,
    required this.platform,
    required this.onPlatform,
    required this.speed,
    required this.onSpeed,
    this.more = const [],
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return FilterRow([
      if (connected.length > 1)
        MenuCell<GamePlatform?>(
          tooltip: l10n.translate('accounts_scores'),
          options: [
            (null, l10n.translate('both_accounts')),
            for (final p in connected) (p, p.label),
          ],
          selected: platform,
          onChanged: onPlatform,
        ),
      MenuCell<String>(
        tooltip: l10n.translate('time_control'),
        options: [
          for (final s in speeds)
            (
              s,
              s == 'all'
                  ? l10n.translate('all_speeds')
                  : GameView.speedLabel(s, l10n)
            ),
        ],
        selected: speed,
        onChanged: onSpeed,
      ),
      ...more,
    ]);
  }
}
