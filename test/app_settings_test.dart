import 'package:chad/services/app_settings.dart';
import 'package:chad/theme/app_theme.dart';
import 'package:chad/theme/board_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('guarda y restaura tema y ajustes del motor', () async {
    final settings = AppSettings();
    await settings.load();
    settings.setTheme(ThemeMode.light);
    settings.setAccent(AppAccent.violet);
    settings.setSeconds(10);
    settings.setInfiniteAnalysis(true);
    settings.setSkill(12);
    settings.setVariations(3);
    settings.setShowBestMove(false);
    await settings.pendingWrites;
    final restored = AppSettings();
    await restored.load();
    expect(restored.themeMode, ThemeMode.light);
    expect(restored.accent, AppAccent.violet);
    expect(restored.analysisSeconds, 10);
    expect(restored.infiniteAnalysis, isTrue);
    expect(restored.skillLevel, 12);
    expect(restored.variations, 3);
    expect(restored.showBestMove, isFalse);
    settings.dispose();
    restored.dispose();
  });

  test('el modo oculto sigue activo hasta que se desactiva', () async {
    final settings = AppSettings();
    final restored = AppSettings();
    addTearDown(settings.dispose);
    addTearDown(restored.dispose);
    await settings.load();
    expect(settings.hideMoves, isFalse);
    settings.setHideMoves(true);
    await settings.pendingWrites;
    await restored.load();
    expect(restored.hideMoves, isTrue);
    restored.setHideMoves(false);
    await restored.pendingWrites;
    await settings.load();
    expect(settings.hideMoves, isFalse);
  });

  test('los acentos mantienen contraste de texto en ambos temas', () {
    double contrast(Color a, Color b) {
      final first = a.computeLuminance();
      final second = b.computeLuminance();
      final lighter = first > second ? first : second;
      final darker = first > second ? second : first;
      return (lighter + 0.05) / (darker + 0.05);
    }
    for (final accent in AppAccent.values) {
      for (final theme in [AppTheme.light(accent), AppTheme.dark(accent)]) {
        final scheme = theme.colorScheme;
        expect(contrast(scheme.primary, scheme.onPrimary), greaterThanOrEqualTo(4.5));
        expect(contrast(scheme.primaryContainer, scheme.onPrimaryContainer), greaterThanOrEqualTo(4.5));
        expect(contrast(scheme.secondaryContainer, scheme.onSecondaryContainer), greaterThanOrEqualTo(4.5));
      }
    }
  });

  test('todos los tableros contrastan con los contornos negros de las piezas', () {
    double contrast(Color a, Color b) {
      final first = a.computeLuminance();
      final second = b.computeLuminance();
      return ((first > second ? first : second) + 0.05) /
          ((first > second ? second : first) + 0.05);
    }
    final darkSquares = <Color>{};
    for (final accent in AppAccent.values) {
      for (final brightness in Brightness.values) {
        final colors = BoardColors.forTheme(accent, brightness);
        darkSquares.add(colors.darkSquare);
        for (final background in [colors.lightSquare, colors.darkSquare, colors.selectedSquare]) {
          expect(contrast(BoardColors.coordinateInk, background), greaterThanOrEqualTo(4.5));
        }
      }
    }
    expect(darkSquares.length, greaterThanOrEqualTo(AppAccent.values.length));
  });

  test('corrige valores fuera de rango y tiempos desconocidos', () async {
    SharedPreferences.setMockInitialValues({
      'analysis_seconds': 99, 'stockfish_skill': -1, 'stockfish_variations': 99,
      'theme_mode': 'desconocido', 'theme_accent': 'desconocido',
    });
    final settings = AppSettings();
    await settings.load();
    expect(settings.analysisSeconds, 3);
    expect(settings.skillLevel, 0);
    expect(settings.variations, 5);
    expect(settings.themeMode, ThemeMode.dark);
    expect(settings.accent, AppAccent.green);
    settings.dispose();
  });
}
