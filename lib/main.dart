import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'l10n/app_localizations.dart';
import 'pages/dashboard_page.dart';
import 'pages/dna_page.dart';
import 'pages/game_list_page.dart';
import 'pages/settings_page.dart';
import 'pages/stats_page.dart';
import 'services/app_settings.dart';
import 'services/game_repository.dart';
import 'theme/app_colors.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The layouts are built for a phone held upright; the review screen in
  // particular has no room for its board in landscape.
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  // The app's own licence, next to those of its packages.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
        const ['ChessDNA'], await rootBundle.loadString('LICENSE'));
  });
  // Before the first frame, so the app does not start in another language.
  await AppSettings.instance.load();
  GameRepository.instance.init();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppSettings.instance,
      builder: (context, _) => _app(AppSettings.instance.language),
    );
  }

  Widget _app(String? language) {
    return MaterialApp(
      title: 'ChessDNA',
      locale: language == null ? null : Locale(language),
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

/// The four tabs behind the bottom navigation bar.
class AnalysisHomePage extends StatefulWidget {
  const AnalysisHomePage({super.key});

  @override
  State<AnalysisHomePage> createState() => _AnalysisHomePageState();
}

class _AnalysisHomePageState extends State<AnalysisHomePage>
    with WidgetsBindingObserver {
  static const int _statsTab = 2;
  static const int _dnaTab = 3;

  int _selectedIndex = 0;

  /// Tabs are built when first opened, so that starting the app does not
  /// already run the analyses of tabs nobody looks at.
  final Set<int> _opened = {0};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Games played in the meantime appear without pulling to refresh.
    if (state == AppLifecycleState.resumed) {
      GameRepository.instance.refreshStale();
    }
  }

  void _open(int index) => setState(() {
        _selectedIndex = index;
        _opened.add(index);
      });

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
            icon: const Icon(Icons.settings_outlined),
            tooltip: l10n.translate('settings_title'),
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const SettingsPage())),
          ),
          const SizedBox(width: 4),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: _open,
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
            icon: const Icon(Icons.bar_chart_rounded),
            label: l10n.translate('stats'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.fingerprint_rounded),
            label: l10n.translate('analysis'),
          ),
        ],
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          DashboardPage(
            onOpenStats: () => _open(_statsTab),
            onOpenDna: () => _open(_dnaTab),
          ),
          for (final (i, page) in const [
            GameListPage(),
            StatsPage(),
            DnaPage(),
          ].indexed)
            _opened.contains(i + 1) ? page : const SizedBox.shrink(),
        ],
      ),
    );
  }
}
