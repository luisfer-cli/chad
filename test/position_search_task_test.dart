import 'package:chad/services/position_search.dart';
import 'package:chad/services/position_search_task.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const fen = 'rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2';
  const pgn = '[Event "Una"]\n[Result "1-0"]\n\n1. e4 e5 2. Nf3 1-0';

  test('la búsqueda por lotes conserva índices y resultados', () async {
    final games = List<String>.filled(70, pgn);
    final progress = <double>[];
    final task = PositionSearchTask(fen: fen, games: games, onProgress: progress.add);
    final result = await task.result;
    final expected = searchPosition({'fen': fen, 'games': games});
    expect(result, expected);
    expect(progress.last, 1);
  });

  test('la búsqueda se puede cancelar', () async {
    final task = PositionSearchTask(fen: fen, games: List<String>.filled(500, pgn));
    final cancelled = expectLater(task.result, throwsA(isA<PositionSearchCancelled>()));
    task.cancel();
    await cancelled;
  });
}
