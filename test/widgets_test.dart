import 'dart:async';

import 'package:chessdna/l10n/app_localizations.dart';
import 'package:chessdna/models/game_view.dart';
import 'package:chessdna/services/api_client.dart';
import 'package:chessdna/services/game_repository.dart';
import 'package:chessdna/theme/app_theme.dart';
import 'package:chessdna/widgets/app_ui.dart';
import 'package:chessdna/widgets/connect_dialog.dart';
import 'package:chessdna/widgets/evaluation_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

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

/// A button that opens the connect dialog with [onConnect].
Widget dialogHost(
        Future<void> Function(String username, VoidCallback onValidated)
            onConnect) =>
    app(Builder(
      builder: (context) => TextButton(
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => ConnectDialog(
              platform: GamePlatform.lichess, onConnect: onConnect),
        ),
        child: const Text('open'),
      ),
    ));

Future<void> openDialog(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  expect(find.byType(ConnectDialog), findsOneWidget);
}

void main() {
  group('ConnectDialog', () {
    testWidgets('does nothing for an empty username', (tester) async {
      int calls = 0;
      await tester.pumpWidget(dialogHost((_, __) async => calls++));
      await tester.pumpAndSettle();
      await openDialog(tester);

      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();

      expect(calls, 0);
      expect(find.byType(ConnectDialog), findsOneWidget);
    });

    testWidgets('stays open and shows the error for an unknown account',
        (tester) async {
      await tester.pumpWidget(dialogHost((_, __) async {
        throw const AppException(AppErrorCode.notFound);
      }));
      await tester.pumpAndSettle();
      await openDialog(tester);

      await tester.enterText(find.byType(TextField), 'nobody');
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();

      expect(find.byType(ConnectDialog), findsOneWidget);
      expect(
          find.text('Account not found. Check the username.'), findsOneWidget);

      // Typing a correction clears the old error.
      await tester.enterText(find.byType(TextField), 'somebody');
      await tester.pump();
      expect(find.text('Account not found. Check the username.'), findsNothing);
    });

    testWidgets('closes as soon as the account is validated', (tester) async {
      final gamesLoaded = Completer<void>();
      String? connected;
      await tester.pumpWidget(dialogHost((username, onValidated) async {
        connected = username;
        onValidated();
        await gamesLoaded.future; // games still loading
      }));
      await tester.pumpAndSettle();
      await openDialog(tester);

      await tester.enterText(find.byType(TextField), '  me  ');
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();

      expect(connected, 'me'); // trimmed
      expect(find.byType(ConnectDialog), findsNothing);

      gamesLoaded.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('closes only itself when connecting finishes at once',
        (tester) async {
      // Validation and the game download both complete in the same instant,
      // while the dialog is still animating out.
      await tester.pumpWidget(dialogHost((_, onValidated) async {
        onValidated();
      }));
      await tester.pumpAndSettle();
      await openDialog(tester);

      await tester.enterText(find.byType(TextField), 'someone');
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();

      expect(find.byType(ConnectDialog), findsNothing);
      // The page underneath is still there.
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('gives the buttons back after an unexpected error',
        (tester) async {
      await tester.pumpWidget(dialogHost((_, __) async {
        throw const FormatException('<html>');
      }));
      await tester.pumpAndSettle();
      await openDialog(tester);

      await tester.enterText(find.byType(TextField), 'someone');
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();

      expect(find.text('The server returned an error. Please try again later.'),
          findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(ConnectDialog), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('ignores a second submit while connecting', (tester) async {
      final pending = Completer<void>();
      int calls = 0;
      await tester.pumpWidget(dialogHost((_, __) {
        calls++;
        return pending.future;
      }));
      await tester.pumpAndSettle();
      await openDialog(tester);

      await tester.enterText(find.byType(TextField), 'me');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(calls, 1);
      pending.complete();
      await tester.pumpAndSettle();
      expect(find.byType(ConnectDialog), findsNothing);
    });
  });

  group('shared widgets', () {
    testWidgets('AppChip shows its label and reports taps', (tester) async {
      int taps = 0;
      await tester.pumpWidget(app(Row(children: [
        AppChip(selected: true, label: 'Blitz', onTap: () => taps++),
        AppChip(selected: false, label: 'Rapid', onTap: () => taps += 10),
      ])));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Blitz'));
      await tester.tap(find.text('Rapid'));
      expect(taps, 11);
    });

    testWidgets('EmptyState shows its action only when one is given',
        (tester) async {
      int actions = 0;
      await tester.pumpWidget(app(EmptyState(
        icon: Icons.inbox,
        title: 'Nothing here',
        message: 'Add something',
        actionLabel: 'Add',
        onAction: () => actions++,
      )));
      await tester.pumpAndSettle();
      expect(find.text('Nothing here'), findsOneWidget);
      await tester.tap(find.text('Add'));
      expect(actions, 1);

      await tester.pumpWidget(
          app(const EmptyState(icon: Icons.inbox, title: 'Nothing here')));
      await tester.pumpAndSettle();
      expect(find.byType(FilledButton), findsNothing);
    });

    testWidgets('ResultSquare is read out in words', (tester) async {
      await tester.pumpWidget(app(const ResultSquare(GameOutcome.draw)));
      await tester.pumpAndSettle();
      expect(find.text('½'), findsOneWidget);
      expect(find.bySemanticsLabel('Draw'), findsOneWidget);
    });
  });

  group('EvaluationChart', () {
    Widget chart(Map<int, dynamic> data, {ValueChanged<int>? onSelected}) =>
        app(Center(
          child: SizedBox(
            width: 320,
            height: 64,
            child: EvaluationChart(
              analysisData: data,
              totalMoves: 10,
              currentMoveIndex: 1,
              onMoveSelected: onSelected ?? (_) {},
            ),
          ),
        ));

    testWidgets('explains itself without data', (tester) async {
      await tester.pumpWidget(chart(const {}));
      await tester.pumpAndSettle();
      expect(find.text('Turn on Live Analysis to see the evaluation graph.'),
          findsOneWidget);
    });

    testWidgets('draws evaluations and mates without errors', (tester) async {
      await tester.pumpWidget(chart({
        -1: {'eval': 15},
        0: {'eval': 30},
        1: {'eval': -50},
        2: {'mate': 3},
        3: {'mate': -2},
      }));
      await tester.pumpAndSettle();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
