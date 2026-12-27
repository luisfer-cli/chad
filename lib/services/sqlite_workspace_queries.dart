part of 'sqlite_game_archive.dart';

Future<void> _upgradeWorkspace(Database db) async {
  await db.execute('ALTER TABLE games ADD COLUMN removed INTEGER NOT NULL DEFAULT 0');
  await db.execute('ALTER TABLE info ADD COLUMN next_ordinal INTEGER NOT NULL DEFAULT 0');
  await db.execute('ALTER TABLE info ADD COLUMN indexed_until INTEGER NOT NULL DEFAULT 0');
  await db.execute('''UPDATE info SET next_ordinal = game_count,
      indexed_until = CASE WHEN positions_ready = 1 THEN game_count ELSE 0 END''');
  for (final field in ['white', 'black']) {
    await db.execute('CREATE INDEX active_$field ON games($field COLLATE NOCASE, ordinal) WHERE removed = 0');
  }
  await db.execute('CREATE INDEX active_invalid ON games(position_error) WHERE removed = 0 AND position_error = 1');
  await db.execute('CREATE INDEX removed_games ON games(ordinal) WHERE removed = 1');
  await db.execute('CREATE INDEX active_exact ON games(white, black, event, result) WHERE removed = 0');
}

typedef ArchivePlayer = ({String name, int games});

({List<String> conditions, List<Object> args}) _gameFilters(String? player, String? result) => (
  conditions: [if (player != null) '(games.white = ? COLLATE NOCASE OR games.black = ? COLLATE NOCASE)',
    if (result != null) 'games.result = ?'],
  args: [if (player != null) ...[player, player], if (result != null) result],
);

extension ArchiveWorkspace on SqliteGameArchive {
  Future<List<IndexedGameSummary>> _findGames({int? from, bool reverse = false,
      String? player, String? result, String? fen, int limit = 51}) async {
    if (limit < 1 || limit > 200) throw RangeError('Página inválida');
    final filters = _gameFilters(player, result);
    final where = ['removed = 0', ...filters.conditions];
    final args = <Object>[...filters.args];
    final direction = reverse ? 'DESC' : 'ASC';
    if (fen != null) { where.add('position = ?'); args.add(positionKey(fen)); }
    if (from != null) {
      where.add('${fen == null ? 'ordinal' : 'game'} ${reverse ? '<' : '>'} ?');
      args.add(from);
    }
    final db = await _db;
    final condition = where.join(' AND ');
    final rows = fen == null
      ? await db.query('games', columns: ['ordinal', 'white', 'black', 'event', 'result'],
          where: condition, whereArgs: args, orderBy: 'ordinal $direction', limit: limit)
      : await db.rawQuery('''SELECT games.ordinal, games.white, games.black, games.event, games.result
          FROM occurrences JOIN games ON games.ordinal = occurrences.game
          WHERE $condition GROUP BY occurrences.game ORDER BY occurrences.game $direction LIMIT ?''', [...args, limit]);
    return [for (final row in rows) IndexedGameSummary(index: row['ordinal'] as int,
      white: row['white'] as String, black: row['black'] as String, event: row['event'] as String,
      result: row['result'] as String)];
  }

  Future<List<ArchivePlayer>> _players({String query = '', String? after, int limit = 51}) async {
    if (limit < 1 || limit > 200) throw RangeError('Página inválida');
    final pattern = '${query.trim().replaceAll('\\', '\\\\').replaceAll('%', '\\%').replaceAll('_', '\\_')}%';
    final where = "removed = 0 AND NAMEFIELD LIKE ? ESCAPE '\\'"
        '${after == null ? '' : ' AND NAMEFIELD COLLATE NOCASE > ?'}';
    final args = <Object>[pattern, if (after != null) after];
    final rows = await (await _db).rawQuery('''SELECT min(name) AS name, count(*) AS games FROM (
      SELECT white AS name FROM games WHERE ${where.replaceAll('NAMEFIELD', 'white')}
      UNION ALL SELECT black AS name FROM games WHERE ${where.replaceAll('NAMEFIELD', 'black')}
        AND black != white COLLATE NOCASE
    ) GROUP BY name COLLATE NOCASE ORDER BY name COLLATE NOCASE LIMIT ?''', [...args, ...args, limit]);
    return [for (final row in rows) (name: row['name'] as String, games: row['games'] as int)];
  }

  Future<Map<String, int>> resultCounts({String? player, String? result}) async {
    final filters = _gameFilters(player, result);
    final where = ['removed = 0', ...filters.conditions].join(' AND ');
    final rows = await (await _db).rawQuery('SELECT result, COUNT(*) AS n FROM games WHERE $where '
      'GROUP BY result', filters.args);
    return {for (final row in rows) row['result'] as String: row['n'] as int};
  }

  static Map<String, Object> _fields(PgnGame game) => {'raw': game.raw, 'white': game.white,
    'black': game.black, 'event': game.event, 'result': game.result};

