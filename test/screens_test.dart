import 'package:chessdna/dna/style_features.dart';
import 'package:chessdna/dna/style_matcher.dart';
import 'package:chessdna/l10n/app_localizations.dart';
import 'package:chessdna/models/analysis_stats.dart';
import 'package:chessdna/models/piece_strength_data.dart';
import 'package:chessdna/models/player_data.dart';
import 'package:chessdna/pages/analysis_compare_page.dart';
import 'package:chessdna/pages/dashboard_page.dart';
import 'package:chessdna/pages/game_list_page.dart';
import 'package:chessdna/pages/game_replay_page.dart';
import 'package:chessdna/pages/gm_compare_page.dart';
import 'package:chessdna/pages/settings_page.dart';
import 'package:chessdna/pages/stats_page.dart';
import 'package:chessdna/services/app_settings.dart';
import 'package:chessdna/services/game_repository.dart';
import 'package:chessdna/theme/app_theme.dart';
import 'package:chessdna/widgets/app_ui.dart';
import 'package:chessdna/widgets/chess_piece.dart';
import 'package:chessdna/widgets/player_detail_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

Widget app(Widget page, {String language = 'en', double textScale = 1}) =>
    MaterialApp(
      theme: AppTheme.theme,
      locale: Locale(language),
      supportedLocales: const [Locale('en'), Locale('tr')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!),
      home: Scaffold(body: page),
    );

