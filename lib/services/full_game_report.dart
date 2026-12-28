import 'package:dartchess/dartchess.dart' as chess;

import '../models/chess_evaluation.dart';
import '../models/move_grade.dart';
import 'analysis_patch.dart';
import 'full_game_analysis.dart';

class ReviewedPosition {
  const ReviewedPosition({required this.score, required this.pv, this.bestUci, this.grade,
    this.hasAlternative = false});
  final ChessEvaluation? score;
  final List<String> pv;
  final String? bestUci;
  final MoveGrade? grade;
  /// A recommended branch for the move played from this position.
  final bool hasAlternative;
}

/// An annotated copy; never writes to the database or overwrites existing NAGs.
class FullGameReport {
  const FullGameReport._(this.plan, this.pgn, this.positions, this.chartValues, this.annotations);

  factory FullGameReport.fromAnalysis(FullGameAnalysisPlan plan, List<FullGameEvaluation> evaluations) {
    final game = chess.PgnGame.parsePgn(plan.game.raw);
    if (game.headers['Result'] == '*') game.headers['Result'] = plan.game.result;
    // Collect the original main line before inserting any engine alternatives.
    final nodes = <chess.PgnNode<chess.PgnNodeData>>[game.moves];
    while (nodes.last.children.isNotEmpty) {
      nodes.add(nodes.last.children.first);
    }
    final positions = <ReviewedPosition>[];
    final annotations = <AnalysisAnnotation>[];
    MoveGrade? automaticGrade;
    for (var ply = 0; ply < evaluations.length; ply++) {
      final item = evaluations[ply];
      final start = plan.steps[ply];
      final line = _legalLine(start.position, item.pv);
      final best = line.firstOrNull?.uci;
      final node = nodes[ply];
      MoveGrade? grade;
      if (node is chess.PgnChildNode<chess.PgnNodeData>) {
        grade = MoveGrade.fromNags(node.data.nags);
        if (grade == null && automaticGrade != null) {
          grade = automaticGrade;
          node.data.nags = [...?node.data.nags, grade.nag];
          annotations.add(AnalysisAnnotation.grade(ply, start.label, grade));
        }
      }
      automaticGrade = _judgeMove(plan, evaluations, ply, best);
      final hasAlternative = automaticGrade == MoveGrade.mistake || automaticGrade == MoveGrade.blunder;
      if (hasAlternative) {
        final moves = List<String>.unmodifiable(line.map((move) => move.uci));
        if (mergeEngineVariation(node, start.position, moves)) {
          final after = plan.steps[ply + 1].label;
          annotations.add(AnalysisAnnotation.variation(ply, 'Alternativa a $after',
            line.map((move) => move.san).join(' '), moves));
        }
      }
      positions.add(ReviewedPosition(score: item.score, bestUci: best, grade: grade,
        hasAlternative: hasAlternative, pv: List.unmodifiable(line.map((move) => move.san))));
    }
    return FullGameReport._(plan, game.makePgn(), List.unmodifiable(positions),
      List.unmodifiable(evaluations.map((item) => item.score?.plotValue)), List.unmodifiable(annotations));
  }

  final FullGameAnalysisPlan plan;
  final String pgn;
  final List<ReviewedPosition> positions;
  final List<double?> chartValues;
  final List<AnalysisAnnotation> annotations;

  static MoveGrade? _judgeMove(FullGameAnalysisPlan plan, List<FullGameEvaluation> evaluations,
      int ply, String? best) {
    const minimumDepth = 8;
    final played = plan.playedMoveAt(ply);
    if (best == null || played == null || best == played || ply + 1 >= evaluations.length) return null;
    final before = evaluations[ply];
    final after = evaluations[ply + 1];
    final next = after.score;
    // A mate or stalemate on the board is exact even without a search.
    if (next == null || before.depth < minimumDepth ||
        (after.depth < minimumDepth && plan.steps[ply + 1].position.hasSomeLegalMoves)) return null;
    return before.score?.gradeAfter(next, whiteMoved: plan.steps[ply].whiteToMove);
  }

  static List<_VariationMove> _legalLine(chess.Position position, List<String> moves) {
    final line = <_VariationMove>[];
    for (final uci in moves) {
      try {
        final move = chess.NormalMove.fromUci(uci);
        if (!position.isLegal(move)) break;
        final (next, san) = position.makeSan(move);
        line.add((san: san, uci: position.normalizeMove(move).uci));
        position = next;
      } catch (_) { break; }
    }
    return line;
  }

}

typedef _VariationMove = ({String san, String uci});