  Future<int> addGames(List<PgnGame> games, {String? Function(PgnGame)? uniqueId}) async {
    if (games.isEmpty) return 0;
    final db = await _db;
    return db.transaction((txn) async {
      final info = await SqliteGameArchive._info(txn);
      final ids = <String>{};
      if (uniqueId != null) {
        var cursor = 0;
        while (true) {
          final rows = await SqliteGameArchive._rawPage(txn, cursor);
          if (rows.isEmpty) break;
          for (final row in rows) {
            final id = uniqueId(SqliteGameArchive._parseGame(row['raw'] as String));
            if (id == null) throw const FormatException('Partida local sin identificador.');
            ids.add(id);
            cursor = (row['ordinal'] as int) + 1;
          }
        }
      }
      final start = info['next_ordinal'] as int;
      var next = start;
      var batch = txn.batch();
      var pending = 0;
      for (final game in games) {
        if (uniqueId != null) {
          final id = uniqueId(game);
          if (id == null) throw const FormatException('Partida nueva sin identificador.');
          if (!ids.add(id)) continue;
        }
        batch.insert('games', {'ordinal': next++, ..._fields(game)});
        if (++pending == 256) {
          await batch.commit(noResult: true);
          batch = txn.batch();
          pending = 0;
        }
      }
      if (pending > 0) await batch.commit(noResult: true);
      final added = next - start;
      if (added > 0) await txn.update('info', {'game_count': (info['game_count'] as int) + added,
        'next_ordinal': next, 'positions_ready': 0}, where: 'id = 1');
      return added;
    });
  }

  Future<List<IndexedGameSummary>> removedGames({int? after, int limit = 51}) async {
    if (limit < 1 || limit > 200) throw RangeError('Página inválida');
    final rows = await (await _db).query('games', columns: ['ordinal', 'white', 'black', 'event', 'result'],
      where: 'removed = 1 AND ordinal > ?', whereArgs: [after ?? -1], orderBy: 'ordinal', limit: limit);
    return [for (final row in rows) IndexedGameSummary(index: row['ordinal'] as int,
      white: row['white'] as String, black: row['black'] as String, event: row['event'] as String,
      result: row['result'] as String)];
  }

  /// Stable ordinals survive removal/undo. Existing position entries remain
  /// valid and result queries exclude removed rows.
  Future<Set<int>> setGamesRemoved(Set<int> ids, {required bool removed}) async {
    if (ids.isEmpty) return {};
    final db = await _db;
    return db.transaction((txn) async {
      final changed = <int>{};
      final ordered = ids.toList();
      final value = removed ? 1 : 0;
      for (var i = 0; i < ordered.length; i += 400) {
        final part = ordered.skip(i).take(400).toList();
        final placeholders = List.filled(part.length, '?').join(',');
        final where = 'removed != ? AND ordinal IN ($placeholders)';
        final args = [value, ...part];
        final rows = await txn.query('games', columns: ['ordinal'], where: where, whereArgs: args);
        changed.addAll(rows.map((row) => row['ordinal'] as int));
        await txn.update('games', {'removed': value}, where: where, whereArgs: args);
      }
      await txn.rawUpdate('UPDATE info SET game_count = game_count + ? WHERE id = 1',
        [removed ? -changed.length : changed.length]);
      return changed;
    });
  }

  Future<int> tagGames(Set<int> ids, String label) async {
    final tag = label.trim();
    if (tag.isEmpty || tag.contains(RegExp(r'[,"\\\r\n]'))) throw const FormatException('Etiqueta inválida.');
    final db = await _db;
    return db.transaction((txn) async {
      var count = 0;
      for (final id in ids) {
        final raw = await SqliteGameArchive._singleRaw(txn, id);
        if (raw == null) continue;
        final game = SqliteGameArchive._parseGame(raw);
        final tags = (game.tags['CHADTags'] ?? '').split(',').map((tag) => tag.trim())
          .where((tag) => tag.isNotEmpty).toSet();
        if (!tags.add(tag)) continue;
        final header = game.headerText.trimRight().replaceAll(RegExp(r'^\[CHADTags[ \t]+"[^\r\n]*"\][ \t]*\r?\n?',
          multiLine: true), '').trimRight();
        final updated = '${header.isEmpty ? '[Event "${game.event}"]' : header}\n'
          '[CHADTags "${tags.join(', ')}"]\n\n${game.rawMoveText}';
        SqliteGameArchive._parseGame(updated);
        await txn.update('games', {'raw': updated}, where: 'ordinal = ?', whereArgs: [id]);
        count++;
      }
      return count;
    });
  }

