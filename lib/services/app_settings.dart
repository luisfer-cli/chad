import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppAccent { green, blue, violet, amber }

/// Preferences shared by the settings screen and the analysis engine.
class AppSettings extends ChangeNotifier {
  ThemeMode themeMode = ThemeMode.dark;
  AppAccent accent = AppAccent.green;
  int analysisSeconds = 3;
  bool infiniteAnalysis = false;
  int skillLevel = 20;
  int variations = 1;
  bool showBestMove = true;
  bool hideMoves = false;
  final Map<String, Object> _failed = {};
  bool get saveFailed => _failed.isNotEmpty;
  Future<void> _writes = Future.value();
  bool _disposed = false;

  void _notify() { if (!_disposed) notifyListeners(); }

  @override
  void dispose() { _disposed = true; super.dispose(); }

  static const durations = [1, 2, 3, 5, 10, 20];

  Future<void> get pendingWrites => _writes;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    themeMode = switch (prefs.getString('theme_mode')) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
    accent = AppAccent.values.where((value) => value.name == prefs.getString('theme_accent'))
        .firstOrNull ?? AppAccent.green;
    final seconds = prefs.getInt('analysis_seconds') ?? 3;
    analysisSeconds = durations.contains(seconds) ? seconds : 3;
    infiniteAnalysis = prefs.getBool('stockfish_infinite') ?? false;
    skillLevel = (prefs.getInt('stockfish_skill') ?? 20).clamp(0, 20);
    variations = (prefs.getInt('stockfish_variations') ?? 1).clamp(1, 5);
    showBestMove = prefs.getBool('show_best_move') ?? true;
    hideMoves = prefs.getBool('hide_moves') ?? false;
    _notify();
  }

  void setTheme(ThemeMode value) {
    themeMode = value;
    _save('theme_mode', value.name);
  }

  void setAccent(AppAccent value) {
    accent = value;
    _save('theme_accent', value.name);
  }

  void setSeconds(int value) {
    if (!durations.contains(value)) return;
    analysisSeconds = value;
    _save('analysis_seconds', value);
  }

  void setInfiniteAnalysis(bool value) {
    infiniteAnalysis = value;
    _save('stockfish_infinite', value);
  }

  void setSkill(int value) {
    skillLevel = value.clamp(0, 20);
    _save('stockfish_skill', skillLevel);
  }

  void setVariations(int value) {
    variations = value.clamp(1, 5);
    _save('stockfish_variations', variations);
  }

  void setShowBestMove(bool value) {
    showBestMove = value;
    _save('show_best_move', value);
  }

  void setHideMoves(bool value) {
    if (hideMoves == value) return;
    hideMoves = value;
    _save('hide_moves', value);
  }

  void retryFailed() {
    for (final entry in Map<String, Object>.of(_failed).entries) {
      _save(entry.key, entry.value);
    }
  }

  void _save(String key, Object value) {
    _notify();
    _writes = _writes.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final bool saved;
        if (value is int) {
          saved = await prefs.setInt(key, value);
        } else if (value is bool) {
          saved = await prefs.setBool(key, value);
        } else {
          saved = await prefs.setString(key, value as String);
        }
        if (!saved) throw StateError('No se guardó la preferencia');
        _failed.remove(key);
        _notify();
      } catch (_) {
        _failed[key] = value;
        _notify();
      }
    });
  }
}

class SettingsScope extends InheritedNotifier<AppSettings> {
  const SettingsScope({required AppSettings settings, required super.child, super.key}) : super(notifier: settings);

  static AppSettings? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsScope>()?.notifier;
}
