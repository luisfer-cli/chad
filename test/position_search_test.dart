import 'package:chad/services/position_search.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('encuentra transposiciones y variantes, contando una partida una vez', () {
    final initial = chess.Chess.initial;
    final e4 = initial.play(initial.parseSan('e4')!);
    final result = searchPosition({'fen': e4.fen, 'games': <String>[
      '[Event "A"]\n[Result "1-0"]\n\n1. e4 e5 (1... c5) *',
      '[Event "B"]\n[Result "0-1"]\n\n1. d4 d5 *',
      '[Event "C"]\n[Result "1/2-1/2"]\n\n1. Nf3 (1. e4 c5) d5 *',
    ]});
    expect(result['matches'], [0, 2]);
    expect(result['continuations'], {'e5': 1, 'c5': 2});
    expect((result['results'] as Map)['1-0'], 1);
    expect((result['results'] as Map)['1/2-1/2'], 1);
  });

  test('valida la sintaxis FEN de la búsqueda', () {
    expect(isSearchFen(chess.Chess.initial.fen), isTrue);
    expect(isSearchFen('8/8/8/8/8/8/8/K6k w - -'), isTrue);
    expect(isSearchFen('8/8/8/8/8/8/8/K7k w - -'), isFalse);
    expect(isSearchFen('8/8/8/8/8/8/8/K6k x - -'), isFalse);
    expect(isSearchFen('8/8/8/8/8/8/8/K6k w - - 0 0'), isFalse);
  });

  test('la comparación ignora los contadores pero no el turno ni enroques', () {
    expect(positionKey('8/8/8/8/8/8/8/K6k w - - 4 30'),
        positionKey('8/8/8/8/8/8/8/K6k w - - 0 1'));
    expect(positionKey('8/8/8/8/8/8/8/K6k w - - 4 30'),
        isNot(positionKey('8/8/8/8/8/8/8/K6k b - - 4 30')));
  });
}