  Future<int> normalizePlayer(String from, String to) async {
    final name = to.trim();
    if (name.isEmpty || name.contains(RegExp(r'["\\\r\n]'))) throw const FormatException('Nombre inválido.');
    final db = await _db;
    return db.transaction((txn) async {
      var cursor = -1;
      var changed = 0;
      while (true) {
        final rows = await txn.query('games', columns: ['ordinal', 'white', 'black'],
          where: 'ordinal > ? AND removed = 0 AND (white = ? COLLATE NOCASE OR black = ? COLLATE NOCASE)',
          whereArgs: [cursor, from, from], orderBy: 'ordinal', limit: 128);
        if (rows.isEmpty) return changed;
        for (final row in rows) {
          cursor = row['ordinal'] as int;
          final raw = await SqliteGameArchive._singleRaw(txn, cursor);
          if (raw == null) continue;
          final game = SqliteGameArchive._parseGame(raw);
          var header = game.headerText.trimRight();
          final updates = <String, Object>{};
          for (final (column, key) in [('white', 'White'), ('black', 'Black')]) {
            if ((row[column] as String).toLowerCase() != from.toLowerCase()) continue;
            final matcher = RegExp('^\\[$key[ \\t]+"[^\\r\\n]*"\\][ \\t]*', multiLine: true);
            final replacement = '[$key "$name"]';
            header = matcher.hasMatch(header) ? header.replaceAllMapped(matcher, (_) => replacement) :
              '$header\n$replacement';
            updates[column] = name;
          }
          if (updates.isEmpty) continue;
          await txn.update('games', {'raw': '${header.trimLeft()}\n\n${game.rawMoveText}', ...updates},
            where: 'ordinal = ?', whereArgs: [cursor]);
          changed++;
        }
      }
    });
  }

  Future<Set<int>> exactDuplicates({int limit = 1000}) async {
    final rows = await (await _db).rawQuery('''SELECT g.ordinal FROM games g WHERE g.removed = 0 AND EXISTS (
      SELECT 1 FROM games older WHERE older.removed = 0 AND older.white = g.white
        AND older.black = g.black AND older.event = g.event AND older.result = g.result
        AND older.ordinal < g.ordinal AND older.raw = g.raw
    ) ORDER BY g.ordinal LIMIT ?''', [limit]);
    return {for (final row in rows) row['ordinal'] as int};
  }

  /// Copy, move or merge with SQLite SQL, without sending game payloads across
  /// the platform channel. Moves require rollback journals for crash-atomic
  /// commits across both independent archives.
  Future<int> _transferTo(SqliteGameArchive destination, {Set<int>? ids,
      bool move = false, bool skipDuplicates = false}) async {
    if (filename == destination.filename) throw ArgumentError('Elige otra base.');
    if (ids?.isEmpty ?? false) return 0;
    if (move && skipDuplicates) throw ArgumentError('Un traslado no descarta duplicados.');
    await destination.count(); // Create/upgrade before attaching.
    final connection = SqliteGameArchive(filename, factory: _factory);
    try {
      final db = await connection._db;
      await db.execute('ATTACH DATABASE ? AS dest', [destination.filename]);
      if (move) {
        for (final schema in ['main', 'dest']) {
          final mode = (await db.rawQuery('PRAGMA $schema.journal_mode')).single.values.single;
          if (!const {'delete', 'truncate', 'persist'}.contains(mode)) {
            throw StateError('No se puede garantizar un traslado atómico. Usa Copiar.');
          }
        }
      }
      return await db.transaction((txn) async {
        await txn.execute('CREATE TEMP TABLE chosen_ids (ordinal INTEGER PRIMARY KEY)');
        if (ids != null) {
          final batch = txn.batch();
          for (final id in ids) { batch.insert('chosen_ids', {'ordinal': id}); }
          await batch.commit(noResult: true);
        }
        await txn.execute('CREATE TEMP TABLE transfer_rows (seq INTEGER PRIMARY KEY, original INTEGER NOT NULL UNIQUE)');
        await txn.execute('''INSERT INTO transfer_rows(original)
          SELECT ${skipDuplicates ? 'MIN(g.ordinal)' : 'g.ordinal'} FROM main.games g
          WHERE g.removed = 0 ${ids == null ? '' : 'AND g.ordinal IN (SELECT ordinal FROM chosen_ids)'}
          ${skipDuplicates ? '''AND NOT EXISTS (SELECT 1 FROM dest.games d WHERE d.removed = 0
              AND d.white = g.white AND d.black = g.black AND d.event = g.event
              AND d.result = g.result AND d.raw = g.raw) GROUP BY g.raw''' : ''}
          ORDER BY g.ordinal''');
        final n = Sqflite.firstIntValue(await txn.rawQuery('SELECT COUNT(*) FROM transfer_rows')) ?? 0;
        if (n == 0) return 0;
        await txn.execute('''INSERT INTO dest.games(ordinal, raw, white, black, event, result)
          SELECT (SELECT next_ordinal FROM dest.info WHERE id = 1) + t.seq - 1,
              g.raw, g.white, g.black, g.event, g.result FROM transfer_rows t
              JOIN main.games g ON g.ordinal = t.original''');
        await txn.rawUpdate('UPDATE dest.info SET game_count = game_count + ?, next_ordinal = next_ordinal + ?, '
          'positions_ready = 0 WHERE id = 1', [n, n]);
        if (move) {
          await txn.execute('UPDATE main.games SET removed = 1 WHERE ordinal IN (SELECT original FROM transfer_rows)');
          await txn.rawUpdate('UPDATE main.info SET game_count = game_count - ? WHERE id = 1', [n]);
        }
        return n;
      });
    } finally {
      await connection.close();
    }
  }
}
