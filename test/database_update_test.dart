import 'dart:convert';
import 'dart:io';

import 'package:chad/models/pgn_database.dart';
import 'package:chad/services/database_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FailingRemoveStore extends DatabaseStore {
  @override
  Future<PgnDatabase> removeGames(PgnDatabase database, Set<int> indexes) async => throw StateError('error simulado');
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('sincroniza por ID sin sobrescribir anotaciones y rechaza identificadores ausentes', () async {
    final directory = await Directory.systemTemp.createTemp('chad_sync_');
    addTearDown(() => directory.delete(recursive: true));
    const existing = '[Event "Lichess"]\n[Site "https://lichess.org/abcdefgh"]\n\n1. e4 {nota local} *';
    const repeated = '[Event "Lichess"]\n[Site "https://lichess.org/abcdefgh"]\n\n1. e4 *';
    const added = '[Event "Lichess"]\n[Site "https://lichess.org/ijklmnop"]\n\n1. d4 *';
    final file = File('${directory.path}/sync.pgn');
    await file.writeAsString(existing);
    final db = PgnDatabase(name: 'sync.pgn', path: file.path, games: PgnGame.parseAll(existing));
    final store = DatabaseStore();
    final (updated, count) = await store.syncProfileGames(db, '$repeated\n\n$added\n\n$added', provider: 'lichess');
    expect(count, 1);
    expect(updated.games, hasLength(2));
    expect(updated.games.first.raw, existing);
    expect((await store.syncProfileGames(updated, '$repeated\n\n$added', provider: 'lichess')).$2, 0);
    await expectLater(store.syncProfileGames(updated, '[Event "Sin ID"]\n\n1. e4 *', provider: 'lichess'), throwsFormatException);
    expect(await file.readAsString(), contains('{nota local}'));
  });

  test('unifica jugadores con copia y rechaza una base modificada externamente', () async {
    final directory = await Directory.systemTemp.createTemp('chad_names_');
    addTearDown(() => directory.delete(recursive: true));
    const source = '[Event "Torneo"]\n[White "A. Perez"]\n[Black "Perez, Ana"]\n\n1. e4 {A. Perez} *\n\n'
      '[Event "Torneo"]\n[White "Otro"]\n[Black "A. Perez"]\n\n1. d4 *';
    final file = File('${directory.path}/nombres.pgn');
    await file.writeAsString(source);
    final db = PgnDatabase(name: 'nombres.pgn', path: file.path, games: PgnGame.parseAll(source));
    final store = DatabaseStore();
    final (updated, backup) = await store.normalizeNames(db, players: true, from: 'A. Perez', to: 'Perez, Ana');
    expect(updated.games.first.white, 'Perez, Ana');
    expect(updated.games.last.black, 'Perez, Ana');
    expect(updated.games.first.raw, contains('{A. Perez}'));
    expect(backup, isNotNull);
    expect(await backup!.readAsString(), source);
    await expectLater(store.normalizeNames(db, players: true, from: 'A. Perez', to: 'Otro'), throwsStateError);
    final restored = await store.restoreBackup(updated, backup);
    expect(restored.games.first.white, 'A. Perez');
  });

  test('las bases recientes no leen PGN hasta abrir la base seleccionada', () async {
    final directory = await Directory.systemTemp.createTemp('chad_recent_');
    addTearDown(() => directory.delete(recursive: true));
    final invalid = File('${directory.path}/invalida.pgn');
    final valid = File('${directory.path}/valida.pgn');
    await invalid.writeAsBytes([0xff]);
    await valid.writeAsString('[Event "Una"]\n\n1. e4 *');
    SharedPreferences.setMockInitialValues({'recent_pgn_paths_v1': [invalid.path, valid.path]});
    final store = DatabaseStore();
    final recent = await store.recentSummaries();
    expect(recent.map((entry) => entry.path), [invalid.path, valid.path]);
    expect(recent.last.gameCount, isNull);
    final opened = await store.openRecent(recent.last);
    expect(opened.games, hasLength(1));
    expect((await store.recentSummaries()).last.gameCount, 1);
    await expectLater(store.openRecent(recent.first),
      throwsA(anyOf(isA<FileSystemException>(), isA<FormatException>())));
  });

  test('invalida el recuento derivado si el PGN cambia fuera de la aplicación', () async {
    final directory = await Directory.systemTemp.createTemp('chad_count_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/base.pgn');
    await file.writeAsString('[Event "A"]\n\n1. e4 *');
    SharedPreferences.setMockInitialValues({'recent_pgn_paths_v1': [file.path]});
    final store = DatabaseStore();
    await store.openRecent((await store.recentSummaries()).single);
    expect((await store.recentSummaries()).single.gameCount, 1);
    await file.writeAsString('[Event "A"]\n\n1. e4 *\n\n[Event "B"]\n\n1. d4 *');
    expect((await store.recentSummaries()).single.gameCount, isNull);
    final reopened = await store.openRecent((await store.recentSummaries()).single);
    expect(reopened.games, hasLength(2));
    expect((await store.recentSummaries()).single.gameCount, 2);
  });

  test('importa por bloques sin alterar bytes ni sobrescribir otra base', () async {
    final directory = await Directory.systemTemp.createTemp('chad_stream_');
    addTearDown(() => directory.delete(recursive: true));
    final store = DatabaseStore(documentsDirectory: () async => directory);
    final bytes = utf8.encode('\ufeff[Event "Torneo"]\r\n[White "José"]\r\n\r\n'
        '1. e4 {anotación} (1. d4) *\r\n');
    final progress = <double>[];
    final input = Stream<List<int>>.fromIterable(bytes.map((byte) => [byte]));
    final first = (await store.importPgnStream('torneo.pgn', input,
      totalBytes: bytes.length, onProgress: progress.add))!;
    final second = (await store.importPgnStream('torneo.pgn', Stream.value([42])))!;

    expect(first.name, 'torneo.pgn');
    expect(second.name, 'torneo_1.pgn');
    expect(first.sizeBytes, bytes.length);
    expect(await File(first.path).readAsBytes(), bytes);
    expect((await store.openRecent(first)).games.single.white, 'José');
    expect(progress, orderedEquals([...progress]..sort()));
    expect(progress.last, 1);
    expect((await store.recentSummaries()).map((item) => item.path), [second.path, first.path]);
  });

  test('una importación cancelada o con UTF-8 inválido no se publica', () async {
    final directory = await Directory.systemTemp.createTemp('chad_stream_failure_');
    addTearDown(() => directory.delete(recursive: true));
    final store = DatabaseStore(documentsDirectory: () async => directory);
    final library = Directory('${directory.path}/databases');
    var cancelled = false;
    var requestedSecondChunk = false;
    Stream<List<int>> chunks() async* {
      yield [42];
      requestedSecondChunk = true;
      yield [42];
    }

    expect(await store.importPgnStream('cancel.pgn', chunks(), totalBytes: 2,
      onProgress: (_) => cancelled = true, isCancelled: () => cancelled), isNull);
    expect(requestedSecondChunk, isFalse);
    // The incomplete sequence can only be rejected when the decoder closes.
    await expectLater(store.importPgnStream('invalido.pgn',
      Stream.fromIterable(<List<int>>[[42], [0xc3]])), throwsFormatException);
    expect(await store.recentSummaries(), isEmpty);
    expect(await library.list().toList(), isEmpty);
  });

  test('la biblioteca detecta bases grandes sin leer su contenido', () async {
    final directory = await Directory.systemTemp.createTemp('chad_large_route_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/grande.pgn');
    final handle = await file.open(mode: FileMode.write);
    try {
      await handle.truncate(8 * 1024 * 1024);
    } finally {
      await handle.close();
    }
    SharedPreferences.setMockInitialValues({'recent_pgn_paths_v1': [file.path]});
    final store = DatabaseStore();
    final entry = (await store.recentSummaries()).single;
    expect(entry.prefersIndexed, isTrue);
    expect(entry.gameCount, isNull);
  });

  test('importa descargas en bases nuevas sin sobrescribir archivos existentes', () async {
    final directory = await Directory.systemTemp.createTemp('chad_profile_');
    addTearDown(() => directory.delete(recursive: true));
    final store = DatabaseStore(documentsDirectory: () async => directory);
    const game = '[Event "Una"]\n[White "A"]\n[Black "B"]\n\n1. e4 {nota} *';
    final first = await store.importPgnText('lichess_alice', game);
    final second = await store.importPgnText('lichess_alice', '$game\n\n$game');
    expect(first.path, isNot(second.path));
    expect(await File(first.path).readAsString(), contains('{nota}'));
    expect(second.games, hasLength(2));
    expect((await store.recent()).map((item) => item.path), containsAll([first.path, second.path]));
    await expectLater(store.importPgnText('vacío', 'no es un PGN'), throwsFormatException);
    expect((await store.recent()), hasLength(2));
  });

  test('agrega un PGN completo conservando la posición y variantes', () async {
    final directory = await Directory.systemTemp.createTemp('chad_append_');
    addTearDown(() => directory.delete(recursive: true));
    const existing = '[Event "Anterior"]\n\n1. d4 *';
    const raw = '[Event "Importada"]\n[SetUp "1"]\n[FEN "8/8/8/8/8/8/4k3/6K1 b - - 0 1"]\n\n1... Kd3 {idea} *';
    final file = File('${directory.path}/base.pgn');
    await file.writeAsString(existing);
    final db = PgnDatabase(name: 'base.pgn', path: file.path, games: PgnGame.parseAll(existing));
    final result = await DatabaseStore().appendPgn(db, raw);
    expect(result.games, hasLength(2));
    expect(result.games.last.raw, raw);
    expect(await file.readAsString(), contains('[FEN "8/8/8/8/8/8/4k3/6K1 b - - 0 1"]'));
  });

  test('selección por índice conserva duplicados y copia PGN íntegros', () async {
    final directory = await Directory.systemTemp.createTemp('chad_bulk_');
    addTearDown(() => directory.delete(recursive: true));
    const game = '[Event "Una"]\n[White "A"]\n[Black "B"]\n\n1. e4 {nota} *';
    const other = '[Event "Otra"]\n[White "C"]\n[Black "D"]\n\n1. d4 *';
    final source = File('${directory.path}/source.pgn');
    final target = File('${directory.path}/target.pgn');
    await source.writeAsString('; encabezado\n$game\n\n$game\n\n$other');
    await target.writeAsString(other);
    final from = PgnDatabase(name: 'source.pgn', path: source.path, games: PgnGame.parseAll(await source.readAsString()));
    final to = PgnDatabase(name: 'target.pgn', path: target.path, games: PgnGame.parseAll(other));
    final store = DatabaseStore();
    expect(store.duplicateGroups(from).values.single, [0, 1]);
    final copied = await store.copyGames(from, to, {1});
    expect(copied.games, hasLength(2));
    expect(copied.games.last.raw, game);
    final removed = await store.removeGames(from, {0, 2});
    expect(removed.games.single.raw, game);
    expect(await source.readAsString(), startsWith('; encabezado\n'));
    expect(await store.backups(removed), hasLength(1));
  });

  test('combina bases omitiendo únicamente duplicados exactos', () async {
    final directory = await Directory.systemTemp.createTemp('chad_merge_');
    addTearDown(() => directory.delete(recursive: true));
    const game = '[Event "Una"]\n\n1. e4 {nota} *';
    const different = '[Event "Una"]\n\n1. e4 {otra nota} *';
    final target = File('${directory.path}/target.pgn');
    final source = File('${directory.path}/source.pgn');
    await target.writeAsString(game);
    await source.writeAsString('$game\n\n$different');
    final to = PgnDatabase(name: 'target', path: target.path, games: PgnGame.parseAll(game));
    final from = PgnDatabase(name: 'source', path: source.path, games: PgnGame.parseAll(await source.readAsString()));
    final merged = await DatabaseStore().merge(to, from, skipExactDuplicates: true);
    expect(merged.games, hasLength(2));
    expect(merged.games.last.raw, different);
  });

  test('etiqueta solo las partidas seleccionadas y permite deshacer sin perder PGN', () async {
    final directory = await Directory.systemTemp.createTemp('chad_labels_');
    addTearDown(() => directory.delete(recursive: true));
    const game = '[Event "Una"]\r\n[White "A"]\r\n[Black "B"]\r\n\r\n1. e4 {nota} *';
    final file = File('${directory.path}/games.pgn');
    await file.writeAsString('$game\r\n\r\n$game');
    final original = await file.readAsString();
    final database = PgnDatabase(name: 'games.pgn', path: file.path, games: PgnGame.parseAll(original));
    final store = DatabaseStore();
    final (updated, backup) = await store.setGameLabels(database, {1}, ['Trabajo', 'Revisar']);
    expect(updated.games, hasLength(2));
    expect(updated.games.first.raw, database.games.first.raw);
    expect(updated.games.last.tags['CHADTags'], 'Trabajo, Revisar');
    expect(updated.games.last.raw, contains('{nota}'));
    expect(await file.readAsString(), contains('[Event "Una"]\r\n[CHADTags "Trabajo, Revisar"]\r\n'));
    final undone = await store.restoreBackup(updated, backup!);
    expect(await file.readAsString(), original);
    expect(undone.games.last.tags.containsKey('CHADTags'), isFalse);
  });

  test('un traslado parcial conserva la copia y notifica que debe revisarse', () async {
    final directory = await Directory.systemTemp.createTemp('chad_move_');
    addTearDown(() => directory.delete(recursive: true));
    const game = '[Event "Una"]\n\n1. e4 *';
    final source = File('${directory.path}/source.pgn');
    final target = File('${directory.path}/target.pgn');
    await source.writeAsString(game);
    await target.writeAsString('');
    final from = PgnDatabase(name: 'source', path: source.path, games: PgnGame.parseAll(game));
    final to = PgnDatabase(name: 'target', path: target.path, games: const []);
    await expectLater(_FailingRemoveStore().moveGames(from, to, {0}), throwsA(isA<PartialMoveException>()));
    expect(await source.readAsString(), game);
    expect((await target.readAsString()).trim(), game);
  });

  test('mueve bases a la papelera y permite restaurar sin sobrescribir', () async {
    final directory = await Directory.systemTemp.createTemp('chad_trash_');
    addTearDown(() => directory.delete(recursive: true));
    const game = '[Event "Una"]\n\n1. e4 *';
    final source = File('${directory.path}/base.pgn');
    await source.writeAsString(game);
    final database = PgnDatabase(name: 'base.pgn', path: source.path, games: PgnGame.parseAll(game));
    final store = DatabaseStore();
    await store.deleteDatabase(database);
    expect(await source.exists(), isFalse);
    final entries = await store.deletedDatabases(parentDirectory: directory.path);
    expect(entries.single.name, 'base.pgn');
    await source.writeAsString('otra base');
    await expectLater(store.restoreDeletedDatabase(entries.single), throwsA(isA<FileSystemException>()));
    expect(await source.readAsString(), 'otra base');
    await source.delete();
    final restored = await store.restoreDeletedDatabase(entries.single);
    expect(await File(restored.path).readAsString(), game);
    expect(await store.deletedDatabases(parentDirectory: directory.path), isEmpty);
  });

  test('operaciones en lote rechazan bases modificadas externamente', () async {
    final directory = await Directory.systemTemp.createTemp('chad_bulk_stale_');
    addTearDown(() => directory.delete(recursive: true));
    const game = '[Event "Una"]\n\n1. e4 *';
    final source = File('${directory.path}/source.pgn');
    final target = File('${directory.path}/target.pgn');
    await source.writeAsString(game);
    await target.writeAsString(game);
    final from = PgnDatabase(name: 'source', path: source.path, games: PgnGame.parseAll(game));
    final to = PgnDatabase(name: 'target', path: target.path, games: PgnGame.parseAll(game));
    await target.writeAsString('[Event "Cambio"]\n\n1. d4 *');
    await expectLater(DatabaseStore().copyGames(from, to, {0}), throwsStateError);
    expect(await source.readAsString(), game);
    expect(await target.readAsString(), contains('Cambio'));
  });

  test('duplica y renombra sin reemplazar otra base y conserva respaldos', () async {
    final directory = await Directory.systemTemp.createTemp('chad_manage_');
    addTearDown(() => directory.delete(recursive: true));
    const game = '[Event "Una"]\n\n1. e4 *';
    final source = File('${directory.path}/source.pgn');
    await source.writeAsString(game);
    final database = PgnDatabase(name: 'source.pgn', path: source.path, games: PgnGame.parseAll(game));
    final store = DatabaseStore();
    final copy = await store.duplicateDatabase(database, 'copia');
    expect(await File(copy.path).readAsString(), game);
    await expectLater(store.renameDatabase(database, 'copia'), throwsA(isA<FileSystemException>()));
    final edited = await store.updateGame(database, database.games.first,
      white: 'A', black: 'B', event: 'Una', date: '2024.01.01', result: '*', moves: '1. e4');
    final renamed = await store.renameDatabase(edited, 'renombrada');
    expect(await File(source.path).exists(), isFalse);
    expect(await store.backups(renamed), hasLength(1));
    expect(renamed.games.single.white, 'A');
    expect(await File(copy.path).readAsString(), game);
  });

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
