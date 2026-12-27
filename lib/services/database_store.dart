import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' show DatabaseFactory;

import '../models/pgn_database.dart';
import 'pgn_offset_index.dart';
import 'sqlite_game_archive.dart';

part 'workspace_database_store.dart';

/// A recent database reference, without reading or parsing the PGN.
class RecentDatabase {
  const RecentDatabase({required this.name, required this.path, this.gameCount, this.sizeBytes,
    this.isNative = false});
  final String name;
  final String path;
  final int? gameCount;
  final int? sizeBytes;
  final bool isNative;

  // Keep the classic editor for smaller databases. This is a conservative
  // rollout threshold, not a guarantee about a particular device's RAM.
  bool get prefersIndexed => (sizeBytes ?? 0) >= 8 * 1024 * 1024;
}

class _DiscardDecodedText implements Sink<String> {
  const _DiscardDecodedText();

  @override
  void add(String _) {}

  @override
  void close() {}
}

class DeletedDatabase {
  const DeletedDatabase({required this.originalPath, required this.trashPath});
  final String originalPath;
  final String trashPath;
  String get name => path.basename(originalPath);
}

/// Copy succeeded but removal failed; the source was not intentionally modified.
class PartialMoveException implements Exception {
  const PartialMoveException(this.target);
  final PgnDatabase target;
}

class DatabaseStore {
  DatabaseStore({Future<Directory> Function()? documentsDirectory, DatabaseFactory? sqliteFactory})
      : _documentsDirectory = documentsDirectory ?? getApplicationDocumentsDirectory,
        _sqliteFactory = sqliteFactory;
  final Future<Directory> Function() _documentsDirectory;
  final DatabaseFactory? _sqliteFactory;
  static const _indexKey = 'recent_pgn_paths_v1';
  static const _nativeIndexKey = 'recent_chad_paths_v1';
  static const _nativeNamesKey = 'chad_archive_names_v1';
  static const _nativeTrashKey = 'chad_archive_trash_v1';
  static const _recentCountsKey = 'recent_pgn_counts_v1';

  Future<List<PgnGame>> _parse(String source) => compute(PgnGame.parseAll, source);

  /// Flush a temporary file next to the database before replacing the original.
  Future<File?> _writeAtomically(File file, String content, {String? expectedSource}) async {
    File? createdBackup;
    var committed = false;
    final tempDirectory = await file.parent.createTemp('.chad-save-');
    final temporary = File('${tempDirectory.path}/pending.pgn');
    try {
      await temporary.writeAsString(content, flush: true);
      if (expectedSource != null && (!await file.exists() || await file.readAsString() != expectedSource)) {
        throw StateError('La base cambió durante la operación.');
      }
      if (await file.exists()) {
        final directory = Directory('${file.parent.path}/.backups/${file.uri.pathSegments.last}');
        await directory.create(recursive: true);
        var stamp = DateTime.now().toUtc().microsecondsSinceEpoch;
        var backup = File('${directory.path}/$stamp.pgn');
        while (await backup.exists()) { backup = File('${directory.path}/${++stamp}.pgn'); }
        await file.copy(backup.path);
        createdBackup = backup;
      }
      await temporary.rename(file.path);
      committed = true;
      return createdBackup;
    } finally {
      try {
        if (await tempDirectory.exists()) await tempDirectory.delete(recursive: true);
      } catch (_) {
        if (!committed) rethrow;
      }
    }
  }

  Future<void> _moveToUnusedPath(File source, String destination) async {
    final target = File(destination);
    await target.create(exclusive: true);
    try { await source.rename(destination); } catch (_) { await target.delete(); rethrow; }
  }

  /// Reject a stale snapshot before changing the source file.
  Future<String> _validatedSource(PgnDatabase database) async {
    final source = await File(database.path).readAsString();
    final current = await _parse(source);
    if (current.length != database.games.length) {
      throw StateError('La base cambió. Vuelve a abrirla antes de guardar.');
    }
    for (var i = 0; i < current.length; i++) {
      if (current[i].raw != database.games[i].raw) {
        throw StateError('La base cambió. Vuelve a abrirla antes de guardar.');
      }
    }
    return source;
  }

  /// Resolve the exact original span and reject stale snapshots before editing.
  Future<(String, int, int)> _gameSpan(PgnDatabase database, int index) async {
    final source = await _validatedSource(database);
    final current = database.games;
    var cursor = 0;
    for (var i = 0; i <= index; i++) {
      final start = source.indexOf(current[i].raw, cursor);
      if (start < 0) throw StateError('No se pudo localizar la partida original.');
      final end = start + current[i].raw.length;
      if (i == index) return (source, start, end);
      cursor = end;
    }
    throw StateError('No se pudo localizar la partida original.');
  }

