import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/pgn_database.dart';

class DatabaseStore {
  static const _indexKey = 'recent_pgn_paths_v1';

  /// Flush a temporary file next to the database before replacing the original.
  Future<void> _writeAtomically(File file, String content) async {
    final tempDirectory = await file.parent.createTemp('.chad-save-');
    final temporary = File('${tempDirectory.path}/pending.pgn');
    try {
      await temporary.writeAsString(content, flush: true);
      if (await file.exists()) {
        final directory = Directory('${file.parent.path}/.backups/${file.uri.pathSegments.last}');
        await directory.create(recursive: true);
        var stamp = DateTime.now().toUtc().microsecondsSinceEpoch;
        var backup = File('${directory.path}/$stamp.pgn');
        while (await backup.exists()) { backup = File('${directory.path}/${++stamp}.pgn'); }
        await file.copy(backup.path);
      }
      await temporary.rename(file.path);
    } finally {
      if (await tempDirectory.exists()) await tempDirectory.delete(recursive: true);
    }
  }

  /// Resolve the exact original span and reject stale snapshots before editing.
  Future<(String, int, int)> _gameSpan(PgnDatabase database, int index) async {
    final source = await File(database.path).readAsString();
    final current = PgnGame.parseAll(source);
    if (current.length != database.games.length) {
      throw StateError('La base cambió. Vuelve a abrirla antes de guardar.');
    }
    for (var i = 0; i < current.length; i++) {
      if (current[i].raw != database.games[i].raw) {
        throw StateError('La base cambió. Vuelve a abrirla antes de guardar.');
      }
    }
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
        games: PgnGame.parseAll(source),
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
    await _writeAtomically(file, combined);
    return PgnDatabase(name: database.name, path: database.path,
        games: PgnGame.parseAll(combined));
  }

  String _gamePgn({required String white, required String black,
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
    var generated = _gamePgn(white: white, black: black, event: event,
        date: date, result: result, moves: moves);
    // Preserve unedited Site and Round tags, as well as non-standard metadata.
    for (final tag in ['Site', 'Round']) {
      final match = RegExp('^\\[$tag\\s+".*"\\]\\s*\$', multiLine: true).firstMatch(oldGame.raw);
      if (match != null) generated = generated.replaceFirst('[$tag "?"]', match.group(0)!.trim());
    }
    const replacedTags = {'Event', 'Site', 'Date', 'Round', 'White', 'Black', 'Result'};
    final extraTags = RegExp(r'^\[(\w+)\s+".*"\]\s*$', multiLine: true)
        .allMatches(oldGame.raw)
        .where((match) => !replacedTags.contains(match.group(1)))
        .map((match) => match.group(0)!.trim())
        .join('\n');
    final replacement = extraTags.isEmpty ? generated : generated.replaceFirst('\n\n', '\n$extraTags\n\n');
    final index = database.games.indexOf(oldGame);
    if (index < 0) throw StateError('La partida ya no está en la base.');
    final (source, start, end) = await _gameSpan(database, index);
    final updated = source.replaceRange(start, end, replacement);
    await _writeAtomically(File(database.path), updated);
    return PgnDatabase(name: database.name, path: database.path, games: PgnGame.parseAll(updated));
  }

  Future<PgnDatabase> removeGame(PgnDatabase database, PgnGame game) async {
    final index = database.games.indexOf(game);
    if (index < 0) throw StateError('La partida ya no está en la base.');
    final (source, start, end) = await _gameSpan(database, index);
    final updated = source.replaceRange(start, end, '');
    await _writeAtomically(File(database.path), updated);
    return PgnDatabase(name: database.name, path: database.path, games: PgnGame.parseAll(updated));
  }

  Future<PgnDatabase> merge(PgnDatabase target, PgnDatabase source) async {
    if (target.path == source.path) throw const FormatException('No puedes combinar una base consigo misma.');
    final file = File(target.path);
    final existing = await file.readAsString();
    final addition = source.games.map((game) => game.raw).join('\n\n');
    final combined = addition.trim().isEmpty ? existing :
        existing.trim().isEmpty ? addition : '$existing\n\n$addition';
    await _writeAtomically(file, combined);
    return PgnDatabase(name: target.name, path: target.path, games: PgnGame.parseAll(combined));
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
    final available = await backups(database);
    if (!available.any((item) => item.path == backup.path)) throw StateError('Copia no encontrada.');
    final source = await backup.readAsString();
    await _writeAtomically(File(database.path), source);
    return PgnDatabase(name: database.name, path: database.path, games: PgnGame.parseAll(source));
  }

  Future<void> exportDatabase(PgnDatabase database) async {
    final bytes = utf8.encode(database.games.map((game) => game.raw).join('\n\n'));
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

  Future<void> deleteDatabase(PgnDatabase database) async {
    final file = File(database.path);
    if (await file.exists()) await file.delete();
    final prefs = await SharedPreferences.getInstance();
    final paths = prefs.getStringList(_indexKey) ?? <String>[];
    paths.remove(database.path);
    await prefs.setStringList(_indexKey, paths);
  }

  String _escape(String value) => value.replaceAll('"', "'");

  Future<void> _remember(String path) async {
    final prefs = await SharedPreferences.getInstance();
    final paths = prefs.getStringList(_indexKey) ?? <String>[];
    paths.remove(path);
    paths.insert(0, path);
    await prefs.setStringList(_indexKey, paths);
  }

  Future<PgnDatabase?> importPgn() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pgn'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final picked = result.files.single;
    final bytes = picked.bytes;
    if (bytes == null) throw const FormatException('No se pudo leer el archivo.');
    // Reject invalid UTF-8 rather than silently replacing bytes in the source.
    final source = utf8.decode(bytes);
    final directory = await getApplicationDocumentsDirectory();
    final pgnDirectory = Directory('${directory.path}/databases');
    await pgnDirectory.create(recursive: true);
    final safeName = picked.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final dot = safeName.toLowerCase().endsWith('.pgn') ? safeName.length - 4 : safeName.length;
    final stem = safeName.substring(0, dot);
    final suffix = safeName.substring(dot);
    var file = File('${pgnDirectory.path}/$safeName');
    for (var copy = 1; await file.exists(); copy++) {
      file = File('${pgnDirectory.path}/${stem}_$copy$suffix');
    }
    await _writeAtomically(file, source);
    await _remember(file.path);
    return PgnDatabase(
      name: file.uri.pathSegments.last,
      path: file.path,
      games: PgnGame.parseAll(source),
    );
  }
}
