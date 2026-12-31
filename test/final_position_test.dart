import 'package:chessdna/models/final_position.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('names the last move of White and of Black', () {
    final white = FinalPosition.of({'moves': 'e4 e5 Qh5 Nc6 Bc4 Nf6 Qxf7#'})!;
    expect(white.move, '4. Qxf7');
    expect((white.from, white.to, white.isMate), ('h5', 'f7', true));

    final black = FinalPosition.of({'moves': 'f3 e5 g4 Qh4#'})!;
    expect(black.move, '2… Qh4');
    expect(black.isMate, isTrue);
  });

  test('starts from the position the game was given', () {
    final position = FinalPosition.of({
      'moves': 'Ra8#',
      'initialFen': '6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 30',
    })!;
    expect(position.move, '30. Ra8');
    expect(position.isMate, isTrue);
  });

  test('is absent without moves or when they do not fit', () {
    expect(FinalPosition.of({}), isNull);
    expect(FinalPosition.of({'moves': 'e4 e5 Ke4'}), isNull);
  });
}
