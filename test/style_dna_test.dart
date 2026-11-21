import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:chessdna/dna/style_features.dart';
import 'package:chessdna/dna/style_matcher.dart';

void main() {
  group('normal distribution helpers', () {
    test('cdf and inverse round-trip', () {
      for (final p in [1e-6, 0.01, 0.2, 0.5, 0.8, 0.99, 1 - 1e-6]) {
        expect(normalCdf(inverseNormalCdf(p)), closeTo(p, 1e-6));
      }
      expect(normalCdf(0), closeTo(0.5, 1e-9));
      expect(inverseNormalCdf(0.975), closeTo(1.959964, 1e-5));
    });
  });

  test('Dart extractor matches the research project on unchanged features', () {
    final reference =
        jsonDecode(File('test/fixtures/style_parity.json').readAsStringSync());
    final games = File('test/fixtures/lichess_sample.ndjson')
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .map((l) => StyleGame.fromGameMap(jsonDecode(l), 'EricRosen')!)
        .toList();

    final features = extractStyleFeatures(games)!;
    expect(features.gamesAnalyzed, reference['games_analyzed']);

    final dart = features.toMap();
    const fixed = {'bishop_style', 'endgame_transition'};
    (reference['features'] as Map<String, dynamic>).forEach((name, value) {
      if (fixed.contains(name)) return;
      expect(dart[name], closeTo((value as num).toDouble(), 1e-6),
          reason: name);
    });
  });

  group('StyleMatcher', () {
    // Two features would be enough, but vectors must have 12 entries for the
    // style formula; pad with a constant column.
    List<double> vec(double a, double b) => [a, b, ...List.filled(10, 0.5)];

    final matcher = StyleMatcher.fromJson({
      'quantiles': [
        [0.0, 1.0, 2.0, 3.0, 4.0],
        [0.0, 1.0, 2.0, 3.0, 4.0],
        for (int i = 0; i < 10; i++) [0.1, 0.3, 0.5, 0.7, 0.9],
      ],
      'gms': [
        {
          'name': 'Low',
          'style': 'defensive',
          'vectors': [vec(0.5, 0.5)]
        },
        {
          'name': 'High',
          'style': 'aggressive',
          'vectors': [vec(3.5, 3.5), vec(3.9, 3.0)]
        },
        {
          'name': 'Mixed',
          'style': 'universal',
          'vectors': [vec(3.5, 0.5)]
        },
      ],
    });

    test('quantile normalisation follows sklearn', () {
      final n = matcher.normalize(vec(2.0, 1.0));
      expect(n[0], closeTo(0.0, 1e-9)); // median
      expect(n[1], closeTo(inverseNormalCdf(0.25), 1e-9));
      // Outside the observed range clips instead of extrapolating.
      expect(matcher.normalize(vec(-5, 99))[0], lessThan(-5));
      expect(matcher.normalize(vec(-5, 99))[1], greaterThan(5));
    });

    test('closest grandmasters come first, one entry per grandmaster', () {
      final r = matcher.match(StyleFeatures(vec(3.6, 3.4), 50));
      expect(
          r.matches.map((m) => m.gm.name).toList(), ['High', 'Mixed', 'Low']);
      expect(r.matches.first.similarity, greaterThan(95));
      expect(r.lowConfidence, isFalse);
      expect(matcher.match(StyleFeatures(vec(1, 1), 12)).lowConfidence, isTrue);
    });

    test('style formula', () {
      final f = List.filled(12, 0.5);
      expect(StyleMatcher.classify(f), PlayStyle.defensive);
      expect(
          StyleMatcher.classify([...f]
            ..[0] = 1
            ..[1] = 1
            ..[6] = 1),
          PlayStyle.aggressive);
      expect(
          StyleMatcher.classify([...f]
            ..[11] = 1
            ..[9] = 1
            ..[6] = 0),
          PlayStyle.endgame);
    });
  });
}
