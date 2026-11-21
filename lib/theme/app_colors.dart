import 'package:flutter/material.dart';

/// The palette shared by every screen: a near-black background, two surface
/// levels, one cyan accent, and green / red / amber kept for meaning (win,
/// loss, caution). Screens take colours from here instead of using Material
/// accent colours directly.
class AppColors {
  // Brand
  static const Color primary = Color(0xFF00E5FF); // cyan of the logo
  static const Color accent = Color(0xFFFF4D8D); // pink of the logo, sparingly

  // Platforms
  static const Color lichess = Colors.white;
  static const Color chessCom = Color(0xFF81B64C);

  // Backgrounds
  static const Color background = Color(0xFF0E1214);
  static const Color surface = Color(0xFF161B1F);
  static const Color surfaceHigh = Color(0xFF1F272C);
  static const Color outline = Color(0xFF2A3339);
  static final Color surfaceLight = Colors.white.withValues(alpha: 0.05);

  // Text
  static const Color textPrimary = Color(0xFFF2F5F7);
  static const Color textSecondary = Color(0xFF9AA6AE);
  static const Color textMuted = Color(0xFF6B7780);

  // Meaning
  static const Color success = Color(0xFF4ADE80);
  static const Color error = Color(0xFFF87171);
  static const Color warning = Color(0xFFFBBF24);
}
