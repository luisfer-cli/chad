import 'dart:io';

import 'package:chad/services/pgn_offset_index.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  test('indexa por bytes UTF-8, pagina, persiste y detecta cambios', () async {
    final dir = await Directory.systemTemp.createTemp('chad_index_');
    addTearDown(() => dir.delete(recursive: true));
    const first = '[Event "Torneo"]\r\n[White "José"]\r\n[Black "Ana"]\r\n\r\n1. e4 {ñ} *';
    const second = '[Event "Otro"]\n[White "李"]\n[Black "Eva"]\n\n1. d4 *';
    final file = File('${dir.path}/partidas.pgn');
    await file.writeAsString('$first\r\n\r\n$second\n');
    final index = PgnOffsetIndex(factory: databaseFactoryFfi, databasePath: '${dir.path}/index.db');
    expect(await index.ensureIndexed(file.path), 2);
    expect((await index.page(file.path, offset: 1, limit: 1)).single.white, '李');
    expect((await index.readGame(file.path, 0)).raw, first);
    expect((await index.readGame(file.path, 1)).raw, second);
    await index.close();
    final reopened = PgnOffsetIndex(factory: databaseFactoryFfi, databasePath: '${dir.path}/index.db');
    expect(await reopened.ensureIndexed(file.path), 2);
    await file.writeAsString('$first\n');
    await expectLater(reopened.readGame(file.path, 0), throwsStateError);
    expect(await reopened.ensureIndexed(file.path), 1);
    await reopened.close();
  });

  test('conserva offsets entre bloques y lotes, incluso en la última página', () async {
    final dir = await Directory.systemTemp.createTemp('chad_index_batches_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/partidas.pgn');
    final index = PgnOffsetIndex(factory: databaseFactoryFfi, databasePath: '${dir.path}/index.db');
    addTearDown(index.close);
    final longComment = List.filled(70000, 'ñ').join();
    const count = 2100;
    String game(int i) => '[Event "Torneo $i"]\r\n[White "José"]\r\n'
        '\r\n1. e4${i == 1023 ? ' {$longComment}' : ''} *';
    await file.writeAsString(List.generate(count, game).join('\r\n\r\n'));

    expect(await index.ensureIndexed(file.path), count);
    final boundaryPage = await index.page(file.path, offset: 1023, limit: 3);
    expect(boundaryPage.map((game) => game.index), [1023, 1024, 1025]);
    expect(boundaryPage.first.event, 'Torneo 1023');
    expect((await index.readGame(file.path, 1023)).raw, game(1023));
    expect((await index.readGame(file.path, 1024)).raw, game(1024));
    expect((await index.page(file.path, offset: count - 1)).single.index, count - 1);
    expect((await index.readGame(file.path, count - 1)).raw, game(count - 1));
    expect(await index.page(file.path, offset: count), isEmpty);
  });

  test('un fallo después de escribir un lote no deja un índice parcial', () async {
    final dir = await Directory.systemTemp.createTemp('chad_index_rollback_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/partidas.pgn');
    final dbPath = '${dir.path}/index.db';
    final index = PgnOffsetIndex(factory: databaseFactoryFfi, databasePath: dbPath);
    addTearDown(index.close);
    await file.writeAsString('[Event "Original"]\n\n1. e4 *');
    expect(await index.ensureIndexed(file.path), 1);
    await file.writeAsString(List.filled(1100, '[Event "Nueva"]\n\n1. d4 *\n\n').join());
    await file.writeAsBytes([255], mode: FileMode.append);
    await expectLater(index.ensureIndexed(file.path), throwsFormatException);

    await index.close();
    final db = await databaseFactoryFfi.openDatabase(dbPath);
    addTearDown(db.close);
    expect((await db.query('sources')).single['count'], 1);
    expect((await db.query('games')).single['event'], 'Original');
  });

  test('indexa un PGN sin Event como una única partida', () async {
    final dir = await Directory.systemTemp.createTemp('chad_index_noevent_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/partida.pgn');
    await file.writeAsString('[White "Ana"]\n[Black "Luis"]\n\n1. e4 *');
    final index = PgnOffsetIndex(factory: databaseFactoryFfi, databasePath: '${dir.path}/index.db');
    expect(await index.ensureIndexed(file.path), 1);
    expect((await index.page(file.path, offset: 0)).single.white, 'Ana');
    expect((await index.readGame(file.path, 0)).white, 'Ana');
    await index.close();
  });
}
