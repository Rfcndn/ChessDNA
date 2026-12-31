import 'package:chess/chess.dart' as chess_lib;
import 'package:chess_vectors_flutter/chess_vectors_flutter.dart';
import 'package:flutter/material.dart';

import '../dna/style_matcher.dart';
import '../theme/app_colors.dart';

/// One chess piece. In the app the user is always White and whoever they are
/// compared with is Black.
class ChessPiece extends StatelessWidget {
  /// p, n, b, r, q or k.
  final String type;
  final bool white;
  final double size;

  const ChessPiece(this.type,
      {super.key, required this.white, required this.size});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: SizedBox(
          width: size,
          height: size,
          child: switch ((type, white)) {
            ('p', true) => WhitePawn(size: size),
            ('n', true) => WhiteKnight(size: size),
            ('b', true) => WhiteBishop(size: size),
            ('r', true) => WhiteRook(size: size),
            ('q', true) => WhiteQueen(size: size),
            ('k', true) => WhiteKing(size: size),
            ('p', _) => BlackPawn(size: size),
            ('n', _) => BlackKnight(size: size),
            ('b', _) => BlackBishop(size: size),
            ('r', _) => BlackRook(size: size),
            ('q', _) => BlackQueen(size: size),
            ('k', _) => BlackKing(size: size),
            _ => null,
          },
        ),
      );
}

/// The piece that stands for a playstyle.
const Map<PlayStyle, String> stylePieces = {
  PlayStyle.aggressive: 'n',
  PlayStyle.positional: 'b',
  PlayStyle.defensive: 'r',
  PlayStyle.universal: 'q',
  PlayStyle.endgame: 'k',
};

/// Paints the squares of a board: [columns] by [rows], the top left one light
/// unless [darkFirst].
class SquaresPainter extends CustomPainter {
  final int columns;
  final int rows;
  final Color light;
  final Color dark;
  final bool darkFirst;

  /// Squares (column, row) drawn in yellow.
  final Set<(int, int)> marked;

  const SquaresPainter({
    this.columns = 8,
    this.rows = 8,
    this.light = AppColors.cream,
    this.dark = AppColors.greenLight,
    this.darkFirst = false,
    this.marked = const {},
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / columns, h = size.height / rows;
    canvas.drawRect(Offset.zero & size, Paint()..color = light);
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < columns; c++) {
        final mark = marked.contains((c, r));
        if (!mark && (r + c).isEven != darkFirst) continue;
        // Reaches a little under its neighbours, so no gap can show.
        canvas.drawRect(
            Rect.fromLTWH(c * w, r * h, w, h),
            Paint()
              ..isAntiAlias = false
              ..color = mark ? AppColors.yellow : dark);
      }
    }
  }

  @override
  bool shouldRepaint(SquaresPainter old) =>
      old.columns != columns ||
      old.rows != rows ||
      old.light != light ||
      old.dark != dark ||
      old.darkFirst != darkFirst ||
      old.marked.length != marked.length ||
      !old.marked.containsAll(marked);
}

/// A still picture of a position, as wide as its parent. Shows [rows] ranks:
/// all of them, or those around [focus].
class PositionBoard extends StatelessWidget {
  final String fen;

  /// Squares to highlight, e.g. those of the last move.
  final List<String> marked;

  /// The square that must be visible when not all ranks are.
  final String? focus;
  final int rows;

  /// The board seen from Black's side.
  final bool flipped;
  final String? label;

  const PositionBoard({
    super.key,
    required this.fen,
    this.marked = const [],
    this.focus,
    this.rows = 8,
    this.flipped = false,
    this.label,
  });

  /// Column and row on the screen, counted from the top left of all ranks.
  (int, int) _cell(String square) {
    final file = square.codeUnitAt(0) - 97;
    final rank = square.codeUnitAt(1) - 49;
    return flipped ? (7 - file, rank) : (file, 7 - rank);
  }

  @override
  Widget build(BuildContext context) {
    final board = chess_lib.Chess.fromFEN(fen);
    final top = focus == null || rows >= 8
        ? 0
        : (_cell(focus!).$2 - rows ~/ 2).clamp(0, 8 - rows);
    return Semantics(
      image: true,
      label: label,
      child: AspectRatio(
        aspectRatio: 8 / rows,
        child: LayoutBuilder(builder: (context, constraints) {
          final size = constraints.maxWidth / 8;
          return CustomPaint(
            painter: SquaresPainter(
              rows: rows,
              darkFirst: top.isOdd,
              marked: {
                for (final s in marked)
                  if (_cell(s) case (final c, final r)) (c, r - top)
              },
            ),
            child: Stack(children: [
              for (final square in chess_lib.Chess.SQUARES.keys)
                if (board.get(square) case final piece?)
                  if (_cell(square) case (final c, final r)
                      when r >= top && r < top + rows)
                    Positioned(
                      left: (c + 0.05) * size,
                      top: (r - top + 0.05) * size,
                      child: ChessPiece(piece.type.name,
                          white: piece.color == chess_lib.Color.WHITE,
                          size: size * 0.9),
                    ),
            ]),
          );
        }),
      ),
    );
  }
}
