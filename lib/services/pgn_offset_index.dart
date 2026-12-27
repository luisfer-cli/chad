import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../models/pgn_database.dart';

class IndexedGameSummary {
  const IndexedGameSummary({required this.index, required this.white, required this.black,
    required this.event, required this.result});
  final int index;
  final String white, black, event, result;
}

/// Persistent byte-offset index. It never modifies the source PGN.
/// Index entries are invalidated by file size or modification time changes.
class PgnOffsetIndex {
  PgnOffsetIndex({DatabaseFactory? factory, String? databasePath})
      : _factory = factory, _path = databasePath;
  final DatabaseFactory? _factory;
  final String? _path;
  Future<Database>? _opening;
  static const _insertBatchSize = 1024;

  Future<Database> get _database => _opening ??= _open().catchError((Object error, StackTrace stack) {
    _opening = null;
    Error.throwWithStackTrace(error, stack);
  });

  Future<Database> _open() async {
    final factory = _factory ?? databaseFactory;
    final filename = _path ?? path.join(await factory.getDatabasesPath(), 'pgn_offsets.db');
    return factory.openDatabase(filename, options: OpenDatabaseOptions(version: 1, singleInstance: false,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) async {
        await db.execute('CREATE TABLE sources (path TEXT PRIMARY KEY, size INTEGER NOT NULL, modified INTEGER NOT NULL, count INTEGER NOT NULL)');
        await db.execute('''CREATE TABLE games (source TEXT NOT NULL REFERENCES sources(path) ON DELETE CASCADE,
          ordinal INTEGER NOT NULL, start INTEGER NOT NULL, length INTEGER NOT NULL,
          white TEXT NOT NULL, black TEXT NOT NULL, event TEXT NOT NULL, result TEXT NOT NULL,
          PRIMARY KEY(source, ordinal))''');
      }));
  }

  Future<void> close() async {
    final opening = _opening;
    _opening = null;
    if (opening != null) await (await opening).close();
  }

  static bool _same(FileStat a, FileStat b) => a.type == FileSystemEntityType.file &&
    b.type == FileSystemEntityType.file && a.size == b.size && a.modified == b.modified;

  Future<Map<String, Object?>> _checkedSource(String source, DatabaseExecutor db) async {
    final rows = await db.query('sources', where: 'path = ?', whereArgs: [source]);
    if (rows.isEmpty) throw StateError('La base no está indexada.');
    final stat = await File(source).stat();
    final row = rows.single;
    if (stat.type != FileSystemEntityType.file || stat.size != row['size'] ||
        stat.modified.millisecondsSinceEpoch != row['modified']) {
      throw StateError('La base cambió; vuelve a indexarla.');
    }
    return row;
  }

  /// Returns the number of entries, rebuilding the index if metadata changed.
  Future<int> ensureIndexed(String source, {void Function(double)? onProgress,
      void Function(int)? onGamesFound}) async {
    final file = File(source);
    final before = await file.stat();
    if (before.type != FileSystemEntityType.file) throw FileSystemException('No se encontró el PGN.', source);
    final db = await _database;
    try {
      final cached = await _checkedSource(source, db);
      final count = cached['count'] as int;
      onGamesFound?.call(count);
      return count;
    } on StateError {
      // Build a fresh index below.
    }
    return db.transaction((txn) async {
      await txn.delete('sources', where: 'path = ?', whereArgs: [source]);
      await txn.insert('sources', {'path': source, 'size': before.size,
        'modified': before.modified.millisecondsSinceEpoch, 'count': 0});
      var batch = txn.batch();
      var pending = 0;
      var offset = 0;
      var lineStart = 0;
      var gameStart = -1;
      var count = 0;
      var nonWhitespace = false;
      final tags = <String, String>{};
      final header = RegExp(r'^\[(\w+)\s+"(.*)"\]\r?$');
      final event = RegExp(r'^\[Event\s+"');
      const decoder = Utf8Decoder();
      // Complete lines are decoded directly from the chunk. Only a line
      // crossing a chunk boundary needs to be assembled in a buffer.
      final partial = BytesBuilder(copy: false);

      void addGame(int end) {
        if (gameStart < 0) return;
        batch.insert('games', {'source': source, 'ordinal': count++, 'start': gameStart,
          'length': end - gameStart, 'white': tags['White'] ?? 'Desconocido',
          'black': tags['Black'] ?? 'Desconocido', 'event': tags['Event'] ?? 'Partida',
          'result': tags['Result'] ?? '*'});
        pending++;
      }

      Future<void> flushBatch() async {
        // This executes the batch without committing the enclosing transaction.
        await batch.commit(noResult: true);
        batch = txn.batch();
        pending = 0;
      }

      void processLine(String text) {
        if (!nonWhitespace && text.trim().isNotEmpty) nonWhitespace = true;
        if (!text.startsWith('[')) return;
        if (event.hasMatch(text)) {
          addGame(lineStart);
          gameStart = lineStart;
          tags.clear();
        }
        final match = header.firstMatch(text);
        if (match != null) tags[match.group(1)!] = match.group(2)!;
      }

      await for (final bytes in file.openRead()) {
        final chunk = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
        var start = 0;
        for (var i = 0; i < chunk.length; i++) {
          if (chunk[i] != 10) continue;
          if (partial.isEmpty) {
            processLine(decoder.convert(chunk, start, i));
          } else {
            if (i > start) partial.add(Uint8List.sublistView(chunk, start, i));
            processLine(decoder.convert(partial.takeBytes()));
          }
          start = i + 1;
          lineStart = offset + start;
          if (pending == _insertBatchSize) await flushBatch();
        }
        if (start < chunk.length) partial.add(Uint8List.sublistView(chunk, start));
        offset += chunk.length;
        if (before.size > 0) onProgress?.call(offset / before.size);
        onGamesFound?.call(count);
      }
      if (partial.isNotEmpty) {
        processLine(decoder.convert(partial.takeBytes()));
        if (pending == _insertBatchSize) await flushBatch();
      }
      if (gameStart < 0 && nonWhitespace) gameStart = 0;
      addGame(offset);
      if (pending != 0) await flushBatch();
      final after = await file.stat();
      if (!_same(before, after) || offset != before.size) throw StateError('La base cambió durante la indexación.');
      await txn.update('sources', {'count': count}, where: 'path = ?', whereArgs: [source]);
      onGamesFound?.call(count);
      return count;
    });
  }

  Future<List<IndexedGameSummary>> page(String source, {required int offset, int limit = 50}) async {
    if (offset < 0 || limit < 1 || limit > 500) throw RangeError('Página inválida.');
    final db = await _database;
    await _checkedSource(source, db);
    // Ordinals are dense and zero-based per source. Seek via the primary
    // key instead of walking past every row before a deep page.
    final rows = await db.query('games',
      columns: ['ordinal', 'white', 'black', 'event', 'result'],
      where: 'source = ? AND ordinal >= ?', whereArgs: [source, offset],
      orderBy: 'ordinal', limit: limit);
    await _checkedSource(source, db);
    return [for (final row in rows) IndexedGameSummary(index: row['ordinal'] as int,
      white: row['white'] as String, black: row['black'] as String,
      event: row['event'] as String, result: row['result'] as String)];
  }

  /// Sequential migration feed. Only one SQL page and a bounded window of
  /// contiguous PGN bytes are read at a time (or one oversized game).
  Stream<(IndexedGameSummary, String)> rawGames(String source) async* {
    final db = await _database;
    final snapshot = await _checkedSource(source, db);
    final expected = snapshot['count'] as int;
    final file = await File(source).open();
    var next = 0;
    try {
      while (next < expected) {
        final rows = await db.query('games', where: 'source = ? AND ordinal >= ?',
          whereArgs: [source, next], orderBy: 'ordinal', limit: 256);
        if (rows.isEmpty) throw StateError('El índice cambió durante la conversión.');
        for (var i = 0; i < rows.length;) {
          final start = rows[i]['start'] as int;
          var end = start + (rows[i]['length'] as int);
          var j = i + 1;
          while (j < rows.length) {
            final row = rows[j];
            final rowStart = row['start'] as int;
            final rowEnd = rowStart + (row['length'] as int);
            if (rowStart != end || rowEnd - start > 2 * 1024 * 1024) break;
            end = rowEnd;
            j++;
          }
          await file.setPosition(start);
          final bytes = await file.read(end - start);
          if (bytes.length != end - start) throw StateError('El PGN cambió durante la conversión.');
          for (; i < j; i++) {
            final row = rows[i];
            if (row['ordinal'] != next || next >= expected) throw StateError('El índice cambió.');
            final from = (row['start'] as int) - start;
            final to = from + (row['length'] as int);
            yield (IndexedGameSummary(index: next++, white: row['white'] as String,
              black: row['black'] as String, event: row['event'] as String,
              result: row['result'] as String), const Utf8Decoder().convert(bytes, from, to));
          }
        }
      }
      final after = await _checkedSource(source, db);
      if (snapshot['size'] != after['size'] || snapshot['modified'] != after['modified'] ||
          snapshot['count'] != after['count']) throw StateError('El PGN cambió durante la conversión.');
    } finally {
      await file.close();
    }
  }

  Future<PgnGame> readGame(String source, int index) async {
    final db = await _database;
    await _checkedSource(source, db);
    final rows = await db.query('games', columns: ['start', 'length'],
      where: 'source = ? AND ordinal = ?', whereArgs: [source, index]);
    if (rows.length != 1) throw RangeError('Partida inexistente.');
    final file = await File(source).open();
    try {
      await file.setPosition(rows.single['start'] as int);
      final length = rows.single['length'] as int;
      final bytes = await file.read(length);
      if (bytes.length != length) throw StateError('La base cambió durante la lectura.');
      await _checkedSource(source, db);
      final games = PgnGame.parseAll(utf8.decode(bytes));
      if (games.length != 1) throw const FormatException('No se pudo leer la partida indexada.');
      return games.single;
    } finally {
      await file.close();
    }
  }
}