  /// Lists recent paths without loading the contents of any database.
  Future<List<RecentDatabase>> recentSummaries({bool includeNative = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final paths = prefs.getStringList(_indexKey) ?? const <String>[];
    final cached = _decodeRecentCounts(prefs.getString(_recentCountsKey));
    final databases = <RecentDatabase>[];
    for (final path in paths) {
      final file = File(path);
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) continue;
      final entry = cached[path];
      final count = entry is Map && entry['size'] == stat.size &&
          entry['modified'] == stat.modified.millisecondsSinceEpoch && entry['count'] is int &&
          (entry['count'] as int) >= 0 ? entry['count'] as int : null;
      databases.add(RecentDatabase(name: file.uri.pathSegments.last, path: path,
        gameCount: count, sizeBytes: stat.size));
    }
    if (includeNative) {
      final native = <RecentDatabase>[];
      final names = _decodeRecentCounts(prefs.getString(_nativeNamesKey));
      final trash = (prefs.getStringList(_nativeTrashKey) ?? const <String>[]).toSet();
      for (final filename in prefs.getStringList(_nativeIndexKey) ?? const <String>[]) {
        if (trash.contains(filename)) continue;
        final stat = await File(filename).stat();
        if (stat.type == FileSystemEntityType.file && stat.size > 0) {
          native.add(RecentDatabase(name: names[filename] as String? ?? path.basenameWithoutExtension(filename), path: filename,
            sizeBytes: stat.size, isNative: true));
        }
      }
      databases.insertAll(0, native);
    }
    return databases;
  }

  SqliteGameArchive openArchive(RecentDatabase source) => SqliteGameArchive(source.path, factory: _sqliteFactory);

  Future<RecentDatabase> importWorkspaceText(String name, String pgn) async {
    final games = await _parse(pgn);
    if (games.isEmpty) throw const FormatException('No se encontraron partidas.');
    return this.newWorkspace(name, games: games);
  }

  /// The PGN is the migration source, not a file the native editor modifies.
  /// Game progress reports games found while reading (no total yet), then
  /// games written to the staged archive out of the known total.
  Future<RecentDatabase> createNativeCopy(RecentDatabase source, {
    bool scratchIndex = false,
    void Function(double)? onProgress,
    void Function(int count, int? total)? onGameProgress,
    bool Function()? isCancelled,
  }) async {
    void checkCancelled() {
      if (isCancelled?.call() ?? false) throw const ArchiveOperationCancelled();
    }
    checkCancelled();
    if (source.isNative) throw ArgumentError('Se esperaba una base PGN.');
    final parent = Directory(path.join((await _documentsDirectory()).path, 'native_databases'));
    await parent.create(recursive: true);
    final stage = await parent.createTemp('.conversion-');
    final staged = File(path.join(stage.path, 'archive.chad'));
    final archive = SqliteGameArchive(staged.path, factory: _sqliteFactory);
    final index = PgnOffsetIndex(factory: _sqliteFactory,
      databasePath: scratchIndex ? path.join(stage.path, 'offsets.db') :
        _sqliteFactory == null ? null : path.join(parent.path, '.offsets.db'));
    File? destination;
    var published = false;
    try {
      final total = await index.ensureIndexed(source.path, onProgress: (value) {
        checkCancelled();
        onProgress?.call(value.clamp(0.0, 1.0).toDouble() / 2);
      }, onGamesFound: onGameProgress == null ? null : (count) => onGameProgress(count, null));
      checkCancelled();
      onProgress?.call(.5);
      onGameProgress?.call(0, total);
      Stream<(IndexedGameSummary, String)> rows() async* {
        await for (final row in index.rawGames(source.path)) {
          checkCancelled();
          if (row.$1.index >= total) throw StateError('El PGN cambió durante la conversión.');
          yield row;
        }
        checkCancelled();
      }
      final count = await archive.importGames(rows(), onGamesWritten: (count) {
        checkCancelled();
        onProgress?.call(.5 + .49 * count / total);
        onGameProgress?.call(count, total);
      });
      if (count != total) throw StateError('El PGN cambió durante la conversión.');
      // Close SQLite before moving the database out of its staging directory.
      await archive.close();
      final stem = path.basenameWithoutExtension(source.name).replaceAll(RegExp(r'[/\\\x00-\x1f]'), '_');
      for (var copy = 0; ; copy++) {
        checkCancelled();
        final name = copy == 0 ? stem : '${stem}_$copy';
        final candidate = File(path.join(parent.path, '$name${SqliteGameArchive.extension}'));
        try {
          await candidate.create(exclusive: true);
          destination = candidate;
          break;
        } on PathExistsException {
          // Avoid overwriting another archive.
        }
      }
      final targetPath = destination.path;
      checkCancelled();
      await staged.rename(targetPath);
      await _remember(targetPath, key: _nativeIndexKey);
      published = true;
      onProgress?.call(1);
      return RecentDatabase(name: path.basenameWithoutExtension(targetPath), path: targetPath,
        isNative: true, gameCount: count);
    } finally {
      try {
        await archive.close();
      } finally {
        try {
          await index.close();
        } finally {
          if (!published && destination != null) await destination.delete();
          await stage.delete(recursive: true);
        }
      }
    }
  }

  Future<RecentDatabase?> exportNativeCopy(RecentDatabase source, {bool Function()? isCancelled}) async {
    if (!source.isNative) throw ArgumentError('Se esperaba una base SQLite.');
    final archive = SqliteGameArchive(source.path, factory: _sqliteFactory);
    try {
      return await archive.withPgnBytes((bytes) => importPgnStream(
        '${path.basenameWithoutExtension(source.name)}_export.pgn', bytes, isCancelled: isCancelled));
    } finally {
      await archive.close();
    }
  }

