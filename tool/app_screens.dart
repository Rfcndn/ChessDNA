// Saves pictures of the app's own screens for the videos of ChessDNA Studio.
//
//   flutter test tool/app_screens.dart
//
// SCREENS_OUT   folder to write to (default: build/app_screens)
// SCREENS_LANG  en (default) or tr
// SCREENS_SIZE  width x height, e.g. 405x720 for the store (default: 360x820)
// SCREENS_ONLY  pattern for the pictures' names, to save only those
//
// These are the real widgets with the real style matching; only the player is
// an example. The sample games are public Lichess games of the chess bots maia1
// (the player) and maia9 (the friend), with every name replaced. Some of them
// stand in for the games of a Chess.com account.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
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
import 'package:chessdna/pages/gm_compare_page.dart';
import 'package:chessdna/services/game_repository.dart';
import 'package:chessdna/services/storage_service.dart';
import 'package:chessdna/theme/app_colors.dart';
import 'package:chessdna/theme/app_theme.dart';
import 'package:chessdna/widgets/app_ui.dart';
import 'package:chessdna/widgets/record_bar.dart';
import 'package:chessdna/widgets/square_navigation.dart';
import 'package:chessdna/widgets/style_board.dart';
import 'package:chessdna/widgets/style_share_card.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/fakes.dart';

final Size phone = switch (Platform.environment['SCREENS_SIZE']) {
  final String size => Size(
      double.parse(size.split('x').first), double.parse(size.split('x').last)),
  null => const Size(360, 820),
};
const double pixelRatio = 3;
const double statusBar = 34;
final String language = Platform.environment['SCREENS_LANG'] ?? 'en';
final String player = language == 'tr' ? 'Sen' : 'You';
final String friend = language == 'tr' ? 'Arkadaşın' : 'Friend';

/// The review picture stops at White's blunder on move three of this game.
const String reviewedGame = 'sample50';
const List<IconData> reviewSteps = [
  Icons.priority_high_sharp,
  Icons.priority_high_sharp,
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
  Future<void> load(String family, Future<ByteData> font) =>
      (FontLoader(family)..addFont(font)).load();
  await load('MaterialIcons', read('materialicons-regular.otf'));
  // The theme's own, and what Flutter falls back to.
  await load('Roboto', read('roboto-regular.ttf'));
  await load('Sofia Sans', rootBundle.load('assets/fonts/SofiaSans.ttf'));
  await load('Sofia Sans Condensed',
      rootBundle.load('assets/fonts/SofiaSansCondensed.ttf'));
}

Widget appIn(String language) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme,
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

