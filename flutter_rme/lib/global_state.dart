import 'package:flutter/material.dart';

class GlobalState with ChangeNotifier {
  // Added for Theme Management
  ThemeMode _themeMode = ThemeMode.system; // Default to system theme
  ThemeMode get themeMode => _themeMode;

  void toggleTheme() {
    _themeMode = _themeMode == ThemeMode.light
        ? ThemeMode.dark
        : ThemeMode.light;
    notifyListeners(); // Notify listeners that the theme has changed
  }

  void setThemeMode(ThemeMode mode) {
    if (_themeMode != mode) {
      _themeMode = mode;
      notifyListeners();
    }
  }
  // End Theme Management Additions
}