  static Map<String, dynamic> _decodeRecentCounts(String? source) {
    if (source == null) return {};
    try {
      final decoded = jsonDecode(source);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : {};
    } catch (_) { return {}; }
  }

  /// Reads and parses only the database the user chose to open.
  Future<PgnDatabase> openRecent(RecentDatabase database) async {
    final file = File(database.path);
    final before = await file.stat();
    final source = await file.readAsString();
    final games = await _parse(source);
    final after = await file.stat();
    if (before.type != FileSystemEntityType.file || after.type != FileSystemEntityType.file ||
        before.size != after.size || before.modified != after.modified) {
      throw StateError('La base cambió mientras se abría.');
    }
    // These metadata are only an optional display cache, never write validation.
    try {
      final prefs = await SharedPreferences.getInstance();
      final counts = _decodeRecentCounts(prefs.getString(_recentCountsKey));
      final paths = (prefs.getStringList(_indexKey) ?? const <String>[]).toSet();
      counts.removeWhere((key, _) => !paths.contains(key));
      counts[database.path] = {'size': after.size, 'modified': after.modified.millisecondsSinceEpoch,
        'count': games.length};
      await prefs.setString(_recentCountsKey, jsonEncode(counts));
    } catch (_) { /* The count cache is optional. */ }
    return PgnDatabase(name: database.name, path: database.path, games: games);
  }

  Future<List<PgnDatabase>> recent() async {
    final prefs = await SharedPreferences.getInstance();
    final paths = prefs.getStringList(_indexKey) ?? const [];
    final databases = <PgnDatabase>[];
    for (final path in paths) {
      final file = File(path);
      if (!await file.exists()) continue;
      final source = await file.readAsString();
      databases.add(PgnDatabase(
        name: file.uri.pathSegments.last,
        path: path,
        games: await _parse(source),
      ));
    }
    return databases;
  }

  Future<PgnDatabase> createDatabase(String requestedName) async {
    final name = requestedName.trim().endsWith('.pgn')
        ? requestedName.trim()
        : '${requestedName.trim()}.pgn';
    if (name == '.pgn') throw const FormatException('Escribe un nombre.');
    final directory = await getApplicationDocumentsDirectory();
    final pgnDirectory = Directory('${directory.path}/databases');
    await pgnDirectory.create(recursive: true);
    final safeName = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final file = File('${pgnDirectory.path}/$safeName');
    if (await file.exists()) throw const FileSystemException('Ya existe una base con ese nombre.');
    await file.create();
    await _remember(file.path);
    return PgnDatabase(name: name, path: file.path, games: const []);
  }

  /// Append a complete PGN without discarding FEN, headers, comments or variations.
  Future<PgnDatabase> appendPgn(PgnDatabase database, String raw) async {
    final input = raw.trim();
    if (!RegExp(r'^\[Event\s+"', multiLine: true).hasMatch(input)) {
      throw const FormatException('La partida necesita una cabecera Event.');
    }
    final parsed = await _parse(input);
    if (parsed.length != 1) throw const FormatException('Se esperaba una sola partida.');
    final existing = await _validatedSource(database);
    final combined = existing.trim().isEmpty ? input : '$existing\n\n$input';
    final games = await _parse(combined);
    if (games.length != database.games.length + 1) throw StateError('No se pudo conservar la partida.');
    await _writeAtomically(File(database.path), combined, expectedSource: existing);
    return PgnDatabase(name: database.name, path: database.path, games: games);
  }

  Future<PgnDatabase> addGame(PgnDatabase database, {
    required String white,
    required String black,
    required String event,
    required String date,
    required String result,
    required String moves,
  }) async {
    final file = File(database.path);
    final pgn = _gamePgn(white: white, black: black, event: event,
        date: date, result: result, moves: moves);
    final existing = await file.readAsString();
    final combined = existing.trim().isEmpty ? pgn : '$existing\n\n$pgn';
    final games = await _parse(combined);
    await _writeAtomically(file, combined, expectedSource: existing);
    return PgnDatabase(name: database.name, path: database.path, games: games);
  }

  static String _gamePgn({required String white, required String black,
      required String event, required String date, required String result,
      required String moves}) => '[Event "${_escape(event)}"]\n'
      '[Site "?"]\n[Date "$date"]\n[Round "?"]\n'
      '[White "${_escape(white)}"]\n[Black "${_escape(black)}"]\n'
      '[Result "$result"]\n\n${moves.trim()} $result';

  Future<PgnDatabase> updateGame(PgnDatabase database, PgnGame oldGame, {
    required String white,
    required String black,
    required String event,
    required String date,
    required String result,
    required String moves,
  }) async {
    final replacement = editedGamePgn(oldGame, white: white, black: black, event: event,
      date: date, result: result, moves: moves);
    final index = database.games.indexOf(oldGame);
    if (index < 0) throw StateError('La partida ya no está en la base.');
    final (source, start, end) = await _gameSpan(database, index);
    final updated = source.replaceRange(start, end, replacement);
    final games = await _parse(updated);
    await _writeAtomically(File(database.path), updated, expectedSource: source);
    return PgnDatabase(name: database.name, path: database.path, games: games);
  }

