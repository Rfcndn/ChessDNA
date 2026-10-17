class PieceStatDetail {
  final String pieceType; // p, n, b, r, q, k
  int moveCount = 0;
  int captureCount = 0; // Gladiator: How many enemies this piece captured
  int victimCount = 0; // Victim: How many times this piece was captured
  int checkmateCount = 0; // Assassin: How many times this piece delivered mate
  Map<String, int> topMoves =
      {}; // Track frequency of specific moves (e.g. "e4": 50)
  List<int> heatmap =
      List.filled(64, 0); // Heatmap: Frequency of occupation (0-63)

  PieceStatDetail(this.pieceType);

  Map<String, dynamic> toJson() => {
        'pieceType': pieceType,
        'moveCount': moveCount,
        'captureCount': captureCount,
        'victimCount': victimCount,
        'checkmateCount': checkmateCount,
        'topMoves': topMoves,
        'heatmap': heatmap,
      };

  factory PieceStatDetail.fromJson(Map<String, dynamic> json) {
    var s = PieceStatDetail(json['pieceType']);
    s.moveCount = json['moveCount'] ?? 0;
    s.captureCount = json['captureCount'] ?? 0;
    s.victimCount = json['victimCount'] ?? 0;
    s.checkmateCount = json['checkmateCount'] ?? 0;
    if (json['topMoves'] != null) {
      s.topMoves = Map<String, int>.from(json['topMoves']);
    }
    if (json['heatmap'] != null) {
      s.heatmap = List<int>.from(json['heatmap']);
    }
    return s;
  }
}

class AnalysisStats {
  final Map<String, PieceStatDetail> pieceStats;
  final Map<String, PieceStatDetail>
      enemyStats; // Track enemy pieces that mated us

  // Game End Stats
  int winsByFlag = 0; // Timeout win
  int lossesByFlag = 0; // Timeout loss
  int winsByResign = 0; // Resignation win
  int lossesByResign = 0; // Resignation loss

  // New Stats
  int comebackWins = 0; // Won after being down -2.0 or worse
  Map<String, int> openingStats = {}; // Frequency of openings

  AnalysisStats({
    required this.pieceStats,
    required this.enemyStats,
    this.winsByFlag = 0,
    this.lossesByFlag = 0,
    this.winsByResign = 0,
    this.lossesByResign = 0,
    this.comebackWins = 0,
    Map<String, int>? openingStats,
  }) : openingStats = openingStats ?? {};

  factory AnalysisStats.empty() {
    return AnalysisStats(
      pieceStats: {
        'p': PieceStatDetail('p'),
        'n': PieceStatDetail('n'),
        'b': PieceStatDetail('b'),
        'r': PieceStatDetail('r'),
        'q': PieceStatDetail('q'),
        'k': PieceStatDetail('k'),
      },
      enemyStats: {
        'p': PieceStatDetail('p'),
        'n': PieceStatDetail('n'),
        'b': PieceStatDetail('b'),
        'r': PieceStatDetail('r'),
        'q': PieceStatDetail('q'),
        'k': PieceStatDetail('k'),
      },
    );
  }

  // Helpers to get Top Performers

  // Standard Piece Counts for Normalization
  static const Map<String, int> normFactors = {
    'p': 8,
    'n': 2,
    'b': 2,
    'r': 2,
    'q': 1,
    'k': 1,
  };

  // Gladiator: Max captures (Normalized)
  PieceStatDetail get gladiator {
    return _getTopNormalized(pieceStats, (s) => s.captureCount);
  }

  // Victim: Max victim count (Normalized)
  PieceStatDetail get victim {
    return _getTopNormalized(pieceStats, (s) => s.victimCount);
  }

  // Marathoner: Max moves (Normalized)
  PieceStatDetail get marathoner {
    return _getTopNormalized(pieceStats, (s) => s.moveCount);
  }

  // Assassin: Max mates (Raw count, No Normalization)
  // King cannot checkmate (technically), so exclude it.
  PieceStatDetail get assassin {
    return _getTopNormalized(pieceStats, (s) => s.checkmateCount,
        excludeKing: true, normalize: false);
  }

  // Enemy: Which enemy piece mated us the most? (Raw count, No Normalization)
  PieceStatDetail get enemy {
    return _getTopNormalized(enemyStats, (s) => s.checkmateCount,
        excludeKing: true, normalize: false);
  }

