part of 'database_store.dart';

extension NativeLibrary on DatabaseStore {
  static const _convertedKey = 'chad_converted_sources_v1';
  static const _documentsChannel = MethodChannel('chad/workspace_documents');

  Future<List<RecentDatabase>> workspaceCatalog({bool includePgn = false}) async {
    final all = await recentSummaries(includeNative: true);
    if (!includePgn) return all.where((entry) => entry.isNative).toList();
    final prefs = await SharedPreferences.getInstance();
    final converted = DatabaseStore._decodeRecentCounts(prefs.getString(_convertedKey));
    final hidden = (prefs.getStringList(DatabaseStore._nativeIndexKey) ?? const <String>[]).toSet();
    return all.where((entry) => entry.isNative || !hidden.contains(converted[entry.path])).toList();
  }

  Future<RecentDatabase> openLegacyPgn(RecentDatabase source, {
    void Function(double)? onProgress, void Function(int, int?)? onGameProgress,
    bool Function()? isCancelled,
  }) async {
    if (source.isNative) return source;
    final prefs = await SharedPreferences.getInstance();
    final converted = DatabaseStore._decodeRecentCounts(prefs.getString(_convertedKey));
    for (final existing in await workspaceCatalog()) {
      if (existing.path == converted[source.path]) return existing;
    }
    final archive = await createNativeCopy(source, onProgress: onProgress,
      onGameProgress: onGameProgress, isCancelled: isCancelled);
    converted[source.path] = archive.path;
    await prefs.setString(_convertedKey, jsonEncode(converted));
    return archive;
  }

