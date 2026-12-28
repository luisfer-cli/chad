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

  /// Lichess-style advice: compare winning chances for ordinary scores, but
  /// treat entering or losing a forced mate separately. The result still
  /// depends on the depth and quality of the two engine searches.
  MoveGrade? gradeAfter(ChessEvaluation after, {required bool whiteMoved}) {
    final direction = whiteMoved ? 1 : -1;
    if (mate || after.mate) {
      final beforePov = direction * value;
      final afterPov = direction * after.value;
      if (!mate && after.mate && afterPov < 0) return _mateGrade(-beforePov);
      if (mate && beforePov > 0 && (!after.mate || afterPov < 0)) {
        return _mateGrade(after.mate ? 0 : afterPov);
      }
      // A slower mate or a different distance in an already lost position
      // is not itself a new error.
      return null;
    }
    final loss = (plotValue - after.plotValue) * direction;
    if (loss >= 0.30) return MoveGrade.blunder;
    if (loss >= 0.20) return MoveGrade.mistake;
    if (loss >= 0.10) return MoveGrade.inaccuracy;
    return null;
  }

  static MoveGrade _mateGrade(int remainingAdvantage) {
    if (remainingAdvantage > 999) return MoveGrade.inaccuracy;
    if (remainingAdvantage > 700) return MoveGrade.mistake;
    return MoveGrade.blunder;
  }
}
