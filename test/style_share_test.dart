import 'dart:typed_data';

import 'package:chessdna/dna/style_features.dart';
import 'package:chessdna/dna/style_matcher.dart';
import 'package:chessdna/l10n/app_localizations.dart';
import 'package:chessdna/pages/style_share_page.dart';
import 'package:chessdna/theme/app_theme.dart';
import 'package:chessdna/widgets/style_share_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Widget app(Widget home, {Locale locale = const Locale('en', 'US')}) =>
    MaterialApp(
      theme: AppTheme.darkTheme,
      locale: locale,
      supportedLocales: const [Locale('en', 'US'), Locale('tr', 'TR')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    );

StyleResult resultWith(List<(String, PlayStyle, double)> matches) =>
    StyleResult(
      features: StyleFeatures(List.filled(12, 0.5), 120),
      percentiles: List.filled(12, 0.5),
      style: PlayStyle.defensive,
      matches: [
        for (final (name, style, similarity) in matches)
          GmMatch(GmProfile(name, '', style, const []), similarity),
      ],
      lowConfidence: false,
    );

final threeMatches = resultWith([
  ('Mariya Muzychuk', PlayStyle.defensive, 83.4),
  ('Finegold', PlayStyle.endgame, 78.0),
  ('Marshall', PlayStyle.aggressive, 71.6),
]);

void main() {
  group('StyleShareCard', () {
    testWidgets('shows the account, the style and the three grandmasters',
        (tester) async {
      await tester.pumpWidget(app(Scaffold(
          body: Center(
              child: StyleShareCard(result: threeMatches, account: 'Zed')))));
      await tester.pumpAndSettle();

      expect(find.text('Zed'), findsOneWidget);
      expect(find.text('Defensive Master'), findsOneWidget);
      expect(find.text('Mariya Muzychuk'), findsOneWidget);
      expect(find.text('83%'), findsOneWidget);
      expect(find.text('Finegold'), findsOneWidget);
      expect(find.text('78%'), findsOneWidget);
      expect(find.text('Marshall'), findsOneWidget);
      expect(find.text('72%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('writes the percentage the Turkish way', (tester) async {
      await tester.pumpWidget(app(
          Scaffold(
              body: Center(
                  child: StyleShareCard(result: threeMatches, account: 'Zed'))),
          locale: const Locale('tr', 'TR')));
      await tester.pumpAndSettle();

      expect(find.text('%83'), findsOneWidget);
      expect(find.text('Savunma Ustası'), findsOneWidget);
    });

    testWidgets('fits long names, a single match and a huge system font',
        (tester) async {
      final result = resultWith([
        (
          'Maxime Vachier-Lagrave de la Très Longue',
          PlayStyle.universal,
          100.0
        ),
      ]);
      await tester.pumpWidget(app(MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
        child: Scaffold(
            body: Center(
                child: StyleShareCard(
                    result: result,
                    account: 'a_very_long_username_1234567890 · another_one'))),
      )));
      await tester.pumpAndSettle();

      expect(find.text('100%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('StyleSharePage', () {
    testWidgets('shares the card as a PNG with a caption', (tester) async {
      Uint8List? png;
      String? caption;
      await tester.pumpWidget(app(StyleSharePage(
        result: threeMatches,
        account: 'Zed',
        shareImage: (bytes, text) async {
          png = bytes;
          caption = text;
        },
      )));
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(find.text('Share'));
        for (int i = 0; i < 40 && png == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      await tester.pump();

      expect(png, isNotNull);
      // PNG signature.
      expect(png!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
      expect(caption, contains('Mariya Muzychuk'));
      expect(caption, contains('83%'));
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('points to a screenshot when sharing fails', (tester) async {
      await tester.pumpWidget(app(StyleSharePage(
        result: threeMatches,
        account: 'Zed',
        shareImage: (_, __) async => throw Exception('no share target'),
      )));
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(find.text('Share'));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pumpAndSettle();

      expect(
          find.text(
              'Could not share the card. You can take a screenshot instead.'),
          findsOneWidget);
      // The button works again.
      expect(
          tester
              .widget<FilledButton>(find.ancestor(
                  of: find.text('Share'),
                  matching: find.byWidgetPredicate((w) => w is FilledButton)))
              .onPressed,
          isNotNull);
    });

    testWidgets('fits a small phone without overflowing', (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
          app(StyleSharePage(result: threeMatches, account: 'Zed')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Mariya Muzychuk'), findsOneWidget);
    });
  });
}
