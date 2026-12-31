import 'package:chess/chess.dart' as chess_lib;

import '../calculation.dart' show sanTokens;

/// How a game stood when it ended, for the picture on the home page.
class FinalPosition {
  final String fen;

  /// Squares the last move left and reached.
  final String from;
  final String to;

  /// The last move with its number, e.g. "17. Rd8" or "31… Qe2", without the
  /// sign for check or mate.
  final String move;
  final bool isMate;

  const FinalPosition._(this.fen, this.from, this.to, this.move, this.isMate);

  /// Null without moves, or when they cannot be replayed.
  static FinalPosition? of(Map<String, dynamic> game) {
    final sans = sanTokens(game['moves'] ?? '');
    if (sans.isEmpty) return null;
    try {
      final start = game['initialFen']?.toString();
      final board =
          start == null ? chess_lib.Chess() : chess_lib.Chess.fromFEN(start);
      for (final san in sans) {
        if (!board.move(san)) return null;
      }
      final last = board.history.last;
      final white = last.move.color == chess_lib.Color.WHITE;
      final san = sans.last.replaceAll(RegExp(r'[+#]+$'), '');
      return FinalPosition._(
          board.fen,
          last.move.fromAlgebraic,
          last.move.toAlgebraic,
          '${last.move_number}${white ? '. ' : '… '}$san',
          board.in_checkmate);
    } catch (_) {
      return null;
    }
  }
}
