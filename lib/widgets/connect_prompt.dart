import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../services/game_repository.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'connect_dialog.dart';
import 'platform_icon.dart';

/// Shown on tabs that need an account: says why, and connects right there.
class ConnectPrompt extends StatelessWidget {
  final IconData icon;
  final String message;

  const ConnectPrompt({super.key, required this.icon, required this.message});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.primary.withValues(alpha: 0.12)),
              child: Icon(icon, size: 34, color: AppColors.primary),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(l10n.translate('profile_not_selected'),
                textAlign: TextAlign.center, style: text.titleLarge),
            const SizedBox(height: AppSpacing.sm),
            Text(message,
                textAlign: TextAlign.center,
                style: text.bodyMedium
                    ?.copyWith(color: AppColors.textSecondary, height: 1.4)),
            const SizedBox(height: AppSpacing.xl),
            for (final p in GamePlatform.values) ...[
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => showConnectDialog(context, p),
                  icon: PlatformIcon(p, size: 20),
                  label: Text(l10n
                      .translate('connect_title')
                      .replaceAll('{platform}', p.label)),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
          ],
        ),
      ),
    );
  }
}
