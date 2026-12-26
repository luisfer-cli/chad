import 'package:chad/models/pgn_database.dart';
import 'package:chad/services/review_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const first = PgnGame(tags: {}, moves: '1. e4', raw: '1. e4 *');
  const second = PgnGame(tags: {}, moves: '1. d4', raw: '1. d4 *');
  const database = PgnDatabase(name: 'Una', path: '/one.pgn', games: [first, second]);

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('recuerda la partida y posición por base y tolera reordenaciones', () async {
    await ReviewProgress.save(database, 1, 'fen guardado');
    final progress = await ReviewProgress.load(database);
    expect(progress?.index, 1);
    expect(progress?.fen, 'fen guardado');
    const reordered = PgnDatabase(name: 'Una', path: '/one.pgn', games: [second, first]);
    expect((await ReviewProgress.load(reordered))?.index, 0);
    const other = PgnDatabase(name: 'Otra', path: '/two.pgn', games: [first, second]);
    expect(await ReviewProgress.load(other), isNull);
    const removed = PgnDatabase(name: 'Una', path: '/one.pgn', games: [first]);
    expect(await ReviewProgress.load(removed), isNull);
  });
}
