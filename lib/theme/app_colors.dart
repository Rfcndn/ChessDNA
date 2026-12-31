import 'package:flutter/material.dart';

/// The palette shared by every screen, taken from a tournament hall: the
/// green and cream of a roll-up board, black ink, and one yellow for what
/// matters right now (the last move, the next step). Red only means a loss
/// or a mistake.
class AppColors {
  // The board
  static const Color green = Color(0xFF17402F);
  static const Color greenLight = Color(0xFF3F7A56); // dark squares
  static const Color cream = Color(0xFFEEF1E1); // light squares
  static const Color yellow = Color(0xFFFFD23F);

  /// Behind a chart: a dark square that stays in the background.
  static const Color creamDark = Color(0xFFDDE5CD);

  static const Color primary = green;

  // Backgrounds
  static const Color background = Colors.white;
  static const Color surface = cream;
  static const Color surfaceHigh = creamDark;
  static const Color outline = Color(0xFFC9D3BA);

  // Text
  static const Color textPrimary = Color(0xFF10261C);
  static const Color textSecondary = Color(0xFF465A4E);
  static const Color textMuted = Color(0xFF56695D);

  /// On [green] and [greenLight].
  static const Color onGreen = Colors.white;

  // Meaning
  static const Color success = green;
  static const Color drawn = Color(0xFFA9B8A4);
  static const Color error = Color(0xFFB93420);
  static const Color mistake = Color(0xFFA34A00);
  static const Color warning = Color(0xFF7A5B00);
}
