/// Grafiğe beslenecek veriyi tutar ve normalize eder.
class PieceStrengthData {
  final Map<String, double> rawPlayerValues; // Normalized values (39 sum)
  final Map<String, double>
      absolutePlayerValues; // Absolute values (No sum limit)

  // Standart Değerler (Sabitler)
  static const Map<String, double> standardValues = {
    'p': 1.0,
    'n': 3.0,
    'b': 3.0,
    'r': 5.0,
    'q': 9.0
  };

  // Eksen Sırası (Grafikte saat yönünde)
  static const List<String> axisOrder = ['p', 'n', 'b', 'r', 'q'];

  /// Evaluated moves behind each value; empty for data saved before samples
  /// were tracked.
  final Map<String, int> sampleCounts;

  /// Must match ChessValueCalculator.minSamples.
  static const int minSamples = 30;

  PieceStrengthData(this.rawPlayerValues,
      [Map<String, double>? absoluteValues, Map<String, int>? sampleCounts])
      : absolutePlayerValues = absoluteValues ?? Map.from(rawPlayerValues),
        sampleCounts = sampleCounts ?? const {};

  /// True when the value for [piece] rests on too few evaluated moves and is
  /// just the standard value.
  bool isLowSample(String piece) =>
      sampleCounts.isNotEmpty && (sampleCounts[piece] ?? 0) < minSamples;

  Map<String, dynamic> toJson() => {
        'raw': rawPlayerValues,
        'absolute': absolutePlayerValues,
        'samples': sampleCounts,
      };

  factory PieceStrengthData.fromJson(Map<String, dynamic> json) {
    // Handle legacy format (where json was directly the map)
    if (!json.containsKey('raw') && !json.containsKey('absolute')) {
      // Legacy fallout
      final Map<String, double> values = {};
      json.forEach((key, value) {
        if (value is num) values[key] = value.toDouble();
      });
      return PieceStrengthData(values, values);
    }

    // New format
    final Map<String, double> raw = {};
    if (json['raw'] != null) {
      (json['raw'] as Map)
          .forEach((k, v) => raw[k.toString()] = (v as num).toDouble());
    }

    final Map<String, double> abs = {};
    if (json['absolute'] != null) {
      (json['absolute'] as Map)
          .forEach((k, v) => abs[k.toString()] = (v as num).toDouble());
    }

    final Map<String, int> samples = {};
    if (json['samples'] != null) {
      (json['samples'] as Map)
          .forEach((k, v) => samples[k.toString()] = (v as num).toInt());
    }

    return PieceStrengthData(raw, abs, samples);
  }

  /// How much better or worse [piece] is played, in percent: against the
  /// player's own average, or with [absolute] against a typical club player.
  double deviation(String piece, {bool absolute = false}) {
    final values = absolute ? absolutePlayerValues : rawPlayerValues;
    final base = standardValues[piece]!;
    return ((values[piece] ?? base) / base - 1) * 100;
  }

  /// The radar's scale: the reference (0% deviation) sits on the middle
  /// ring, and [chartSpan] percent above or below it reaches the edge or the
  /// centre. Differences between pieces are a few percent, so plotting the
  /// values themselves would draw every player as the same regular pentagon.
  static const double chartReference = 50;

  static double chartSpan({required bool absolute}) => absolute ? 20 : 6;

  /// Radar values (0-100) in [axisOrder].
  List<double> chartValues({required bool absolute}) => [
        for (final piece in axisOrder)
          chartValueOf(deviation(piece, absolute: absolute), absolute: absolute)
      ];

  static double chartValueOf(double deviation, {required bool absolute}) =>
      (chartReference + deviation / chartSpan(absolute: absolute) * 45)
          .clamp(4.0, 100.0);

  /// Inverse of [chartValueOf], for showing a touched point.
  static double deviationOfChartValue(double value, {required bool absolute}) =>
      (value - chartReference) / 45 * chartSpan(absolute: absolute);
}
