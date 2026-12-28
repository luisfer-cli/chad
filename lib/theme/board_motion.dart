import 'package:flutter/material.dart';

/// A piece commits immediately; this short motion only decorates its new state.
abstract final class BoardMotion {
  static const moveDuration = Duration(milliseconds: 160);
  static const moveCurve = Curves.easeOutCubic;

  // Engine state swaps a glyph once; no looping animation or haptic.
  static const engineStatusDuration = Duration(milliseconds: 140);
}
