import 'dart:math';

import 'package:chad/models/repertoire_training.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter_test/flutter_test.dart';

void main() {
  const pgn = '[Event "Aperturas"]\n[Result "*"]\n\n1. e4 (1. d4 d5) e5 *';

  test('acepta distintas ramas y responde con una jugada registrada', () {
    for (final san in ['e4', 'd4']) {
      final training = RepertoireTraining.fromPgn(pgn, chess.Side.white, random: Random(1));
      final move = training.current.position.parseSan(san)!;
      expect(training.play(move), isTrue);
      expect(training.complete, isTrue);
      expect(training.canGrade, isTrue);
      expect(training.remembered, isTrue);
      expect(training.plies, 2);
    }
  });

  test('errores y pistas afectan el resultado del repaso', () {
    final training = RepertoireTraining.fromPgn(pgn, chess.Side.white, random: Random(1));
    expect(training.play(training.current.position.parseSan('c4')!), isFalse);
    expect(training.mistakes, 1);
    expect(training.hint(), containsAll(['e4', 'd4']));
    expect(training.play(training.current.position.parseSan('e4')!), isTrue);
    expect(training.remembered, isFalse);
  });

  test('no programa un repaso si el usuario no jugó', () {
    final training = RepertoireTraining.fromPgn(
      '[Event "Corta"]\n\n1. e4 *', chess.Side.black, random: Random(1));
    expect(training.complete, isTrue);
    expect(training.canGrade, isFalse);
  });

  test('rechaza PGN con movimientos inválidos en variantes', () {
    expect(() => RepertoireTraining.fromPgn(
      '[Event "Inválida"]\n\n1. e4 (1. e5) *', chess.Side.white), throwsFormatException);
  });
}