/// The sample games, moved so that the newest one was played just now.
List<Map<String, dynamic>> sampleGames(String file) {
  final text = utf8
      .decode(gzip.decode(File('tool/$file').readAsBytesSync()))
      .replaceAll('"You"', '"$player"')
      .replaceAll('"Friend"', '"$friend"')
      .replaceAll('"Rival ', language == 'tr' ? '"Rakip ' : '"Rival ');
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

/// What the Pieces tab stores after analysing [games] of [name].
PlayerData analysed(List<Map<String, dynamic>> games, String name) {
  final processed = ChessCalculation().processGames(games, name);
  final result = ChessValueCalculator.calculate(processed);
  return PlayerData(
    username: name,
    displayName: name,
    strengthData: PieceStrengthData(result.deviations,
        sampleCounts: result.sampleCounts, rating: result.rating),
    stats: result.stats,
    gameCount: processed.length,
  );
}

class _ExampleChessCom extends FakeChessCom {
  @override
  Future<Map<String, dynamic>?> fetchUserStats(String username) async => {
        for (final (speed, rating) in const [
          ('bullet', 1312),
          ('blitz', 1385),
          ('rapid', 1464)
        ])
          'chess_$speed': {
            'last': {'rating': rating}
          }
      };
}

void main() {
  final out = Platform.environment['SCREENS_OUT'] ?? 'build/app_screens';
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
    final games = sampleGames('sample_games.ndjson.gz');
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
      for (final data in [
        analysed(sampleGames('sample_games_friend.ndjson.gz'), friend),
        analysed(games, player),
      ]) {
        await StorageService().saveToFavorites(data);
      }

      GameRepository.instance = GameRepository(
          lichess: lichess, chessCom: FakeChessCom(), storage: MemoryStorage());
      await GameRepository.instance.connect(GamePlatform.lichess, player);
    });
    final oneAccount = GameRepository.instance;
    late final GameRepository twoAccounts;
    await tester.runAsync(() async {
      bool onChessCom(int i) => i % 5 == 1 || i % 5 == 3;
      twoAccounts = GameRepository(
          lichess: FakeLichess()
            ..profile = lichess.profile
            ..games = [
              for (final (i, g) in games.indexed)
                if (!onChessCom(i)) g
            ],
          chessCom: _ExampleChessCom()
            ..games = [
              for (final (i, g) in games.indexed)
                if (onChessCom(i)) g
            ],
          storage: MemoryStorage());
      await twoAccounts.connect(GamePlatform.lichess, player);
      await twoAccounts.connect(GamePlatform.chessCom, player);
    });

    List<double> box(Finder finder) {
      final r = tester.getRect(finder);
      return [
        for (final v in [r.left, r.top, r.width, r.height])
          double.parse(v.toStringAsFixed(1))
      ];
    }

    final greenBand = find
        .byWidgetPredicate((w) => w is Container && w.color == AppColors.green);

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
      await tester.tap(find.byIcon(Icons.fingerprint_sharp).last);
      await settle(4);
      final page = find.byType(ListView).last;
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
        'title': box(inPage(greenBand).first),
        'board': box(inPage(find.byType(StyleBoard))),
      };
      await save(name);

      // The same player next to that grandmaster.
      tester.state<NavigatorState>(find.byType(Navigator).first).push(
          MaterialPageRoute<void>(
              builder: (_) =>
                  GmComparePage(result: result, match: result.matches.first)));
      await settle(4);
      Rect inCompare(Finder f) => tester.getRect(
          find.descendant(of: find.byType(GmComparePage), matching: f).first);
      final head = inCompare(greenBand);
      final top = inCompare(find.byType(AppBar)).top + statusBar;
      styles[gm.name]['compare'] = {
        'file': 'match/${slug(gm.name)}',
        'head': [0.0, top, head.width, head.bottom - top],
      };
      await save('match/${slug(gm.name)}');
    }
    manifest['styles'] = styles;

    // ------------------------------------------------- the other screens
    StyleDnaService.instance =
        _FixedStyle(exampleFor('Kasparov', matcher, raw)!);
    final screens = <String, dynamic>{};

    /// Saves the screen with the places of its [parts]; those that are not
    /// fully above the bottom bar are left out.
    Future<void> saveTab(String name, Map<String, Finder> parts) async {
      final menu = tester.getRect(find.byType(SquareNavigation)).top;
      screens[name] = {
        'file': name,
        'parts': {
          for (final MapEntry(:key, :value) in parts.entries)
            if (value.evaluate().isNotEmpty &&
                tester.getRect(value.first).bottom <= menu)
              key: box(value.first)
        },
      };
      await save(name);
    }

    /// The strip or row across the page that shows [text].
    Finder rowOf(String text) => find
        .ancestor(
            of: find.textContaining(text).hitTestable(),
            matching: find.byWidgetPredicate((w) =>
                w is Material && w.type == MaterialType.canvas ||
                w is Container && w.color != null))
        .hitTestable();

    Future<void> open(IconData tab) async {
      await show(appIn(language));
      await tester.tap(find.byIcon(tab).last);
      await settle(4);
    }

    // Both accounts in one app.
    GameRepository.instance = twoAccounts;
    if (wanted('home')) {
      await open(Icons.home_outlined);
      await saveTab('home', {
        'latest': find
            .byWidgetPredicate((w) => w is Band && w.color == AppColors.yellow),
        'style': find
            .byWidgetPredicate((w) => w is Band && w.color == AppColors.green),
      });
    }
    if (wanted('games')) {
      await open(Icons.format_list_bulleted_sharp);
      final rows = find.ancestor(
          of: find.byType(ResultSquare).hitTestable(),
          matching: find.byType(InkWell));
      await saveTab('games', {
        'record': find.byType(RecordBar).hitTestable(),
        for (int i = 0; i < min(5, rows.evaluate().length); i++)
          'game${i + 1}': rows.at(i),
      });
    }
    if (wanted('stats')) {
      await open(Icons.bar_chart_sharp);
      await saveTab('stats', {'results': find.byType(RecordBar).hitTestable()});
    }
    for (final (name, title) in const [
      ('openings', 'stats_openings'),
      ('daytime', 'stats_day'),
    ]) {
      if (!wanted(name)) continue;
      await open(Icons.bar_chart_sharp);
      final l10n =
          AppLocalizations.of(tester.element(find.byType(SquareNavigation)))!;
      final header = find.text(l10n.translate(title));
      final page = find
          .byWidgetPredicate(
              (w) => w is ListView && w.scrollDirection == Axis.vertical)
          .hitTestable()
          .last;
      await tester.dragUntilVisible(header, page, const Offset(0, -200));
      await settle(3);
      await tester.drag(page, Offset(0, 190 - tester.getRect(header).top));
      await settle(3);
      screens[name] = {'file': name, 'parts': <String, dynamic>{}};
      await save(name);
    }

    // The strength of the pieces, alone and next to a friend.
    GameRepository.instance = oneAccount;
    if (wanted('pieces')) {
      await open(Icons.fingerprint_sharp);
      await tester.tap(find
          .descendant(
              of: find.byType(SquareTabs<bool>), matching: find.byType(InkWell))
          .hitTestable()
          .at(1));
      await settle();
      await saveTab('pieces', {
        'board': find.byType(PieceBoard),
        'you': rowOf(player),
      });
    }
    if (wanted('friends')) {
      await open(Icons.fingerprint_sharp);
      await tester.tap(find
          .descendant(
              of: find.byType(SquareTabs<bool>), matching: find.byType(InkWell))
          .hitTestable()
          .at(1));
      await settle();
      await tester.tap(find.byIcon(Icons.bookmark_border_sharp));
      await settle(4);
      await tester.tap(find.text(friend).last);
      await settle();
      await saveTab('friends', {
        'board': find.byType(PieceBoard),
        'you': rowOf(player),
        'friend': rowOf(friend),
      });
    }

    if (wanted('compare')) {
      await show(appIn(language));
      await tester.tap(find.byIcon(Icons.fingerprint_sharp).last);
      await settle(4);
      final row = find.text('Kasparov');
      await tester.dragUntilVisible(
          row, find.byType(ListView).last, const Offset(0, -200));
      await settle(2);
      await tester.tap(row.first);
      await settle();
      expect(find.byType(GmComparePage), findsOneWidget);
      await save('compare');
    }

    if (wanted('share-card')) {
      await show(appIn(language));
      await tester.tap(find.byIcon(Icons.fingerprint_sharp).last);
      await settle(4);
      final strip = find.byIcon(Icons.ios_share_sharp);
      await tester.dragUntilVisible(
          strip, find.byType(ListView).last, const Offset(0, -200));
      await settle(2);
      await tester.tap(strip);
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
      screens['review'] = {
        'file': 'review',
        'parts': {
          'verdict': box(find
              .ancestor(
                  of: find.textContaining('Nxe5').first,
                  matching: find.byWidgetPredicate(
                      (w) => w is Container && w.color != null))
              .first),
        },
      };
      await save('review');
    }

    manifest['screens'] = screens;
    expect(tester.takeException(), isNull);
    File('$out/screens.json').writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(manifest));
    debugDisableShadows = true;
    await tester.pumpWidget(const SizedBox());
  });
}
