import 'package:flutter/material.dart';

import '../models/move_grade.dart';

/// Opaque annotation fills use the same contrast pair on the board and in
/// notation, independent of the board palette or the current theme.
abstract final class MoveGradeColors {
  static const onGrade = Color(0xFF171B25);

  static Color fill(MoveGrade grade) => switch (grade) {
    MoveGrade.good => const Color(0xFFBDE5B7),
    MoveGrade.mistake => const Color(0xFFFFCCA6),
    MoveGrade.brilliant => const Color(0xFFCCBEFF),
    MoveGrade.blunder => const Color(0xFFFFB8C4),
    MoveGrade.interesting => const Color(0xFFB0E3F5),
    MoveGrade.inaccuracy => const Color(0xFFFFE099),
  };
}
