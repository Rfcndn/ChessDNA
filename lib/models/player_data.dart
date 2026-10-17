import 'dart:ui';
import 'piece_strength_data.dart';
import 'analysis_stats.dart';

class PlayerData {
  final String username;
  final PieceStrengthData strengthData;
  final Color color;
  final DateTime timestamp;
  final int gameCount;
  final String? displayName;
  final AnalysisStats? stats;
  final CoachInsight? coachInsight;

  String get name => displayName ?? "$username ($gameCount)";

  PlayerData({
    required this.username,
    required this.strengthData,
    required this.color,
    DateTime? timestamp,
    this.gameCount = 100,
    this.displayName,
    this.stats,
    this.coachInsight,
  }) : timestamp = timestamp ?? DateTime.now();

  Map<String, dynamic> toJson() {
    return {
      'username': username,
      'strengthData': strengthData.toJson(),
      'color': color.toARGB32(), // Save Color as int
      'timestamp': timestamp.toIso8601String(),
      'gameCount': gameCount,
      'displayName': displayName,
      'stats': stats?.toJson(),
      'coachInsight': coachInsight?.toJson(),
    };
  }

  factory PlayerData.fromJson(Map<String, dynamic> json) {
    return PlayerData(
      username: json['username'],
      strengthData: PieceStrengthData.fromJson(json['strengthData']),
      color: Color(json['color']),
      timestamp: DateTime.parse(json['timestamp']),
      gameCount: json['gameCount'] ?? 100,
      displayName: json['displayName'],
      stats:
          json['stats'] != null ? AnalysisStats.fromJson(json['stats']) : null,
      coachInsight: json['coachInsight'] != null
          ? CoachInsight.fromJson(json['coachInsight'])
          : null,
    );
  }
}
