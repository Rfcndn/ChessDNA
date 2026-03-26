import 'package:flutter_test/flutter_test.dart';
import 'package:my_flutter_app/calculation.dart';
import 'package:my_flutter_app/models/analysis_stats.dart';

void main() {
  test('Calculate processes game properly and updates moveCounts', () {
    // 1. Create dummy data
    // White player: "Hero"
    // Moves: 1. e4 e5 2. Nf3 Nc6
    // ACPL for White: [10, 20] (for e4 and Nf3)

    final Map<String, dynamic> game = {
      'id': 'testgame',
      'isWhite': true, // Player is white
      'didWin': true,
      'moves': '1. e4 e5 2. Nf3 Nc6',
      'acpl': [10, 20], // Corresponds to e4 and Nf3
      'minPlayerEval': 100,
      'opening': 'King\'s Pawn Game',
      'status': 'mate',
    };

    final games = [game];

    // 2. Run calculation
    final CalculationResult result = ChessValueCalculator.calculate(games);

    // 3. Verify stats
    // Pawn (e4) -> 1 move
    // Knight (Nf3) -> 1 move
    // Total moves -> 2

    // Check if stats are populated
    // Note: implementation details are hidden in `strengthValues` calculation logic
    // but we can infer from strength values or direct print if we could see logs.
    // However, the function returns `CalculationResult`.

    // We can't access `stats` map directly from result, as it is internal.
    // But `strengthValues` are derived from stats.
    // 'p' base value 1.0.
    // If moveCount > 0, calculation happens. If moveCount == 0, it stays baseValue * 1.0 (or similar? logic dependent).

    // Wait, let's look at logic:
    // stats['p'].moveCount should be 1.
    // stats['n'].moveCount should be 1.

    // If moveCount is 0, logic:
    // double playerGlobalAvg ...
    // ...
    // if (stat.moveCount > 0) { ... }

    // Providing we can't inspect private vars, how do we verify?
    // We can infer from `strengthValues`.
    // If ACPL is provided, strength value should deviate from base value.

    // Also `funStats.pieceStats['p'].moveCount` IS accessible and public.
    // Let's check `funStats.pieceStats['p'].moveCount`.

    final pStats = result.stats.pieceStats['p'];
    final nStats = result.stats.pieceStats['n'];

    // These should definitely have moveCount >= 1 because they are updated in the loop unconditionally
    // (lines 302-304 in calculation.dart)
    // "1. Marathoner" section updates funStats regardless of ACPL logic.

    expect(pStats?.moveCount, 1, reason: "Pawn should move once");
    expect(nStats?.moveCount, 1, reason: "Knight should move once");

    // But the user complained about `stats.movecount` preventing ACPL calc.
    // This implies the internal `stats` map used for strength calc.
    // This is NOT exposed.
    // However, the BUG is likely in the `if (halfMoveIndex < acplList.length)` block.

    // If that block is skipped, `stats[p].moveCount` remains 0 (in internal map).
    // Consequently, `rawValues` calculation will skip the ACPL adjustment block.
    // `strengthValues['p']` will be exactly `baseValue * 1.0` (unless survival factor applies).

    // Let's check strengthValues.
    // Base 'p' = 1.0
    // If ACPL logic works, it should be adjusted.
    // survivalCount is 1? (didWin=true).

    print("Pawn Strength: ${result.strengthValues['p']}");

    // If logic is broken (index mismatch), let's see what happens.
    // Move 0 (e4): halfMoveIndex=0. acplList[0]=10. Updated.
    // Move 2 (Nf3): halfMoveIndex=2. acplList has length 2. 2 < 2 is FALSE.
    // So Nf3 is SKIPPED.
    // Internal stats['n'].moveCount will be 0.
    // So Knight strength will be default?
  });
}
