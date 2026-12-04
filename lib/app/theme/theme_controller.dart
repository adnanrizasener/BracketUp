import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A small local preference only; never stores competition or player data.
/// Without [preferences] the choice is kept in memory for this run only.
class ThemeController extends ChangeNotifier {
  ThemeController({SharedPreferences? preferences}) : _storage = preferences;
  static const preferenceKey = 'theme_mode';
  final SharedPreferences? _storage;
  ThemeMode _mode = ThemeMode.system;
  ThemeMode get mode => _mode;

  Future<void> load() async {
    final value = _storage?.getString(preferenceKey);
    _mode = ThemeMode.values.firstWhere(
      (mode) => mode.name == value,
      orElse: () => ThemeMode.system,
    );
    notifyListeners();
  }

  Future<void> select(ThemeMode mode) async {
    _mode = mode;
    notifyListeners();
    try {
      await _storage?.setString(preferenceKey, mode.name);
    } on Exception {
      // Theme switching remains available when local storage is unavailable.
    }
  }
}
