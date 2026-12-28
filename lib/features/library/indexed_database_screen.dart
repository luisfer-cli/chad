import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../models/pgn_database.dart';
import '../../services/database_store.dart';
import '../../services/pgn_offset_index.dart';
import '../../services/sqlite_game_archive.dart';
import '../analysis/game_review_screen.dart';
import 'create_game_screen.dart';
import 'library_overview.dart';

class IndexedDatabaseScreen extends StatefulWidget {
  const IndexedDatabaseScreen({required this.database, this.allowFullOpen = false,
    this.store, this.onLibraryChanged, super.key});
  final RecentDatabase database;
  final bool allowFullOpen;
  final DatabaseStore? store;
  final Future<void> Function()? onLibraryChanged;

  @override
  State<IndexedDatabaseScreen> createState() => _IndexedDatabaseScreenState();
}

enum _Operation { load, open, convert, export }

typedef _GamePage = ({List<IndexedGameSummary> games, int total, int offset});

class _IndexedDatabaseScreenState extends State<IndexedDatabaseScreen> {
  late final _store = widget.store ?? DatabaseStore();
  final _index = PgnOffsetIndex();
  late final _archive = widget.database.isNative ? SqliteGameArchive(widget.database.path) : null;
  static const _pageSize = 50;
  _GamePage? _page;
  _Operation? _operation;
  double? _progress;
  bool _cancelling = false;
  String? _notice;

  @override
  void initState() { super.initState(); _load(); }

  @override
  void dispose() {
    if (_operation == null) unawaited(_close());
    super.dispose();
  }

  Future<void> _close() async {
    try { await _archive?.close(); } finally { await _index.close(); }
  }

  bool get _cancelled => !mounted || _cancelling;

  void _progressChanged(double value) {
    if (mounted && !_cancelling && (_progress == null || value >= _progress! + .01 || value == 1)) {
      setState(() => _progress = value);
    }
  }

  Future<void> _run(_Operation operation, Future<void> Function() action) async {
    if (_operation != null) return;
    setState(() { _operation = operation; _notice = null; _progress = null; _cancelling = false; });
    try {
      await action();
    } on ArchiveOperationCancelled {
      if (mounted) setState(() => _notice = 'Conversión cancelada. El PGN original no cambió.');
    } catch (_) {
      if (mounted) setState(() => _notice = switch (operation) {
        _Operation.load => 'No se pudo leer la base. Comprueba el archivo y reintenta.',
        _Operation.open => 'No se pudo abrir la partida. Vuelve a intentarlo.',
        _Operation.convert => 'No se pudo crear la copia editable. Comprueba el PGN y el espacio libre.',
        _Operation.export => 'No se pudo exportar el PGN. Comprueba el espacio libre y reintenta.',
      });
    } finally {
      if (mounted) {
        setState(() => _operation = null);
      } else {
        await _close();
      }
    }
  }

  Future<void> _readPage(int offset) async {
    final source = widget.database.path;
    final archive = _archive;
    final total = archive != null ? await archive.count() :
        await _index.ensureIndexed(source, onProgress: _progressChanged);
    final safe = total == 0 ? 0 : offset.clamp(0, ((total - 1) ~/ _pageSize) * _pageSize).toInt();
    final games = archive != null ? await archive.page(offset: safe) : await _index.page(source, offset: safe);
    if (mounted) setState(() => _page = (games: games, total: total, offset: safe));
  }

  Future<void> _load({int offset = 0}) => _run(_Operation.load, () => _readPage(offset));