  Future<RecentDatabase?> pickWorkspacePgn({void Function(double)? onProgress,
      void Function(int, int?)? onGameProgress, bool Function()? isCancelled}) async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.custom,
      allowedExtensions: const ['pgn'], withData: false, withReadStream: true);
    if (picked == null || picked.files.isEmpty || (isCancelled?.call() ?? false)) return null;
    final input = picked.files.single;
    final filename = input.path;
    if (filename != null) {
      return createNativeCopy(RecentDatabase(name: input.name, path: filename),
        scratchIndex: true, onProgress: onProgress, onGameProgress: onGameProgress,
        isCancelled: isCancelled);
    }
    final stream = input.readStream;
    if (stream == null) throw const FormatException('No se pudo leer el PGN.');
    final temporary = await (await _documentsDirectory()).createTemp('.pgn-input-');
    try {
      final file = File(path.join(temporary.path, 'input.pgn'));
      final sink = await file.open(mode: FileMode.writeOnly);
      try {
        await for (final bytes in stream) {
          if (isCancelled?.call() ?? false) return null;
          await sink.writeFrom(bytes);
        }
      } finally { await sink.close(); }
      return await createNativeCopy(RecentDatabase(name: input.name, path: file.path),
        scratchIndex: true, onProgress: onProgress, onGameProgress: onGameProgress,
        isCancelled: isCancelled);
    } finally { await temporary.delete(recursive: true); }
  }

  Future<RecentDatabase> newWorkspace(String name, {List<PgnGame> games = const [], RecentDatabase? copyOf}) async {
    final label = _workspaceName(name);
    final root = Directory(path.join((await _documentsDirectory()).path, 'native_databases'));
    await root.create(recursive: true);
    final stage = await root.createTemp('.new-');
    final pending = File(path.join(stage.path, 'base.chad'));
    final archive = SqliteGameArchive(pending.path, factory: _sqliteFactory);
    final source = copyOf == null ? null : openArchive(copyOf);
    File? destination;
    var committed = false;
    try {
      await archive.count();
      if (games.isNotEmpty) await archive.addGames(games);
      if (source != null) await source.transferTo(archive);
      final count = await archive.count();
      await archive.close();
      for (var suffix = 0; ; suffix++) {
        final stem = suffix == 0 ? label : '${label}_$suffix';
        final file = File(path.join(root.path, '$stem.chad'));
        try { await file.create(exclusive: true); destination = file; break; }
        on PathExistsException { /* Another base already uses this filename. */ }
      }
      final target = await pending.rename(destination.path);
      final name = path.basenameWithoutExtension(target.path);
      await _remember(target.path, key: DatabaseStore._nativeIndexKey);
      committed = true;
      return RecentDatabase(name: name, path: target.path, isNative: true, gameCount: count);
    } finally {
      try { await source?.close(); }
      finally {
        try { await archive.close(); }
        finally {
          if (!committed && destination != null) await destination.delete();
          await stage.delete(recursive: true);
        }
      }
    }
  }

  Future<int> syncWorkspace(RecentDatabase source, String pgn, {required String provider}) async {
    if (!const {'lichess', 'chesscom'}.contains(provider)) throw const FormatException('Servicio desconocido.');
    final games = await _parse(pgn);
    if (games.isEmpty) throw const FormatException('No se encontraron partidas.');
    final archive = openArchive(source);
    try { return await archive.addGames(games, uniqueId: (game) => DatabaseStore._providerGameId(game, provider)); }
    finally { await archive.close(); }
  }

  Future<RecentDatabase> renameWorkspace(RecentDatabase archive, String name) async {
    final label = _workspaceName(name);
    final prefs = await SharedPreferences.getInstance();
    final names = DatabaseStore._decodeRecentCounts(prefs.getString(DatabaseStore._nativeNamesKey));
    names[archive.path] = label;
    if (!await prefs.setString(DatabaseStore._nativeNamesKey, jsonEncode(names))) {
      throw StateError('No se pudo guardar el nombre.');
    }
    return RecentDatabase(name: label, path: archive.path, isNative: true);
  }

  Future<void> trashWorkspace(RecentDatabase archive, {required bool removed}) async {
    final prefs = await SharedPreferences.getInstance();
    final trash = (prefs.getStringList(DatabaseStore._nativeTrashKey) ?? const <String>[]).toSet();
    if (removed) { trash.add(archive.path); } else { trash.remove(archive.path); }
    if (!await prefs.setStringList(DatabaseStore._nativeTrashKey, trash.toList())) {
      throw StateError('No se pudo actualizar la papelera.');
    }
  }

  Future<List<RecentDatabase>> workspaceTrash() async {
    final prefs = await SharedPreferences.getInstance();
    final names = DatabaseStore._decodeRecentCounts(prefs.getString(DatabaseStore._nativeNamesKey));
    return [for (final filename in prefs.getStringList(DatabaseStore._nativeTrashKey) ?? const <String>[])
      if (await File(filename).exists()) RecentDatabase(name: names[filename] as String? ??
        path.basenameWithoutExtension(filename), path: filename, isNative: true)];
  }

  Future<bool> saveWorkspacePgn(RecentDatabase source) async {
    final temporary = await (await _documentsDirectory()).createTemp('.pgn-export-');
    final archive = openArchive(source);
    final filename = '${_workspaceName(source.name)}.pgn';
    try {
      final staged = File(path.join(temporary.path, 'export.pgn'));
      final sink = staged.openWrite();
      try { await archive.withPgnBytes(sink.addStream); }
      finally { await sink.close(); }
      if (Platform.isAndroid) {
        return await _documentsChannel.invokeMethod<bool>('savePgn', {'path': staged.path, 'name': filename}) ?? false;
      }
      if (Platform.isIOS) {
        return await FilePicker.platform.saveFile(dialogTitle: 'Exportar PGN', fileName: filename,
          bytes: await staged.readAsBytes()) != null;
      }
      final target = await FilePicker.platform.saveFile(dialogTitle: 'Exportar PGN', fileName: filename);
      if (target == null) return false;
      await staged.copy(target);
      return true;
    } finally {
      try { await archive.close(); } finally { await temporary.delete(recursive: true); }
    }
  }

  static String _workspaceName(String input) {
    final name = input.trim().replaceFirst(RegExp(r'\.(pgn|chad)$', caseSensitive: false), '').trim();
    if (name.isEmpty || name == '.' || name == '..' || name.length > 100 ||
        name.contains(RegExp(r'[/\\\x00-\x1f]'))) throw const FormatException('Nombre de base inválido.');
    return name;
  }
}
