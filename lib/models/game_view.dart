import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/app_colors.dart';

enum GameOutcome { win, loss, draw }

/// Read helpers over the game map shared by Lichess and normalized
/// Chess.com games.
class GameView {
  final Map<String, dynamic> game;
  const GameView(this.game);

  Map<String, dynamic>? _player(String color) =>
      (game['players'] as Map?)?[color] as Map<String, dynamic>?;

  /// Account name, "Stockfish N" for Lichess AI games, otherwise null.
  String? rawName(String color) {
    final player = _player(color);
    final name = player?['user']?['name'];
    if (name != null) return name.toString();
    final aiLevel = player?['aiLevel'];
    return aiLevel != null ? 'Stockfish $aiLevel' : null;
  }

  String name(String color, AppLocalizations l10n) =>
      rawName(color) ?? l10n.translate('player_$color');

  int? rating(String color) => (_player(color)?['rating'] as num?)?.toInt();

  bool isWhite(String username) =>
      rawName('white')?.trim().toLowerCase() == username.trim().toLowerCase();

  GameOutcome outcome(String username) {
    final winner = game['winner'];
    if (winner == null) return GameOutcome.draw;
    return (winner == 'white') == isWhite(username)
        ? GameOutcome.win
        : GameOutcome.loss;
  }

  DateTime get createdAt => DateTime.fromMillisecondsSinceEpoch(
      (game['createdAt'] as num?)?.toInt() ?? 0);

  /// Opening name, when the platform knows it.
  String? get openingName {
    final opening = game['opening'];
    return opening is Map ? opening['name']?.toString() : null;
  }

  /// True when the platform already analysed the game with an engine.
  bool get isAnalysed {
    final analysis = game['analysis'];
    return analysis is List && analysis.isNotEmpty;
  }

  /// bullet / blitz / rapid / classical / daily / unknown
  String get speed =>
      (game['perf'] ?? game['speed'] ?? 'unknown').toString().toLowerCase();

  static IconData speedIcon(String speed) {
    switch (speed) {
      case 'bullet':
        return Icons.rocket_launch;
      case 'blitz':
        return Icons.flash_on;
      case 'rapid':
        return Icons.timer;
      case 'classical':
      case 'daily':
        return Icons.hourglass_bottom;
      default:
        return Icons.help_outline;
    }
  }

  static String speedLabel(String speed, AppLocalizations l10n) {
    final key = 'speed_$speed';
    final label = l10n.translate(key);
    return label == key ? speed : label;
  }

  static String outcomeLabel(GameOutcome outcome, AppLocalizations l10n) =>
      l10n.translate(outcome.name);

  static Color outcomeColor(GameOutcome outcome) {
    switch (outcome) {
      case GameOutcome.win:
        return AppColors.success;
      case GameOutcome.loss:
        return AppColors.error;
      case GameOutcome.draw:
        return AppColors.textSecondary;
    }
  }
}
