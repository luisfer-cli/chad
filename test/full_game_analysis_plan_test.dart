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

  test('envía el historial UCI de la principal con el enroque normalizado', () {
    final game = PgnGame.parseAll('1. e4 e5 2. Nf3 Nc6 3. Bc4 Nf6 4. O-O *').single;
    final plan = FullGameAnalysisPlan.fromGame(game);
    expect(plan.positionCommand(0), 'position fen ${plan.steps.first.fen}');
    expect(plan.positionCommand(7), endsWith(' moves e2e4 e7e5 g1f3 b8c6 f1c4 g8f6 e1h1'));
  });

  test('compara evaluaciones desde blancas aunque cambie el turno', () {
    expect(formatFullGameScore(score: 52, mate: false, whiteToMove: true), '+0.52');
    expect(formatFullGameScore(score: 52, mate: false, whiteToMove: false), '-0.52');
    expect(formatFullGameScore(score: 3, mate: true, whiteToMove: false), 'M-3');
    expect(formatFullGameScore(score: 0, mate: true, whiteToMove: true), 'Mate negras');
  });

  test('una partida sin jugadas no arranca el motor', () {
    const game = PgnGame(tags: {}, moves: '', raw: '[Event "Prueba"]\n\n*');
    final plan = FullGameAnalysisPlan.fromGame(game);
    expect(plan.canRun, isFalse);
  });
}
