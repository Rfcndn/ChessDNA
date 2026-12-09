import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'l10n/app_localizations.dart';
import 'pages/about_page.dart';
import 'pages/dashboard_page.dart';
import 'pages/dna_page.dart';
import 'pages/game_list_page.dart';
import 'services/game_repository.dart';
import 'services/stockfish_service.dart';
import 'theme/app_colors.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // The layouts are built for a phone held upright; the review screen in
  // particular has no room for its board in landscape.
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  // The app's own licence, next to those of its packages.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
        const ['ChessDNA'], await rootBundle.loadString('LICENSE'));
  });
  StockfishService().init();
  GameRepository.instance.init();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ChessDNA',
      theme: AppTheme.darkTheme,
      home: const AnalysisHomePage(),
      supportedLocales: const [
        Locale('en', 'US'),
        Locale('tr', 'TR'),
      ],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      localeResolutionCallback: (locale, supportedLocales) {
        if (locale != null) {
          for (final supported in supportedLocales) {
            if (supported.languageCode == locale.languageCode) return supported;
          }
        }
        return supportedLocales.first;
      },
    );
  }
}

/// The three tabs behind the bottom navigation bar.
class AnalysisHomePage extends StatefulWidget {
  const AnalysisHomePage({super.key});

  @override
  State<AnalysisHomePage> createState() => _AnalysisHomePageState();
}

class _AnalysisHomePageState extends State<AnalysisHomePage> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: Image.asset('assets/icon.png', width: 30, height: 30),
            ),
            const SizedBox(width: 10),
            const Text.rich(TextSpan(children: [
              TextSpan(text: 'Chess'),
              TextSpan(text: 'DNA', style: TextStyle(color: AppColors.primary)),
            ])),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: l10n.translate('about_title'),
            onPressed: () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => const AboutPage())),
          ),
          const SizedBox(width: 4),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) =>
            setState(() => _selectedIndex = index),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home_rounded),
            label: l10n.translate('dashboard'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.history_rounded),
            label: l10n.translate('games'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.fingerprint_rounded),
            label: l10n.translate('analysis'),
          ),
        ],
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: const [
          DashboardPage(),
          GameListPage(),
          DnaPage(),
        ],
      ),
    );
  }
}
