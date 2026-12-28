import 'dart:io';

import 'package:chad/models/pgn_database.dart';
import 'package:chad/services/duplicate_pgn_merge.dart';
import 'package:chad/services/sqlite_game_archive.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _header = '[Event "Prueba"]\n[White "Ana"]\n[Black "Luis"]\n';
final _first = PgnGame.parseAll('$_header[CHADTags "mías"]\n\n1. e4! {Original} e5 *').single;
final _second = PgnGame.parseAll('$_header[CHADTags "estudio"]\n\n'
  '1. e4 \$14 {Otra nota} (1. d4 d5 {Plan}) e5 *').single;

void main() {
  sqfliteFfiInit();

  test('previsualiza comentarios y ramas nuevas conservando NAG y etiquetas', () {
    final preview = DuplicateMergePreview.create(_first, _second)!;
    final game = chess.PgnGame.parsePgn(preview.pgn);
    expect(preview.comments, containsAll([contains('Otra nota'), contains('Plan')]));
    expect(preview.variations.single, contains('d4 d5'));
    expect(game.moves.children.map((node) => node.data.san), ['e4', 'd4']);
    expect(game.moves.children.first.data.nags, containsAll([1, 14]));
    expect(game.moves.children.first.data.comments, containsAll(['Original', 'Otra nota']));
    expect(game.headers['CHADTags'], 'mías, estudio');
    expect(DuplicateMergePreview.create(_first, PgnGame.parseAll('$_header\n1. d4 d5 *').single), isNull);
  });

  test('fusiona y deshace en SQLite; una copia modificada invalida la confirmación', () async {
    final folder = await Directory.systemTemp.createTemp('chad-merge-');
    final db = SqliteGameArchive('${folder.path}/test.chad', factory: databaseFactoryFfi);
    addTearDown(() async { await db.close(); await folder.delete(recursive: true); });
    await db.addGames([_first, _second]);
    final preview = DuplicateMergePreview.create(_first, _second)!;
    await expectLater(db.mergeDuplicateGames(keeper: 0, duplicate: 1,
      expectedKeeper: _first.raw, expectedDuplicate: 'desactualizada', merged: preview.pgn), throwsStateError);
    expect(await db.count(), 2);
    final undo = await db.mergeDuplicateGames(keeper: 0, duplicate: 1,
      expectedKeeper: _first.raw, expectedDuplicate: _second.raw, merged: preview.pgn);
    expect(await db.count(), 1);
    expect((await db.readGame(0)).raw, contains('Otra nota'));
    expect((await db.removedGames()).single.index, 1);
    await db.undoDuplicateMerge(undo);
    expect(await db.count(), 2);
    expect((await db.readGame(0)).raw, _first.raw);
    expect((await db.readGame(1)).raw, _second.raw);
  });
}
