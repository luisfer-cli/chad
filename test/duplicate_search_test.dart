import 'package:chad/services/duplicate_search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('identifica candidatas con la misma línea y conserva las anotaciones', () {
    const headers = '[Event "Torneo"]\n[Date "2024.02.03"]\n[White "Ana"]\n[Black "Luis"]\n\n';
    final games = [
      '${headers}1. e4 e5 2. Nf3 *',
      '${headers}1. e4 {comentario} e5 2. Nf3 *',
      '${headers}1. d4 d5 *',
      '[Event "Otro"]\n[White "Ana"]\n[Black "Luis"]\n\n1. e4 e5 2. Nf3 *',
    ];
    expect(findGameDuplicateCandidates(games), [1]);
    expect(findExactDuplicateIndexes(games), isEmpty);
  });
}
