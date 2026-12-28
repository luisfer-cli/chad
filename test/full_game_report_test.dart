import 'package:chad/models/chess_evaluation.dart';
import 'package:chad/models/move_grade.dart';
import 'package:chad/models/pgn_database.dart';
import 'package:chad/services/full_game_analysis.dart';
import 'package:chad/services/full_game_report.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter_test/flutter_test.dart';

FullGameEvaluation sample(int cp, List<String> pv, {int depth = 12}) =>
  (score: ChessEvaluation.centipawns(cp), depth: depth, pv: pv);

void main() {
  test('la escala es acotada y los cambios de blancas y negras se califican desde su lado', () {
    const equal = ChessEvaluation.centipawns(0);
    const whiteEdge = ChessEvaluation.centipawns(200);
    const blackEdge = ChessEvaluation.centipawns(-200);
    expect(equal.plotValue, 0);
    expect(whiteEdge.plotValue, greaterThan(const ChessEvaluation.centipawns(100).plotValue));
    expect(whiteEdge.plotValue, lessThan(1));
    expect(blackEdge.plotValue, closeTo(-whiteEdge.plotValue, 1e-9));
    expect(equal.gradeAfter(whiteEdge, whiteMoved: true), isNull);
    expect(equal.gradeAfter(whiteEdge, whiteMoved: false), MoveGrade.blunder);
    expect(equal.gradeAfter(blackEdge, whiteMoved: true), MoveGrade.blunder);
    expect(ChessEvaluation.fromEngine(score: 0, mate: true, whiteToMove: true).plotValue, -1);
  });

  test('anota la principal, conserva NAGs y fusiona la variante sin cambiar la fuente', () {
    const original = '[Event "Prueba"]\n\n1. e4 \$14 (1. d4) e5! *';
    final plan = FullGameAnalysisPlan.fromGame(PgnGame.parseAll(original).single);
    final report = FullGameReport.fromAnalysis(plan, [
      sample(0, ['d2d4', 'd7d5']),
      sample(-200, ['c7c5']),
      sample(200, ['g1f3']),
    ]);
    final tree = chess.PgnGame.parsePgn(report.pgn).moves;
    expect(report.plan.game.raw, original);
    expect(tree.children.map((node) => node.data.san), ['e4', 'd4']);
    expect(tree.children.first.data.nags, containsAll([14, 4]));
    expect(tree.children.first.children.first.data.nags, [1]);
    expect(tree.children.first.children.map((node) => node.data.san), ['e5', 'c5']);
    expect(tree.children.last.children.single.data.san, 'd5');
    expect(report.positions.first.pv, ['d4', 'd5']);
    expect(report.positions.last.grade, MoveGrade.good);
  });

  test('no penaliza elegir la recomendación o una evaluación superficial', () {
    final plan = FullGameAnalysisPlan.fromGame(PgnGame.parseAll('1. e4 *').single);
    for (final start in [sample(0, ['e2e4']), sample(0, ['d2d4'], depth: 4)]) {
      final report = FullGameReport.fromAnalysis(plan, [start, sample(-200, ['e7e5'])]);
      expect(report.positions.last.grade, isNull);
    }
  });
}