  // Global Top Move: The single most played move across all pieces
  MapEntry<String, int> get mostFrequentMove {
    String bestMove = "-";
    int maxCount = 0;

    for (var stat in pieceStats.values) {
      if (stat.topMoves.isNotEmpty) {
        // Find top move for this piece
        var sorted = stat.topMoves.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        var top = sorted.first;

        // Check if it beats the global max
        // Note: Moves are unique to pieces (e.g. 'e4' is pawn, 'Nf3' is knight)
        // so we don't need to sum them up across pieces usually.
        // Even if we did, keeping it simple for now: Which PIECE's top move is the most frequent?
        // Wait, the user wants "Total most played move".
        // Since SAN is unique per piece type (except maybe captures like exd5), mostly unique.
        // Actually, 'd4' is only p. 'Nd4' is n. So we can just compare maxes.
        if (top.value > maxCount) {
          maxCount = top.value;
          bestMove = top.key;
        }
      }
    }
    return MapEntry(bestMove, maxCount);
  }

  PieceStatDetail _getTopNormalized(Map<String, PieceStatDetail> source,
      int Function(PieceStatDetail) selector,
      {bool excludeKing = false, bool normalize = true}) {
    PieceStatDetail? best;
    double maxVal = -1.0;

    source.forEach((key, stat) {
      if (excludeKing && key == 'k') return;

      final int raw = selector(stat);
      double normalized;

      if (normalize) {
        final int divisor = normFactors[key] ?? 1;
        normalized = raw / divisor;
      } else {
        normalized = raw.toDouble();
      }

      // > check handles tie-breaking by order, could be improved but sufficient.
      if (normalized > maxVal) {
        maxVal = normalized;
        best = stat;
      }
    });
    return best ?? PieceStatDetail('p');
  }

  Map<String, dynamic> toJson() {
    return {
      'pieceStats':
          pieceStats.map((key, value) => MapEntry(key, value.toJson())),
      'enemyStats':
          enemyStats.map((key, value) => MapEntry(key, value.toJson())),
      'winsByFlag': winsByFlag,
      'lossesByFlag': lossesByFlag,
      'winsByResign': winsByResign,
      'lossesByResign': lossesByResign,
      'comebackWins': comebackWins,
      'openingStats': openingStats,
    };
  }

  factory AnalysisStats.fromJson(Map<String, dynamic> json) {
    Map<String, PieceStatDetail> pieceMap = {};
    if (json['pieceStats'] != null) {
      json['pieceStats'].forEach((key, value) {
        pieceMap[key] = PieceStatDetail.fromJson(value);
      });
    }

    Map<String, PieceStatDetail> enemyMap = {};
    if (json['enemyStats'] != null) {
      json['enemyStats'].forEach((key, value) {
        enemyMap[key] = PieceStatDetail.fromJson(value);
      });
    } else {
      // Fallback for old data
      enemyMap = {
        'p': PieceStatDetail('p'),
        'n': PieceStatDetail('n'),
        'b': PieceStatDetail('b'),
        'r': PieceStatDetail('r'),
        'q': PieceStatDetail('q'),
        'k': PieceStatDetail('k'),
      };
    }

    return AnalysisStats(
      pieceStats: pieceMap,
      enemyStats: enemyMap,
      winsByFlag: json['winsByFlag'] ?? 0,
      lossesByFlag: json['lossesByFlag'] ?? 0,
      winsByResign: json['winsByResign'] ?? 0,
      lossesByResign: json['lossesByResign'] ?? 0,
      comebackWins: json['comebackWins'] ?? 0,
      openingStats: json['openingStats'] != null
          ? Map<String, int>.from(json['openingStats'])
          : {},
    );
  }
}

class CoachInsight {
  final String pieceType;

  /// Localization key of the advice text (resolved in the UI).
  final String messageKey;
  final String puzzleTheme;

  CoachInsight({
    required this.pieceType,
    required this.messageKey,
    required this.puzzleTheme,
  });

  Map<String, dynamic> toJson() => {
        'pieceType': pieceType,
        'messageKey': messageKey,
        'puzzleTheme': puzzleTheme,
      };

  factory CoachInsight.fromJson(Map<String, dynamic> json) => CoachInsight(
        pieceType: json['pieceType'],
        messageKey: json['messageKey'],
        puzzleTheme: json['puzzleTheme'],
      );
}

class CalculationResult {
  /// Values relative to the player's own average (radar "relative" mode).
  final Map<String, double> strengthValues;

  /// Values against a fixed reference accuracy (radar "absolute" mode).
  final Map<String, double> absoluteValues;
  final AnalysisStats stats;
  final CoachInsight? coachInsight;

  /// Evaluated moves per piece type; pieces below the minimum keep their
  /// standard value.
  final Map<String, int> sampleCounts;

  /// Average Lichess-style move accuracy, null without engine evaluations.
  final double? overallAccuracy;

  /// Games whose move list could not be fully replayed.
  final int partialGames;

  CalculationResult(this.strengthValues, this.absoluteValues, this.stats,
      {this.coachInsight,
      this.sampleCounts = const {},
      this.overallAccuracy,
      this.partialGames = 0});
}
