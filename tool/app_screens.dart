// Saves pictures of the app's own screens for the videos of ChessDNA Studio.
//
//   flutter test tool/app_screens.dart
//
// SCREENS_OUT   folder to write to (default: build/app_screens)
// SCREENS_LANG  en (default) or tr
// SCREENS_ONLY  pattern for the pictures' names, to save only those
//
// These are the real widgets with the real style matching; only the player is
// an example. The games in sample_games.ndjson.gz are public Lichess games of
// the chess bot maia1, with every name replaced.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:chessdna/calculation.dart';
import 'package:chessdna/dna/style_dna_service.dart';
import 'package:chessdna/dna/style_features.dart';
import 'package:chessdna/dna/style_matcher.dart';
import 'package:chessdna/l10n/app_localizations.dart';
import 'package:chessdna/main.dart';
import 'package:chessdna/models/piece_strength_data.dart';
import 'package:chessdna/models/player_data.dart';
import 'package:chessdna/pages/game_replay_page.dart';
import 'package:chessdna/services/game_repository.dart';
import 'package:chessdna/services/storage_service.dart';
import 'package:chessdna/theme/app_colors.dart';
import 'package:chessdna/theme/app_theme.dart';
import 'package:chessdna/widgets/app_ui.dart';
import 'package:chessdna/widgets/gm_compare_sheet.dart';
import 'package:chessdna/widgets/style_share_card.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/fakes.dart';

/// Tall enough for three grandmasters above the navigation bar.
const Size phone = Size(360, 820);
const double pixelRatio = 3;
const double statusBar = 34;
const String player = 'You';

/// The review picture stops at White's blunder on move three of this game.
const String reviewedGame = 'sample50';
const List<IconData> reviewSteps = [
  Icons.report_gmailerrorred_rounded,
  Icons.report_gmailerrorred_rounded,
];

/// Names a viewer knows. They are preferred next to the grandmaster a
/// picture is made for.
const Set<String> famous = {
  'Alekhine', 'Alexander Grischuk', 'Alexei Shirov', 'Alireza Firouzja', //
  'Anish Giri', 'Arjun Erigaisi', 'Botvinnik', 'Bronstein', 'Capablanca',
  'Ding Liren', 'Euwe', 'Fabiano Caruana', 'Fischer', 'Gukesh D',
  'Hikaru Nakamura', 'Hou Yifan', 'Ian Nepomniachtchi', 'Ivanchuk',
  'Jan-Krzysztof Duda', 'Karjakin', 'Karpov', 'Kasparov', 'Keres',
  'Korchnoi', 'Kramnik', 'Larsen', 'Lasker', 'Leko', 'Levon Aronian',
  'Magnus Carlsen', 'Mamedyarov', 'Morozevich', 'Nodirbek Abdusattorov',
  'Vincent Keymer', 'Viswanathan Anand', 'Wesley So',
};

/// Answers every request with the same result.
class _FixedStyle implements StyleDnaService {
  _FixedStyle(this.result);
  final StyleResult result;

  @override
  Future<StyleResult?> analyzeCached(List<AccountGames> accounts) =>
      SynchronousFuture(result);
  @override
  Future<StyleResult?> analyze(List<AccountGames> accounts) =>
      SynchronousFuture(result);
  @override
  Future<StyleMatcher> get matcher => throw UnimplementedError();
}

String slug(String name) => name
    .toLowerCase()
    .replaceAll(RegExp('[áàâä]'), 'a')
    .replaceAll(RegExp('[óöő]'), 'o')
    .replaceAll(RegExp('[^a-z0-9]+'), '-');

/// An example player whose closest grandmaster is [name]: that grandmaster's
/// habits mixed with some of another one's. The app's own matcher decides the
/// rest, so the picture shows nothing the app would not say.
///
/// The example shares the grandmaster's style unless [anyStyle]: hardly any
/// habits are classified as universal, so those four need another one.
StyleResult? exampleFor(
    String name, StyleMatcher matcher, Map<String, List<List<double>>> raw,
    {bool anyStyle = false}) {
  final style = matcher.gms.firstWhere((g) => g.name == name).style;
  StyleResult? best;
  double bestScore = double.negativeInfinity;
  for (final own in raw[name]!) {
    for (final MapEntry(:key, :value) in raw.entries) {
      if (key == name) continue;
      for (final share in const [0.25, 0.35, 0.45]) {
        final mixed = [
          for (int i = 0; i < own.length; i++)
            own[i] * (1 - share) + value.first[i] * share
        ];
        final r = matcher.match(StyleFeatures(mixed, 200));
        final top = r.matches.first;
        if (top.gm.name != name) continue;
        if (r.style != style && !anyStyle) continue;
        final others = r.matches.skip(1);
        // A believable result: clearly ahead, but not a perfect copy.
        final score = -(top.similarity - 86).abs() / 6 +
            others.where((m) => famous.contains(m.gm.name)).length +
            others.where((m) => m.gm.style == style).length * 0.6;
        if (score > bestScore) (best, bestScore) = (r, score);
      }
    }
  }
  return best ??
      (anyStyle ? null : exampleFor(name, matcher, raw, anyStyle: true));
}