/// A phone of [size] logical pixels.
void setPhone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Lets background isolates (compute) finish.
Future<void> settle(WidgetTester tester) async {
  for (int i = 0; i < 20; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

const smallPhone = Size(320, 640);

void main() {
  late FakeLichess lichess;
  late FakeChessCom chessCom;
  late GameRepository repo;
  late MemoryStorage storage;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    lichess = FakeLichess();
    chessCom = FakeChessCom();
    storage = MemoryStorage();
    repo =
        GameRepository(lichess: lichess, chessCom: chessCom, storage: storage);
    GameRepository.instance = repo;
  });

  List<Map<String, dynamic>> history() {
    final now = DateTime.now().millisecondsSinceEpoch;
    return [
      for (int i = 0; i < 12; i++)
        {
          ...game('g$i', now - i * 3600000,
              black: 'Rival$i', winner: i.isEven ? 'white' : 'black'),
          'rated': true,
          'status': i % 3 == 0 ? 'mate' : 'resign',
          'opening': {
            'name': i < 8 ? 'Italian Game: Classical' : 'Ruy Lopez: Berlin'
          },
          'players': {
            'white': {
              'user': {'name': 'me'},
              'rating': 1500 - i * 5,
              'ratingDiff': 5
            },
            'black': {
              'user': {'name': 'Rival$i'},
              'rating': 1400 + i * 20
            },
          },
        }
    ];
  }

  group('StatsPage', () {
    testWidgets('offers to connect without an account', (tester) async {
      await tester.pumpWidget(app(const StatsPage()));
      await tester.pumpAndSettle();
      expect(find.text('No account connected'), findsOneWidget);
      expect(find.byType(Band), findsNWidgets(2));
    });

    for (final (language, scale) in [('en', 1.0), ('tr', 1.6)]) {
      testWidgets('shows every section on a small phone ($language, x$scale)',
          (tester) async {
        setPhone(tester, smallPhone);
        lichess.games = history();
        await repo.connect(GamePlatform.lichess, 'me');
        await tester.pumpWidget(
            app(const StatsPage(), language: language, textScale: scale));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.byType(Band), 300,
            scrollable: find.byType(Scrollable).first);
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Rival10'), findsOneWidget); // best win
      });
    }

    testWidgets('says so when a filter leaves nothing', (tester) async {
      lichess.games = history();
      await repo.connect(GamePlatform.lichess, 'me');
      await tester.pumpWidget(app(const StatsPage()));
      await tester.pumpAndSettle();
      expect(find.text('50%'), findsWidgets);
      await tester.tap(find.text('All speeds'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bullet'));
      await tester.pumpAndSettle();
      expect(find.text('No games match these filters.'), findsOneWidget);
    });
  });

  group('GameListPage', () {
    setUp(() async {
      lichess.games = history();
      await repo.connect(GamePlatform.lichess, 'me');
    });

    testWidgets('searches opponents and openings', (tester) async {
      await tester.pumpWidget(app(const GameListPage()));
      await tester.pumpAndSettle();
      expect(find.text('6 won · 6 lost'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'rival11');
      await tester.pumpAndSettle();
      expect(find.text('Rival11'), findsOneWidget);
      expect(find.text('Rival1'), findsNothing);

      await tester.enterText(find.byType(TextField), 'ruy');
      await tester.pumpAndSettle();
      expect(find.text('2 won · 2 lost'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'nobody');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('6 won · 6 lost'), findsOneWidget);
    });

    testWidgets('finds a capital letter typed on a Turkish keyboard',
        (tester) async {
      await tester.pumpWidget(app(const GameListPage()));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'İtalian');
      await tester.pumpAndSettle();
      expect(find.text('4 won · 4 lost'), findsOneWidget);
    });

    testWidgets('searches loaded games the merged list does not reach yet',
        (tester) async {
      // A full page of newer Chess.com games: older ones are still to load,
      // so the merged list ends before the Lichess games.
      final now = DateTime.now().millisecondsSinceEpoch;
      chessCom.games = [
        for (int i = 0; i < 100; i++) game('c$i', now + 100000 - i)
      ];
      await repo.connect(GamePlatform.chessCom, 'me');
      expect(repo.canLoadMore(GamePlatform.chessCom), isTrue);
      await tester.pumpWidget(app(const GameListPage()));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'rival11');
      await tester.pumpAndSettle();
      expect(find.text('Rival11'), findsOneWidget);
    });

    testWidgets('the keyboard stays closed after visiting another page',
        (tester) async {
      await tester.pumpWidget(app(Builder(
          builder: (context) => Column(children: [
                TextButton(
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const Scaffold(body: Text('B')))),
                    child: const Text('open')),
                const Expanded(child: GameListPage()),
              ]))));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      Navigator.pop(tester.element(find.text('B')));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('filters by result and colour', (tester) async {
      await tester.pumpWidget(app(const GameListPage()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(InkWell, 'Lost').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('0 won · 6 lost'), findsOneWidget);
    });
  });

  group('DashboardPage', () {
    testWidgets('asks before disconnecting', (tester) async {
      lichess.games = history();
      await repo.connect(GamePlatform.lichess, 'me');
      await tester.pumpWidget(app(const DashboardPage()));
      await tester.pump();

      Future<void> choose(String button) async {
        await tester.tap(find.byIcon(Icons.more_horiz_sharp));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Disconnect'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(TextButton, button));
        await tester.pumpAndSettle();
      }

      await choose('Cancel');
      expect(repo.of(GamePlatform.lichess).isConnected, isTrue);
      await choose('Disconnect');
      expect(repo.of(GamePlatform.lichess).isConnected, isFalse);
    });

    testWidgets('fits a small phone with large text', (tester) async {
      setPhone(tester, smallPhone);
      lichess.games = history();
      await repo.connect(GamePlatform.lichess, 'me');
      await tester.pumpWidget(app(
          DashboardPage(onOpenStats: () {}, onOpenDna: () {}),
          language: 'tr',
          textScale: 1.6));
      await tester.pump();
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the home page shows how the latest game ended', (tester) async {
    setPhone(tester, const Size(400, 860));
    lichess.games = [
      {
        ...game('g', DateTime.now().millisecondsSinceEpoch, winner: 'white'),
        'moves': 'e4 e5 Qh5 Nc6 Bc4 Nf6 Qxf7#',
        'status': 'mate',
      }
    ];
    await repo.connect(GamePlatform.lichess, 'me');
    await tester.pumpWidget(app(const DashboardPage()));
    await tester.pump();
    expect(find.text('4. Qxf7 mate, you won'), findsOneWidget);
    expect(tester.widget<PositionBoard>(find.byType(PositionBoard)).marked,
        ['h5', 'f7']);
  });

  testWidgets('settings change the language and the board', (tester) async {
    final settings = AppSettings.instance;
    addTearDown(() async {
      await settings.setLanguage(null);
      await settings.setBoard(BoardTheme.green);
    });
    await tester.pumpWidget(app(const SettingsPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Türkçe'));
    await tester.tap(find.text('Wood'));
    await tester.pumpAndSettle();
    expect(settings.language, 'tr');
    expect(settings.board, BoardTheme.wood);

    // Still there after a restart.
    final restarted = AppSettings();
    await restarted.load();
    expect(restarted.language, 'tr');
    expect(restarted.board, BoardTheme.wood);
  });

  group('GameReplayPage', () {
    // Scholar's mate, with White's third move judged a mistake.
    Map<String, dynamic> mateGame() => {
          ...game('', 0, white: 'Someone', black: 'Other', winner: 'white')
            ..remove('id'),
          'moves': 'e4 e5 Qh5 Nc6 Bc4 Nf6 Qxf7#',
          'status': 'mate',
          'opening': {'eco': 'C20', 'name': "King's Pawn Game"},
          'clocks': [18000, 17900, 17700, 17500, 17400, 17000],
          'analysis': [
            {'eval': 30},
            {'eval': 30},
            {
              'eval': -80,
              'best': 'g1f3',
              'judgment': {'name': 'Mistake'}
            },
            {'eval': -70},
            {'eval': -60},
            {'mate': 1},
          ],
        };

    Future<void> open(WidgetTester tester, Map<String, dynamic> data,
        {String user = 'me', double textScale = 1}) async {
      await tester.pumpWidget(app(
          GameReplayPage(gameData: data, currentUsername: user),
          textScale: textScale));
      await settle(tester);
    }

    testWidgets('explains a mistake and reports the accuracy', (tester) async {
      setPhone(tester, const Size(400, 860));
      await open(tester, mateGame());
      expect(find.text("King's Pawn Game"), findsOneWidget);
      // Somebody else's game is shown from White's side: White at the bottom.
      expect(tester.getCenter(find.text('Someone')).dy,
          greaterThan(tester.getCenter(find.text('Other')).dy));
      expect(find.byTooltip('Accuracy'), findsNWidgets(2));

      await tester.tap(find.byTooltip('Next mistake'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('2. Qh5? Mistake'), findsOneWidget);
      expect(find.text('better: Nf3'), findsOneWidget);

      await tester.tap(find.byTooltip('Accuracy').first);
      await tester.pumpAndSettle();
      expect(find.text('Game report'), findsOneWidget);
      expect(find.text('2. Qh5'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a mate without a sign counts for the winner', (tester) async {
      setPhone(tester, const Size(400, 860));
      final data = mateGame();
      data['analysis'] = [
        ...data['analysis'] as List,
        {'mate': 0}
      ];
      await open(tester, data);
      await tester.tap(find.byTooltip('Accuracy').first);
      await tester.pumpAndSettle();
      expect(find.text('4. Qxf7#'), findsNothing); // not a blunder
      expect(find.text('2. Qh5'), findsOneWidget);
    });

    testWidgets('shows the mate at the end, not an even position',
        (tester) async {
      setPhone(tester, const Size(400, 860));
      await open(tester, mateGame());
      await tester.tap(find.byTooltip('Last move'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('#'), findsOneWidget);
      expect(find.text('0.0'), findsNothing);
    });

    testWidgets('flips the board and copies the game', (tester) async {
      setPhone(tester, const Size(400, 860));
      String? copied;
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      });
      await open(tester, mateGame());
      await tester.tap(find.byTooltip('Flip board'));
      await tester.pump();
      expect(tester.getCenter(find.text('Someone')).dy,
          lessThan(tester.getCenter(find.text('Other')).dy));

      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy PGN'));
      await tester.pumpAndSettle();
      expect(copied, contains('4. Qxf7# 1-0'));
    });

    testWidgets('plays through the game and stops at the end', (tester) async {
      setPhone(tester, const Size(400, 860));
      await open(tester, mateGame());
      await tester.tap(find.byTooltip('Play'));
      await tester.pump();
      expect(find.byTooltip('Pause'), findsOneWidget);
      for (int i = 0; i < 9; i++) {
        await tester.pump(const Duration(milliseconds: 1200));
      }
      expect(find.byTooltip('Play'), findsOneWidget);
      expect(find.text('#'), findsOneWidget);
    });

    testWidgets('steps with a swipe on the board', (tester) async {
      setPhone(tester, const Size(400, 860));
      await open(tester, mateGame());
      expect(find.text('3:00'), findsWidgets);
      await tester.fling(
          find.bySemanticsLabel('e4'), const Offset(-150, 0), 1000);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.bySemanticsLabel('e4, White Pawn'), findsOneWidget);
    });

    testWidgets('fits a small phone and large text', (tester) async {
      setPhone(tester, smallPhone);
      await open(tester, mateGame(), user: 'Other', textScale: 1.5);
      expect(tester.takeException(), isNull);
    });

    testWidgets('offers the engine for a game without analysis',
        (tester) async {
      setPhone(tester, const Size(400, 860));
      await open(tester, mateGame()..remove('analysis'));
      expect(find.text('Analyse this game'), findsOneWidget);
      expect(find.byTooltip('Accuracy'), findsNothing);
    });
  });

  testWidgets('a Chess.com account gets Piece DNA from the device',
      (tester) async {
    setPhone(tester, const Size(400, 860));
    const moves = 'e4 e5 Nf3 Nc6 Bb5 a6 Ba4 Nf6 O-O Be7';
    chessCom.games = [
      for (int i = 0; i < 3; i++)
        {...game('c$i', 100 - i, winner: 'white'), 'moves': moves}
    ];
    await tester.runAsync(() => repo.connect(GamePlatform.chessCom, 'me'));
    await tester.pumpWidget(app(AnalysisComparePage(
        lichess: lichess,
        storage: storage,
        evaluate: (_) async => {'eval': 20})));
    await settle(tester);

    await tester.scrollUntilVisible(find.text('Analyse on this device'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Analyse on this device'));
    await settle(tester);
    await tester.drag(find.byType(ListView), const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(find.text('Details'), findsOneWidget);
    expect(storage.saved.single.username, 'me (Chess.com)');
    expect(find.text('Analyse on this device'), findsNothing);

    // Removing can be undone.
    await tester.tap(find.byTooltip('Remove'));
    await tester.pump();
    expect(find.text('Details'), findsNothing);
    await tester.pump(const Duration(milliseconds: 750));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Details'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a third player takes the place of the second on the board',
      (tester) async {
    setPhone(tester, const Size(400, 860));
    PlayerData player(String name, double queen) => PlayerData(
        username: name,
        displayName: name,
        strengthData: PieceStrengthData({'q': queen, 'p': 0},
            sampleCounts: const {'q': 90, 'p': 90}, rating: 1500),
        gameCount: 10);
    for (final p in [player('Ann', 1), player('Bo', 2), player('Cy', 3)]) {
      await storage.saveToFavorites(p);
    }
    await tester.pumpWidget(
        app(AnalysisComparePage(lichess: lichess, storage: storage)));
    await tester.pumpAndSettle();
    for (final name in ['Ann', 'Bo', 'Cy']) {
      await tester.tap(find.byIcon(Icons.bookmark_border_sharp));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }
    expect(find.text('Best piece: Queen'), findsOneWidget);
    expect(find.text('+1.0 · +2.0'), findsOneWidget);
    await tester.tap(find.text('Cy'));
    await tester.pumpAndSettle();
    expect(find.text('+1.0 · +3.0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the piece details fit a small phone with large text',
      (tester) async {
    setPhone(tester, smallPhone);
    final stats = AnalysisStats.empty();
    stats.pieceStats['q']!
      ..checkmateCount = 5
      ..moveCount = 40
      ..captureCount = 9;
    stats.pieceStats['r']!.checkmateCount = 6;
    final player = PlayerData(
      username: 'me',
      displayName: 'me',
      strengthData: const PieceStrengthData({}),
      stats: stats,
      gameCount: 10,
    );
    await tester
        .pumpWidget(app(PlayerDetailSheet(player: player), textScale: 1.5));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('compares the user with a grandmaster', (tester) async {
    setPhone(tester, smallPhone);
    const gm = GmProfile('Tal', 'LAT', PlayStyle.aggressive, []);
    final match = GmMatch(gm, 81, List.filled(12, 0.9));
    final result = StyleResult(
      features: StyleFeatures(List.filled(12, 0.5), 50),
      percentiles: List.filled(12, 0.2),
      style: PlayStyle.defensive,
      matches: [match],
      lowConfidence: false,
    );
    await tester.pumpWidget(app(GmComparePage(result: result, match: match)));
    await tester.pumpAndSettle();
    expect(find.text('You and Tal'), findsOneWidget);
    expect(find.text('81%'), findsOneWidget);
    expect(find.text('20 · 90'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
