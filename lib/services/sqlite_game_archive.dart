import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/foundation.dart' show compute;
import 'package:sqflite/sqflite.dart';

import '../models/pgn_database.dart';
import 'pgn_offset_index.dart';
import 'position_search.dart';

part 'sqlite_workspace_queries.dart';

typedef ArchiveMergeUndo = ({int keeper, int duplicate, String original, String merged});

class ArchiveOperationCancelled implements Exception {
  const ArchiveOperationCancelled();
}

/// One independent database. PGN is the payload of a row, not the container:
/// edits and queries do not have to rewrite or parse any other game.
class SqliteGameArchive {
  SqliteGameArchive(this.filename, {DatabaseFactory? factory}) : _providedFactory = factory;

  static const extension = '.chad';
  final String filename;
  final DatabaseFactory? _providedFactory;
  DatabaseFactory get _factory => _providedFactory ?? databaseFactory;
  Future<Database>? _opening;

  Future<Database> get _db => _opening ??= _factory.openDatabase(filename,
    options: OpenDatabaseOptions(singleInstance: false, version: 2,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        // Cross-file moves rely on SQLite's rollback super-journal, not WAL.
        final journal = (await db.rawQuery('PRAGMA journal_mode')).single.values.single;
        if (journal == 'wal') await db.rawQuery('PRAGMA journal_mode = DELETE');
      },
      onUpgrade: (db, _, _) => _upgradeWorkspace(db),
      onCreate: (db, _) async {
        await db.execute('''CREATE TABLE info (id INTEGER PRIMARY KEY CHECK(id = 1),
          game_count INTEGER NOT NULL, positions_ready INTEGER NOT NULL DEFAULT 0,
          skipped INTEGER NOT NULL DEFAULT 0)''');
        await db.execute('INSERT INTO info(id, game_count) VALUES (1, 0)');
        await db.execute('''CREATE TABLE games (ordinal INTEGER PRIMARY KEY,
          raw TEXT NOT NULL, white TEXT NOT NULL, black TEXT NOT NULL,
          event TEXT NOT NULL, result TEXT NOT NULL, position_result TEXT,
          position_error INTEGER NOT NULL DEFAULT 0)''');
        await db.execute('''CREATE TABLE occurrences (position TEXT NOT NULL,
          game INTEGER NOT NULL REFERENCES games(ordinal) ON DELETE CASCADE,
          san TEXT NOT NULL, PRIMARY KEY(position, game, san)) WITHOUT ROWID''');
        await db.execute('CREATE INDEX occurrences_by_game ON occurrences(game)');
        await _upgradeWorkspace(db);
      },
    )).catchError((Object error, StackTrace stack) {
      _opening = null;
      Error.throwWithStackTrace(error, stack);
    });

  Future<void> close() async {
    final opening = _opening;
    _opening = null;
    if (opening != null) await (await opening).close();
  }

  static Future<Map<String, Object?>> _info(DatabaseExecutor db) async =>
      (await db.query('info', where: 'id = 1')).single;

  Future<int> count() async => (await _info(await _db))['game_count'] as int;

  Future<List<IndexedGameSummary>> findGames({int? from, bool reverse = false,
      String? player, String? result, String? fen, int limit = 51}) =>
    this._findGames(from: from, reverse: reverse, player: player, result: result, fen: fen, limit: limit);

  Future<List<ArchivePlayer>> players({String query = '', String? after, int limit = 51}) =>
    this._players(query: query, after: after, limit: limit);

  Future<int> transferTo(SqliteGameArchive destination, {Set<int>? ids,
      bool move = false, bool skipDuplicates = false}) =>
    this._transferTo(destination, ids: ids, move: move, skipDuplicates: skipDuplicates);

  /// Only used to populate a newly staged archive prior to publication.
  Future<int> importGames(Stream<(IndexedGameSummary, String)> rows,
      {void Function(int)? onGamesWritten}) async {
    final db = await _db;
    return db.transaction((txn) async {
      if ((await _info(txn))['game_count'] != 0) throw StateError('La base no está vacía.');
      var batch = txn.batch();
      var count = 0;
      var pending = 0;
      var pendingBytes = 0;
      await for (final (game, raw) in rows) {
        if (game.index != count) throw StateError('Orden de partidas incorrecto.');
        batch.insert('games', {'ordinal': count++, 'raw': raw.trim(),
          'white': game.white, 'black': game.black, 'event': game.event, 'result': game.result});
        pendingBytes += raw.length;
        if (++pending == 256 || pendingBytes >= 1024 * 1024) {
          await batch.commit(noResult: true);
          onGamesWritten?.call(count);
          batch = txn.batch();
          pending = 0;
          pendingBytes = 0;
        }
      }
      if (pending > 0) {
        await batch.commit(noResult: true);
        onGamesWritten?.call(count);
      }
      if (count == 0) throw const FormatException('No hay partidas para convertir.');
      await txn.update('info', {'game_count': count, 'next_ordinal': count}, where: 'id = 1');
      return count;
    });
  }

  Future<List<IndexedGameSummary>> page({required int offset, int limit = 50}) async {
    if (offset < 0 || limit < 1 || limit > 500) throw RangeError('Página inválida.');
    final rows = await (await _db).query('games',
      columns: ['ordinal', 'white', 'black', 'event', 'result'],
      where: 'removed = 0 AND ordinal >= ?', whereArgs: [offset], orderBy: 'ordinal', limit: limit);
    return [for (final row in rows) IndexedGameSummary(index: row['ordinal'] as int,
      white: row['white'] as String, black: row['black'] as String,
      event: row['event'] as String, result: row['result'] as String)];
  }

  static PgnGame _parseGame(String raw) {
    final games = PgnGame.parseAll(raw);
    if (games.length != 1) throw const FormatException('Se esperaba una sola partida.');
    return games.single;
  }

  Future<PgnGame> readGame(int ordinal) async {
    final db = await _db;
    final raw = await db.transaction((txn) => _singleRaw(txn, ordinal), exclusive: false);
    if (raw == null) throw RangeError('Partida inexistente.');
    return _parseGame(raw);
  }

  Future<void> updateGame(int ordinal, {required String expectedRaw, required String replacement}) async {
    final updated = _parseGame(replacement);
    final db = await _db;
    await db.transaction((txn) => _updateRaw(txn, ordinal, expectedRaw, updated));
  }

  /// Update the keeper and soft-delete the duplicate in the same transaction.
  Future<ArchiveMergeUndo> mergeDuplicateGames({required int keeper, required int duplicate,
      required String expectedKeeper, required String expectedDuplicate, required String merged}) async {
    if (keeper == duplicate) throw ArgumentError('Selecciona dos partidas');
    final updated = _parseGame(merged);
    final db = await _db;
    await db.transaction((txn) async {
      if (await _singleRaw(txn, duplicate) != expectedDuplicate) throw StateError('La copia cambió');
      await _updateRaw(txn, keeper, expectedKeeper, updated);
      await txn.update('games', {'removed': 1}, where: 'ordinal = ?', whereArgs: [duplicate]);
      await txn.rawUpdate('UPDATE info SET game_count = game_count - 1 WHERE id = 1');
    });
    return (keeper: keeper, duplicate: duplicate, original: expectedKeeper, merged: updated.raw);
  }

  Future<void> undoDuplicateMerge(ArchiveMergeUndo undo) async {
    final original = _parseGame(undo.original);
    final db = await _db;
    await db.transaction((txn) async {
      final restored = await txn.update('games', {'removed': 0},
        where: 'ordinal = ? AND removed = 1', whereArgs: [undo.duplicate]);
      if (restored != 1) throw StateError('La copia ya no está en la papelera');
      await _updateRaw(txn, undo.keeper, undo.merged, original);
      await txn.rawUpdate('UPDATE info SET game_count = game_count + 1 WHERE id = 1');
    });
  }

  static Future<void> _updateRaw(Transaction txn, int ordinal, String expectedRaw, PgnGame updated) async {
    final current = await txn.query('games', columns: ['position_error'],
      where: 'ordinal = ? AND removed = 0', whereArgs: [ordinal]);
    if (current.isEmpty || await _singleRaw(txn, ordinal) != expectedRaw) {
      throw StateError('La partida cambió. Vuelve a abrirla.');
    }
    final info = await _info(txn);
    final positions = ordinal < (info['indexed_until'] as int)
        ? await compute(_collectPositions, updated.raw) : null;
    await txn.update('games', {'raw': updated.raw, 'white': updated.white, 'black': updated.black,
      'event': updated.event, 'result': updated.result, 'position_result': positions?.$3,
      'position_error': positions?.$2 == true ? 1 : 0},
      where: 'ordinal = ?', whereArgs: [ordinal]);
    if (positions != null) {
      await txn.delete('occurrences', where: 'game = ?', whereArgs: [ordinal]);
      final batch = txn.batch();
      _insertOccurrences(batch, ordinal, positions.$1);
      await batch.commit(noResult: true);
      final skipped = (info['skipped'] as int) - (current.single['position_error'] as int)
          + (positions.$2 ? 1 : 0);
      await txn.update('info', {'skipped': skipped}, where: 'id = 1');
    }
  }

  static const _payloadBudget = 1024 * 1024;

  static Future<String?> _singleRaw(DatabaseExecutor db, int ordinal) async {
    final rows = await db.rawQuery('SELECT bytes, raw FROM (SELECT length(CAST(raw AS BLOB)) AS bytes, '
      'CASE WHEN length(CAST(raw AS BLOB)) <= ? THEN raw END AS raw FROM games WHERE ordinal = ? AND removed = 0)',
      [_payloadBudget, ordinal]);
    if (rows.isEmpty) return null;
    final size = rows.single['bytes'] as int;
    if (size > _payloadBudget) return _largeRaw(db, ordinal, size);
    return rows.single['raw'] as String;
  }

  // Android CursorWindow may not accommodate a single very large PGN comment.
  static Future<String> _largeRaw(DatabaseExecutor db, int ordinal, int size) async {
    final bytes = BytesBuilder(copy: false);
    while (bytes.length < size) {
      final rows = await db.rawQuery('SELECT substr(CAST(raw AS BLOB), ?, ?) AS chunk '
        'FROM games WHERE ordinal = ?', [bytes.length + 1, _payloadBudget ~/ 2, ordinal]);
      final chunk = rows.single['chunk'] as Uint8List;
      if (chunk.isEmpty) throw StateError('No se pudo leer la partida completa.');
      bytes.add(chunk);
    }
    return utf8.decode(bytes.takeBytes());
  }

  // Fetch bounded payload pages for export/indexing inside a consistent view.
  static Future<List<Map<String, Object?>>> _rawPage(DatabaseExecutor db, int offset,
      {bool includeRemoved = false}) async {
    final active = includeRemoved ? '' : 'AND removed = 0';
    final sizes = await db.rawQuery('SELECT ordinal, length(CAST(raw AS BLOB)) AS bytes '
        'FROM games WHERE ordinal >= ? $active ORDER BY ordinal LIMIT 128', [offset]);
    if (sizes.isEmpty) return const [];
    final firstBytes = sizes.first['bytes'] as int;
    if (firstBytes > _payloadBudget) {
      final ordinal = sizes.first['ordinal'] as int;
      return [{'ordinal': ordinal, 'raw': await _largeRaw(db, ordinal, firstBytes)}];
    }
    var end = offset;
    var bytes = 0;
    for (final row in sizes) {
      bytes += row['bytes'] as int;
      if (end > offset && bytes > _payloadBudget) break;
      end = (row['ordinal'] as int) + 1;
    }
    return db.query('games', columns: ['ordinal', 'raw'], where: 'ordinal >= ? AND ordinal < ? $active',
      whereArgs: [offset, end], orderBy: 'ordinal');
  }

  /// The consumer must finish reading before returning (e.g. stage a PGN copy).
  Future<T> withPgnBytes<T>(Future<T> Function(Stream<List<int>>) consume) async {
    final db = await _db;
    return db.transaction((txn) => consume(_pgnBytes(txn)), exclusive: false);
  }

  static Stream<List<int>> _pgnBytes(DatabaseExecutor db) async* {
    var offset = 0;
    while (true) {
      final rows = await _rawPage(db, offset);
      if (rows.isEmpty) return;
      for (final row in rows) {
        yield utf8.encode('${row['raw']}\n\n');
        offset = (row['ordinal'] as int) + 1;
      }
    }
  }

  /// Build lazily, in one transaction. Aborting does not publish an incomplete
  /// index. The same worker parses all pages, without keeping the archive in RAM.
  Future<void> ensurePositions({void Function(double)? onProgress, bool Function()? isCancelled}) async {
    void checkCancellation() {
      if (isCancelled?.call() ?? false) throw const ArchiveOperationCancelled();
    }
    final db = await _db;
    if ((await _info(db))['positions_ready'] == 1) return;
    await db.transaction((txn) async {
      final info = await _info(txn);
      if (info['positions_ready'] == 1) return;
      final end = info['next_ordinal'] as int;
      final start = info['indexed_until'] as int;
      var skipped = info['skipped'] as int;
      var offset = start;
      final port = ReceivePort();
      final responses = StreamIterator<dynamic>(port);
      Isolate? worker;
      try {
        checkCancellation();
        worker = await Isolate.spawn(_positionsWorker, port.sendPort, onExit: port.sendPort);
        if (!await responses.moveNext() || responses.current is! SendPort) {
          throw StateError('No se pudo iniciar el índice.');
        }
        final receiver = responses.current as SendPort;
        while (offset < end) {
          checkCancellation();
          final rows = await _rawPage(txn, offset, includeRemoved: true);
          if (rows.isEmpty) break;
          receiver.send([for (final row in rows) row['raw'] as String]);
          if (!await responses.moveNext() || responses.current is! List) {
            throw StateError('No se pudo construir el índice.');
          }
          checkCancellation();
          final positions = (responses.current as List).cast<_GamePositions>();
          var batch = txn.batch();
          var pending = 0;
          for (var i = 0; i < rows.length; i++) {
            final ordinal = rows[i]['ordinal'] as int;
            final (entries, invalid, result) = positions[i];
            if (invalid) skipped++;
            batch.update('games', {'position_error': invalid ? 1 : 0, 'position_result': result},
              where: 'ordinal = ?', whereArgs: [ordinal]);
            pending++;
            for (final (fen, san) in entries) {
              batch.insert('occurrences', {'position': fen, 'game': ordinal, 'san': san});
              if (++pending >= 2048) {
                checkCancellation();
                await batch.commit(noResult: true);
                batch = txn.batch();
                pending = 0;
              }
            }
          }
          if (pending > 0) await batch.commit(noResult: true);
          offset = (rows.last['ordinal'] as int) + 1;
          onProgress?.call((offset - start) / (end - start));
        }
        checkCancellation();
        await txn.update('info', {'positions_ready': 1, 'indexed_until': end, 'skipped': skipped}, where: 'id = 1');
      } finally {
        worker?.kill(priority: Isolate.immediate);
        port.close();
        await responses.cancel();
      }
    });
  }

  /// Lists games supporting a continuation, once per game, in archive order.
  Future<List<IndexedGameSummary>> continuationGames(String fen, String san,
      {int after = -1, int limit = 51}) async {
    if (san.isEmpty || after < -1 || limit < 1 || limit > 500) {
      throw ArgumentError('Consulta de referencia inválida.');
    }
    final db = await _db;
    return db.transaction((txn) async {
      if ((await _info(txn))['positions_ready'] != 1) {
        throw StateError('La base no tiene índice de posiciones.');
      }
      final rows = await txn.rawQuery('''SELECT game AS ordinal, white, black, event, games.result
        FROM occurrences JOIN games ON games.ordinal = occurrences.game AND games.removed = 0
        WHERE position = ? AND san = ? AND game > ? ORDER BY game LIMIT ?''',
        [positionKey(fen), san, after, limit]);
      return [for (final row in rows) IndexedGameSummary(index: row['ordinal'] as int,
        white: row['white'] as String, black: row['black'] as String,
        event: row['event'] as String, result: row['result'] as String)];
    }, exclusive: false);
  }

  Future<Map<String, Object>> explore(String fen) => _explore(fen);

  /// Aggregate the same results and filters used by the archive's game list.
  /// The counts cover every matching game, not just the current page.
  Future<Map<String, Object>> positionReference(String fen, {String? player, String? result}) =>
    _explore(fen, player: player, result: result, useHeaderResult: true);

  Future<Map<String, Object>> _explore(String fen, {String? player, String? result,
      bool useHeaderResult = false}) async {
    final db = await _db;
    final key = positionKey(fen);
    final filters = _gameFilters(player, result);
    final active = ['games.removed = 0', ...filters.conditions].join(' AND ');
    final resultField = useHeaderResult ? 'games.result' : 'games.position_result';
    final args = [key, ...filters.args];
    return db.transaction((txn) async {
      final info = await _info(txn);
      if (info['positions_ready'] != 1) throw StateError('La base no tiene índice de posiciones.');
      final continuations = await txn.rawQuery('''SELECT san, $resultField AS result, COUNT(*) AS n
        FROM occurrences JOIN games ON games.ordinal = occurrences.game
        WHERE position = ? AND san != '' AND $active GROUP BY san, $resultField''', args);
      final moveCounts = <String, int>{};
      final moveResults = <String, Map<String, int>>{};
      for (final row in continuations) {
        final san = row['san'] as String;
        final n = row['n'] as int;
        final buckets = moveResults.putIfAbsent(san, _resultBuckets);
        final result = _resultBucket(row['result']);
        buckets[result] = buckets[result]! + n;
        moveCounts[san] = (moveCounts[san] ?? 0) + n;
      }
      final totals = await txn.rawQuery('''SELECT $resultField AS result, COUNT(*) AS n
        FROM (SELECT DISTINCT game FROM occurrences WHERE position = ?) match_games
        JOIN games ON games.ordinal = match_games.game WHERE $active GROUP BY $resultField''', args);
      final results = _resultBuckets();
      var count = 0;
      for (final row in totals) {
        final n = row['n'] as int;
        final bucket = _resultBucket(row['result']);
        results[bucket] = results[bucket]! + n;
        count += n;
      }
      final skipped = Sqflite.firstIntValue(await txn.rawQuery(
        'SELECT COUNT(*) FROM games WHERE $active AND position_error = 1', filters.args)) ?? 0;
      return {'matchCount': count, 'results': results, 'skipped': skipped,
        'continuations': moveCounts, 'continuationResults': moveResults};
    }, exclusive: false);
  }

  static Map<String, int> _resultBuckets() => {'1-0': 0, '0-1': 0, '1/2-1/2': 0, '*': 0};
  static String _resultBucket(Object? value) => switch (value) {
    '1-0' => '1-0', '0-1' => '0-1', '1/2-1/2' => '1/2-1/2', _ => '*',
  };
}

