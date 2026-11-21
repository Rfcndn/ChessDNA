/// A side line the user plays on the board from a position of a replayed
/// game. The game's own moves are never changed; the variation is a separate
/// list of moves with a cursor that can step back and forth through it.
class Variation {
  /// Keys for variation positions in maps that are otherwise indexed by the
  /// game's move index (-1 = start position, 0.. = after that move).
  static const int firstKey = -100;

  /// Map key of the position after the variation's move [index].
  static int keyOf(int index) => firstKey - index;

  /// True when [key] refers to a variation position.
  static bool isKey(int key) => key <= firstKey;

  final List<String> _fens = [];
  final List<String> _sans = [];
  final List<(String, String)> _squares = [];
  int _cursor = 0;

  /// Moves in the line, in order (SAN).
  List<String> get sans => List.unmodifiable(_sans);

  int get length => _sans.length;

  /// How many of the line's moves are currently on the board (0..length).
  int get cursor => _cursor;

  bool get isEmpty => _sans.isEmpty;

  /// True while the board shows a position of the variation rather than a
  /// position of the game.
  bool get isActive => _cursor > 0;

  bool get canStepForward => _cursor < _sans.length;

  /// Position on the board, or null when the cursor is at the branch point.
  String? get currentFen => _cursor == 0 ? null : _fens[_cursor - 1];

  /// From and to squares of the move that led to the current position.
  (String, String)? get currentSquares =>
      _cursor == 0 ? null : _squares[_cursor - 1];

  String? fenAtKey(int key) {
    final index = firstKey - key;
    return index >= 0 && index < _fens.length ? _fens[index] : null;
  }

  /// Plays a move at the cursor. Moves after the cursor are replaced, as in
  /// any analysis board. Returns the index of the first position that
  /// changed, so cached results from there on can be dropped.
  int add({
    required String fen,
    required String san,
    required (String, String) squares,
  }) {
    final from = _cursor;
    _fens.removeRange(from, _fens.length);
    _sans.removeRange(from, _sans.length);
    _squares.removeRange(from, _squares.length);
    _fens.add(fen);
    _sans.add(san);
    _squares.add(squares);
    _cursor = _sans.length;
    return from;
  }

  void stepBack() {
    if (_cursor > 0) _cursor--;
  }

  void stepForward() {
    if (canStepForward) _cursor++;
  }

  /// Shows the position after the line's move [index].
  void goTo(int index) => _cursor = (index + 1).clamp(0, _sans.length);

  void toEnd() => _cursor = _sans.length;

  void clear() {
    _fens.clear();
    _sans.clear();
    _squares.clear();
    _cursor = 0;
  }
}
