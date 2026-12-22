import 'dart:math' as math;

import 'style_features.dart';

/// The five playstyles, keys match the localization keys `style_<key>`.
enum PlayStyle { aggressive, positional, defensive, universal, endgame }

class GmProfile {
  final String name;
  final String country;
  final PlayStyle style;

  /// Gaussian-normalized vectors, one per game chunk.
  final List<List<double>> normalized;

  const GmProfile(this.name, this.country, this.style, this.normalized);
}

class GmMatch {
  final GmProfile gm;

  /// Cosine similarity in percent (0-100).
  final double similarity;

  /// The grandmaster's features as percentiles (0-1), from the group of
  /// games that matched best. Empty when unknown.
  final List<double> percentiles;

  const GmMatch(this.gm, this.similarity, [this.percentiles = const []]);
}

class StyleResult {
  final StyleFeatures features;

  /// Each feature as a percentile (0-1) of the grandmaster pool.
  final List<double> percentiles;
  final PlayStyle style;
  final List<GmMatch> matches;

  /// Fewer games than [StyleMatcher.minGames]: shown, but flagged.
  final bool lowConfidence;

  const StyleResult({
    required this.features,
    required this.percentiles,
    required this.style,
    required this.matches,
    required this.lowConfidence,
  });
}

/// Places a player's style vector among the grandmaster profiles bundled in
/// `assets/dna/gm_classical.json` (built by `tool/build_gm_profiles.dart`).
class StyleMatcher {
  static const int minGames = 30;

  /// Per feature, the sorted grandmaster values (the quantile table of a
  /// QuantileTransformer fitted with n_quantiles = number of rows).
  final List<List<double>> _quantiles;
  final List<GmProfile> gms;

  /// The tables of [normalize], built once instead of on every call: the
  /// reference levels, and both lists negated and reversed.
  late final List<List<double>> _refs = [
    for (final q in _quantiles)
      [for (int i = 0; i < q.length; i++) i / (q.length - 1)]
  ];
  late final List<List<double>> _backQuantiles = [
    for (final q in _quantiles) [for (final v in q.reversed) -v]
  ];
  late final List<List<double>> _backRefs = [
    for (final r in _refs) [for (final v in r.reversed) -v]
  ];

  StyleMatcher._(this._quantiles, this.gms);

  factory StyleMatcher.fromJson(Map<String, dynamic> json) {
    final quantiles = [
      for (final col in json['quantiles'] as List)
        [for (final v in col as List) (v as num).toDouble()]
    ];
    final partial = StyleMatcher._(quantiles, const []);
    final gms = [
      for (final g in json['gms'] as List)
        GmProfile(
          g['name'],
          g['country'] ?? '',
          PlayStyle.values.byName(g['style']),
          [
            for (final v in g['vectors'] as List)
              partial
                  .normalize([for (final x in v as List) (x as num).toDouble()])
          ],
        )
    ];
    return StyleMatcher._(quantiles, gms);
  }

  StyleResult match(StyleFeatures features, {int top = 3}) {
    final normalized = normalize(features.values);
    final best = <GmProfile, double>{};
    final bestVector = <GmProfile, List<double>>{};
    for (final gm in gms) {
      for (final v in gm.normalized) {
        final sim = _cosine(normalized, v);
        if (sim > (best[gm] ?? -2)) {
          best[gm] = sim;
          bestVector[gm] = v;
        }
      }
    }
    final ranked = best.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final percentiles = normalized.map(normalCdf).toList();

    return StyleResult(
      features: features,
      percentiles: percentiles,
      style: classify(percentiles),
      matches: [
        for (final e in ranked.take(top))
          GmMatch(e.key, (e.value * 100).clamp(0.0, 100.0),
              bestVector[e.key]!.map(normalCdf).toList()),
      ],
      lowConfidence: features.gamesAnalyzed < minGames,
    );
  }