  static String editedGamePgn(PgnGame oldGame, {required String white, required String black,
    required String event, required String date, required String result, required String moves}) {
    var generated = _gamePgn(white: white, black: black, event: event,
        date: date, result: result, moves: moves);
    // Preserve unedited tags without treating bracketed lines inside comments
    // as extra headers.
    final header = oldGame.headerText;
    for (final tag in ['Site', 'Round']) {
      final match = RegExp('^\\[$tag\\s+".*"\\]\\s*\$', multiLine: true).firstMatch(header);
      if (match != null) generated = generated.replaceFirst('[$tag "?"]', match.group(0)!.trim());
    }
    const replacedTags = {'Event', 'Site', 'Date', 'Round', 'White', 'Black', 'Result'};
    final extraTags = RegExp(r'^\[(\w+)\s+".*"\]\s*$', multiLine: true)
        .allMatches(header)
        .where((match) => !replacedTags.contains(match.group(1)))
        .map((match) => match.group(0)!.trim())
        .join('\n');
    return extraTags.isEmpty ? generated : generated.replaceFirst('\n\n', '\n$extraTags\n\n');
  }

  Future<PgnDatabase> removeGame(PgnDatabase database, PgnGame game) async {
    final index = database.games.indexOf(game);
    if (index < 0) throw StateError('La partida ya no está en la base.');
    final (source, start, end) = await _gameSpan(database, index);
    final updated = source.replaceRange(start, end, '');
    final games = await _parse(updated);
    await _writeAtomically(File(database.path), updated, expectedSource: source);
    return PgnDatabase(name: database.name, path: database.path, games: games);
  }

  /// Removes selected occurrences, preserving untouched bytes and making one backup.
  Future<PgnDatabase> removeGames(PgnDatabase database, Set<int> indexes) async =>
      (await removeGamesWithUndo(database, indexes)).$1;

  Future<(PgnDatabase, File?)> removeGamesWithUndo(PgnDatabase database, Set<int> indexes) async {
    if (indexes.any((index) => index < 0 || index >= database.games.length)) {
      throw RangeError('Selección de partidas inválida.');
    }
    final source = await _validatedSource(database);
    if (indexes.isEmpty) return (database, null);
    var cursor = 0;
    final ranges = <(int, int)>[];
    for (var i = 0; i < database.games.length; i++) {
      final start = source.indexOf(database.games[i].raw, cursor);
      if (start < 0) throw StateError('No se pudo localizar la partida original.');
      final end = start + database.games[i].raw.length;
      if (indexes.contains(i)) ranges.add((start, end));
      cursor = end;
    }
    var updated = source;
    for (final (start, end) in ranges.reversed) {
      updated = updated.replaceRange(start, end, '');
    }
    final games = await _parse(updated);
    final backup = await _writeAtomically(File(database.path), updated, expectedSource: source);
    return (PgnDatabase(name: database.name, path: database.path, games: games), backup);
  }

  /// Labels are stored as a PGN extension tag and travel with the game.
  Future<(PgnDatabase, File?)> setGameLabels(PgnDatabase database, Set<int> indexes, List<String> labels) async {
    if (indexes.any((index) => index < 0 || index >= database.games.length)) {
      throw RangeError('Selección de partidas inválida.');
    }
    final clean = labels.map((label) => label.trim()).where((label) => label.isNotEmpty).toSet().toList();
    if (clean.any((label) => label.contains(RegExp(r'[\",\\\r\n]')))) {
      throw const FormatException('Las etiquetas no pueden contener comas, comillas ni barras inversas.');
    }
    final source = await _validatedSource(database);
    if (indexes.isEmpty) return (database, null);
    final ranges = <(int, int, String)>[];
    var cursor = 0;
    final event = RegExp(r'^\[Event\s+"[^"\r\n]*"\][ \t]*(?=\r?$)', multiLine: true);
    final existing = RegExp(r'^\[CHADTags\s+"[^"\r\n]*"\][ \t]*\r?\n?', multiLine: true);
    for (var i = 0; i < database.games.length; i++) {
      final raw = database.games[i].raw;
      final start = source.indexOf(raw, cursor);
      if (start < 0) throw StateError('No se pudo localizar la partida original.');
      final end = start + raw.length;
      if (indexes.contains(i)) {
        final withoutTags = raw.replaceAll(existing, '');
        final header = event.firstMatch(withoutTags);
        if (header == null) throw const FormatException('La partida necesita una cabecera Event para etiquetarse.');
        final newline = raw.contains('\r\n') ? '\r\n' : '\n';
        final replacement = clean.isEmpty ? withoutTags : withoutTags.replaceRange(header.end, header.end,
          '$newline[CHADTags "${clean.join(', ')}"]');
        ranges.add((start, end, replacement));
      }
      cursor = end;
    }
    var updated = source;
    for (final (start, end, replacement) in ranges.reversed) {
      updated = updated.replaceRange(start, end, replacement);
    }
    final games = await _parse(updated);
    if (games.length != database.games.length) throw StateError('No se pudo conservar la estructura del PGN.');
    for (var i = 0; i < games.length; i++) {
      if (!indexes.contains(i) && games[i].raw != database.games[i].raw) {
        throw StateError('No se pudieron conservar las partidas sin seleccionar.');
      }
      if (indexes.contains(i) && (games[i].tags['CHADTags'] ?? '') != clean.join(', ')) {
        throw StateError('No se pudieron leer las etiquetas guardadas.');
      }
    }
    final backup = await _writeAtomically(File(database.path), updated, expectedSource: source);
    return (PgnDatabase(name: database.name, path: database.path, games: games), backup);
  }

