import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../services/app_settings.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import 'about_page.dart';

/// Language, board colours and the way to the About page.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings.instance;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final l10n = AppLocalizations.of(context)!;
        return Scaffold(
          appBar: AppBar(title: Text(l10n.translate('settings_title'))),
          body: ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              SectionHeader(l10n.translate('settings_language')),
              AppCard(
                padding: EdgeInsets.zero,
                child: RadioGroup<String?>(
                  groupValue: settings.language,
                  onChanged: settings.setLanguage,
                  child: Column(children: [
                    RadioListTile<String?>(
                        value: null,
                        title:
                            Text(l10n.translate('settings_language_system'))),
                    // Each language in its own name, readable to whoever
                    // is looking for it.
                    const RadioListTile<String?>(
                        value: 'tr', title: Text('Türkçe')),
                    const RadioListTile<String?>(
                        value: 'en', title: Text('English')),
                  ]),
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              SectionHeader(l10n.translate('settings_board')),
              Row(
                children: [
                  for (final theme in BoardTheme.values) ...[
                    if (theme != BoardTheme.values.first)
                      const SizedBox(width: AppSpacing.md),
                    Expanded(child: _boardOption(l10n, settings, theme)),
                  ],
                ],
              ),
              const SizedBox(height: AppSpacing.xl),
              AppCard(
                padding: EdgeInsets.zero,
                child: ListTile(
                  leading:
                      const Icon(Icons.info_outline, color: AppColors.primary),
                  title: Text(l10n.translate('about_title')),
                  subtitle: Text(l10n.translate('settings_about_sub'),
                      style: Theme.of(context).textTheme.bodySmall),
                  trailing: const Icon(Icons.chevron_right,
                      color: AppColors.textMuted),
                  onTap: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const AboutPage())),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _boardOption(
      AppLocalizations l10n, AppSettings settings, BoardTheme theme) {
    final selected = settings.board == theme;
    final name = l10n.translate('board_${theme.name}');
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      excludeSemantics: true,
      onTap: () => settings.setBoard(theme),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSpacing.radiusSmall),
        onTap: () => settings.setBoard(theme),
        child: Column(children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppSpacing.radiusSmall),
              border: Border.all(
                  width: 2,
                  color: selected ? AppColors.primary : AppColors.outline),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: AspectRatio(
                aspectRatio: 1,
                child: Column(children: [
                  for (int row = 0; row < 4; row++)
                    Expanded(
                      child: Row(children: [
                        for (int col = 0; col < 4; col++)
                          Expanded(
                            child: ColoredBox(
                                color: (row + col).isEven
                                    ? theme.light
                                    : theme.dark,
                                child: const SizedBox.expand()),
                          ),
                      ]),
                    ),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color:
                      selected ? AppColors.primary : AppColors.textSecondary)),
        ]),
      ),
    );
  }
}
