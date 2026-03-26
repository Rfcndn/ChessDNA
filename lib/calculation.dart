import 'package:chess/chess.dart' as chess_lib;
import 'models/analysis_stats.dart';

class ChessCalculation {
  /// Ham Lichess oyun verilerini işleyip analiz için anlamlı hale getirir.
  List<Map<String, dynamic>> processGames(
      List<Map<String, dynamic>> rawGames, String targetUser) {
    final List<Map<String, dynamic>> processedGames = [];

    for (final game in rawGames) {
      // Analiz olsun veya olmasın, oyun verisini al
      final processed = _extractCrucialMetrics(game, targetUser);
      if (processed != null) {
        processedGames.add(processed);
      }
    }

    if (processedGames.isEmpty) {
      throw Exception("Hiçbir oyun verisi işlenemedi.");
    }

    return processedGames;
  }

  /// Algoritman için gerekli olan verileri ayıklar ve temizler.
  Map<String, dynamic>? _extractCrucialMetrics(
      Map<String, dynamic> game, String targetUser) {
    try {
      final whitePlayer = game['players']['white']['user']['name'] ?? 'Anon';
      final isWhite = whitePlayer.toLowerCase() == targetUser.toLowerCase();
      final myColor = isWhite ? 'white' : 'black';
      final winner = game['winner'];
      bool didWin = winner == myColor;
      final moves = game['moves'] ?? "";
      final analysis = game['analysis'];

      List<int> myAcplList = [];
      int? minPlayerEval;

      if (analysis != null && analysis is List) {
        int prevEval = 15;

        for (int i = 0; i < analysis.length; i++) {
          final node = analysis[i];
          if (node == null) continue;

          // 1. Eval Handling
          int currentEval = prevEval;
          if (node['eval'] != null) {
            currentEval = node['eval'];
          } else if (node['mate'] != null) {
            int mateVal = node['mate'];
            currentEval = mateVal > 0 ? 9999 : -9999;
          }

          // 2. Move Ownership
          bool isWhiteMoved = (i % 2 == 0);
          bool isMyMove =
              (isWhite && isWhiteMoved) || (!isWhite && !isWhiteMoved);

          // 3. ACPL Calculation
          int moveAcpl = 0;
          if (node['acpl'] != null) {
            moveAcpl = node['acpl'];
          } else {
            if (isWhiteMoved) {
              int diff = prevEval - currentEval;
              moveAcpl = diff > 0 ? diff : 0;
            } else {
              int diff = currentEval - prevEval;
              moveAcpl = diff > 0 ? diff : 0;
            }
          }

          if (moveAcpl > 1000) {
            moveAcpl = 500;
          }

          // 4. Populate List
          if (isMyMove) {
            myAcplList.add(moveAcpl);
            int myPerspectiveEval = isWhite ? currentEval : -currentEval;
            if (minPlayerEval == null || myPerspectiveEval < minPlayerEval) {
              minPlayerEval = myPerspectiveEval;
            }
          }
          prevEval = currentEval;
        }
      }

      return {
        'id': game['id'],
        'isWhite': isWhite,
        'didWin': didWin,
        'moves': moves,
        'acpl': myAcplList,
        'minPlayerEval': minPlayerEval,
        'opening': game['opening']?['name'] ?? 'Unknown',
        'status': game['status'] ?? 'unknown',
      };
    } catch (e) {
      return null;
    }
  }
}

/// A dedicated data structure to hold transient analysis data per piece type.
class _PieceStat {
  int moveCount = 0;
  int totalAcpl = 0;
  int survivalCount = 0;
  final double baseValue;

  _PieceStat(this.baseValue);

  double get averageAcpl => moveCount == 0 ? 0.0 : totalAcpl / moveCount;
}

class ChessValueCalculator {
  // Standard Piece Counts for the "Army Sum" (8P, 2N, 2B, 2R, 1Q)
  static const Map<String, int> _standardArmyCounts = {
    'p': 8,
    'n': 2,
    'b': 2,
    'r': 2,
    'q': 1
  };