  static String? _providerGameId(PgnGame game, String provider) {
      for (final tag in ['Site', 'Link']) {
        final uri = Uri.tryParse(game.tags[tag] ?? '');
        if (uri == null || uri.scheme != 'https' || uri.hasPort || uri.userInfo.isNotEmpty) continue;
        final host = uri.host.toLowerCase();
        if (provider == 'lichess' && host == 'lichess.org') {
          final match = RegExp(r'^/([A-Za-z0-9]{8})(?:/)?$').firstMatch(uri.path);
          if (match != null) return match.group(1);
        }
        if (provider == 'chesscom' && (host == 'www.chess.com' || host == 'chess.com')) {
          final match = RegExp(r'^/game/(live|daily)/([0-9]+)/?$').firstMatch(uri.path);
          if (match != null) return '${match.group(1)}/${match.group(2)}';
        }
      }
    return null;
  }

  /// Appends previously unseen provider game IDs without changing local games.
  /// Rejects unknown IDs instead of guessing whether a game is a duplicate.
  Future<(PgnDatabase, int)> syncProfileGames(PgnDatabase database, String source, {required String provider}) async {
    if (provider != 'lichess' && provider != 'chesscom') throw const FormatException('Servicio desconocido.');
    final content = source.trim();
    if (content.isEmpty || !RegExp(r'^\[Event\s+"').hasMatch(content)) {
      throw const FormatException('PGN no reconocido.');
    }
    final incoming = await _parse(content);
    if (incoming.isEmpty) throw const FormatException('No hay partidas.');
    final original = await _validatedSource(database);
    final ids = <String>{};
    for (final game in database.games) {
      final id = _providerGameId(game, provider);
      if (id == null) throw const FormatException('La base contiene partidas sin identificador del servicio.');
      ids.add(id);
    }
    final added = <String>[];
    for (final game in incoming) {
      final id = _providerGameId(game, provider);
      if (id == null) throw const FormatException('La descarga contiene partidas sin identificador del servicio.');
      if (ids.add(id)) added.add(game.raw);
    }
    if (added.isEmpty) return (database, 0);
    final updated = '$original${original.isEmpty ? '' : '\n\n'}${added.join('\n\n')}\n';
    final games = await _parse(updated);
    if (games.length != database.games.length + added.length) throw const FormatException('No se pudo conservar el PGN.');
    await _writeAtomically(File(database.path), updated, expectedSource: original);
    return (PgnDatabase(name: database.name, path: database.path, games: games), added.length);
  }

  /// Replaces an exact player or event name, preserving all other PGN bytes.
  /// A backup is made and stale database snapshots are rejected.
  Future<(PgnDatabase, File?)> normalizeNames(PgnDatabase database, {
    required bool players, required String from, required String to,
  }) async {
    if (from.trim().isEmpty || to.trim().isEmpty || from == to ||
        to.contains(RegExp(r'["\\\r\n]'))) {
      throw const FormatException('Nombre de destino inválido.');
    }
    final source = await _validatedSource(database);
    final ranges = <(int, int, String)>[];
    final tags = players ? ['White', 'Black'] : ['Event'];
    var cursor = 0;
    for (final game in database.games) {
      final start = source.indexOf(game.raw, cursor);
      if (start < 0) throw StateError('No se pudo localizar la partida original.');
      final end = start + game.raw.length;
      var replacement = game.raw;
      for (final tag in tags) {
        if (game.tags[tag] != from) continue;
        final pattern = RegExp('^\\[$tag\\s+"([^"\\r\\n]*)"\\][ \\t]*(?=\\r?\$)', multiLine: true);
        final matches = pattern.allMatches(replacement).toList();
        if (matches.length != 1 || matches.single.group(1) != from) {
          throw const FormatException('Cabecera ambigua; no se modificó la base.');
        }
        final match = matches.single;
        final header = match.group(0)!;
        final valueStart = match.start + header.indexOf('"') + 1;
        replacement = replacement.replaceRange(valueStart, valueStart + from.length, to);
      }
      if (replacement != game.raw) ranges.add((start, end, replacement));
      cursor = end;
    }
    if (ranges.isEmpty) return (database, null);
    var updated = source;
    for (final (start, end, replacement) in ranges.reversed) {
      updated = updated.replaceRange(start, end, replacement);
    }
    final games = await _parse(updated);
    if (games.length != database.games.length) throw StateError('No se pudo conservar la estructura del PGN.');
    final backup = await _writeAtomically(File(database.path), updated, expectedSource: source);
    return (PgnDatabase(name: database.name, path: database.path, games: games), backup);
  }

