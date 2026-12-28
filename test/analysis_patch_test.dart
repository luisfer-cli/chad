import 'package:chad/models/move_grade.dart';
import 'package:chad/models/pgn_database.dart';
import 'package:chad/services/analysis_patch.dart';
import 'package:chad/services/full_game_analysis.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter_test/flutter_test.dart';

void main() {
  const source = '1. e4! {Mi comentario} e5 *';
  final plan = FullGameAnalysisPlan.fromGame(PgnGame.parseAll(source).single);

  test('aplica solo las anotaciones seleccionadas sin reemplazar una calificación manual', () {
    final patch = AnalysisPatch(plan, const [
      AnalysisAnnotation.grade(1, '1. e4', MoveGrade.blunder),
      AnalysisAnnotation.variation(0, 'Alternativa', 'd4 d5', ['d2d4', 'd7d5']),
    ]);
    final edited = patch.apply(source)!;
    final tree = chess.PgnGame.parsePgn(edited).moves;
    expect(tree.children.map((node) => node.data.san), ['e4', 'd4']);
    expect(tree.children.first.data.comments, contains('Mi comentario'));
    expect(tree.children.first.data.nags, [1]);
    expect(tree.children.last.children.single.data.san, 'd5');
    expect(patch.apply(edited), isNull);
    expect(patch.apply('1. d4 d5 *'), isNull);
  });

  test('agregar una calificación no agrega continuaciones no elegidas', () {
    final patch = AnalysisPatch(plan, const [AnalysisAnnotation.grade(2, '1... e5', MoveGrade.inaccuracy)]);
    final edited = chess.PgnGame.parsePgn(patch.apply(source)!);
    expect(edited.moves.children, hasLength(1));
    expect(edited.moves.children.single.children.single.data.nags, [6]);
  });
}
