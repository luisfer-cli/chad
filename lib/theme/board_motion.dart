import 'package:flutter/material.dart';

/// A piece commits immediately; this short motion only decorates its new state.
abstract final class BoardMotion {
  static const moveDuration = Duration(milliseconds: 180);
  static const moveCurve = Curves.easeInOut;
}