typedef _GamePositions = (Set<(String, String)>, bool, String);

void _positionsWorker(SendPort reply) {
  final requests = ReceivePort();
  reply.send(requests.sendPort);
  requests.listen((message) => reply.send((message as List).cast<String>().map(_collectPositions).toList()));
}

void _insertOccurrences(Batch batch, int ordinal, Set<(String, String)> positions) {
  for (final (fen, san) in positions) {
    batch.insert('occurrences', {'position': fen, 'game': ordinal, 'san': san});
  }
}

_GamePositions _collectPositions(String raw) {
  try {
    final game = chess.PgnGame.parsePgn(raw);
    final initial = chess.PgnGame.startingPosition(game.headers);
    final stack = <(chess.Position, chess.PgnNode<chess.PgnNodeData>)>[(initial, game.moves)];
    final entries = <(String, String)>{};
    var invalid = false;
    while (stack.isNotEmpty) {
      final (position, node) = stack.removeLast();
      final key = positionKey(position.fen);
      var hasLegalChild = false;
      for (final child in node.children) {
        final san = child.data.san;
        final move = position.parseSan(san);
        if (move == null || !position.isLegal(move)) {
          invalid = true;
          continue;
        }
        hasLegalChild = true;
        entries.add((key, san));
        stack.add((position.play(move), child));
      }
      if (!hasLegalChild) entries.add((key, ''));
    }
    return (entries, invalid, game.headers['Result'] ?? '*');
  } catch (_) {
    return (<(String, String)>{}, true, '*');
  }
}