Future<void> loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT']!;
  final dir = '$root/bin/cache/artifacts/material_fonts';
  Future<ByteData> read(String file) async =>
      ByteData.sublistView(await File('$dir/$file').readAsBytes());
  final roboto = FontLoader('Roboto');
  for (final weight in ['regular', 'medium', 'bold', 'black']) {
    roboto.addFont(read('roboto-$weight.ttf'));
  }
  await roboto.load();
  await (FontLoader('MaterialIcons')
        ..addFont(read('materialicons-regular.otf')))
      .load();
  // The chess glyphs that mark the platforms; a phone has its own.
  const symbols = [
    'C:/Windows/Fonts/seguisym.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'
  ];
  final found = symbols.map(File.new).firstWhere((f) => f.existsSync());
  await (FontLoader('Symbols')
        ..addFont(found.readAsBytes().then(ByteData.sublistView)))
      .load();
}

/// The app with the fonts a phone falls back to, which tests do not have.
Widget appIn(String language) {
  final theme = AppTheme.darkTheme;
  const fallback = ['Symbols'];
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme.copyWith(
      textTheme: theme.textTheme.apply(fontFamilyFallback: fallback),
      appBarTheme: theme.appBarTheme.copyWith(
          titleTextStyle:
              theme.appBarTheme.titleTextStyle!.copyWith(fontFamily: 'Roboto')),
    ),
    locale: Locale(language),
    supportedLocales: const [Locale('en'), Locale('tr')],
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: const AnalysisHomePage(),
  );
}

/// The sample games, moved so that the newest one was played just now.
List<Map<String, dynamic>> sampleGames() {
  final text = utf8.decode(
      gzip.decode(File('tool/sample_games.ndjson.gz').readAsBytesSync()));
  final games = [
    for (final line in const LineSplitter().convert(text))
      jsonDecode(line) as Map<String, dynamic>
  ];
  final now = DateTime.now();
  for (int i = 0; i < games.length; i++) {
    final length = games[i]['lastMoveAt'] - games[i]['createdAt'] as int;
    final at = now.subtract(Duration(hours: 1 + i * 7));
    games[i]['createdAt'] = at.millisecondsSinceEpoch;
    games[i]['lastMoveAt'] = at.millisecondsSinceEpoch + length;
  }
  return games;
}

