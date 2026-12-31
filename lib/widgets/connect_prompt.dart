import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../services/game_repository.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'app_ui.dart';
import 'connect_dialog.dart';

/// Shown on tabs that need an account: says why, and connects right there.
class ConnectPrompt extends StatelessWidget {
  final String message;

  const ConnectPrompt({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Container(
          color: AppColors.green,
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, AppSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.translate('profile_not_selected'),
                  style: AppText.display(42,
                      weight: 900, height: 0.95, color: AppColors.onGreen)),
              const SizedBox(height: AppSpacing.md),
              Text(message,
                  style:
                      AppText.body(16, height: 1.4, color: AppColors.onGreen)),
            ],
          ),
        ),
        const ConnectBands(),
      ],
    );
  }
}

/// One strip per platform that opens its connect dialog.
class ConnectBands extends StatelessWidget {
  const ConnectBands({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(children: [
      for (final p in GamePlatform.values)
        Band(
          title:
              l10n.translate('connect_title').replaceAll('{platform}', p.label),
          color: p == GamePlatform.values.first
              ? AppColors.yellow
              : AppColors.surface,
          onTap: () => showConnectDialog(context, p),
        ),
    ]);
  }
}
