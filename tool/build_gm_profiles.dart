// Builds assets/dna/gm_classical.json from the grandmaster PGN archives of
// the ChessDNA research project, using the same Dart feature extractor as
// the app so the bundled profiles and on-device results are computed
// identically.
//
//   dart run tool/build_gm_profiles.dart <fide_games_dir> [output.json]
//
// Selection mirrors the research pipeline (extract_features.py): the first
// 500 games of each archive, two chunks of 200 (games 0-199 and 200-399);
// archives with fewer than 500 games are skipped. FIDE top-50 players keep
// their registry style (tool/gm_registry.json); everyone else is labelled
// with the percentile formula.

import 'dart:convert';
import 'dart:io';

import 'package:chessdna/calculation.dart' show sanTokens;
import 'package:chessdna/dna/style_features.dart';
import 'package:chessdna/dna/style_matcher.dart';

const int _gamesNeeded = 500;
const int _chunkSize = 200;

class _PgnGame {
  final Map<String, String> headers;
  final String moves;
  _PgnGame(this.headers, this.moves);
}

List<_PgnGame> _readPgn(String content, int limit) {
  final games = <_PgnGame>[];
  final headerRe = RegExp(r'^\[(\w+)\s+"(.*)"\]\s*$');
  for (final raw in content.replaceAll('\r', '').split('[Event ')) {
    if (raw.trim().isEmpty) continue;
    final headers = <String, String>{};
    final moves = StringBuffer();
    for (final line in '[Event $raw'.split('\n')) {
      final t = line.trim();
      if (t.isEmpty) continue;
      final m = headerRe.firstMatch(t);
      if (m != null) {
        headers[m.group(1)!] = m.group(2)!;
      } else {
        moves.write('$t ');
      }
    }
    games.add(_PgnGame(headers, moves.toString()));
    if (games.length >= limit) break;
  }
  return games;
}

/// Same matching order as the research project's `_get_player_color`.
bool? _playerIsWhite(_PgnGame g, List<String> names) {
  final white = (g.headers['White'] ?? '').toLowerCase();
  final black = (g.headers['Black'] ?? '').toLowerCase();
  for (final name in names) {
    if (white.contains(name)) return true;
    if (black.contains(name)) return false;
    final parts = name.split(RegExp(r'\s+')).where((p) => p.length >= 2).toList();
    if (parts.isEmpty) continue;
    if (parts.every(white.contains)) return true;
    if (parts.every(black.contains)) return false;
    if (white.contains(parts.last)) return true;
    if (black.contains(parts.last)) return false;
  }
  return null;
}

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('usage: dart run tool/build_gm_profiles.dart <fide_games_dir> [out]');
    exit(64);
  }
  final dir = Directory(args[0]);
  final out = File(args.length > 1 ? args[1] : 'assets/dna/gm_classical.json');
  final registry = {
    for (final g in jsonDecode(File('tool/gm_registry.json').readAsStringSync()) as List)
      (g['name'] as String).toLowerCase(): g as Map<String, dynamic>
  };

  final displayNames = Map<String, dynamic>.from(
      jsonDecode(File('tool/gm_display_names.json').readAsStringSync()));

  final files = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.pgn'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  final rows = <({String name, String country, String? style, List<List<double>> vectors})>[];
  final sw = Stopwatch()..start();

  for (final file in files) {
    final name = file.uri.pathSegments.last.replaceAll('.pgn', '');
    final reg = registry[name.toLowerCase()];
    final names = [
      name.toLowerCase(),
      if (reg?['lichess_username'] != null) (reg!['lichess_username'] as String).toLowerCase(),
    ];

    final games = _readPgn(file.readAsStringSync(encoding: latin1), _gamesNeeded);
    if (games.length < _gamesNeeded) {
      stderr.writeln('skip $name: ${games.length} games');
      continue;
    }

    final vectors = <List<double>>[];
    for (int chunk = 0; chunk < 2; chunk++) {
      final styleGames = <StyleGame>[];
      for (final g in games.sublist(chunk * _chunkSize, (chunk + 1) * _chunkSize)) {
        if (g.headers.containsKey('FEN')) continue;
        final isWhite = _playerIsWhite(g, names);
        if (isWhite == null) continue;
        styleGames.add(StyleGame(
            san: sanTokens(g.moves), isWhite: isWhite, eco: g.headers['ECO']));
      }
      final features = extractStyleFeatures(styleGames);
      if (features != null) vectors.add(features.values);
    }
    if (vectors.length < 2) {
      stderr.writeln('skip $name: no usable chunks');
      continue;
    }

    final fideRank = reg?['fide_rank'] as int?;
    rows.add((
      name: reg?['name'] ?? displayNames[name] ?? name,
      country: reg?['country'] ?? '',
      style: fideRank != null && fideRank <= 50 ? reg!['style'] as String : null,
      vectors: vectors,
    ));
    stderr.writeln('[${rows.length}] $name (${sw.elapsed.inSeconds}s)');
  }

  // Quantile table: every grandmaster chunk, sorted per feature.
  final quantiles = [
    for (int j = 0; j < styleFeatureNames.length; j++)
      ([for (final r in rows) ...r.vectors.map((v) => v[j])]..sort())
  ];

  final json = {
    'version': 1,
    'source': 'Yapay_Zeka_Projesi data/fide_games (pgnmentor.com archives); '
        'derived statistics only',
    'featureNames': styleFeatureNames,
    'quantiles': [
      for (final q in quantiles) [for (final v in q) double.parse(v.toStringAsFixed(6))]
    ],
    'gms': <Map<String, dynamic>>[],
  };

  final matcher = StyleMatcher.fromJson({...json, 'gms': const []});
  for (final r in rows) {
    final style = r.style ??
        StyleMatcher.classify(
            matcher.normalize(r.vectors.first).map(normalCdf).toList()).name;
    (json['gms'] as List).add({
      'name': r.name,
      'country': r.country,
      'style': style,
      'vectors': [
        for (final v in r.vectors) [for (final x in v) double.parse(x.toStringAsFixed(6))]
      ],
    });
  }

  out.parent.createSync(recursive: true);
  out.writeAsStringSync(jsonEncode(json));
  stderr.writeln('wrote ${rows.length} grandmasters to ${out.path} '
      '(${out.lengthSync()} bytes) in ${sw.elapsed.inSeconds}s');
}
