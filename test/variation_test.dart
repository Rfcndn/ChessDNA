import 'package:chessdna/models/variation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Variation line(List<String> sans) {
    final v = Variation();
    for (final san in sans) {
      v.add(fen: 'fen-$san', san: san, squares: ('a1', 'a2'));
    }
    return v;
  }

  test('starts empty at the branch point', () {
    final v = Variation();
    expect(v.isEmpty, isTrue);
    expect(v.isActive, isFalse);
    expect(v.currentFen, isNull);
    expect(v.currentSquares, isNull);
  });

  test('moves are appended and the cursor follows', () {
    final v = line(['Nf6', 'Bg5']);
    expect(v.sans, ['Nf6', 'Bg5']);
    expect(v.cursor, 2);
    expect(v.currentFen, 'fen-Bg5');
    expect(v.isActive, isTrue);
  });

  test('stepping back to the branch point keeps the line', () {
    final v = line(['Nf6', 'Bg5']);
    v.stepBack();
    expect(v.currentFen, 'fen-Nf6');
    v.stepBack();
    expect(v.isActive, isFalse);
    expect(v.length, 2);
    v.stepBack(); // no further
    expect(v.cursor, 0);
    v.stepForward();
    expect(v.currentFen, 'fen-Nf6');
    v.toEnd();
    expect(v.canStepForward, isFalse);
  });

  test('a move in the middle replaces the rest of the line', () {
    final v = line(['Nf6', 'Bg5', 'h6']);
    v.goTo(0);
    final changedFrom =
        v.add(fen: 'fen-c4', san: 'c4', squares: ('c2', 'c4'));
    expect(changedFrom, 1);
    expect(v.sans, ['Nf6', 'c4']);
    expect(v.currentSquares, ('c2', 'c4'));
  });

  test('keys map to positions and never collide with game indices', () {
    final v = line(['Nf6', 'Bg5']);
    expect(Variation.isKey(-1), isFalse);
    expect(Variation.isKey(0), isFalse);
    expect(Variation.isKey(Variation.keyOf(0)), isTrue);
    expect(v.fenAtKey(Variation.keyOf(0)), 'fen-Nf6');
    expect(v.fenAtKey(Variation.keyOf(1)), 'fen-Bg5');
    expect(v.fenAtKey(Variation.keyOf(2)), isNull);
  });

  test('clear returns to an empty line', () {
    final v = line(['Nf6'])..clear();
    expect(v.isEmpty, isTrue);
    expect(v.fenAtKey(Variation.keyOf(0)), isNull);
  });
}
