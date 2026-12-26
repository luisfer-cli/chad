import 'package:dartchess/dartchess.dart' as chess;
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../models/pgn_database.dart';
import '../models/repertoire_training.dart';
import '../models/woodpecker_plan.dart';

class WoodpeckerSet {
  const WoodpeckerSet({required this.id, required this.name, required this.plan,
    required this.doneToday});
  final int id;
  final String name;
  final WoodpeckerPlan plan;
  final int doneToday;
}

/// Owns independent copies of the PGN problems and transactional round progress.
class WoodpeckerStore {
  WoodpeckerStore({DatabaseFactory? factory, String? databasePath})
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
    final filename = _path ?? path.join(await factory.getDatabasesPath(), 'woodpecker.db');
    return factory.openDatabase(filename, options: OpenDatabaseOptions(version: 1,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) async {
        await db.execute('''CREATE TABLE sets (
          id INTEGER PRIMARY KEY, name TEXT NOT NULL, first_days INTEGER NOT NULL,
          round INTEGER NOT NULL, completed INTEGER NOT NULL, started TEXT NOT NULL)''');
        await db.execute('''CREATE TABLE problems (
          set_id INTEGER NOT NULL REFERENCES sets(id) ON DELETE CASCADE,
          position INTEGER NOT NULL, raw TEXT NOT NULL, PRIMARY KEY(set_id, position))''');
        await db.execute('''CREATE TABLE completions (
          set_id INTEGER NOT NULL REFERENCES sets(id) ON DELETE CASCADE,
          round INTEGER NOT NULL, position INTEGER NOT NULL, day TEXT NOT NULL,
          PRIMARY KEY(set_id, round, position))''');
      }));
  }

  static String _day(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  /// The PGN starting position is the puzzle position; its side to move solves it.
  /// Validate all variations before committing, so nothing is silently omitted.
  static void validateProblem(String raw) {
    final parsed = chess.PgnGame.parsePgn(raw);
    final position = chess.PgnGame.startingPosition(parsed.headers);
    final training = RepertoireTraining.fromPgn(raw, position.turn);
    if (training.complete) throw const FormatException('Problema sin solución.');
  }

  Future<int> create(String name, List<PgnGame> games, int firstDays, {DateTime? now}) async {
    if (name.trim().isEmpty || games.isEmpty || firstDays < 1 || firstDays > 365) {
      throw const FormatException('Conjunto no válido.');
    }
    for (final game in games) { validateProblem(game.raw); }
    final db = await _database;
    return db.transaction((txn) async {
      final id = await txn.insert('sets', {'name': name.trim(), 'first_days': firstDays,
        'round': 0, 'completed': 0, 'started': _day(now ?? DateTime.now())});
      final batch = txn.batch();
      for (var i = 0; i < games.length; i++) {
        batch.insert('problems', {'set_id': id, 'position': i, 'raw': games[i].raw});
      }
      await batch.commit(noResult: true);
      return id;
    });
  }

  Future<List<WoodpeckerSet>> all({DateTime? now}) async {
    final db = await _database;
    final rows = await db.rawQuery('''SELECT sets.*,
      (SELECT COUNT(*) FROM problems WHERE set_id = sets.id) AS total,
      (SELECT COUNT(*) FROM completions WHERE set_id = sets.id AND round = sets.round AND day = ?) AS today
      FROM sets ORDER BY id DESC''', [_day(now ?? DateTime.now())]);
    return rows.map((row) => WoodpeckerSet(id: row['id'] as int, name: row['name'] as String,
      doneToday: row['today'] as int, plan: WoodpeckerPlan(problemCount: row['total'] as int,
        firstRoundDays: row['first_days'] as int, round: row['round'] as int,
        completed: row['completed'] as int, roundStart: DateTime.parse(row['started'] as String)))).toList();
  }

  Future<String?> nextProblem(int id) async {
    final db = await _database;
    final rows = await db.rawQuery('''SELECT problems.raw FROM problems JOIN sets ON sets.id = problems.set_id
      WHERE sets.id = ? AND problems.position = sets.completed''', [id]);
    return rows.isEmpty ? null : rows.single['raw'] as String;
  }

  /// The expected index/round makes retries idempotent and rejects stale sessions.
  Future<bool> complete(int id, int round, int position, {DateTime? now}) async {
    final db = await _database;
    return db.transaction((txn) async {
      final sets = await txn.query('sets', where: 'id = ?', whereArgs: [id]);
      if (sets.isEmpty || sets.single['round'] != round || sets.single['completed'] != position) return false;
      final problem = await txn.query('problems', columns: ['position'],
        where: 'set_id = ? AND position = ?', whereArgs: [id, position]);
      if (problem.isEmpty) return false;
      await txn.insert('completions', {'set_id': id, 'round': round,
        'position': position, 'day': _day(now ?? DateTime.now())});
      await txn.update('sets', {'completed': position + 1}, where: 'id = ?', whereArgs: [id]);
      return true;
    });
  }

  Future<void> nextRound(int id, {DateTime? now}) async {
    final db = await _database;
    await db.transaction((txn) async {
      final rows = await txn.rawQuery('''SELECT sets.*,
        (SELECT COUNT(*) FROM problems WHERE set_id = sets.id) AS total FROM sets WHERE id = ?''', [id]);
      if (rows.isEmpty) throw StateError('Conjunto inexistente');
      final row = rows.single;
      final plan = WoodpeckerPlan(problemCount: row['total'] as int, firstRoundDays: row['first_days'] as int,
        round: row['round'] as int, completed: row['completed'] as int,
        roundStart: DateTime.parse(row['started'] as String));
      final next = plan.startNextRound(now ?? DateTime.now());
      await txn.update('sets', {'round': next.round, 'completed': 0,
        'started': _day(next.roundStart)}, where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<void> delete(int id) async {
    final db = await _database;
    await db.delete('sets', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> close() async { if (_opening != null) await (await _opening!).close(); _opening = null; }
}
