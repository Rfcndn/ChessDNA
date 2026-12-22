import 'package:chess/chess.dart' as chess_lib;

import 'game_view.dart';

/// Web page of [game], or null when unknown. [asBlack] opens Lichess games
/// from Black's side.
String? gameUrl(Map<String, dynamic> game, {bool asBlack = false}) {
  final id = game['id']?.toString() ?? '';
  // Chess.com games are identified by their address.
  if (id.startsWith('https://')) return id;
  if (!RegExp(r'^[A-Za-z0-9]{8,12}$').hasMatch(id)) return null;
  return 'https://lichess.org/$id${asBlack ? '/black' : ''}';
}

/// The game as PGN, with [sans] as its moves.
String buildPgn(Map<String, dynamic> game, List<String> sans) {
  final view = GameView(game);
  String two(int n) => n.toString().padLeft(2, '0');
  final date = view.createdAt;
  final result = switch (game['winner']) {
    'white' => '1-0',
    'black' => '0-1',
    _ => '1/2-1/2',
  };
  final fen = game['initialFen']?.toString();
  final opening = game['opening'];
  final tags = <String, String?>{
    'Event': game['rated'] == false ? 'Casual game' : 'Rated game',
    'Site': gameUrl(game) ?? '?',
    'Date': '${date.year}.${two(date.month)}.${two(date.day)}',
    'White': view.rawName('white') ?? '?',
    'Black': view.rawName('black') ?? '?',
    'Result': result,
    'WhiteElo': view.rating('white')?.toString(),
    'BlackElo': view.rating('black')?.toString(),
    'ECO': opening is Map ? opening['eco']?.toString() : null,
    'Opening': view.openingName,
    if (fen != null) 'SetUp': '1',
    'FEN': fen,
  };

  final startsBlack = fen != null && fen.split(' ').elementAtOrNull(1) == 'b';
  final moves = StringBuffer();
  for (int i = 0; i < sans.length; i++) {
    final ply = i + (startsBlack ? 1 : 0);
    if (ply.isEven) {
      moves.write('${ply ~/ 2 + 1}. ');
    } else if (i == 0) {
      moves.write('1... ');
    }
    moves.write('${sans[i]} ');
  }
  return [
    for (final MapEntry(:key, :value) in tags.entries)
      if (value != null)
        '[$key "${value.replaceAll(RegExp(r'\s+'), ' ').replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"]',
    '',
    '$moves$result',
    '',
  ].join('\n');
}

/// Writes an engine move such as "g1f3" the way players do ("Nf3"); null
/// when it cannot be played in [fen].
String? uciToSan(String fen, String? uci) {
  if (uci == null || uci.length < 4) return null;
  try {
    final chess = chess_lib.Chess.fromFEN(fen);
    for (final move in chess.generate_moves({'square': uci.substring(0, 2)})) {
      if (move.toAlgebraic == uci.substring(2, 4) &&
          (move.promotion == null ||
              move.promotion!.name == uci.substring(4))) {
        return chess.move_to_san(move);
      }
    }
  } catch (_) {
    // An unreadable position has no move to show.
  }
  return null;
}
