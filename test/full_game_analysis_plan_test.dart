import 'package:chad/models/pgn_database.dart';
import 'package:chad/services/full_game_analysis.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('prepara solo la línea principal y conserva la perspectiva del turno', () {
    final game = PgnGame.parseAll('[Event "Prueba"]\n\n1. e4 (1. d4 d5) c5 2. Nf3 *').single;
    final plan = FullGameAnalysisPlan.fromGame(game);
    expect(plan.canRun, isTrue);
    expect(plan.steps.map((step) => step.label), ['Inicio', '1. e4', '1... c5', '2. Nf3']);
    expect(plan.steps.map((step) => step.whiteToMove), [true, false, true, false]);
  });

  test('una partida sin jugadas no arranca el motor', () {
    const game = PgnGame(tags: {}, moves: '', raw: '[Event "Prueba"]\n\n*');
    final plan = FullGameAnalysisPlan.fromGame(game);
    expect(plan.canRun, isFalse);
  });
}
