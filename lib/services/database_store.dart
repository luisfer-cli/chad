import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/pgn_database.dart';

class DatabaseStore {
  static const _indexKey = 'recent_pgn_paths_v1';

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
    final cleanMoves = moves.trim();
    final pgn = '[Event "${_escape(event)}"]\n'
        '[Site "?"]\n[Date "$date"]\n[Round "?"]\n'
        '[White "${_escape(white)}"]\n[Black "${_escape(black)}"]\n'
        '[Result "$result"]\n\n$cleanMoves $result\n\n';
    final existing = await file.readAsString();
    await file.writeAsString('$existing$pgn', flush: true);
    return PgnDatabase(name: database.name, path: database.path,
        games: PgnGame.parseAll('$existing$pgn'));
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
    final source = utf8.decode(bytes, allowMalformed: true);
    final directory = await getApplicationDocumentsDirectory();
    final pgnDirectory = Directory('${directory.path}/databases');
    await pgnDirectory.create(recursive: true);
    final safeName = picked.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final file = File('${pgnDirectory.path}/$safeName');
    await file.writeAsString(source, flush: true);
    await _remember(file.path);
    return PgnDatabase(
      name: picked.name,
      path: file.path,
      games: PgnGame.parseAll(source),
    );
  }
}
