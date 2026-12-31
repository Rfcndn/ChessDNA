import 'package:flutter/material.dart';

import '../dna/style_features.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../l10n/app_localizations.dart';
import 'chess_piece.dart';

/// Left edges for two pieces whose places are [a] and [b]: kept between [low]
/// and [high] and at least [gap] apart, so neither hides the other.
(double, double) _apart(
    double a, double b, double gap, double low, double high) {
  a = a.clamp(low, high);
  b = b.clamp(low, high);
  if ((a - b).abs() >= gap) return (a, b);
  final left = ((a + b - gap) / 2).clamp(low, high - gap);
  return a <= b ? (left, left + gap) : (left + gap, left);
}

/// Eight habits as the eight files of a board: the user's white pawn and the
/// grandmaster's black one stand higher the stronger the habit is.
class StyleBoard extends StatelessWidget {
  /// Percentiles (0-1) in the order of [styleFeatureNames].
  final List<double> mine;
  final List<double>? theirs;
  final String? theirName;

  const StyleBoard(
      {super.key, required this.mine, this.theirs, this.theirName});

  /// The files, left to right. The other four are in the list below the
  /// board on the style page.
  static const List<String> files = [
    'sharpness',
    'complexity',
    'prophylaxis',
    'center_character',
    'flank_bias',
    'queen_usage',
    'rook_style',
    'endgame_transition',
  ];

  static int _rank(double percentile) => (percentile * 8).floor().clamp(0, 7);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(children: [
      Semantics(
        image: true,
        label: [
          for (final f in files)
            '${l10n.translate('feat_$f')} '
                '${(mine[styleFeatureNames.indexOf(f)] * 100).round()}'
                '${theirs == null ? '' : ', $theirName '
                    '${(theirs![styleFeatureNames.indexOf(f)] * 100).round()}'}'
        ].join('. '),
        child: AspectRatio(
          aspectRatio: 1,
          child: LayoutBuilder(builder: (context, constraints) {
            final s = constraints.maxWidth / 8;
            return CustomPaint(
              painter: const SquaresPainter(),
              child: Stack(children: [
                for (final (file, name) in files.indexed)
                  ..._pawns(file, styleFeatureNames.indexOf(name), s),
              ]),
            );
          }),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 7),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final f in files)
            Expanded(
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(l10n.translate('file_$f'),
                        textAlign: TextAlign.center,
                        style: AppText.display(15, weight: 700)),
                  ),
                ),
              ),
            ),
        ]),
      ),
    ]);
  }

  List<Widget> _pawns(int file, int feature, double s) {
    final a = _rank(mine[feature]);
    final b = theirs == null ? null : _rank(theirs![feature]);
    Widget pawn(int rank, bool white,
            {double dx = 0, double dy = 0, double scale = 0.9}) =>
        Positioned(
          left: (file + (1 - scale) / 2 + dx) * s,
          top: (7 - rank + (1 - scale) / 2 + dy) * s,
          child: ChessPiece('p', white: white, size: s * scale),
        );
    // On one square they stand next to each other.
    if (a == b) {
      return [
        pawn(b!, false, dx: 0.2, dy: -0.07, scale: 0.78),
        pawn(a, true, dx: -0.2, dy: 0.07, scale: 0.78),
      ];
    }
    return [if (b != null) pawn(b, false), pawn(a, true)];
  }
}

/// One habit as a row of a board: the pawns stand further right the stronger
/// it is. Rows drawn below each other with a growing [index] form the board.
class HabitRow extends StatelessWidget {
  final int index;
  final double mine;
  final double theirs;
  final double width;
  final double height;

  const HabitRow({
    super.key,
    required this.index,
    required this.mine,
    required this.theirs,
    required this.width,
    this.height = 48,
  });

  @override
  Widget build(BuildContext context) {
    const size = 40.0;
    // The pawn's own shape is narrower than its box.
    final (a, b) = _apart(mine * width - size / 2, theirs * width - size / 2,
        15, -8, width - size + 8);
    Widget pawn(double left, bool white) => Positioned(
          left: left,
          top: (height - size) / 2,
          child: ChessPiece('p', white: white, size: size),
        );
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: SquaresPainter(rows: 1, darkFirst: index.isOdd),
        child: Stack(
            clipBehavior: Clip.none, children: [pawn(b, false), pawn(a, true)]),
      ),
    );
  }
}

/// The five pieces on five rows of a board. Each stands right of the yellow
/// line when it is played better than the reference.
class PieceBoard extends StatelessWidget {
  static const List<String> pieces = ['p', 'n', 'b', 'r', 'q'];

  /// Places (0-1, 0.5 = the line) in the order of [pieces].
  final List<double> mine;
  final List<double>? theirs;

  const PieceBoard({super.key, required this.mine, this.theirs});

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 8 / 5,
        child: LayoutBuilder(builder: (context, constraints) {
          final w = constraints.maxWidth;
          final s = w / 8;
          double at(double value) =>
              (value * w - s * 0.45).clamp(0.0, w - s * 0.9);
          (double, double) places(int row) =>
              _apart(at(mine[row]), at(theirs![row]), s * 0.5, 0, w - s * 0.9);
          Widget piece(int row, double left, bool white) => Positioned(
                left: left,
                top: (row + 0.05) * s,
                child: ChessPiece(pieces[row], white: white, size: s * 0.9),
              );
          return CustomPaint(
            painter: const SquaresPainter(rows: 5, darkFirst: true),
            child: Stack(children: [
              Positioned(
                left: w / 2 - 2,
                top: 0,
                bottom: 0,
                child: const SizedBox(
                    width: 4, child: ColoredBox(color: AppColors.yellow)),
              ),
              for (int i = 0; i < pieces.length; i++)
                if (theirs == null)
                  piece(i, at(mine[i]), true)
                else ...[
                  piece(i, places(i).$2, false),
                  piece(i, places(i).$1, true),
                ],
            ]),
          );
        }),
      );
}