void main() {
  final out = Platform.environment['SCREENS_OUT'] ?? 'build/app_screens';
  final language = Platform.environment['SCREENS_LANG'] ?? 'en';
  final only = RegExp(Platform.environment['SCREENS_ONLY'] ?? '');
  final key = GlobalKey();
  final manifest = <String, dynamic>{
    'width': phone.width,
    'height': phone.height,
  };

  testWidgets('saves the screens', timeout: Timeout.none, (tester) async {
    debugDisableShadows = false;
    tester.view
      ..physicalSize = phone * pixelRatio
      ..devicePixelRatio = pixelRatio
      ..padding = const FakeViewPadding(top: statusBar * pixelRatio);
    addTearDown(tester.view.reset);

    /// Lets background isolates and images finish.
    Future<void> settle([int rounds = 8]) async {
      for (int i = 0; i < rounds; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    Future<void> save(String name, {Finder? part}) async {
      final RenderRepaintBoundary boundary = part == null
          ? key.currentContext!.findRenderObject() as RenderRepaintBoundary
          : tester.renderObject(part);
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: pixelRatio);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        final file = File('$out/$name.$language.png');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(data!.buffer.asUint8List());
      });
    }

    bool wanted(String name) => name.contains(only);
    Future<void> show(Widget child) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(RepaintBoundary(key: key, child: child));
      final context = tester.element(find.byType(MaterialApp));
      await tester.runAsync(
          () => precacheImage(const AssetImage('assets/icon.png'), context));
      await settle();
    }

    late StyleMatcher matcher;
    final raw = <String, List<List<double>>>{};
    final games = sampleGames();
    final lichess = FakeLichess()
      ..games = games
      ..profile = {
        'perfs': {
          'bullet': {'rating': 1559, 'games': 212},
          'blitz': {'rating': 1541, 'games': 634},
          'rapid': {'rating': 1627, 'games': 418},
        }
      };
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() async {
      await loadFonts();
      final json = jsonDecode(
              await rootBundle.loadString('assets/dna/gm_classical.json'))
          as Map<String, dynamic>;
      matcher = StyleMatcher.fromJson(json);
      for (final g in json['gms'] as List) {
        raw[g['name']] = [
          for (final v in g['vectors'] as List)
            [for (final x in v as List) (x as num).toDouble()]
        ];
      }

      // The Pieces tab shows a saved analysis without asking the network.
      final calculation = ChessCalculation();
      final processed = calculation.processGames(games, player);
      final result = ChessValueCalculator.calculate(processed);
      await StorageService().saveToFavorites(PlayerData(
        username: player,
        displayName: player,
        strengthData: PieceStrengthData(result.deviations,
            sampleCounts: result.sampleCounts, rating: result.rating),
        stats: result.stats,
        color: AppColors.primary,
        gameCount: processed.length,
      ));

      GameRepository.instance = GameRepository(
          lichess: lichess, chessCom: FakeChessCom(), storage: MemoryStorage());
      await GameRepository.instance.connect(GamePlatform.lichess, player);
    });

    List<double> box(Finder finder) {
      final r = tester.getRect(finder);
      return [
        for (final v in [r.left, r.top, r.width, r.height])
          double.parse(v.toStringAsFixed(1))
      ];
    }

    // -------------------------------------------- one per grandmaster
    final styles = <String, dynamic>{};
    for (final gm in matcher.gms) {
      final name = 'style/${slug(gm.name)}';
      if (!wanted(name)) continue;
      final result = exampleFor(gm.name, matcher, raw);
      if (result == null) {
        debugPrint('no example for ${gm.name}');
        continue;
      }
      StyleDnaService.instance = _FixedStyle(result);
      await show(appIn(language));
      await tester.tap(find.byIcon(Icons.fingerprint_rounded).last);
      await settle(4);
      final page = find.byType(ListView).last;
      final menu = tester.getRect(find.byType(NavigationBar)).top;
      Finder inPage(Finder f) => find.descendant(of: page, matching: f);
      styles[gm.name] = {
        'file': name,
        'style': result.style.name,
        'matches': [
          for (final m in result.matches)
            {
              'name': m.gm.name,
              'style': m.gm.style.name,
              'percent': m.similarity.round()
            }
        ],
        'card': box(inPage(find.byWidgetPredicate((w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration! as BoxDecoration).gradient != null))),
        'rows': [
          for (int i = 0; i < 3; i++) box(inPage(find.byType(AppCard)).at(i))
        ],
      };
      expect(tester.getRect(inPage(find.byType(AppCard)).at(2)).bottom,
          lessThanOrEqualTo(menu),
          reason: '${gm.name}: the third grandmaster is cut off');
      await save(name);
    }
    manifest['styles'] = styles;

    // ------------------------------------------------- the other screens
    StyleDnaService.instance =
        _FixedStyle(exampleFor('Kasparov', matcher, raw)!);
    for (final (name, icon) in const [
      ('home', Icons.home_rounded),
      ('games', Icons.history_rounded),
      ('stats', Icons.bar_chart_rounded),
      ('pieces', Icons.fingerprint_rounded),
    ]) {
      if (!wanted(name)) continue;
      await show(appIn(language));
      await tester.tap(find.byIcon(icon).last);
      await settle(4);
      if (name == 'pieces') {
        await tester.tap(find.byType(Tab).at(1));
        await settle();
      }
      await save(name);
    }

    if (wanted('compare')) {
      await show(appIn(language));
      await tester.tap(find.byIcon(Icons.fingerprint_rounded).last);
      await settle(4);
      await tester.tap(find.text('Kasparov').first);
      await settle();
      expect(find.byType(GmCompareSheet), findsOneWidget);
      await save('compare');
    }

    if (wanted('share-card')) {
      await show(appIn(language));
      await tester.tap(find.byIcon(Icons.fingerprint_rounded).last);
      await settle(4);
      await tester.drag(find.byType(ListView).last, const Offset(0, -300));
      await settle(2);
      await tester.tap(find.byIcon(Icons.share));
      await settle();
      await save('share-card',
          part: find
              .ancestor(
                  of: find.byType(StyleShareCard),
                  matching: find.byType(RepaintBoundary))
              .first);
    }

    if (wanted('review')) {
      // Without an id the page does not look for a saved analysis.
      final game = {...games.firstWhere((g) => g['id'] == reviewedGame)}
        ..remove('id');
      await show(appIn(language));
      tester.state<NavigatorState>(find.byType(Navigator).first).push(
          MaterialPageRoute<void>(
              builder: (_) =>
                  GameReplayPage(gameData: game, currentUsername: player)));
      await settle(20);
      for (final at in reviewSteps) {
        await tester.tap(find.byIcon(at));
        await settle(3);
      }
      manifest['review'] = {
        'file': 'review',
        'verdict': box(find
            .ancestor(
                of: find.textContaining('Nxe5').first,
                matching: find.byWidgetPredicate(
                    (w) => w is Container && w.decoration != null))
            .first),
      };
      await save('review');
    }

    expect(tester.takeException(), isNull);
    File('$out/screens.json').writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(manifest));
    debugDisableShadows = true;
    await tester.pumpWidget(const SizedBox());
  });
}
