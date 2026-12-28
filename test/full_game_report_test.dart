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

  test('distingue perder un mate de tardar más en darlo', () {
    final whiteMate = ChessEvaluation.fromEngine(score: 2, mate: true, whiteToMove: true);
    final slowerWhiteMate = ChessEvaluation.fromEngine(score: 6, mate: true, whiteToMove: true);
    final blackMate = ChessEvaluation.fromEngine(score: 2, mate: true, whiteToMove: false);
    expect(whiteMate.gradeAfter(slowerWhiteMate, whiteMoved: true), isNull);
    expect(whiteMate.gradeAfter(const ChessEvaluation.centipawns(1100), whiteMoved: true), MoveGrade.inaccuracy);
    expect(whiteMate.gradeAfter(const ChessEvaluation.centipawns(800), whiteMoved: true), MoveGrade.mistake);
    expect(whiteMate.gradeAfter(blackMate, whiteMoved: true), MoveGrade.blunder);
    expect(const ChessEvaluation.centipawns(0).gradeAfter(whiteMate, whiteMoved: false), MoveGrade.blunder);
    expect(const ChessEvaluation.centipawns(1100).gradeAfter(whiteMate, whiteMoved: false), MoveGrade.inaccuracy);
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

  test('solo inserta alternativas para errores, no para imprecisiones ni diferencias pequeñas', () {
    final plan = FullGameAnalysisPlan.fromGame(PgnGame.parseAll('1. e4 *').single);
    for (final (centipawns, expectedGrade, keepBranch) in const [
      (-20, null, false),
      (-60, MoveGrade.inaccuracy, false),
      (-120, MoveGrade.mistake, true),
      (-200, MoveGrade.blunder, true),
    ]) {
      final report = FullGameReport.fromAnalysis(plan, [
        sample(0, ['d2d4', 'd7d5']), sample(centipawns, ['e7e5']),
      ]);
      final tree = chess.PgnGame.parsePgn(report.pgn).moves;
      expect(report.positions.last.grade, expectedGrade);
      expect(report.positions.first.hasAlternative, keepBranch);
      expect(tree.children.map((node) => node.data.san), keepBranch ? ['e4', 'd4'] : ['e4']);
      expect(report.annotations.where((item) => item.moves.isNotEmpty).length, keepBranch ? 1 : 0);
    }
  });

  test('no penaliza elegir la recomendación o una evaluación superficial', () {
    final plan = FullGameAnalysisPlan.fromGame(PgnGame.parseAll('1. e4 *').single);
    for (final start in [sample(0, ['e2e4']), sample(0, ['d2d4'], depth: 7), sample(0, ['d2d4'], depth: -1)]) {
      final report = FullGameReport.fromAnalysis(plan, [start, sample(-200, ['e7e5'])]);
      expect(report.positions.last.grade, isNull);
      expect(report.positions.first.hasAlternative, isFalse);
    }
  });
}
