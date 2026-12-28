import 'package:flutter/material.dart';

/// A piece commits immediately; this short motion only decorates its new state.
abstract final class BoardMotion {
  static const moveDuration = Duration(milliseconds: 160);
  static const moveCurve = Curves.easeOutCubic;
  static const gradeDuration = Duration(milliseconds: 140);

  // A short, interruptible reveal of each new batch of analyzed positions.
  static const chartRevealDuration = Duration(milliseconds: 200);
  static const chartRevealCurve = Curves.linear;

  // Engine state swaps a glyph once; no looping animation or haptic.
  static const engineStatusDuration = Duration(milliseconds: 140);
}
