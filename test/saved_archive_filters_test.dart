import 'package:chad/services/saved_archive_filters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('guarda y recupera filtros combinados por base sin mezclarlos', () async {
    SharedPreferences.setMockInitialValues({});
    const one = SavedArchiveFilters('/bases/uno.chad');
    const two = SavedArchiveFilters('/bases/dos.chad');
    const fen = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
    await one.save(const SavedArchiveFilter('Repertorio', player: 'Ana', result: '1/2-1/2', fen: fen));
    final saved = (await one.load()).single;
    expect(saved.player, 'Ana');
    expect(saved.result, '1/2-1/2');
    expect(saved.fen, fen);
    expect(await two.load(), isEmpty);
    await one.save(const SavedArchiveFilter('REPERTORIO', result: '0-1'));
    expect((await one.load()).single.result, '0-1');
    await one.remove('REPERTORIO');
    expect(await one.load(), isEmpty);
  });
}
