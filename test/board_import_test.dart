import 'package:chad/models/board_import.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('conserva variantes y comentarios al importar una partida', () {
    const pgn = '[Event "Prueba"]\n\n1. e4 {idea} e5 (1... c5) 2. Nf3 *';
    final imported = BoardImport.parse(pgn);
    final parsed = chess.PgnGame.parsePgn(imported.pgn);
    expect(imported.pgn, contains('idea'));
    expect(parsed.moves.children.first.children, hasLength(2));
    expect(parsed.headers['Event'], 'Prueba');
  });

  test('admite FEN y conserva turno y posición inicial', () {
    const fen = '8/8/8/8/8/8/4k3/6K1 b - - 0 1';
    final imported = BoardImport.parse(fen);
    final parsed = chess.PgnGame.parsePgn(imported.pgn);
    expect(parsed.headers['FEN'], fen);
    expect(imported.position.turn, chess.Side.black);
  });

  test('rechaza varias partidas, texto vacío y jugadas ilegales', () {
    expect(() => BoardImport.parse(''), throwsFormatException);
    expect(() => BoardImport.parse('[Event "A"]\n\n1. e4 *\n\n[Event "B"]\n\n1. d4 *'), throwsFormatException);
    expect(() => BoardImport.parse('[Event "A"]\n\n1. e4 (1. e5) *'), throwsFormatException);
  });
}