  /// Copies exact PGN entries without mutating the source.
  Future<PgnDatabase> copyGames(PgnDatabase source, PgnDatabase target, Set<int> indexes) async {
    if (source.path == target.path) throw const FormatException('Elige otra base.');
    if (indexes.any((index) => index < 0 || index >= source.games.length)) {
      throw RangeError('Selección de partidas inválida.');
    }
    await _validatedSource(source);
    final existing = await _validatedSource(target);
    if (indexes.isEmpty) return target;
    final ordered = indexes.toList()..sort();
    final addition = ordered.map((index) => source.games[index].raw).join('\n\n');
    final combined = existing.trim().isEmpty ? addition : '$existing\n\n$addition';
    final games = await _parse(combined);
    await _writeAtomically(File(target.path), combined, expectedSource: existing);
    return PgnDatabase(name: target.name, path: target.path, games: games);
  }

  /// A cross-file move copies first. A failure afterwards keeps the copy and reports it.
  Future<(PgnDatabase, PgnDatabase)> moveGames(PgnDatabase source, PgnDatabase target, Set<int> indexes) async {
    final copied = await copyGames(source, target, indexes);
    try {
      final remaining = await removeGames(source, indexes);
      return (remaining, copied);
    } catch (_) {
      throw PartialMoveException(copied);
    }
  }

  /// Groups byte-identical entries; variations or annotations are never ignored.
  Map<String, List<int>> duplicateGroups(PgnDatabase database) {
    final groups = <String, List<int>>{};
    for (var i = 0; i < database.games.length; i++) {
      (groups[database.games[i].raw] ??= []).add(i);
    }
    groups.removeWhere((_, indexes) => indexes.length < 2);
    return groups;
  }

  Future<PgnDatabase> merge(PgnDatabase target, PgnDatabase source, {bool skipExactDuplicates = false}) async {
    if (target.path == source.path) throw const FormatException('No puedes combinar una base consigo misma.');
    final file = File(target.path);
    await _validatedSource(source);
    final existing = await _validatedSource(target);
    final seen = target.games.map((game) => game.raw).toSet();
    final addition = source.games.where((game) => !skipExactDuplicates || seen.add(game.raw))
        .map((game) => game.raw).join('\n\n');
    final combined = addition.trim().isEmpty ? existing :
        existing.trim().isEmpty ? addition : '$existing\n\n$addition';
    final games = await _parse(combined);
    await _writeAtomically(file, combined, expectedSource: existing);
    return PgnDatabase(name: target.name, path: target.path, games: games);
  }

  Future<List<File>> backups(PgnDatabase database) async {
    final file = File(database.path);
    final directory = Directory('${file.parent.path}/.backups/${file.uri.pathSegments.last}');
    if (!await directory.exists()) return [];
    final files = await directory.list().where((item) => item is File && item.path.endsWith('.pgn')).cast<File>().toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  Future<PgnDatabase> restoreBackup(PgnDatabase database, File backup) async {
    final current = await _validatedSource(database);
    final available = await backups(database);
    if (!available.any((item) => item.path == backup.path)) throw StateError('Copia no encontrada.');
    final source = await backup.readAsString();
    final games = await _parse(source);
    await _writeAtomically(File(database.path), source, expectedSource: current);
    return PgnDatabase(name: database.name, path: database.path, games: games);
  }

  Future<void> exportDatabase(PgnDatabase database, {Set<int>? indexes}) async {
    await _validatedSource(database);
    final ordered = indexes == null ? List<int>.generate(database.games.length, (index) => index) :
        (indexes.toList()..sort());
    if (ordered.any((index) => index < 0 || index >= database.games.length)) {
      throw RangeError('Selección de partidas inválida.');
    }
    final bytes = utf8.encode(ordered.map((index) => database.games[index].raw).join('\n\n'));
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Exportar base PGN',
      fileName: database.name.toLowerCase().endsWith('.pgn') ? database.name : '${database.name}.pgn',
      type: FileType.custom,
      allowedExtensions: const ['pgn'],
      bytes: bytes,
    );
    if (path == null) return;
    if (Platform.isAndroid || Platform.isIOS) return;
    await File(path).writeAsBytes(bytes, flush: true);
  }

  String _databaseName(String requested) {
    final name = requested.trim();
    if (name.isEmpty || name == '.' || name == '..' || path.basename(name) != name ||
        name.contains('/') || name.contains('\\')) {
      throw const FormatException('Nombre de base inválido.');
    }
    return name.toLowerCase().endsWith('.pgn') ? name : '$name.pgn';
  }

  Future<FileStat> databaseInfo(PgnDatabase database) => File(database.path).stat();

  Future<PgnDatabase> reloadDatabase(PgnDatabase database) async {
    final content = await File(database.path).readAsString();
    return PgnDatabase(name: database.name, path: database.path, games: await _parse(content));
  }

