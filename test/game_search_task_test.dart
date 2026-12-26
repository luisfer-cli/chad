import 'package:chad/models/game_filter.dart';
import 'package:chad/models/pgn_database.dart';
import 'package:chad/services/game_search_task.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const games = [
    '[Event "Z"]\n[White "Ana"]\n[Black "Luis"]\n[Date "2024.01.01"]\n\n1. e4 *',
    '[Event "A"]\n[White "Ana"]\n[Black "Luis"]\n[Date "2020.01.01"]\n\n1. d4 *',
    '[Event "B"]\n[White "Beto"]\n[Black "Luis"]\n\n1. c4 *',
  ];
  test('filtra y ordena en segundo plano conservando índices originales', () async {
    final task = GameSearchTask(games: games, filter: const GameFilter(white: 'Ana'), query: '', sort: 'event');
    expect(await task.result, [1, 0]);
  });
  test('la búsqueda reutiliza las partidas interpretadas sin cambiar resultados', () async {
    final parsed = games.map((raw) => PgnGame.parseAll(raw).single).toList();
    final fromText = GameSearchTask(games: games, filter: const GameFilter(white: 'Ana'),
      query: '', sort: 'event');
    final fromParsed = GameSearchTask.fromParsed(games: parsed, filter: const GameFilter(white: 'Ana'),
      query: '', sort: 'event');
    expect(await fromParsed.result, await fromText.result);
  });

  test('permite cancelar la búsqueda', () async {
    final task = GameSearchTask(games: List.filled(500, games.first), filter: const GameFilter(), query: 'Ana', sort: 'original');
    final cancelled = expectLater(task.result, throwsA(isA<GameSearchCancelled>()));
    task.cancel();
    await cancelled;
  });
}
