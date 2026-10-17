import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'style_features.dart';
import 'style_matcher.dart';

/// Games from one account, as stored by the repository.
typedef AccountGames = ({String username, List<Map<String, dynamic>> games});

/// Loads the bundled grandmaster profiles once and computes style DNA off
/// the UI thread.
class StyleDnaService {
  StyleDnaService._();
  static final StyleDnaService instance = StyleDnaService._();

  /// Most recent games used per analysis.
  static const int maxGames = 200;

  /// Below this, no result is shown at all.
  static const int minGames = 10;

  Future<StyleMatcher>? _matcher;

  Future<StyleMatcher> get matcher => _matcher ??= rootBundle
      .loadString('assets/dna/gm_classical.json')
      .then((s) => StyleMatcher.fromJson(jsonDecode(s)));

  /// Style DNA over the newest games of one or more accounts, or null when
  /// there are fewer than [minGames] usable games.
  Future<StyleResult?> analyze(List<AccountGames> accounts) async {
    final games = <StyleGame>[];
    for (final a in accounts) {
      for (final g in a.games.take(maxGames)) {
        final sg = StyleGame.fromGameMap(g, a.username);
        if (sg != null && sg.san.isNotEmpty) games.add(sg);
      }
    }
    if (games.length < minGames) return null;

    final features = await compute(extractStyleFeatures, games);
    if (features == null || features.gamesAnalyzed < minGames) return null;
    return (await matcher).match(features);
  }
}
