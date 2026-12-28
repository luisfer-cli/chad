import 'package:flutter_test/flutter_test.dart';
import 'package:chad/models/pgn_database.dart';

void main() {
  test('muestra tablas con ½ sin alterar el resultado canónico del PGN', () {
    final game = PgnGame.parseAll('1. e4 e5 1/2-1/2 {Tablas}').single;
    expect(displayGameResult(game.result), '½-½');
    expect(game.result, '1/2-1/2');
    expect(game.raw, contains('1/2-1/2'));
  });
  test('parses tags and movetext from a PGN game', () {
    final games = PgnGame.parseAll('''
[Event "Casual"]
[White "Ada"]
[Black "Turing"]
[Result "1-0"]

1. e4 e5 2. Nf3 Nc6 1-0
''');

    expect(games, hasLength(1));
    expect(games.single.white, 'Ada');
    expect(games.single.black, 'Turing');
    expect(games.single.result, '1-0');
    expect(games.single.moves, contains('e4 e5'));
  });
}
