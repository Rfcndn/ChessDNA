import 'dart:math' as math;

/// How well a player handles each piece, and how the radar draws it.
class PieceStrengthData {
  /// Accuracy points above or below the player's own average per piece, with
  /// what is typical for that piece already taken out.
  final Map<String, double> deviations;

  /// Evaluated moves behind each value.
  final Map<String, int> sampleCounts;

  /// The player's average rating in the analysed games, null when unknown.
  final double? rating;

  /// Radar axes, clockwise.
  static const List<String> axisOrder = ['p', 'n', 'b', 'r', 'q'];

  /// Fewer evaluated moves than this say next to nothing about a piece.
  static const int minSamples = 30;

  const PieceStrengthData(this.deviations,
      {this.sampleCounts = const {}, this.rating});

  bool isLowSample(String piece) => (sampleCounts[piece] ?? 0) < minSamples;

  Map<String, dynamic> toJson() => {
        'deviations': deviations,
        'samples': sampleCounts,
        'rating': rating,
      };

  /// Data saved by older versions had other units and reads as empty; see
  /// PlayerData.version.
  factory PieceStrengthData.fromJson(Map<String, dynamic> json) =>
      PieceStrengthData(
        {
          for (final e in (json['deviations'] as Map? ?? const {}).entries)
            e.key.toString(): (e.value as num).toDouble()
        },
        sampleCounts: {
          for (final e in (json['samples'] as Map? ?? const {}).entries)
            e.key.toString(): (e.value as num).toInt()
        },
        rating: (json['rating'] as num?)?.toDouble(),
      );

  double deviation(String piece) => deviations[piece] ?? 0;

  /// Rating points that one accuracy point of deviation is drawn as. Move
  /// accuracy says little about level, since everyone meets opponents of
  /// their own strength: the rating carries the level and the pieces only
  /// shift it.
  static const double _ratingPerPoint = 100;

  /// Rating at which the player handles [piece], null without a rating.
  int? level(String piece) => rating == null
      ? null
      : (rating! + deviation(piece) * _ratingPerPoint).round();

  /// The reference ring: the own average, or a rating of [referenceRating].
  static const double chartReference = 50;
  static const int referenceRating = 1500;

  /// Radar values (0-100) in [axisOrder].
  List<double> chartValues({required bool absolute}) => [
        for (final piece in axisOrder)
          absolute
              ? chartValueOfLevel(level(piece) ?? referenceRating)
              : chartValueOfDeviation(deviation(piece))
      ];

  /// Players typically differ by half a point to a point per piece; one point
  /// is two thirds of the way to the edge. Larger values approach the edge.
  static double chartValueOfDeviation(double points) =>
      chartReference + 45 * _tanh(points / 1.2);

  /// 300 is the centre and 2700 the edge.
  static double chartValueOfLevel(num rating) =>
      (chartReference + (rating - referenceRating) / 24).clamp(5.0, 100.0);

  static double _tanh(double x) => 1 - 2 / (math.exp(2 * x) + 1);
}
