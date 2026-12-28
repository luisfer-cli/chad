import 'package:chad/features/analysis/engine_line.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('interpreta líneas MultiPV y evaluación', () {
    final line = EngineLine.parse(
      'info depth 12 multipv 2 score cp 35 pv d2d4 d7d5 c2c4', chess.Chess.initial)!;
    expect(line.index, 2);
    expect(line.evaluation, '+0.35');
    expect(line.san, ['d4', 'd5', 'c4']);
    expect(line.uci.first, 'd2d4');
  });

  test('las puntuaciones y los mates también se muestran desde blancas en turno de negras', () {
    final start = chess.Chess.initial;
    final afterE4 = start.play(start.parseSan('e4')!);
    expect(EngineLine.parse('info score cp 35 pv e7e5', afterE4)?.evaluation, '-0.35');
    expect(EngineLine.parse('info score cp -35 pv e7e5', afterE4)?.evaluation, '+0.35');
    expect(EngineLine.parse('info score mate 2 pv e7e5', afterE4)?.evaluation, 'M-2');
    expect(EngineLine.parse('info score mate -2 pv e7e5', afterE4)?.evaluation, 'M+2');
  });

  test('ignora movimientos ilegales y usa variante uno por defecto', () {
    final line = EngineLine.parse('info score mate -2 pv e2e4 e2e3', chess.Chess.initial)!;
    expect(line.index, 1);
    expect(line.evaluation, 'M-2');
    expect(line.san, ['e4']);
    expect(EngineLine.parse('info depth 1 pv e2e5', chess.Chess.initial), isNull);
    expect(EngineLine.parse('bestmove e2e4', chess.Chess.initial), isNull);
  });
}