  Future<void> _openGame(int ordinal, {bool edit = false}) => _run(_Operation.open, () async {
    final archive = _archive;
    final game = archive != null ? await archive.readGame(ordinal) :
        await _index.readGame(widget.database.path, ordinal);
    if (!mounted) return;
    if (!edit || archive == null) {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => GameReviewScreen(game: game)));
      return;
    }
    final saved = await Navigator.of(context).push<Map<String, String>>(MaterialPageRoute(
      builder: (_) => CreateGameScreen(game: game, onSave: (data) async {
        final replacement = DatabaseStore.editedGamePgn(game, white: data['white']!, black: data['black']!,
          event: data['event']!, date: data['date']!, result: data['result']!, moves: data['moves']!);
        await archive.updateGame(ordinal, expectedRaw: game.raw, replacement: replacement);
      }),
    ));
    if (saved != null && mounted) {
      await _readPage(_page?.offset ?? 0);
      if (mounted) setState(() => _notice = 'Partida guardada en SQLite.');
    }
  });

  Future<void> _convert() => _run(_Operation.convert, () async {
    final copy = await _store.createNativeCopy(widget.database,
      onProgress: _progressChanged, isCancelled: () => _cancelled);
    await widget.onLibraryChanged?.call();
    if (!mounted) return;
    setState(() => _notice = 'Copia editable creada: ${copy.name}');
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => IndexedDatabaseScreen(
      database: copy, store: _store, onLibraryChanged: widget.onLibraryChanged)));
  });

  Future<void> _export() => _run(_Operation.export, () async {
    final copy = await _store.exportNativeCopy(widget.database, isCancelled: () => _cancelled);
    if (copy != null) await widget.onLibraryChanged?.call();
    if (mounted) setState(() => _notice = copy == null ? 'Exportación cancelada.' :
        'Copia PGN en la biblioteca: ${copy.name}');
  });

  @override
  Widget build(BuildContext context) {
    final busy = _operation != null;
    final native = widget.database.isNative;
    final page = _page;
    return Scaffold(
      appBar: AppBar(title: Text(widget.database.name), actions: [
        if (widget.allowFullOpen)
          _ArchiveAction(label: 'Abrir editor PGN (carga toda la base)', icon: Icons.edit_outlined,
            onPressed: busy ? null : () => Navigator.of(context).pop(true)),
        if (native)
          _ArchiveAction(label: 'Exportar copia PGN a la biblioteca', icon: Icons.download_outlined,
            onPressed: busy || page == null ? null : _export)
        else
          _ArchiveAction(label: 'Crear copia SQLite editable', icon: Icons.save_as_outlined,
            onPressed: busy || page == null || page.total == 0 ? null : _convert),
      ]),
      body: Column(children: [
        LibraryNotice(text: native ? 'Base SQLite editable. Los cambios no modifican el PGN original.' :
            'PGN de solo lectura. Crea una copia SQLite para editar por partida.'),
        switch (_operation) {
          _Operation.convert || _Operation.export => _ArchiveTransferStatus(
            label: _operation == _Operation.convert ? 'Creando copia SQLite…' : 'Exportando PGN…',
            progress: _progress, cancelling: _cancelling,
            onCancel: () => setState(() => _cancelling = true)),
          _Operation.load || _Operation.open => LinearProgressIndicator(value: _progress,
            semanticsLabel: 'Leyendo la base'),
          null => const SizedBox.shrink(),
        },
        if (_notice case final message?) Semantics(liveRegion: true, child: LibraryNotice(
          text: message, action: page == null && !busy ? TextButton(
            onPressed: _load, child: const Text('Reintentar')) : null)),
        Expanded(child: switch (page) {
          null => const SizedBox.shrink(),
          (games: [], total: _, offset: _) => const Center(child: Text('No hay partidas en esta base.')),
          final _GamePage data => _ArchiveGameList(games: data.games, enabled: !busy,
            onOpen: _openGame, onEdit: native ? (id) => _openGame(id, edit: true) : null),
        }),
        if (page != null && page.total > 0) _ArchivePagination(page: page, pageSize: _pageSize,
          onPage: busy ? null : (offset) => _load(offset: offset)),
      ]),
    );
  }
}

class _ArchiveAction extends StatelessWidget {
  const _ArchiveAction({required this.label, required this.icon, required this.onPressed});
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(button: true,
    child: IconButton(tooltip: label, onPressed: onPressed, icon: ExcludeSemantics(child: Icon(icon))));
}

class _ArchiveTransferStatus extends StatelessWidget {
  const _ArchiveTransferStatus({required this.label, required this.progress,
    required this.cancelling, required this.onCancel});
  final String label;
  final double? progress;
  final bool cancelling;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Column(children: [
    Semantics(liveRegion: true, child: Text(cancelling ? 'Cancelando…' : label)),
    LinearProgressIndicator(value: progress, semanticsLabel: label),
    TextButton(onPressed: cancelling ? null : onCancel, child: const Text('Cancelar operación')),
  ]);
}

class _ArchiveGameList extends StatelessWidget {
  const _ArchiveGameList({required this.games, required this.enabled, required this.onOpen, this.onEdit});
  final List<IndexedGameSummary> games;
  final bool enabled;
  final ValueChanged<int> onOpen;
  final ValueChanged<int>? onEdit;

  @override
  Widget build(BuildContext context) => ListView.builder(itemCount: games.length,
    itemBuilder: (context, index) {
      final game = games[index];
      return ListTile(key: ValueKey(game.index), minTileHeight: 56,
        title: Text('${game.white} – ${game.black}'),
        subtitle: Text('${game.event} · ${displayGameResult(game.result)}'),
        trailing: onEdit == null ? null : _ArchiveAction(label: 'Editar ${game.white} – ${game.black}',
          icon: Icons.edit_outlined, onPressed: enabled ? () => onEdit!(game.index) : null),
        onTap: enabled ? () => onOpen(game.index) : null);
    });
}

class _ArchivePagination extends StatelessWidget {
  const _ArchivePagination({required this.page, required this.pageSize, required this.onPage});
  final _GamePage page;
  final int pageSize;
  final ValueChanged<int>? onPage;

  @override
  Widget build(BuildContext context) => Wrap(alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center, children: [
      TextButton(onPressed: onPage == null || page.offset == 0 ? null : () => onPage!(page.offset - pageSize),
        child: const Text('Anterior')),
      Text('${page.offset + 1}–${page.offset + page.games.length} / ${page.total}'),
      TextButton(onPressed: onPage == null || page.offset + page.games.length >= page.total ? null :
        () => onPage!(page.offset + pageSize), child: const Text('Siguiente')),
    ]);
}
