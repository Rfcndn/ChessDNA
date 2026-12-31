import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';

/// Version, source code, licenses and data sources. ChessDNA bundles
/// Stockfish (GPLv3), so the app is GPLv3 and its source must be offered.
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  static const String sourceUrl = 'https://github.com/Rfcndn/ChessDNA';
  static const String privacyUrl =
      'https://rfcndn.github.io/ChessDNA/privacy-policy';
  static const String stockfishUrl = 'https://stockfishchess.org';
  static const String contactEmail = 'chessdnaofficial@gmail.com';

  Future<void> _open(BuildContext context, String url) async {
    bool ok;
    try {
      ok =
          await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!ok && context.mounted) {
      showErrorSnackBar(
          context, AppLocalizations.of(context)!.translate('open_failed'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    Widget link(int row, String titleKey, String subtitle, String url) =>
        ListTile(
          tileColor: stripe(row),
          title: Text(l10n.translate(titleKey)),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.open_in_new_sharp, size: 20),
          onTap: () => _open(context, url),
        );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.translate('about_title'))),
      body: FutureBuilder<PackageInfo>(
        future: PackageInfo.fromPlatform(),
        builder: (context, snap) {
          final version = snap.data == null
              ? ''
              : '${snap.data!.version} (${snap.data!.buildNumber})';
          return ListView(
            padding: const EdgeInsets.only(bottom: AppSpacing.xl),
            children: [
              Container(
                color: AppColors.green,
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.lg),
                child: Row(children: [
                  Image.asset('assets/icon.png', width: 96, height: 96),
                  const SizedBox(width: AppSpacing.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedLabel(
                            'ChessDNA',
                            AppText.display(38,
                                weight: 900, color: AppColors.onGreen)),
                        Text('${l10n.translate('about_version')} $version',
                            style: AppText.body(15, color: AppColors.onGreen)),
                      ],
                    ),
                  ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 0),
                child: Text(l10n.translate('about_description'),
                    style: Theme.of(context).textTheme.bodyLarge),
              ),
              SectionHeader(l10n.translate('about_open_source')),
              link(0, 'about_source_code', sourceUrl, sourceUrl),
              ListTile(
                tileColor: stripe(1),
                title: Text(l10n.translate('about_license')),
                subtitle: Text(l10n.translate('about_license_desc')),
              ),
              link(2, 'about_stockfish', l10n.translate('about_stockfish_desc'),
                  stockfishUrl),
              ListTile(
                tileColor: stripe(3),
                title: Text(l10n.translate('about_third_party')),
                trailing: const Icon(Icons.chevron_right_sharp, size: 28),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'ChessDNA',
                  applicationVersion: version,
                ),
              ),
              SectionHeader(l10n.translate('about_data')),
              ListTile(
                tileColor: stripe(0),
                title: Text(l10n.translate('about_data_sources')),
                subtitle: Text(l10n.translate('about_data_sources_desc')),
              ),
              link(1, 'about_privacy', l10n.translate('about_privacy_desc'),
                  privacyUrl),
              link(2, 'about_contact', contactEmail, 'mailto:$contactEmail'),
            ],
          );
        },
      ),
    );
  }
}
