import 'package:dartchess/dartchess.dart' as chess;

import '../models/chess_evaluation.dart';
import '../models/move_grade.dart';
import 'full_game_analysis.dart';

class ReviewedPosition {
  const ReviewedPosition({required this.score, required this.pv, this.bestUci, this.grade});
  final ChessEvaluation? score;
  final List<String> pv;
  final String? bestUci;
  final MoveGrade? grade;
}

/// An annotated copy; never writes to the database or overwrites existing NAGs.
class FullGameReport {
  const FullGameReport._(this.plan, this.pgn, this.positions, this.chartValues);

  factory FullGameReport.fromAnalysis(FullGameAnalysisPlan plan, List<FullGameEvaluation> evaluations) {
    final game = chess.PgnGame.parsePgn(plan.game.raw);
    if (game.headers['Result'] == '*') game.headers['Result'] = plan.game.result;
    // Collect the original main line before inserting any engine alternatives.
    final nodes = <chess.PgnNode<chess.PgnNodeData>>[game.moves];
    while (nodes.last.children.isNotEmpty) {
      nodes.add(nodes.last.children.first);
    }
    final positions = <ReviewedPosition>[];
    for (var ply = 0; ply < evaluations.length; ply++) {
      final item = evaluations[ply];
      final start = plan.steps[ply];
      final line = _legalLine(start.position, item.pv);
      final best = line.firstOrNull?.uci;
      final played = plan.playedMoveAt(ply);
      final node = nodes[ply];
      MoveGrade? grade;
      if (node is chess.PgnChildNode<chess.PgnNodeData>) {
        grade = MoveGrade.fromNags(node.data.nags);
        if (grade == null) {
          final before = evaluations[ply - 1];
          final previousBest = positions.last.bestUci;
          // Don't penalize the engine's own first choice, or compare two
          // shallow/incomplete searches as if they were definitive.
          if (previousBest != null && previousBest != plan.playedMoveAt(ply - 1) &&
              before.depth >= 6 && (item.depth >= 6 || !start.position.hasSomeLegalMoves) && item.score != null) {
            grade = before.score?.gradeAfter(item.score!, whiteMoved: plan.steps[ply - 1].whiteToMove);
            if (grade != null) node.data.nags = [...?node.data.nags, grade.nag];
          }
        }
      }
      if (played != null && best != null && played != best) {
        _mergeVariation(node, line);
      }
      positions.add(ReviewedPosition(score: item.score, bestUci: best, grade: grade,
        pv: List.unmodifiable(line.map((move) => move.san))));
    }
    return FullGameReport._(plan, game.makePgn(), List.unmodifiable(positions),
      List.unmodifiable(evaluations.map((item) => item.score?.plotValue)));
  }

  final FullGameAnalysisPlan plan;
  final String pgn;
  final List<ReviewedPosition> positions;
  final List<double?> chartValues;

  static List<_VariationMove> _legalLine(chess.Position position, List<String> moves) {
    final line = <_VariationMove>[];
    for (final uci in moves) {
      try {
        final move = chess.NormalMove.fromUci(uci);
        if (!position.isLegal(move)) break;
        final (next, san) = position.makeSan(move);
        line.add((position: position, san: san, uci: position.normalizeMove(move).uci));
        position = next;
      } catch (_) { break; }
    }
    return line;
  }

  static void _mergeVariation(chess.PgnNode<chess.PgnNodeData> parent, List<_VariationMove> line) {
    for (final move in line) {
      final existing = parent.children.where((child) {
        final parsed = move.position.parseSan(child.data.san);
        return parsed != null && move.position.normalizeMove(parsed).uci == move.uci;
      }).firstOrNull;
      if (existing != null) {
        parent = existing;
      } else {
        final child = chess.PgnChildNode(chess.PgnNodeData(san: move.san));
        parent.children.add(child);
        parent = child;
      }
    }
  }
}

typedef _VariationMove = ({chess.Position position, String san, String uci});
