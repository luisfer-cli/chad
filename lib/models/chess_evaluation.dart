import 'dart:math' as math;

import 'move_grade.dart';

/// A Stockfish score normalized to White's perspective. For a mate, the
/// sign indicates the winner and the magnitude is the distance to mate.
class ChessEvaluation {
  const ChessEvaluation._(this.value, this.mate);
  const ChessEvaluation.centipawns(int score) : this._(score, false);

  factory ChessEvaluation.fromEngine({required int score, required bool mate, required bool whiteToMove}) {
    if (mate && score == 0) return ChessEvaluation._(whiteToMove ? -1 : 1, true);
    return ChessEvaluation._(whiteToMove ? score : -score, mate);
  }

  final int value;
  final bool mate;

  String get label {
    final sign = value > 0 ? '+' : '';
    return mate ? 'M$sign$value' : '$sign${(value / 100).toStringAsFixed(2)}';
  }

  /// Equal vertical scale for every game. A bounded curve makes small
  /// swings visible near equality without letting large scores flatten it.
  double get plotValue => mate ? value.sign.toDouble() :
    2 / (1 + math.exp(-0.00368208 * value)) - 1;

  /// Classifies a drop in estimated winning chances for the player who moved.
  /// Thresholds are heuristic; not a claim about accuracy or forced wins.
  MoveGrade? gradeAfter(ChessEvaluation after, {required bool whiteMoved}) {
    final loss = (plotValue - after.plotValue) * (whiteMoved ? 1 : -1);
    if (loss >= 0.30) return MoveGrade.blunder;
    if (loss >= 0.20) return MoveGrade.mistake;
    if (loss >= 0.10) return MoveGrade.inaccuracy;
    return null;
  }
}
