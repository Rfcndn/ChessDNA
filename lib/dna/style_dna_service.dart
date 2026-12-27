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

  /// Replaced by `tool/app_screens.dart` to show a chosen result.
  static StyleDnaService instance = StyleDnaService._();

  /// Most recent games used per analysis.
  static const int maxGames = 200;

  /// Below this, no result is shown at all.
  static const int minGames = 10;

  /// Results by the games they were computed from; the home and DNA tabs ask
  /// for the same ones. Only the latest few are kept.
  final Map<String, Future<StyleResult?>> _results = {};
  static const int _keptResults = 12;

  /// Like [analyze], but computes a result again only when the games changed.
  Future<StyleResult?> analyzeCached(List<AccountGames> accounts) {
    final key = accounts
        .map((a) =>
            '${a.username}:${a.games.length}:${a.games.isEmpty ? '' : a.games.first['id']}')
        .join('|');
    final known = _results[key];
    if (known != null) return known;
    while (_results.length >= _keptResults) {
      _results.remove(_results.keys.first);
    }
    final result = analyze(accounts);
    _results[key] = result;
    // A failure must not stick.
    result.then((_) {}, onError: (_) => _results.remove(key));
    return result;
  }

  Future<StyleMatcher>? _matcher;

  Future<StyleMatcher> get matcher {
    final known = _matcher;
    if (known != null) return known;
    final loading = rootBundle
        .loadString('assets/dna/gm_classical.json')
        .then((s) => StyleMatcher.fromJson(jsonDecode(s)));
    // A failed load must be tried again next time.
    loading.then((_) {}, onError: (_) => _matcher = null);
    return _matcher = loading;
  }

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
