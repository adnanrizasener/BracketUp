import 'dart:io';

import 'package:flutter/material.dart';

/// A small local preference only; never stores competition or player data.
/// Android may clear its cache, in which case the default is System again.
class ThemeController extends ChangeNotifier {
  ThemeController({File? preferenceFile}) : _file = preferenceFile;
  final File? _file;
  ThemeMode _mode = ThemeMode.system;
  ThemeMode get mode => _mode;

  Future<void> load() async {
    try {
      final value = await _file?.readAsString();
      _mode = ThemeMode.values.firstWhere(
        (mode) => mode.name == value,
        orElse: () => ThemeMode.system,
      );
    } on FileSystemException {
      _mode = ThemeMode.system;
    }
    notifyListeners();
  }

  Future<void> select(ThemeMode mode) async {
    _mode = mode;
    notifyListeners();
    try {
      await _file?.writeAsString(mode.name, flush: true);
    } on FileSystemException {
      // Theme switching remains available when local storage is unavailable.
    }
  }
}