  Future<PgnDatabase> duplicateDatabase(PgnDatabase database, String requestedName) async {
    final content = await _validatedSource(database);
    final name = _databaseName(requestedName);
    final destination = File(path.join(path.dirname(database.path), name));
    await destination.create(exclusive: true);
    try {
      await destination.writeAsString(content, flush: true);
      await _remember(destination.path);
    } catch (_) {
      await destination.delete();
      rethrow;
    }
    return PgnDatabase(name: name, path: destination.path, games: database.games);
  }

  Future<PgnDatabase> renameDatabase(PgnDatabase database, String requestedName) async {
    await _validatedSource(database);
    final name = _databaseName(requestedName);
    final target = path.join(path.dirname(database.path), name);
    if (path.equals(target, database.path)) return database;
    final destination = File(target);
    // Reserve the name so an existing database cannot be overwritten.
    await destination.create(exclusive: true);
    final oldFile = File(database.path);
    final oldBackups = Directory(path.join(path.dirname(database.path), '.backups', path.basename(database.path)));
    final newBackups = Directory(path.join(path.dirname(database.path), '.backups', name));
    var movedFile = false;
    var movedBackups = false;
    try {
      if (await newBackups.exists()) throw const FileSystemException('Ya existen copias con ese nombre.');
      await oldFile.rename(target);
      movedFile = true;
      if (await oldBackups.exists()) {
        await oldBackups.rename(newBackups.path);
        movedBackups = true;
      }
      final prefs = await SharedPreferences.getInstance();
      final paths = prefs.getStringList(_indexKey) ?? <String>[];
      final updated = paths.map((entry) => entry == database.path ? target : entry).toSet().toList();
      if (!await prefs.setStringList(_indexKey, updated)) throw StateError('No se pudo actualizar la lista de bases.');
    } catch (_) {
      if (movedBackups) await newBackups.rename(oldBackups.path);
      if (movedFile) { await _moveToUnusedPath(destination, database.path); }
      else { await destination.delete(); }
      rethrow;
    }
    return PgnDatabase(name: name, path: target, games: database.games);
  }

  Future<DeletedDatabase> deleteDatabase(PgnDatabase database) async {
    await _validatedSource(database);
    final directory = Directory(path.join(path.dirname(database.path), '.chad-trash'));
    await directory.create(recursive: true);
    final encoded = base64Url.encode(utf8.encode(path.basename(database.path)));
    var stamp = DateTime.now().microsecondsSinceEpoch;
    File destination;
    while (true) {
      destination = File(path.join(directory.path, '$stamp--$encoded.pgn'));
      try { await destination.create(exclusive: true); break; }
      on FileSystemException { if (await destination.exists()) { stamp++; continue; } rethrow; }
    }
    var moved = false;
    try {
      await File(database.path).rename(destination.path);
      moved = true;
      final prefs = await SharedPreferences.getInstance();
      final paths = prefs.getStringList(_indexKey) ?? <String>[];
      paths.remove(database.path);
      if (!await prefs.setStringList(_indexKey, paths)) throw StateError('No se pudo actualizar la lista de bases.');
    } catch (_) {
      if (moved) { await _moveToUnusedPath(destination, database.path); } else { await destination.delete(); }
      rethrow;
    }
    return DeletedDatabase(originalPath: database.path, trashPath: destination.path);
  }

  Future<List<DeletedDatabase>> deletedDatabases({String? parentDirectory}) async {
    final parent = parentDirectory ?? path.join((await getApplicationDocumentsDirectory()).path, 'databases');
    final directory = Directory(path.join(parent, '.chad-trash'));
    if (!await directory.exists()) return [];
    final entries = <DeletedDatabase>[];
    await for (final item in directory.list()) {
      if (item is! File) continue;
      final match = RegExp(r'^\d+--([A-Za-z0-9_=-]+)\.pgn$').firstMatch(path.basename(item.path));
      if (match == null) continue;
      try {
        final name = utf8.decode(base64Url.decode(match.group(1)!));
        if (path.basename(name) != name || name.contains('/') || name.contains('\\')) continue;
        entries.add(DeletedDatabase(originalPath: path.join(parent, name), trashPath: item.path));
      } catch (_) { /* Skip unrelated files. */ }
    }
    entries.sort((a, b) => b.trashPath.compareTo(a.trashPath));
    return entries;
  }

  Future<PgnDatabase> restoreDeletedDatabase(DeletedDatabase entry) async {
    final file = File(entry.trashPath);
    final trashDirectory = path.join(path.dirname(entry.originalPath), '.chad-trash');
    if (!path.equals(path.dirname(entry.trashPath), trashDirectory)) throw const FormatException('Papelera inválida.');
    final content = await file.readAsString();
    final games = await _parse(content);
    final target = File(entry.originalPath);
    await target.create(exclusive: true);
    var moved = false;
    try {
      await file.rename(target.path);
      moved = true;
      await _remember(target.path);
    } catch (_) {
      if (moved) { await _moveToUnusedPath(target, file.path); } else { await target.delete(); }
      rethrow;
    }
    return PgnDatabase(name: path.basename(target.path), path: target.path, games: games);
  }

  static String _escape(String value) => value.replaceAll('"', "'");

