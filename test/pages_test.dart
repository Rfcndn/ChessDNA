import 'dart:convert';
import 'dart:io';

import 'package:chessdna/l10n/app_localizations.dart';
import 'package:chessdna/pages/analysis_compare_page.dart';
import 'package:chessdna/pages/dashboard_page.dart';
import 'package:chessdna/pages/game_list_page.dart';
import 'package:chessdna/services/game_repository.dart';
import 'package:chessdna/theme/app_theme.dart';
import 'package:chessdna/widgets/app_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

Widget app(Widget body) => MaterialApp(
      theme: AppTheme.theme,
      locale: const Locale('en', 'US'),
      supportedLocales: const [Locale('en', 'US'), Locale('tr', 'TR')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: body),
    );

/// Opens the menu that shows [current] and picks [option].
Future<void> choose(WidgetTester tester, String current, String option) async {
  await tester.tap(find.widgetWithText(FilterCell, current));
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

void main() {
  late FakeLichess lichess;
  late FakeChessCom chessCom;
  late MemoryStorage storage;
  late GameRepository repo;

  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.single
          ..physicalSize = const Size(400, 860)
          ..devicePixelRatio = 1;
    addTearDown(view.reset);
    lichess = FakeLichess();
    chessCom = FakeChessCom();
    storage = MemoryStorage();
    repo =
        GameRepository(lichess: lichess, chessCom: chessCom, storage: storage);
    GameRepository.instance = repo;
  });

  /// Text of the opponent names in the list, top to bottom.
  List<String> shownOpponents(WidgetTester tester, Iterable<String> names) {
    final found = <(double, String)>[];
    for (final name in names) {
      for (final element in find.text(name).evaluate()) {
        final box = element.renderObject as RenderBox;
        found.add((box.localToGlobal(Offset.zero).dy, name));
      }
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final f in found) f.$2];
  }

  group('GameListPage', () {
    testWidgets('asks for an account when none is connected', (tester) async {
      await tester.pumpWidget(app(const GameListPage()));
      await tester.pumpAndSettle();
      expect(find.text('No account connected'), findsOneWidget);
    });

    testWidgets('merges both platforms newest first', (tester) async {
      lichess.games = [
        game('l1', 4000, black: 'LichessNew'),
        game('l2', 2000, black: 'LichessOld'),
      ];
      chessCom.games = [
        game('c1', 3000, black: 'ChessComMid'),
        game('c2', 1000, black: 'ChessComOldest'),
      ];
      await repo.connect(GamePlatform.lichess, 'me');
      await repo.connect(GamePlatform.chessCom, 'me');

      await tester.pumpWidget(app(const GameListPage()));
      await tester.pumpAndSettle();

      // Both accounts are fully loaded, so nothing is held back.
      expect(
          shownOpponents(tester,
              ['LichessNew', 'ChessComMid', 'LichessOld', 'ChessComOldest']),
          ['LichessNew', 'ChessComMid', 'LichessOld', 'ChessComOldest']);
      expect(find.text('Load older games'), findsNothing);

      // One platform alone shows everything it has.
      await choose(tester, 'Both accounts', 'Chess.com');
      expect(
          shownOpponents(tester,
              ['LichessNew', 'ChessComMid', 'LichessOld', 'ChessComOldest']),
          ['ChessComMid', 'ChessComOldest']);

      await choose(tester, 'Chess.com', 'Both accounts');
      expect(find.text('LichessNew'), findsOneWidget);
    });

    testWidgets('holds back games older than what a platform has loaded',
        (tester) async {
      // Lichess returns a full page, so it may have older games than 1000.
      lichess.games = [
        for (int i = 0; i < 100; i++)
          game('l$i', 1099 - i, black: i == 0 ? 'LichessNewest' : 'L$i'),
        game('lOld', 400, black: 'LichessUnloaded'),
      ];
      chessCom.games = [
        game('c1', 3000, black: 'ChessComNew'),
        game('c2', 500, black: 'ChessComOld'),
      ];
      await repo.connect(GamePlatform.lichess, 'me');
      await repo.connect(GamePlatform.chessCom, 'me');
      expect(repo.canLoadMore(GamePlatform.lichess), isTrue);
      expect(repo.canLoadMore(GamePlatform.chessCom), isFalse);

      await tester.pumpWidget(app(const GameListPage()));
      await tester.pumpAndSettle();

      // Showing the Chess.com game from 500 would skip the Lichess game
      // from 400..1000 that is not loaded yet.
      expect(find.text('ChessComNew'), findsOneWidget);
      expect(find.text('ChessComOld', skipOffstage: false), findsNothing);

      // Once Lichess has given its last game, everything is shown.
      await repo.loadMore(GamePlatform.lichess);
      expect(repo.canLoadMore(GamePlatform.lichess), isFalse);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('ChessComOld'), 600,
          scrollable: find.byType(Scrollable).last);
      expect(find.text('ChessComOld'), findsOneWidget);
    });

    testWidgets('filters by time control', (tester) async {
      lichess.games = [
        game('b1', 3000, black: 'BlitzGuy'),
        game('r1', 2000, black: 'RapidGuy', speed: 'rapid'),
      ];
      await repo.connect(GamePlatform.lichess, 'me');

      await tester.pumpWidget(app(const GameListPage()));
      await tester.pumpAndSettle();
      expect(find.text('BlitzGuy'), findsOneWidget);
      expect(find.text('RapidGuy'), findsOneWidget);
      // With one account there is no platform chip.
      expect(find.text('Lichess'), findsNothing);

      await choose(tester, 'All speeds', 'Rapid');
      expect(find.text('BlitzGuy'), findsNothing);
      expect(find.text('RapidGuy'), findsOneWidget);
    });

    testWidgets('shows win, loss and draw from the user\'s side',
        (tester) async {
      lichess.games = [
        game('w', 3000, black: 'A', winner: 'white'),
        game('l', 2000, white: 'B', black: 'me', winner: 'white'),
        game('d', 1000, black: 'C'),
      ];
      await repo.connect(GamePlatform.lichess, 'me');

      await tester.pumpWidget(app(const GameListPage()));
      await tester.pumpAndSettle();
      expect(find.text('1'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('½'), findsOneWidget);
      // Read out as words.
      expect(find.bySemanticsLabel(RegExp('Won')), findsOneWidget);
    });
  });

  group('DashboardPage', () {
    testWidgets('welcomes a new user and offers both platforms',
        (tester) async {
      await tester.pumpWidget(app(const DashboardPage()));
      await tester.pumpAndSettle();

      expect(find.text('Which grandmaster do you play like?'), findsOneWidget);
      expect(find.text('Connect Lichess account'), findsOneWidget);
      expect(find.text('Connect Chess.com account'), findsOneWidget);
    });

    testWidgets('hides provisional ratings of unplayed time controls',
        (tester) async {
      lichess.profile = {
        'perfs': {
          'bullet': {'games': 0, 'rating': 1500},
          'blitz': {'games': 120, 'rating': 1916},
          'rapid': {'games': 0, 'rating': 1500},
        }
      };
      lichess.games = [game('g1', 1000, white: 'Zed', black: 'Rival')];
      await repo.connect(GamePlatform.lichess, 'Zed');

      await tester.pumpWidget(app(const DashboardPage()));
      await tester.pumpAndSettle();

      expect(find.text('Zed'), findsOneWidget);
      expect(find.text('1916'), findsOneWidget);
      expect(find.text('1500'), findsNothing);
      expect(find.text('–'), findsNWidgets(2));
      // The welcome text is gone once an account is connected.
      expect(find.text('Which grandmaster do you play like?'), findsNothing);
      expect(find.textContaining('Rival · '), findsOneWidget); // latest game
    });
  });

  group('AnalysisComparePage', () {
    List<Map<String, dynamic>> fixtureGames() => [
          for (final line
              in File('test/fixtures/lichess_sample.ndjson').readAsLinesSync())
            if (line.trim().isNotEmpty) jsonDecode(line) as Map<String, dynamic>
        ];

    /// Lets the page's background isolate (compute) finish.
    Future<void> settle(WidgetTester tester) async {
      for (int i = 0; i < 40; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
    }

    testWidgets('explains when the account has no analysed games',
        (tester) async {
      lichess.analysedGames = [];
      await repo.connect(GamePlatform.lichess, 'EricRosen');

      await tester.pumpWidget(
          app(AnalysisComparePage(lichess: lichess, storage: storage)));
      await settle(tester);

      expect(find.text('No analysed games on your Lichess account'),
          findsOneWidget);
    });

    testWidgets('follows the connected Lichess account', (tester) async {
      lichess.analysedGames = fixtureGames();
      await tester
          .runAsync(() => repo.connect(GamePlatform.lichess, 'EricRosen'));

      await tester.pumpWidget(
          app(AnalysisComparePage(lichess: lichess, storage: storage)));
      await settle(tester);

      // Analysed automatically, without asking for the username.
      expect(find.text('EricRosen'), findsWidgets);
      expect(find.text('Details'), findsOneWidget);

      // Another account without analysed games: the old result must go.
      lichess.analysedGames = [];
      await tester
          .runAsync(() => repo.connect(GamePlatform.lichess, 'SomeoneElse'));
      await settle(tester);

      expect(find.text('Details'), findsNothing);
      expect(find.text('No analysed games on your Lichess account'),
          findsOneWidget);

      // Disconnecting does not bring anything back.
      await tester.runAsync(() => repo.disconnect(GamePlatform.lichess));
      await settle(tester);
      expect(find.text('Details'), findsNothing);
    });
  });
}
