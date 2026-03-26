import 'package:flutter/material.dart';

class AppColors {
  // Brand
  static const Color primary = Color(0xFF00E5FF); // Cyan

  // Platform Specific
  static const Color lichess = Colors.white;
  static const Color chessCom = Color(0xFF7FA650); // Standard green

  // Backgrounds
  static const Color background = Color(0xFF121212);
  static const Color surface = Color(0xFF1E1E1E);
  static final Color surfaceLight = Colors.white.withValues(alpha: 0.05);

  // Text
  static const Color textPrimary = Colors.white;
  static const Color textSecondary = Colors.grey;

  // Status
  static const Color success = Colors.greenAccent;
  static const Color error = Colors.redAccent;
  static const Color warning = Colors.orangeAccent;
}
