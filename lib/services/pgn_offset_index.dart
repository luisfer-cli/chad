import 'dart:convert';
import 'dart:io';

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

  Future<Database> get _database => _opening ??= _open().catchError((Object error, StackTrace stack) {
    _opening = null;
    Error.throwWithStackTrace(error, stack);
  });

  Future<Database> _open() async {
    final factory = _factory ?? databaseFactory;
    final filename = _path ?? path.join(await factory.getDatabasesPath(), 'pgn_offsets.db');
    return factory.openDatabase(filename, options: OpenDatabaseOptions(version: 1,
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
  Future<int> ensureIndexed(String source, {void Function(double)? onProgress}) async {
    final file = File(source);
    final before = await file.stat();
    if (before.type != FileSystemEntityType.file) throw FileSystemException('No se encontró el PGN.', source);
    final db = await _database;
    try {
      final cached = await _checkedSource(source, db);
      return cached['count'] as int;
    } on StateError {
      // Build a fresh index below.
    }
    return db.transaction((txn) async {
      await txn.delete('sources', where: 'path = ?', whereArgs: [source]);
      await txn.insert('sources', {'path': source, 'size': before.size,
        'modified': before.modified.millisecondsSinceEpoch, 'count': 0});
      final line = <int>[];
      var offset = 0;
      var lineStart = 0;
      var gameStart = -1;
      var count = 0;
      var nonWhitespace = false;
      var tags = <String, String>{};
      final header = RegExp(r'^\[(\w+)\s+"(.*)"\]\r?$');
      final event = RegExp(r'^\[Event\s+"');
      Future<void> addGame(int end) async {
        if (gameStart < 0) return;
        await txn.insert('games', {'source': source, 'ordinal': count++, 'start': gameStart,
          'length': end - gameStart, 'white': tags['White'] ?? 'Desconocido',
          'black': tags['Black'] ?? 'Desconocido', 'event': tags['Event'] ?? 'Partida',
          'result': tags['Result'] ?? '*'});
      }
      Future<void> processLine() async {
        final text = utf8.decode(line);
        if (text.trim().isNotEmpty) nonWhitespace = true;
        if (event.hasMatch(text)) {
          await addGame(lineStart);
          gameStart = lineStart;
          tags = {};
        }
        final match = header.firstMatch(text);
        if (match != null) tags[match.group(1)!] = match.group(2)!;
        line.clear();
      }
      await for (final chunk in file.openRead()) {
        for (final byte in chunk) {
          if (byte == 10) {
            await processLine();
            lineStart = offset + 1;
          } else {
            line.add(byte);
          }
          offset++;
        }
        if (before.size > 0) onProgress?.call(offset / before.size);
      }
      if (line.isNotEmpty) await processLine();
      if (gameStart < 0 && nonWhitespace) gameStart = 0;
      await addGame(offset);
      final after = await file.stat();
      if (!_same(before, after) || offset != before.size) throw StateError('La base cambió durante la indexación.');
      await txn.update('sources', {'count': count}, where: 'path = ?', whereArgs: [source]);
      return count;
    });
  }

  Future<List<IndexedGameSummary>> page(String source, {required int offset, int limit = 50}) async {
    if (offset < 0 || limit < 1 || limit > 500) throw RangeError('Página inválida.');
    final db = await _database;
    await _checkedSource(source, db);
    final rows = await db.query('games', where: 'source = ?', whereArgs: [source],
      orderBy: 'ordinal', offset: offset, limit: limit);
    await _checkedSource(source, db);
    return [for (final row in rows) IndexedGameSummary(index: row['ordinal'] as int,
      white: row['white'] as String, black: row['black'] as String,
      event: row['event'] as String, result: row['result'] as String)];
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
