import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_colors.dart';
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

    Widget link(IconData icon, String titleKey, String subtitle, String url) =>
        ListTile(
          leading: Icon(icon, color: AppColors.primary),
          title: Text(l10n.translate(titleKey),
              style: const TextStyle(color: AppColors.textPrimary)),
          subtitle: Text(subtitle,
              style: const TextStyle(
                  color: AppColors.textSecondary, fontSize: 12)),
          trailing: const Icon(Icons.open_in_new,
              color: AppColors.textMuted, size: 18),
          onTap: () => _open(context, url),
        );

    Widget section(String key) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
          child: Text(l10n.upper(l10n.translate(key)),
              style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1)),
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
            children: [
              const SizedBox(height: 16),
              Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Image.asset('assets/icon.png', width: 88, height: 88),
                ),
              ),
              const SizedBox(height: 12),
              const Center(
                child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: 'Chess'),
                      TextSpan(
                          text: 'DNA',
                          style: TextStyle(color: AppColors.primary)),
                    ]),
                    style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 24,
                        fontWeight: FontWeight.w700)),
              ),
              Center(
                child: Text('${l10n.translate('about_version')} $version',
                    style: const TextStyle(color: AppColors.textSecondary)),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(l10n.translate('about_description'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: AppColors.textSecondary, height: 1.4)),
              ),
              section('about_open_source'),
              link(Icons.code, 'about_source_code', sourceUrl, sourceUrl),
              ListTile(
                leading: const Icon(Icons.gavel, color: AppColors.primary),
                title: Text(l10n.translate('about_license'),
                    style: const TextStyle(color: AppColors.textPrimary)),
                subtitle: Text(l10n.translate('about_license_desc'),
                    style: const TextStyle(
                        color: AppColors.textSecondary, fontSize: 12)),
              ),
              link(Icons.memory, 'about_stockfish',
                  l10n.translate('about_stockfish_desc'), stockfishUrl),
              ListTile(
                leading:
                    const Icon(Icons.description, color: AppColors.primary),
                title: Text(l10n.translate('about_third_party'),
                    style: const TextStyle(color: AppColors.textPrimary)),
                trailing:
                    const Icon(Icons.chevron_right, color: AppColors.textMuted),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'ChessDNA',
                  applicationVersion: version,
                ),
              ),
              section('about_data'),
              ListTile(
                leading: const Icon(Icons.cloud, color: AppColors.primary),
                title: Text(l10n.translate('about_data_sources'),
                    style: const TextStyle(color: AppColors.textPrimary)),
                subtitle: Text(l10n.translate('about_data_sources_desc'),
                    style: const TextStyle(
                        color: AppColors.textSecondary, fontSize: 12)),
              ),
              link(Icons.privacy_tip, 'about_privacy',
                  l10n.translate('about_privacy_desc'), privacyUrl),
              link(Icons.mail_outline, 'about_contact', contactEmail,
                  'mailto:$contactEmail'),
              const SizedBox(height: 32),
            ],
          );
        },
      ),
    );
  }
}
