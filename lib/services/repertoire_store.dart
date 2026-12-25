import 'dart:convert';

import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// A local spaced-review item with an independent PGN copy.
class RepertoireItem {
  const RepertoireItem({required this.id, required this.raw, required this.side,
    required this.due, required this.intervalDays});
  final String id;
  final String raw;
  final String side;
  final DateTime due;
  final int intervalDays;

  factory RepertoireItem.fromJson(Map<String, dynamic> json) => RepertoireItem(
    id: json['id'] as String, raw: json['raw'] as String, side: json['side'] as String,
    due: DateTime.parse(json['due'] as String), intervalDays: json['intervalDays'] as int);
  Map<String, Object> toJson() => {'id': id, 'raw': raw, 'side': side,
    'due': due.toUtc().toIso8601String(), 'intervalDays': intervalDays};
}

class RepertoireStore {
  RepertoireStore({DatabaseFactory? factory, String? databasePath})
      : _factory = factory ?? databaseFactory, _databasePath = databasePath;

  static const _legacyKey = 'repertoire_items_v1';
  final DatabaseFactory _factory;
  final String? _databasePath;
  Future<Database>? _opening;

  Future<Database> get _database => _opening ??= _open().catchError((Object error, StackTrace stack) {
    _opening = null;
    Error.throwWithStackTrace(error, stack);
  });

  Future<Database> _open() async {
    final dbPath = _databasePath ?? path.join(await _factory.getDatabasesPath(), 'repertoire.db');
    final db = await _factory.openDatabase(dbPath, options: OpenDatabaseOptions(
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE repertoire (
            id TEXT PRIMARY KEY NOT NULL,
            raw TEXT NOT NULL,
            side TEXT NOT NULL CHECK (side IN ('white', 'black')),
            due TEXT NOT NULL,
            intervalDays INTEGER NOT NULL CHECK (intervalDays >= 0)
          )
        ''');
        await db.execute('CREATE TABLE metadata (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)');
      },
    ));
    // The marker and all imported rows commit together. Keep preferences as a
    // backup, but never re-import them after the marker has been committed.
    await db.transaction((txn) async {
      final marker = await txn.query('metadata', where: 'key = ?', whereArgs: ['legacy_import_v1']);
      if (marker.isNotEmpty) return;
      final prefs = await SharedPreferences.getInstance();
      final source = prefs.getString(_legacyKey);
      if (source != null) {
        final decoded = jsonDecode(source) as List;
        for (final entry in decoded) {
          final item = RepertoireItem.fromJson(Map<String, dynamic>.from(entry as Map));
          await txn.insert('repertoire', item.toJson());
        }
      }
      await txn.insert('metadata', {'key': 'legacy_import_v1', 'value': 'done'});
    });
    return db;
  }

  Future<List<RepertoireItem>> all() async {
    final db = await _database;
    final rows = await db.query('repertoire', orderBy: 'rowid');
    return rows.map((row) => RepertoireItem.fromJson(row)).toList();
  }

  Future<bool> add(String raw, String side, {DateTime? now}) async {
    if (side != 'white' && side != 'black') throw ArgumentError.value(side, 'side');
    final db = await _database;
    return db.transaction((txn) async {
      final existing = await txn.query('repertoire', columns: ['id'],
        where: 'raw = ? AND side = ?', whereArgs: [raw, side], limit: 1);
      if (existing.isNotEmpty) return false;
      final time = (now ?? DateTime.now()).toUtc();
      await txn.rawInsert(
        'INSERT INTO repertoire (id, raw, side, due, intervalDays) VALUES (lower(hex(randomblob(16))), ?, ?, ?, 0)',
        [raw, side, time.toIso8601String()]);
      return true;
    });
  }

  /// Imports all entries in one transaction; identical PGN/band pairs are skipped.
  Future<int> addMany(List<String> games, String side, {DateTime? now}) async {
    if (side != 'white' && side != 'black') throw ArgumentError.value(side, 'side');
    if (games.any((raw) => raw.trim().isEmpty)) throw const FormatException('PGN vacío.');
    final db = await _database;
    final time = (now ?? DateTime.now()).toUtc().toIso8601String();
    return db.transaction((txn) async {
      var added = 0;
      for (final raw in games) {
        final existing = await txn.query('repertoire', columns: ['id'],
          where: 'raw = ? AND side = ?', whereArgs: [raw, side], limit: 1);
        if (existing.isNotEmpty) continue;
        await txn.rawInsert(
          'INSERT INTO repertoire (id, raw, side, due, intervalDays) VALUES (lower(hex(randomblob(16))), ?, ?, ?, 0)',
          [raw, side, time]);
        added++;
      }
      return added;
    });
  }

  /// Replaces only the repertoire copy, preserving its review schedule.
  Future<void> updatePgn(String id, String raw) async {
    if (raw.trim().isEmpty) throw ArgumentError.value(raw, 'raw');
    final db = await _database;
    final count = await db.update('repertoire', {'raw': raw}, where: 'id = ?', whereArgs: [id]);
    if (count == 0) throw StateError('No existe el estudio.');
  }

  Future<void> grade(String id, {required bool remembered, DateTime? now}) async {
    final db = await _database;
    await db.transaction((txn) async {
      final rows = await txn.query('repertoire', where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) throw StateError('No existe el estudio.');
      final item = RepertoireItem.fromJson(rows.single);
      final interval = !remembered ? 1 : item.intervalDays < 1 ? 1 :
          item.intervalDays < 3 ? 3 : item.intervalDays < 7 ? 7 :
          item.intervalDays < 14 ? 14 : item.intervalDays < 30 ? 30 : 60;
      final time = (now ?? DateTime.now()).toUtc();
      await txn.update('repertoire', {
        'due': time.add(Duration(days: interval)).toIso8601String(),
        'intervalDays': interval,
      }, where: 'id = ?', whereArgs: [id]);
    });
  }

  /// Portable logical backup, including PGN and review schedules.
  Future<String> exportBackup() async {
    final items = await all();
    return jsonEncode({'format': 'chad-repertoire', 'version': 1,
      'items': items.map((item) => item.toJson()).toList()});
  }

  /// Validates the complete backup before replacing anything. Replacement is atomic.
  Future<void> restoreBackup(String source) async {
    final decoded = jsonDecode(source);
    if (decoded is! Map || decoded['format'] != 'chad-repertoire' ||
        decoded['version'] != 1 || decoded['items'] is! List) {
      throw const FormatException('Copia de repertorio no válida.');
    }
    final items = <RepertoireItem>[];
    final ids = <String>{};
    for (final entry in decoded['items'] as List) {
      if (entry is! Map) throw const FormatException('Entrada no válida.');
      final item = RepertoireItem.fromJson(Map<String, dynamic>.from(entry));
      if (item.id.isEmpty || item.raw.trim().isEmpty ||
          (item.side != 'white' && item.side != 'black') ||
          item.intervalDays < 0 || !ids.add(item.id)) {
        throw const FormatException('Entrada no válida.');
      }
      items.add(item);
    }
    final db = await _database;
    await db.transaction((txn) async {
      await txn.delete('repertoire');
      for (final item in items) {
        await txn.insert('repertoire', item.toJson());
      }
    });
  }

  Future<void> remove(String id) async {
    final db = await _database;
    await db.delete('repertoire', where: 'id = ?', whereArgs: [id]);
  }
}
