import 'package:dartchess/dartchess.dart' as chess;

import '../models/move_grade.dart';
import '../models/pgn_database.dart';
import 'full_game_analysis.dart';

/// One individually selectable suggestion. Grades refer to the played move;
/// variations start at the position before that move.
class AnalysisAnnotation {
  const AnalysisAnnotation.grade(this.ply, this.label, MoveGrade this.grade) : moves = const [], description = '';
  const AnalysisAnnotation.variation(this.ply, this.label, this.description, this.moves) : grade = null;
  final int ply;
  final String label, description;
  final MoveGrade? grade;
  final List<String> moves;
}

class AnalysisPatch {
  const AnalysisPatch(this.plan, this.annotations);
  final FullGameAnalysisPlan plan;
  final List<AnalysisAnnotation> annotations;

  /// Apply to a separate PGN tree. Never replace an existing manual grade,
  /// reorder the main line, or touch comments and unrelated branches.
  String? apply(String target) {
    final game = PgnGame.parseAll(target).single;
    final current = FullGameAnalysisPlan.fromGame(game);
    if (!plan.sameLineAs(current)) return null;
    final parsed = chess.PgnGame.parsePgn(target);
    if (parsed.headers['Result'] == '*') parsed.headers['Result'] = game.result;
    final nodes = <chess.PgnNode<chess.PgnNodeData>>[parsed.moves];
    while (nodes.last.children.isNotEmpty) { nodes.add(nodes.last.children.first); }
    var changed = false;
    for (final item in annotations) {
      if (item.ply < 0 || item.ply >= nodes.length) continue;
      final node = nodes[item.ply];
      if (item.grade case final grade?) {
        if (node is chess.PgnChildNode<chess.PgnNodeData> && MoveGrade.fromNags(node.data.nags) == null) {
          node.data.nags = [...?node.data.nags, grade.nag];
          changed = true;
        }
      } else if (item.ply < nodes.length - 1) {
        changed = mergeEngineVariation(node, current.steps[item.ply].position, item.moves) || changed;
      }
    }
    return changed ? parsed.makePgn() : null;
  }
}

bool mergeEngineVariation(chess.PgnNode<chess.PgnNodeData> parent, chess.Position position, List<String> moves) {
  // Validate the entire PV before inserting any part of it.
  final line = <({chess.Position position, String uci, String san})>[];
  for (final uci in moves) {
    final move = chess.NormalMove.fromUci(uci);
    if (!position.isLegal(move)) return false;
    final (next, san) = position.makeSan(move);
    line.add((position: position, uci: position.normalizeMove(move).uci, san: san));
    position = next;
  }
  var changed = false;
  for (final step in line) {
    final existing = parent.children.where((child) {
      final move = step.position.parseSan(child.data.san);
      return move != null && step.position.normalizeMove(move).uci == step.uci;
    }).firstOrNull;
    if (existing != null) {
      parent = existing;
    } else {
      final child = chess.PgnChildNode(chess.PgnNodeData(san: step.san));
      parent.children.add(child);
      parent = child;
      changed = true;
    }
  }
  return changed;
}
