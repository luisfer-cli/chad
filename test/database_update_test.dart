import 'dart:io';

import 'package:chad/models/pgn_database.dart';
import 'package:chad/services/database_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('editar y eliminar una partida duplicada no modifica las otras', () async {
    final directory = await Directory.systemTemp.createTemp('chad_test_');
    addTearDown(() => directory.delete(recursive: true));
    const pgn = '[Event "Evento"]\n[Site "Madrid"]\n[Round "3"]\n'
        '[White "A"]\n[Black "B"]\n[Result "*"]\n[ECO "C20"]\n\n1. e4 *';
    final file = File('${directory.path}/test.pgn');
    await file.writeAsString('; cabecera conservada\n$pgn\n\n$pgn');
    final database = PgnDatabase(name: 'test', path: file.path,
        games: PgnGame.parseAll(await file.readAsString()));
    final updated = await DatabaseStore().updateGame(database, database.games.first,
      white: 'Nuevo', black: 'B', event: 'Evento', date: '2024.01.01',
      result: '*', moves: '1. e4');
    expect(updated.games.length, 2);
    expect(updated.games.first.white, 'Nuevo');
    expect(updated.games.last.white, 'A');
    expect(updated.games.first.tags['Site'], 'Madrid');
    expect(updated.games.first.tags['Round'], '3');
    expect(updated.games.first.tags['ECO'], 'C20');
    expect(await file.readAsString(), startsWith('; cabecera conservada\n'));
    final removed = await DatabaseStore().removeGame(updated, updated.games.last);
    expect(removed.games.single.white, 'Nuevo');
    final backups = await DatabaseStore().backups(removed);
    expect(backups, hasLength(2));
    final restored = await DatabaseStore().restoreBackup(removed, backups.first);
    expect(restored.games, hasLength(2));
    expect((await DatabaseStore().backups(restored)).length, 3);
  });

  test('rechaza cambios si la base se modificó desde otra pantalla', () async {
    final directory = await Directory.systemTemp.createTemp('chad_stale_');
    addTearDown(() => directory.delete(recursive: true));
    const original = '[Event "Una"]\n[White "A"]\n[Black "B"]\n\n1. e4 *';
    final file = File('${directory.path}/test.pgn');
    await file.writeAsString(original);
    final database = PgnDatabase(name: 'test', path: file.path, games: PgnGame.parseAll(original));
    const external = '[Event "Otra"]\n[White "C"]\n[Black "D"]\n\n1. d4 *';
    await file.writeAsString(external);
    await expectLater(DatabaseStore().removeGame(database, database.games.first), throwsStateError);
    expect(await file.readAsString(), external);
  });
}
