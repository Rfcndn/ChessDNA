import 'piece_strength_data.dart';
import 'analysis_stats.dart';

class PlayerData {
  final String username;
  final PieceStrengthData strengthData;
  final DateTime timestamp;
  final int gameCount;
  final String? displayName;
  final AnalysisStats? stats;

  /// Version of the analysis that produced this data. Saved results from
  /// an older version are recomputed instead of reused: version 2 keeps
  /// four decimals of piece strength and rotates the heatmap for black,
  /// version 3 measures pieces in accuracy points and stores the rating.
  static const int currentVersion = 3;
  final int version;

  String get name => displayName ?? "$username ($gameCount)";

  PlayerData({
    required this.username,
    required this.strengthData,
    DateTime? timestamp,
    this.gameCount = 100,
    this.displayName,
    this.stats,
    this.version = currentVersion,
  }) : timestamp = timestamp ?? DateTime.now();

  Map<String, dynamic> toJson() {
    return {
      'username': username,
      'strengthData': strengthData.toJson(),
      'timestamp': timestamp.toIso8601String(),
      'gameCount': gameCount,
      'displayName': displayName,
      'stats': stats?.toJson(),
      'version': version,
    };
  }

  factory PlayerData.fromJson(Map<String, dynamic> json) {
    return PlayerData(
      username: json['username'],
      strengthData: PieceStrengthData.fromJson(json['strengthData']),
      timestamp: DateTime.parse(json['timestamp']),
      gameCount: json['gameCount'] ?? 100,
      displayName: json['displayName'],
      version: json['version'] ?? 1,
      stats:
          json['stats'] != null ? AnalysisStats.fromJson(json['stats']) : null,
    );
  }
}