  /// The entry point for calculation.
  static CalculationResult calculate(List<Map<String, dynamic>> games) {
    if (games.isEmpty) {
      return CalculationResult(
          _defaultValues(), _defaultValues(), AnalysisStats.empty());
    }

    // 1. Initialize Stats Containers
    final Map<String, _PieceStat> stats = {
      'p': _PieceStat(1.0),
      'n': _PieceStat(3.0),
      'b': _PieceStat(3.0),
      'r': _PieceStat(5.0),
      'q': _PieceStat(9.0),
    };

    final AnalysisStats funStats = AnalysisStats.empty();

    // --- USER FIX: Explicit Initialization ---
    // Ensure all piece types exist in the map to prevent missing keys
    for (var type in ['p', 'n', 'b', 'r', 'q', 'k']) {
      // PieceStatDetail uses positional argument for pieceType
      funStats.pieceStats[type] = PieceStatDetail(type);
    }
    // -----------------------------------------

    int totalWins = 0;

    // 2. Iterate Games
    for (final gameData in games) {
      final String pgn = gameData['moves'] ?? '';
      final List<dynamic> acplRaw = gameData['acpl'] ?? [];
      final List<int> acplList = acplRaw.cast<int>();

      final bool isWhite = gameData['isWhite'] ?? true;
      final bool didWin = gameData['didWin'] ?? false;

      final String opening = gameData['opening'];
      if (opening.isNotEmpty && opening != 'Unknown') {
        funStats.openingStats[opening] =
            (funStats.openingStats[opening] ?? 0) + 1;
      }

      final int? minEval = gameData['minPlayerEval'];
      if (didWin && minEval != null && minEval < -200) {
        funStats.comebackWins++;
      }

      if (didWin) totalWins++;

      final chess = chess_lib.Chess();

      // --- USER'S EXACT CLEANING LOGIC ---
      final movesList = pgn
          .replaceAll(RegExp(r'\d+\.'), '')
          .replaceAll(RegExp(r'\{[^}]*\}'), '') // Keeping safety for comments
          .split(RegExp(r'\s+'))
          .where((m) => m.isNotEmpty)
          .toList();

      int playerMoveIndex = 0;

      for (final moveSan in movesList) {
        final turn = chess.turn;
        final bool isPlayerMove =
            (turn == (isWhite ? chess_lib.Color.WHITE : chess_lib.Color.BLACK));

        Map<String, int>? myPiecesBefore;
        if (!isPlayerMove) {
          myPiecesBefore = _countPieces(chess.board,
              isWhite ? chess_lib.Color.WHITE : chess_lib.Color.BLACK);
        }

        try {
          if (chess.move(moveSan)) {
            // Move successful

            // --- USER'S EXACT PIECE TYPE LOGIC ---
            String pieceType = 'p';
            String cleanSan = moveSan.replaceAll('+', '').replaceAll('#', '');
            if (cleanSan.startsWith('N')) {
              pieceType = 'n';
            } else if (cleanSan.startsWith('B')) {
              pieceType = 'b';
            } else if (cleanSan.startsWith('R')) {
              pieceType = 'r';
            } else if (cleanSan.startsWith('Q')) {
              pieceType = 'q';
            } else if (cleanSan.startsWith('K') || cleanSan.startsWith('O')) {
              pieceType = 'k';
            } else {
              pieceType = 'p';
            }

            bool isCapture = moveSan.contains('x');
            bool isCheckmate = chess.in_checkmate;

            if (isPlayerMove) {
              // --- IT IS MY MOVE ---

              // 1. Update Stats for the Moving Piece
              if (funStats.pieceStats.containsKey(pieceType)) {
                var ps = funStats.pieceStats[pieceType]!;

                // Move Count
                ps.moveCount++;

                // Top Moves
                ps.topMoves[cleanSan] = (ps.topMoves[cleanSan] ?? 0) + 1;

                // Captures
                if (isCapture) ps.captureCount++;

                // Mates
                if (isCheckmate) ps.checkmateCount++;
              }

              // 2. Heatmap: Update square frequency based on TIME SPENT (Occupation)
              List<dynamic> currentBoard = chess.board;
              for (int i = 0; i < currentBoard.length; i++) {
                // Check if 0x88 board
                if (currentBoard.length == 128 && (i & 0x88) != 0) continue;

                final piece = currentBoard[i];
                if (piece != null &&
                    piece.color ==
                        (isWhite
                            ? chess_lib.Color.WHITE
                            : chess_lib.Color.BLACK)) {
                  String pType = piece.type.name.toLowerCase();
                  if (pType.contains('knight')) {
                    pType = 'n';
                  } else if (pType.contains('bishop')) {
                    pType = 'b';
                  } else if (pType.contains('rook')) {
                    pType = 'r';
                  } else if (pType.contains('queen')) {
                    pType = 'q';
                  } else if (pType.contains('pawn')) {
                    pType = 'p';
                  } else if (pType.contains('king')) {
                    pType = 'k';
                  } else {
                    pType = pType.substring(0, 1);
                  }

                  if (funStats.pieceStats.containsKey(pType)) {
                    int heatmapIdx = -1;
                    if (currentBoard.length == 128) {
                      int r = i >> 4;
                      int f = i & 15;
                      heatmapIdx = (7 - r) * 8 + f;
                    } else {
                      int r = i ~/ 8;
                      int f = i % 8;
                      heatmapIdx = (7 - r) * 8 + f;
                    }

                    if (heatmapIdx >= 0 && heatmapIdx < 64) {
                      funStats.pieceStats[pType]!.heatmap[heatmapIdx]++;
                    }
                  }
                }
              }

              // ACPL Tracking (Şah hariç)
              if (pieceType != 'k' && playerMoveIndex < acplList.length) {
                final int moveAcpl = acplList[playerMoveIndex];
                if (stats.containsKey(pieceType)) {
                  stats[pieceType]!.moveCount++;
                  stats[pieceType]!.totalAcpl += moveAcpl;
                }
              }
              playerMoveIndex++;
            } else {
              // --- RAKİP HAMLESİ ---

              // 1. Victim (Kurban) Analizi
              if (isCapture && myPiecesBefore != null) {
                final myPiecesAfter = _countPieces(chess.board,
                    isWhite ? chess_lib.Color.WHITE : chess_lib.Color.BLACK);

                myPiecesBefore.forEach((type, count) {
                  int after = myPiecesAfter[type] ?? 0;
                  if (after < count) {
                    if (funStats.pieceStats.containsKey(type)) {
                      funStats.pieceStats[type]!.victimCount += (count - after);
                    }
                  }
                });
              }

              // 2. Enemy Checkmate
              if (isCheckmate) {
                if (funStats.enemyStats.containsKey(pieceType)) {
                  funStats.enemyStats[pieceType]!.checkmateCount++;
                }
              }
            }
          }
        } catch (e) {
          // Ignore
        }
      }

      // Oyun Sonu İstatistikleri
      final String status = gameData['status'] ?? '';
      if (status == 'outoftime') {
        didWin ? funStats.winsByFlag++ : funStats.lossesByFlag++;
      }
      if (status == 'resign') {
        didWin ? funStats.winsByResign++ : funStats.lossesByResign++;
      }

      if (didWin) {
        final board = chess.board;
        for (final piece in board) {
          if (piece != null &&
              piece.color ==
                  (isWhite ? chess_lib.Color.WHITE : chess_lib.Color.BLACK)) {
            String type = piece.type.name.toLowerCase();
            if (type.contains('knight')) {
              type = 'n';
            } else if (type.contains('bishop')) {
              type = 'b';
            } else if (type.contains('rook')) {
              type = 'r';
            } else if (type.contains('queen')) {
              type = 'q';
            } else if (type.contains('pawn')) {
              type = 'p';
            } else if (type.contains('king')) {
              type = 'k';
            } else {
              type = type.substring(0, 1);
            }

            if (stats.containsKey(type)) stats[type]!.survivalCount++;
          }
        }
      }
    }

    // ---------------------------------------------------------
    // 3. GÜÇ HESAPLAMA (MUTLAK DEĞERLENDİRME - NET PUAN)
    // ---------------------------------------------------------
    Map<String, double> absoluteValues = {};
    const double benchmarkAcpl = 60.0;

    stats.forEach((key, stat) {
      double totalMultiplier = 1.0;

      // Sensitivity
      double sensitivity;
      if (key == 'q') {
        sensitivity = 1.5;
      } else if (key == 'p') {
        sensitivity = 0.5;
      } else {
        sensitivity = 1.0;
      }

      if (stat.moveCount > 0) {
        double diff = benchmarkAcpl - stat.averageAcpl;
        double acplFactor = (diff / 100.0) * sensitivity;
        totalMultiplier += acplFactor;
      }

      if (totalWins > 0) {
        double rate =
            stat.survivalCount / (_standardArmyCounts[key]! * totalWins);
        double survivalWeight = 0.3 * sensitivity;
        double survivalFactor = (rate - 0.5) * survivalWeight;
        totalMultiplier += survivalFactor;
      }

      double minClamp, maxClamp;
      if (key == 'p') {
        minClamp = 0.6;
        maxClamp = 1.4;
      } else if (key == 'q') {
        minClamp = 0.4;
        maxClamp = 2.2;
      } else {
        minClamp = 0.5;
        maxClamp = 1.8;
      }

      totalMultiplier = totalMultiplier.clamp(minClamp, maxClamp);

      double finalVal = stat.baseValue * totalMultiplier;
      absoluteValues[key] = double.parse(finalVal.toStringAsFixed(2));
    });

    double currentArmySum = (absoluteValues['p']! * 8) +
        (absoluteValues['n']! * 2) +
        (absoluteValues['b']! * 2) +
        (absoluteValues['r']! * 2) +
        (absoluteValues['q']! * 1);

    Map<String, double> relativeValues = {};
    if (currentArmySum > 0) {
      double normalizationFactor = 39.0 / currentArmySum;
      relativeValues = absoluteValues.map((key, val) {
        double finalVal = val * normalizationFactor;
        return MapEntry(key, double.parse(finalVal.toStringAsFixed(2)));
      });
    } else {
      relativeValues = _defaultValues();
    }

    // 4. GENERATE AI COACH INSIGHT
    String weakestPiece = 'p';
    double minStrength = 999.0;
    relativeValues.forEach((key, val) {
      if (val < minStrength) {
        minStrength = val;
        weakestPiece = key;
      }
    });

    final Map<String, String> themes = {
      'p': 'pawnEndgame',
      'n': 'knightEndgame',
      'b': 'bishopEndgame',
      'r': 'rookEndgame',
      'q': 'queenEndgame'
    };

    final Map<String, String> messages = {
      'p':
          'Piyon yapılarını geliştirmeli ve oyun sonunda piyonlarını daha verimli kullanmalısın.',
      'n':
          'Atlarını daha aktif kullanmayı ve çatallardan kaçınmayı deneyebilirsin.',
      'b':
          'Fillerini uzun menzilli silahlara dönüştürmek için çaprazları açık tutmaya çalış.',
      'r':
          'Kalelerini açık hatlara yerleştirmek oyun gücünü ciddi oranda artıracaktır.',
      'q':
          'Vezirini oyun dışı bırakmamaya ve erken kurban etmemeye dikkat etmelisin.'
    };

    final coachInsight = CoachInsight(
      pieceType: weakestPiece,
      message: messages[weakestPiece] ?? "Harika gidiyorsun!",
      puzzleTheme: themes[weakestPiece] ?? "mixed",
    );

    return CalculationResult(relativeValues, absoluteValues, funStats,
        coachInsight: coachInsight);
  }

  static Map<String, double> _defaultValues() {
    return {'p': 1.0, 'n': 3.0, 'b': 3.0, 'r': 5.0, 'q': 9.0};
  }

  static Map<String, int> _countPieces(
      List<dynamic> board, chess_lib.Color color) {
    final Map<String, int> counts = {
      'p': 0,
      'n': 0,
      'b': 0,
      'r': 0,
      'q': 0,
      'k': 0
    };
    for (final piece in board) {
      if (piece != null && piece.color == color) {
        String type = piece.type.name.toLowerCase();
        if (type.contains('knight')) {
          type = 'n';
        } else if (type.contains('bishop')) {
          type = 'b';
        } else if (type.contains('rook')) {
          type = 'r';
        } else if (type.contains('queen')) {
          type = 'q';
        } else if (type.contains('pawn')) {
          type = 'p';
        } else if (type.contains('king')) {
          type = 'k';
        } else {
          type = type.substring(0, 1);
        }

        if (counts.containsKey(type)) {
          counts[type] = (counts[type] ?? 0) + 1;
        }
      }
    }
    return counts;
  }
}
