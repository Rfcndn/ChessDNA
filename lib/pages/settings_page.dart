import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../services/app_settings.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import '../widgets/chess_piece.dart';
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
            padding: const EdgeInsets.only(bottom: AppSpacing.xl),
            children: [
              SectionHeader(l10n.translate('settings_language')),
              for (final (i, (code, name)) in [
                (null, l10n.translate('settings_language_system')),
                // Each language in its own name, readable to whoever is
                // looking for it.
                ('tr', 'Türkçe'),
                ('en', 'English'),
              ].indexed)
                _languageOption(settings, i, code, name),
              SectionHeader(l10n.translate('settings_board')),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final theme in BoardTheme.values)
                    Expanded(child: _boardOption(l10n, settings, theme)),
                ],
              ),
              SectionHeader(l10n.translate('settings_app')),
              ListTile(
                tileColor: AppColors.surface,
                title: Text(l10n.translate('about_title')),
                subtitle: Text(l10n.translate('settings_about_sub')),
                trailing: const Icon(Icons.chevron_right_sharp, size: 28),
                onTap: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const AboutPage())),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _languageOption(
      AppSettings settings, int index, String? code, String name) {
    final selected = settings.language == code;
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        child: Material(
          color: stripe(index),
          child: InkWell(
            onTap: () => settings.setLanguage(code),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg, vertical: 15),
              child: Row(children: [
                Expanded(
                  child: Text(name,
                      style: AppText.body(17, weight: selected ? 700 : 500)),
                ),
                Container(
                  width: 22,
                  height: 22,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                      color: AppColors.background,
                      border:
                          Border.all(color: AppColors.textPrimary, width: 2)),
                  child: selected
                      ? const ColoredBox(color: AppColors.green)
                      : null,
                ),
              ]),
            ),
          ),
        ),
      ),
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
      child: Material(
        color: selected ? AppColors.yellow : AppColors.background,
        child: InkWell(
          onTap: () => settings.setBoard(theme),
          child: Column(children: [
            AspectRatio(
              aspectRatio: 1,
              child: CustomPaint(
                painter: SquaresPainter(
                    columns: 2, rows: 2, light: theme.light, dark: theme.dark),
                child: LayoutBuilder(builder: (context, constraints) {
                  final size = constraints.maxWidth / 2;
                  return Stack(children: [
                    Positioned(
                        left: size,
                        child: ChessPiece('n', white: true, size: size)),
                    Positioned(
                        left: size,
                        top: size,
                        child: ChessPiece('p', white: false, size: size)),
                  ]);
                }),
              ),
            ),
            Container(
              constraints: const BoxConstraints(minHeight: 44),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(name,
                    maxLines: 1,
                    style: AppText.body(15, weight: selected ? 800 : 500)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