  Future<void> _remember(String path, {String key = _indexKey}) async {
    final prefs = await SharedPreferences.getInstance();
    final paths = prefs.getStringList(key) ?? <String>[];
    paths.remove(path);
    paths.insert(0, path);
    if (!await prefs.setStringList(key, paths)) throw StateError('No se pudo actualizar la lista de bases.');
  }

  /// Creates a new library database without overwriting existing user files.
  Future<PgnDatabase> importPgnText(String requestedName, String source) async {
    final content = source.trim();
    if (content.isEmpty || !RegExp(r'^\[Event\s+"').hasMatch(content)) {
      throw const FormatException('El archivo no contiene partidas PGN reconocibles.');
    }
    final games = await _parse(content);
    if (games.isEmpty) throw const FormatException('El archivo no contiene partidas.');
    final directory = await _documentsDirectory();
    final pgnDirectory = Directory('${directory.path}/databases');
    await pgnDirectory.create(recursive: true);
    final sanitized = requestedName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final stem = sanitized.toLowerCase().endsWith('.pgn')
        ? sanitized.substring(0, sanitized.length - 4) : sanitized;
    if (stem.isEmpty || stem == '.' || stem == '..') throw const FormatException('Nombre no válido.');
    var file = File('${pgnDirectory.path}/$stem.pgn');
    for (var copy = 1; await file.exists(); copy++) {
      file = File('${pgnDirectory.path}/${stem}_$copy.pgn');
    }
    // Reserve the destination exclusively so concurrent imports cannot overwrite it.
    await file.create(exclusive: true);
    try {
      await _writeAtomically(file, '$content\n');
      await _remember(file.path);
    } catch (_) {
      if (await file.exists()) await file.delete();
      rethrow;
    }
    return PgnDatabase(name: file.uri.pathSegments.last, path: file.path, games: games);
  }

  Future<RecentDatabase?> importPgn({
    void Function(double)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pgn'],
      withData: false,
      withReadStream: true,
    );
    if (result == null || result.files.isEmpty || (isCancelled?.call() ?? false)) return null;
    final picked = result.files.single;
    final pickedPath = picked.path;
    final stream = picked.readStream ?? (pickedPath == null ? null : File(pickedPath).openRead());
    if (stream == null) throw const FormatException('No se pudo leer el archivo.');
    return importPgnStream(picked.name, stream, totalBytes: picked.size,
      onProgress: onProgress, isCancelled: isCancelled);
  }

  /// Copies and validates incrementally, without decoding the full PGN or
  /// building a game list. A cancelled or failed import is never registered.
  Future<RecentDatabase?> importPgnStream(String name, Stream<List<int>> bytes, {
    int? totalBytes,
    void Function(double)? onProgress,
    bool Function()? isCancelled,
  }) async {
    bool cancelled() => isCancelled?.call() ?? false;
    if (cancelled()) return null;
    final directory = await _documentsDirectory();
    final library = Directory(path.join(directory.path, 'databases'));
    await library.create(recursive: true);
    final staging = await library.createTemp('.chad-import-');
    final pending = File(path.join(staging.path, 'pending.pgn'));
    File? destination;
    var registered = false;
    try {
      final output = await pending.open(mode: FileMode.write);
      final validator = const Utf8Decoder().startChunkedConversion(const _DiscardDecodedText());
      var size = 0;
      var percent = -1;
      try {
        await for (final chunk in bytes) {
          if (cancelled()) return null;
          validator.add(chunk);
          await output.writeFrom(chunk);
          size += chunk.length;
          if (totalBytes != null && totalBytes > 0 && onProgress != null) {
            // Reserve 100% for a committed import; don't rebuild UI per chunk.
            final next = (100 * size ~/ totalBytes).clamp(0, 99);
            if (next != percent) {
              percent = next.toInt();
              onProgress(percent / 100);
            }
          }
          if (cancelled()) return null;
        }
        validator.close();
        if (size == 0) throw const FormatException('El archivo está vacío.');
        await output.flush();
      } finally {
        await output.close();
      }

      final safeName = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final stem = safeName.toLowerCase().endsWith('.pgn')
          ? safeName.substring(0, safeName.length - 4) : safeName;
      if (stem.isEmpty || stem == '.' || stem == '..') throw const FormatException('Nombre no válido.');
      for (var copy = 0; ; copy++) {
        if (cancelled()) return null;
        final basename = copy == 0 ? stem : '${stem}_$copy';
        final candidate = File(path.join(library.path, '$basename.pgn'));
        try {
          await candidate.create(exclusive: true);
          destination = candidate;
          break;
        } on PathExistsException {
          // A concurrent import may have already reserved this name.
        }
      }
      if (cancelled()) return null;
      final target = await pending.rename(destination.path);
      if (cancelled()) return null;
      await _remember(target.path);
      registered = true;
      onProgress?.call(1);
      return RecentDatabase(name: path.basename(target.path), path: target.path, sizeBytes: size);
    } finally {
      try {
        if (!registered && destination != null) await destination.delete();
      } finally {
        try {
          await staging.delete(recursive: true);
        } on FileSystemException {
          if (!registered) rethrow;
        }
      }
    }
  }
}
