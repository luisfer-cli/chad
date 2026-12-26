import 'package:flutter/material.dart';

import '../services/app_settings.dart';
import 'board_colors.dart';

abstract final class AppTheme {
  static const _light = ColorScheme.light(
    primary: Color(0xFF205D42), onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFB4EFD0), onPrimaryContainer: Color(0xFF002112),
    secondary: Color(0xFF456657), onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFC6EBD5), onSecondaryContainer: Color(0xFF052115),
    surface: Color(0xFFF5FAF5), onSurface: Color(0xFF171F1A),
    surfaceContainerHighest: Color(0xFFDFE5DF), onSurfaceVariant: Color(0xFF404942),
    outline: Color(0xFF707A72), error: Color(0xFFBA1A1A),
  );
  static const _dark = ColorScheme.dark(
    primary: Color(0xFF8AD5AA), onPrimary: Color(0xFF003820),
    primaryContainer: Color(0xFF075137), onPrimaryContainer: Color(0xFFB4EFD0),
    secondary: Color(0xFFADD0BA), onSecondary: Color(0xFF193728),
    secondaryContainer: Color(0xFF304E3E), onSecondaryContainer: Color(0xFFC9ECD6),
    surface: Color(0xFF101510), onSurface: Color(0xFFE0E4DD),
    surfaceContainerHighest: Color(0xFF414A42), onSurfaceVariant: Color(0xFFC0C9BF),
    outline: Color(0xFF8A948B), error: Color(0xFFFFB4AB),
  );

  static ColorScheme _accent(ColorScheme base, AppAccent accent) {
    final dark = base.brightness == Brightness.dark;
    return switch (accent) {
      AppAccent.green => base,
      AppAccent.blue => base.copyWith(
        primary: dark ? const Color(0xFFA5C9FF) : const Color(0xFF245C99),
        onPrimary: dark ? const Color(0xFF00315D) : const Color(0xFFFFFFFF),
        primaryContainer: dark ? const Color(0xFF06477D) : const Color(0xFFD5E4FF),
        onPrimaryContainer: dark ? const Color(0xFFD5E4FF) : const Color(0xFF001C38),
        secondary: dark ? const Color(0xFFB8C9E2) : const Color(0xFF526175),
        onSecondary: dark ? const Color(0xFF223247) : const Color(0xFFFFFFFF),
        secondaryContainer: dark ? const Color(0xFF39485F) : const Color(0xFFD5E4FB),
        onSecondaryContainer: dark ? const Color(0xFFD5E4FB) : const Color(0xFF0F1D30),
      ),
      AppAccent.violet => base.copyWith(
        primary: dark ? const Color(0xFFD1BCFF) : const Color(0xFF6750A4),
        onPrimary: dark ? const Color(0xFF381E72) : const Color(0xFFFFFFFF),
        primaryContainer: dark ? const Color(0xFF4F378A) : const Color(0xFFEADDFF),
        onPrimaryContainer: dark ? const Color(0xFFEADDFF) : const Color(0xFF21005D),
        secondary: dark ? const Color(0xFFCCC2DC) : const Color(0xFF625B71),
        onSecondary: dark ? const Color(0xFF332D41) : const Color(0xFFFFFFFF),
        secondaryContainer: dark ? const Color(0xFF4A4458) : const Color(0xFFE8DEF8),
        onSecondaryContainer: dark ? const Color(0xFFE8DEF8) : const Color(0xFF1D192B),
      ),
      AppAccent.amber => base.copyWith(
        primary: dark ? const Color(0xFFFFC66D) : const Color(0xFF805600),
        onPrimary: dark ? const Color(0xFF442C00) : const Color(0xFFFFFFFF),
        primaryContainer: dark ? const Color(0xFF614000) : const Color(0xFFFFDDB3),
        onPrimaryContainer: dark ? const Color(0xFFFFDDB3) : const Color(0xFF281900),
        secondary: dark ? const Color(0xFFE2C18F) : const Color(0xFF705B39),
        onSecondary: dark ? const Color(0xFF3E2E16) : const Color(0xFFFFFFFF),
        secondaryContainer: dark ? const Color(0xFF56442A) : const Color(0xFFFFDDB3),
        onSecondaryContainer: dark ? const Color(0xFFFFDDB3) : const Color(0xFF281900),
      ),
    };
  }

  static ThemeData light(AppAccent accent) => _build(accent, Brightness.light);
  static ThemeData dark(AppAccent accent) => _build(accent, Brightness.dark);

  static ThemeData _build(AppAccent accent, Brightness brightness) {
    final colors = _accent(brightness == Brightness.light ? _light : _dark, accent);
    final base = ThemeData(colorScheme: colors, useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: colors.surface,
      extensions: [BoardColors.forTheme(accent, brightness)],
      appBarTheme: AppBarTheme(
        backgroundColor: colors.surface,
        foregroundColor: colors.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: base.textTheme.titleLarge,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      navigationRailTheme: NavigationRailThemeData(backgroundColor: colors.surface),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
      )),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceContainerHighest.withValues(alpha: .3),
        contentPadding: const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.outlineVariant),
        ),
      ),
      dividerTheme: DividerThemeData(color: colors.outlineVariant, space: 1),
    );
  }
}