  /// sklearn QuantileTransformer(output_distribution='normal').transform.
  List<double> normalize(List<double> raw) {
    const boundsThreshold = 1e-7;
    return [
      for (int j = 0; j < raw.length; j++)
        () {
          final q = _quantiles[j];
          final x = raw[j];
          double p;
          if (x <= q.first) {
            p = 0;
          } else if (x >= q.last) {
            p = 1;
          } else {
            // Average of forward and reversed interpolation, as sklearn does
            // to handle repeated quantile values.
            final forward = _interp(x, q, _refs[j]);
            final backward = -_interp(-x, _backQuantiles[j], _backRefs[j]);
            p = 0.5 * (forward + backward);
          }
          p = p.clamp(boundsThreshold, 1 - boundsThreshold);
          return inverseNormalCdf(p);
        }()
    ];
  }

  /// Weighted score per style over feature percentiles; the formula used to
  /// label the grandmaster data (train_models.py).
  static PlayStyle classify(List<double> f) {
    final scores = {
      PlayStyle.aggressive: f[0] * 1.5 + f[1] * 1.0 + f[6] * 1.0,
      PlayStyle.positional: f[3] * 1.2 + f[7] * 1.2 + f[2] * 1.0 + f[5] * 0.5,
      PlayStyle.defensive: f[2] * 1.8 + (1.0 - f[0]) * 1.2 + (1.0 - f[1]) * 1.0,
      PlayStyle.endgame: f[11] * 1.8 + f[9] * 1.2 + (1.0 - f[6]) * 0.8,
      PlayStyle.universal: 1.15,
    };
    return scores.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  static double _interp(double x, List<double> xp, List<double> fp) {
    if (x <= xp.first) return fp.first;
    if (x >= xp.last) return fp.last;
    int lo = 0, hi = xp.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (xp[mid] <= x) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final span = xp[hi] - xp[lo];
    if (span == 0) return fp[lo];
    return fp[lo] + (x - xp[lo]) * (fp[hi] - fp[lo]) / span;
  }

  static double _cosine(List<double> a, List<double> b) {
    double dot = 0, na = 0, nb = 0;
    for (int i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      na += a[i] * a[i];
      nb += b[i] * b[i];
    }
    if (na == 0 || nb == 0) return 0;
    return dot / (math.sqrt(na) * math.sqrt(nb));
  }
}

/// Standard normal CDF via erf (Abramowitz & Stegun 7.1.26, |err| < 1.5e-7).
double normalCdf(double x) {
  final z = x / math.sqrt2;
  final t = 1 / (1 + 0.3275911 * z.abs());
  final y = 1 -
      (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t -
                      0.284496736) *
                  t +
              0.254829592) *
          t *
          math.exp(-z * z);
  final erf = z >= 0 ? y : -y;
  return 0.5 * (1 + erf);
}

/// Inverse standard normal CDF (Acklam's algorithm, rel. error < 1.2e-9).
double inverseNormalCdf(double p) {
  const a = [
    -3.969683028665376e+01,
    2.209460984245205e+02,
    -2.759285104469687e+02,
    1.383577518672690e+02,
    -3.066479806614716e+01,
    2.506628277459239e+00
  ];
  const b = [
    -5.447609879822406e+01,
    1.615858368580409e+02,
    -1.556989798598866e+02,
    6.680131188771972e+01,
    -1.328068155288572e+01
  ];
  const c = [
    -7.784894002430293e-03,
    -3.223964580411365e-01,
    -2.400758277161838e+00,
    -2.549732539343734e+00,
    4.374664141464968e+00,
    2.938163982698783e+00
  ];
  const d = [
    7.784695709041462e-03,
    3.224671290700398e-01,
    2.445134137142996e+00,
    3.754408661907416e+00
  ];
  const low = 0.02425;
  if (p < low) {
    final q = math.sqrt(-2 * math.log(p));
    return (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q +
            c[5]) /
        ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
  }
  if (p > 1 - low) {
    final q = math.sqrt(-2 * math.log(1 - p));
    return -(((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q +
            c[5]) /
        ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
  }
  final q = p - 0.5;
  final r = q * q;
  return (((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) *
      q /
      (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1);
}
