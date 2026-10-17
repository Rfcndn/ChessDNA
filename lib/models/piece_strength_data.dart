import 'dart:math' as math;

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
  // Eksen Başlıkları (Ekranda görünecek)
  static const List<String> axisTitles = [
    'Piyon',
    'At',
    'Fil',
    'Kale',
    'Vezir'
  ];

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

  /// Standart değerler için normalize edilmiş liste (Hepsi 100 döner)
  List<double> get normalizedStandardValues {
    return List.filled(axisOrder.length, 100.0);
  }

  /// Oyuncu değerleri için normalize edilmiş liste (Hassasiyet Artırılmış)
  /// Farkları abartarak grafikte daha net görünmesini sağlar.
  List<double> get normalizedPlayerValues {
    return axisOrder.map((pieceKey) {
      final playerVal = rawPlayerValues[pieceKey] ?? standardValues[pieceKey]!;
      final stdVal = standardValues[pieceKey]!;

      // 1. Gerçek sapmayı bul (Örn: 3.15 / 3.0 = 1.05 -> %5 artış)
      double ratio = playerVal / stdVal;
      double diff = ratio - 1.0;

      // 2. Farkı abart: %1'lik fark grafikte %4 gibi gözüksün.
      double amplifiedDiff = diff * 4.0;

      // 3. Yeni değeri oluştur (Baz 100), negatife düşmesin.
      return math.max(10.0, 100.0 + (amplifiedDiff * 100.0));
    }).toList();
  }

  /// Absolute values prepared for radar chart (Base 100).
  /// Unlike normalizedPlayerValues, this has no amplification and no sum limit.
  /// It shows the raw strength ratio.
  List<double> get absoluteChartValues {
    return axisOrder.map((pieceKey) {
      final playerVal =
          absolutePlayerValues[pieceKey] ?? standardValues[pieceKey]!;
      final stdVal = standardValues[pieceKey]!;

      // Calculate ratio (e.g., 1.05 / 1.0 = 1.05)
      double ratio = playerVal / stdVal;

      // Convert to Base 100 (e.g., 105.0)
      return ratio * 100.0;
    }).toList();
  }

  /// Grafiğin maksimum sınırını belirlemek için.
  /// Eğer oyuncu %150'ye çıktıysa grafik 150'ye kadar büyümeli.
  double get maxChartValue {
    final maxVal = normalizedPlayerValues
        .reduce((curr, next) => curr > next ? curr : next);
    // En az 120 olsun, daha yüksekse onu al ve biraz pay bırak (+10)
    return (maxVal > 120.0 ? maxVal + 10.0 : 120.0);
  }
}
