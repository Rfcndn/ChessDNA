import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Square colours of the review board.
enum BoardTheme {
  slate(Color(0xFFE9EDF0), Color(0xFF7D8F9C)),
  wood(Color(0xFFF0D9B5), Color(0xFFB58863)),
  green(Color(0xFFEBECD0), Color(0xFF739552)),
  blue(Color(0xFFDEE3E6), Color(0xFF7C9BB5));

  final Color light;
  final Color dark;
  const BoardTheme(this.light, this.dark);
}

/// Preferences chosen on the settings page.
class AppSettings extends ChangeNotifier {
  static final AppSettings instance = AppSettings();

  static const String _keyLanguage = 'setting_language';
  static const String _keyBoard = 'setting_board';

  /// Language code, or null to follow the device.
  String? get language => _language;
  String? _language;

  BoardTheme get board => _board;
  BoardTheme _board = BoardTheme.slate;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _language = prefs.getString(_keyLanguage);
    _board = BoardTheme.values.asNameMap()[prefs.getString(_keyBoard)] ??
        BoardTheme.slate;
    notifyListeners();
  }

  Future<void> setLanguage(String? code) async {
    _language = code;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    if (code == null) {
      await prefs.remove(_keyLanguage);
    } else {
      await prefs.setString(_keyLanguage, code);
    }
  }

  Future<void> setBoard(BoardTheme theme) async {
    _board = theme;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyBoard, theme.name);
  }
}
