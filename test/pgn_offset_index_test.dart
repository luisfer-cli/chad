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
