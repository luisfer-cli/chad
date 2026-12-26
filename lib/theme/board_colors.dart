import 'package:flutter/material.dart';
import 'package:dartchess/dartchess.dart' as chess;

import '../services/app_settings.dart';

/// Board colours are paired with the black-outlined, filled piece set.
@immutable
class BoardColors extends ThemeExtension<BoardColors> {
  const BoardColors({required this.lightSquare, required this.darkSquare, required this.selectedSquare});
  final Color lightSquare;
  final Color darkSquare;
  final Color selectedSquare;

  static Color annotation(chess.CommentShapeColor color) => switch (color) {
    chess.CommentShapeColor.green => const Color(0xFF00853D),
    chess.CommentShapeColor.red => const Color(0xFFCF2525),
    chess.CommentShapeColor.yellow => const Color(0xFFC58B00),
    chess.CommentShapeColor.blue => const Color(0xFF0065C8),
  };

  static const coordinateInk = Color(0xFF000000);
  static const selectionOutline = Color(0xFF17251E);
  static const legalDot = Color(0x99303C30);
  static const legalOutline = Color(0xCC303C30);
  static const fallback = BoardColors(lightSquare: Color(0xFFE9E4D4),
    darkSquare: Color(0xFF64816D), selectedSquare: Color(0xFFF0D176));

  static BoardColors forTheme(AppAccent accent, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return switch (accent) {
      AppAccent.green => BoardColors(lightSquare: dark ? const Color(0xFFE1E7DC) : const Color(0xFFE9E4D4),
        darkSquare: dark ? const Color(0xFF758F7A) : const Color(0xFF64816D), selectedSquare: const Color(0xFFF0D176)),
      AppAccent.blue => BoardColors(lightSquare: dark ? const Color(0xFFDEE7F2) : const Color(0xFFDAE7F5),
        darkSquare: dark ? const Color(0xFF7895B3) : const Color(0xFF6B8BAA), selectedSquare: const Color(0xFFF0D176)),
      AppAccent.violet => BoardColors(lightSquare: dark ? const Color(0xFFE8E0EF) : const Color(0xFFE9E0F2),
        darkSquare: dark ? const Color(0xFFA08DB4) : const Color(0xFF927EAA), selectedSquare: const Color(0xFFF0D176)),
      AppAccent.amber => BoardColors(lightSquare: dark ? const Color(0xFFF0E3CF) : const Color(0xFFF5E6CB),
        darkSquare: dark ? const Color(0xFFBA965F) : const Color(0xFFB58E55), selectedSquare: const Color(0xFFF0D176)),
    };
  }

  @override
  BoardColors copyWith({Color? lightSquare, Color? darkSquare, Color? selectedSquare}) => BoardColors(
    lightSquare: lightSquare ?? this.lightSquare, darkSquare: darkSquare ?? this.darkSquare,
    selectedSquare: selectedSquare ?? this.selectedSquare,
  );

  @override
  BoardColors lerp(covariant BoardColors? other, double t) {
    if (other == null) return this;
    return BoardColors(lightSquare: Color.lerp(lightSquare, other.lightSquare, t)!,
      darkSquare: Color.lerp(darkSquare, other.darkSquare, t)!,
      selectedSquare: Color.lerp(selectedSquare, other.selectedSquare, t)!);
  }
}
