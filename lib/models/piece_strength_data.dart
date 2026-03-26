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

  PieceStrengthData(this.rawPlayerValues, [Map<String, double>? absoluteValues])
      : absolutePlayerValues = absoluteValues ?? Map.from(rawPlayerValues);

  Map<String, dynamic> toJson() => {
        'raw': rawPlayerValues,
        'absolute': absolutePlayerValues,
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

    return PieceStrengthData(raw, abs);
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

      // 2. Farkı abart (Amplify Factor: 12x)
      // %1'lik fark grafikte %12 gibi gözüksün (Ultra yüksek hassasiyet)
      double amplifiedDiff = diff * 12.0;

      // 3. Yeni değeri oluştur (Baz 100)
      return 100.0 + (amplifiedDiff * 100.0);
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
