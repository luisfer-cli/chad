import 'dart:io';

import 'package:chad/models/pgn_database.dart';
import 'package:chad/services/database_store.dart';
import 'package:chad/services/position_search.dart';
import 'package:chad/services/sqlite_game_archive.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _first = '[Event "Primera"]\n[White "José"]\n[Result "1-0"]\n\n'
    '1. Nf3 (1. e4 {nota} e5 \$1) Nf6 2. Ng1 Ng8 3. e4 1-0';
const _second = '[Event "Segunda"]\n[White "李"]\n[Result "0-1"]\n\n1. d4 d5 0-1';
const _replacement = '[Event "Editada"]\n[White "Eva"]\n[Result "*"]\n\n1. c4 *';

void main() {
  sqfliteFfiInit();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('listar bases nativas no requiere consultar el directorio de documentos', () async {
    final store = DatabaseStore(documentsDirectory: () async => throw StateError('Directorio no disponible'));
    expect(await store.recentSummaries(includeNative: true), isEmpty);
  });

  test('convierte un PGN, pagina, edita una fila y exporta sin modificar el original', () async {
    final dir = await Directory.systemTemp.createTemp('chad_native_');
    addTearDown(() => dir.delete(recursive: true));
    final store = DatabaseStore(documentsDirectory: () async => dir, sqliteFactory: databaseFactoryFfi);
    final original = File('${dir.path}/partidas.pgn');
    final source = '$_first\r\n\r\n$_second';
    await original.writeAsString(source);
    final native = await store.createNativeCopy(RecentDatabase(name: 'partidas.pgn', path: original.path));
    final archive = SqliteGameArchive(native.path, factory: databaseFactoryFfi);
    addTearDown(archive.close);
    expect(native.isNative, isTrue);
    expect(await archive.count(), 2);
    expect((await archive.page(offset: 1, limit: 1)).single.white, '李');
    expect((await archive.readGame(0)).raw, _first);
    expect(await store.recentSummaries(), isEmpty);
    expect((await store.recentSummaries(includeNative: true)).single.path, native.path);

    await archive.updateGame(0, expectedRaw: _first, replacement: _replacement);
    await expectLater(archive.updateGame(0, expectedRaw: _first, replacement: _first), throwsStateError);
    expect((await archive.page(offset: 0)).first.event, 'Editada');
    expect((await archive.readGame(1)).raw, _second);
    final exported = (await store.exportNativeCopy(native))!;
    expect(PgnGame.parseAll(await File(exported.path).readAsString()).map((game) => game.raw),
      [_replacement, _second]);
    expect(await original.readAsString(), source);
  });

  test('la importación informa partidas detectadas y escritas en lotes', () async {
    final dir = await Directory.systemTemp.createTemp('chad_import_counts_');
    addTearDown(() => dir.delete(recursive: true));
    final store = DatabaseStore(documentsDirectory: () async => dir, sqliteFactory: databaseFactoryFfi);
    final input = File('${dir.path}/torneo.pgn');
    await input.writeAsString(List.filled(300, _second).join('\n\n'));
    final source = RecentDatabase(name: 'torneo.pgn', path: input.path);
    final detected = <int>[];
    final written = <int>[];
    final native = await store.createNativeCopy(source, scratchIndex: true, onGameProgress: (count, total) {
      if (total == null) { detected.add(count); }
      else { expect(total, 300); written.add(count); }
    });
    expect(detected.last, 300);
    expect(written, [0, 256, 300]);
    expect(native.gameCount, 300);

    var cancelled = false;
    await expectLater(store.createNativeCopy(source, scratchIndex: true, isCancelled: () => cancelled,
      onGameProgress: (count, total) { if (total != null && count == 256) cancelled = true; }),
      throwsA(isA<ArchiveOperationCancelled>()));
    expect((await store.workspaceCatalog()).map((entry) => entry.path), [native.path]);
  });

  test('copia, combina y mueve entre bases conservando identificadores de las partidas restantes', () async {
    final dir = await Directory.systemTemp.createTemp('chad_transfer_');
    addTearDown(() => dir.delete(recursive: true));
    final store = DatabaseStore(documentsDirectory: () async => dir, sqliteFactory: databaseFactoryFfi);
    final source = await store.newWorkspace('Origen', games: PgnGame.parseAll('$_first\n\n$_second'));
    final target = await store.newWorkspace('Destino', games: PgnGame.parseAll(_second));
    final a = store.openArchive(source), b = store.openArchive(target);
    addTearDown(a.close);
    addTearDown(b.close);
    final fen = chess.Chess.initial.fen;
    await b.ensurePositions();
    expect(await a.transferTo(b, skipDuplicates: true), 1);
    expect(await a.count(), 2);
    expect(await b.count(), 2);
    await b.ensurePositions();
    expect((await b.explore(fen))['matchCount'], 2);
    expect(await a.transferTo(b, ids: {0}, move: true), 1);
    expect((await a.findGames()).single.index, 1);
    expect((await b.findGames(from: 0)).map((game) => game.index), [1, 2]);
    expect(await a.setGamesRemoved({1}, removed: true), {1});
    expect(await a.count(), 0);
    expect(await a.setGamesRemoved({1}, removed: false), {1});
    expect((await a.findGames()).single.index, 1);
  });

  test('catálogo de jugadores incluye ambos colores y conserva las variantes al editar metadatos', () async {
    final dir = await Directory.systemTemp.createTemp('chad_players_');
    addTearDown(() => dir.delete(recursive: true));
    final store = DatabaseStore(documentsDirectory: () async => dir, sqliteFactory: databaseFactoryFfi);
    final games = PgnGame.parseAll('$_first\n\n${_second.replaceFirst('[White "李"]', '[White "李"]\n[Black "José"]')}');
    final entry = await store.newWorkspace('Jugadores', games: games);
    final archive = store.openArchive(entry);
    addTearDown(archive.close);
    expect(await archive.players(query: 'Jos'), [(name: 'José', games: 2)]);
    expect((await archive.findGames(player: 'José')).map((game) => game.index), [0, 1]);
    expect(await archive.normalizePlayer('José', 'José Pérez'), 2);
    expect((await archive.findGames(player: 'José Pérez')).length, 2);
    expect(await archive.tagGames({0}, 'Repertorio'), 1);
    final edited = await archive.readGame(0);
    expect(edited.tags['CHADTags'], 'Repertorio');
    expect(edited.raw, contains('(1. e4 {nota}'));
    final renamed = await store.renameWorkspace(entry, 'Consulta');
    expect(renamed.path, entry.path);
    expect((await store.workspaceCatalog()).single.name, 'Consulta');
    await store.trashWorkspace(entry, removed: true);
    expect(await store.workspaceCatalog(), isEmpty);
    expect((await store.workspaceTrash()).single.path, entry.path);
    await store.trashWorkspace(entry, removed: false);
    expect((await store.workspaceCatalog()).single.path, entry.path);
  });

  test('índice de posiciones persistente, cancelable y actualizado por partida', () async {
    final dir = await Directory.systemTemp.createTemp('chad_positions_');
    addTearDown(() => dir.delete(recursive: true));
    final store = DatabaseStore(documentsDirectory: () async => dir, sqliteFactory: databaseFactoryFfi);
    final original = File('${dir.path}/partidas.pgn');
    await original.writeAsString('$_first\n\n$_second');
    final native = await store.createNativeCopy(RecentDatabase(name: 'partidas.pgn', path: original.path));
    final archive = SqliteGameArchive(native.path, factory: databaseFactoryFfi);
    addTearDown(archive.close);
    final start = chess.Chess.initial.fen;
    final reference = searchPosition({'fen': start, 'games': [_first, _second]});

    var cancel = false;
    await expectLater(archive.ensurePositions(isCancelled: () => cancel,
      onProgress: (_) => cancel = true), throwsA(isA<ArchiveOperationCancelled>()));
    await expectLater(archive.explore(start), throwsStateError);
    await archive.ensurePositions();
    await archive.close();
    final result = await archive.explore(start);
    expect(result['matchCount'], 2);
    expect(result['continuations'], reference['continuations']);
    expect(result['results'], reference['results']);
    expect((result['continuations'] as Map)['e4'], 1);
    expect(result['continuationResults'], {
      'e4': {'1-0': 1, '0-1': 0, '1/2-1/2': 0, '*': 0},
      'Nf3': {'1-0': 1, '0-1': 0, '1/2-1/2': 0, '*': 0},
      'd4': {'1-0': 0, '0-1': 1, '1/2-1/2': 0, '*': 0},
    });
    expect((await archive.findGames(fen: start, limit: 1)).single.index, 0);
    expect((await archive.findGames(fen: start, from: 0, limit: 1)).single.index, 1);
    expect((await archive.findGames(fen: start, from: 1, reverse: true, limit: 1)).single.index, 0);
    expect((await archive.findGames(fen: start, player: 'José', result: '1-0')).single.index, 0);
    final matching = await archive.positionReference(start, player: 'José', result: '1-0');
    expect(matching['matchCount'], 1);
    expect(matching['results'], {'1-0': 1, '0-1': 0, '1/2-1/2': 0, '*': 0});
    expect(matching['continuations'], {'e4': 1, 'Nf3': 1});
    expect((await archive.positionReference(start, player: 'José', result: '0-1'))['matchCount'], 0);
    expect((await archive.continuationGames(start, 'e4', limit: 1)).single.index, 0);
    expect(await archive.continuationGames(start, 'e4', after: 0), isEmpty);
    await archive.setGamesRemoved({0}, removed: true);
    expect(await archive.continuationGames(start, 'e4'), isEmpty);
    expect((await archive.explore(start))['continuationResults'], {
      'd4': {'1-0': 0, '0-1': 1, '1/2-1/2': 0, '*': 0},
    });
    await archive.setGamesRemoved({0}, removed: false);

    await archive.updateGame(0, expectedRaw: _first, replacement: _replacement);
    final edited = await archive.explore(start);
    expect(edited['continuations'], {'c4': 1, 'd4': 1});
    expect(edited['results'], {'1-0': 0, '0-1': 1, '1/2-1/2': 0, '*': 1});
    expect(edited['matchCount'], 2);
  });
}
