import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/game_view.dart';
import '../services/game_repository.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'platform_icon.dart';

/// A message in the error colour.
void showErrorSnackBar(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(message, style: const TextStyle(color: Colors.black)),
        backgroundColor: AppColors.error));

/// The one card style of the app: flat surface, hairline border, 16px radius.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  /// Border colour for a card that needs emphasis; hairline outline otherwise.
  final Color? borderColor;
  final Color? color;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.onTap,
    this.borderColor,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color ?? AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radius),
        side: BorderSide(color: borderColor ?? AppColors.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Title above a group of cards, with an optional trailing widget.
class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const SectionHeader(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Align(
                alignment: Alignment.centerRight,
                widthFactor: 1,
                child: trailing!,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Win / loss / draw pill.
class OutcomeBadge extends StatelessWidget {
  final GameOutcome outcome;
  final String label;

  const OutcomeBadge({super.key, required this.outcome, required this.label});

  @override
  Widget build(BuildContext context) {
    final color = GameView.outcomeColor(outcome);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      // Kept compact with a large system font: the badge shares its row with
      // the opponent's name, which needs the space more.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: Text(label,
            maxLines: 1,
            style: TextStyle(
                color: color, fontSize: 12, fontWeight: FontWeight.w700)),
      ),
    );
  }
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
            Icon(icon, size: 44, color: AppColors.textMuted),
            const SizedBox(height: AppSpacing.md),
            Text(title, textAlign: TextAlign.center, style: text.titleMedium),
            if (message != null) ...[
              const SizedBox(height: AppSpacing.xs),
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

/// Pill used for filters; filled with the accent colour when selected.
class AppChip extends StatelessWidget {
  final bool selected;
  final String label;
  final VoidCallback onTap;
  final Widget? leading;

  /// Height a row of chips needs: the pill plus the margin that brings its
  /// touch target to 48.
  static const double rowHeight = 48;

  const AppChip({
    super.key,
    required this.selected,
    required this.label,
    required this.onTap,
    this.leading,
  });

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        selected: selected,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: onTap,
          child: Padding(
            padding:
                const EdgeInsets.only(right: AppSpacing.sm, top: 5, bottom: 5),
            child: _pill(),
          ),
        ),
      ),
    );
  }

  Widget _pill() => Material(
        color: selected ? AppColors.primary : AppColors.surface,
        shape: StadiumBorder(
            side: BorderSide(
                color: selected ? AppColors.primary : AppColors.outline)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 6)],
                Text(label,
                    maxLines: 1,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color:
                            selected ? Colors.black : AppColors.textPrimary)),
              ],
            ),
          ),
        ),
      );
}

/// One scrolling row of filters: platform choice (only with two accounts),
/// then the time controls.
class GameFilterBar extends StatelessWidget {
  final List<GamePlatform> connected;

  /// null = all connected accounts.
  final GamePlatform? platform;
  final ValueChanged<GamePlatform?> onPlatform;
  final List<String> speeds;
  final String speed;
  final ValueChanged<String> onSpeed;

  const GameFilterBar({
    super.key,
    required this.connected,
    required this.platform,
    required this.onPlatform,
    this.speeds = const ['all', 'bullet', 'blitz', 'rapid', 'classical'],
    required this.speed,
    required this.onSpeed,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SizedBox(
      height: AppChip.rowHeight + AppSpacing.sm,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg, vertical: AppSpacing.xs),
        children: [
          if (connected.length > 1) ...[
            for (final p in connected)
              AppChip(
                selected: platform == p,
                label: p.label,
                leading: PlatformIcon(p,
                    size: 15, color: platform == p ? Colors.black : null),
                // Tapping the selected platform goes back to all accounts.
                onTap: () => onPlatform(platform == p ? null : p),
              ),
            Container(
              width: 1,
              margin: const EdgeInsets.fromLTRB(4, 12, 12, 12),
              color: AppColors.outline,
            ),
          ],
          for (final s in speeds)
            AppChip(
              selected: speed == s,
              label: s == 'all'
                  ? l10n.translate('all_categories')
                  : GameView.speedLabel(s, l10n),
              onTap: () => onSpeed(s),
            ),
        ],
      ),
    );
  }
}
