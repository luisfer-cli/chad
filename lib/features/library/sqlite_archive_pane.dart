import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/pgn_database.dart';
import '../../services/database_store.dart';
import '../../services/pgn_offset_index.dart';
import '../../services/sqlite_game_archive.dart';
import '../analysis/game_review_screen.dart';
import '../analysis/opening_explorer_screen.dart';
import 'create_game_screen.dart';
import 'workspace_controls.dart';

typedef TransferRequest = Future<void> Function(RecentDatabase source, Set<int>? games,
    {required bool move, required bool skipDuplicates});

class SqliteArchivePane extends StatefulWidget {
  const SqliteArchivePane({required this.database, required this.store, required this.revision,
    required this.onTransfer, required this.onArchiveMenu, this.position, this.externalBusy = false, super.key});
  final RecentDatabase database;
  final DatabaseStore store;
  final int revision;
  final String? position;
  final bool externalBusy;
  final TransferRequest onTransfer;
  final VoidCallback onArchiveMenu;

  @override
  State<SqliteArchivePane> createState() => _SqliteArchivePaneState();
}

sealed class _Load<T> {
  const _Load();
}
class _Loading<T> extends _Load<T> { const _Loading(); }
class _LoadError<T> extends _Load<T> { const _LoadError(); }
class _Loaded<T> extends _Load<T> { const _Loaded(this.data); final T data; }

typedef _BrowserPage = ({List<IndexedGameSummary> games, int first, bool previous, bool next,
  int? cursor, bool reverse});

class _SqliteArchivePaneState extends State<SqliteArchivePane> {
  static const _size = 50;
  late final _archive = widget.store.openArchive(widget.database);
  _Load<_BrowserPage> _state = const _Loading();
  final _selection = <int>{};
  String? _player, _result, _fen;
  int _request = 0, _running = 0;
  bool _selecting = false, _committing = false;
  String? _message;
  Set<int> _undo = {};

  @override
  void initState() { super.initState(); _fen = widget.position; unawaited(_load()); }

  @override
  void didUpdateWidget(covariant SqliteArchivePane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision || oldWidget.position != widget.position) {
      if (oldWidget.position != widget.position) _fen = widget.position;
      _selection.clear();
      _selecting = false;
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    if (_running == 0) unawaited(_archive.close());
    super.dispose();
  }

  Future<void> _finish() async {
    if (--_running == 0 && !mounted) await _archive.close();
  }

  Future<void> _load({int? from, bool reverse = false, int first = 1}) async {
    final request = ++_request;
    final fen = _fen;
    setState(() => _state = const _Loading());
    _running++;
    try {
      if (fen != null) await _archive.ensurePositions(isCancelled: () => !mounted || request != _request);
      if (!mounted || request != _request) return;
      final rows = await _archive.findGames(from: from, reverse: reverse,
        player: _player, result: _result, fen: fen, limit: _size + 1);
      final more = rows.length > _size;
      final pageRows = rows.take(_size);
      if (!mounted || request != _request) return;
      setState(() => _state = _Loaded((games: reverse ? pageRows.toList().reversed.toList() : pageRows.toList(),
        first: first, previous: reverse ? more : from != null, next: reverse ? from != null : more,
        cursor: from, reverse: reverse)));
    } catch (_) {
      if (mounted && request == _request) setState(() => _state = const _LoadError());
    } finally { await _finish(); }
  }

  Future<void> _commit(Future<void> Function() change) async {
    if (_committing || widget.externalBusy) return;
    setState(() { _committing = true; _message = null; });
    _running++;
    try { await change(); }
    catch (_) { if (mounted) setState(() => _message = 'No se pudo completar la operación. Vuelve a intentarlo.'); }
    finally {
      if (mounted) setState(() => _committing = false);
      await _finish();
    }
  }

  void _switchSelect() => setState(() { _selecting = !_selecting; _selection.clear(); });
  void _toggle(int id) => setState(() {
    _selecting = true;
    if (!_selection.remove(id)) _selection.add(id);
  });

  Future<void> _openGame(int id) => _commit(() async {
    final game = await _archive.readGame(id);
    if (!mounted) return;
    final page = switch (_state) { _Loaded<_BrowserPage>(:final data) => data, _ => null };
    var expected = game.raw;
    var changed = false;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => GameReviewScreen(
      game: game, initialFen: _fen, noteIdentity: '${widget.database.path}:$id',
      onReference: (position) {
        Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => OpeningExplorerScreen(
          initialPosition: position, store: widget.store, initialReference: widget.database)));
      },
      onSavePgn: (raw) async {
        final replacement = PgnGame.parseAll(raw).single.raw;
        await _archive.updateGame(id, expectedRaw: expected, replacement: replacement);
        expected = replacement;
        changed = true;
      },
    )));
    if (mounted && changed) await _load(from: page?.cursor, reverse: page?.reverse ?? false, first: page?.first ?? 1);
  });

  Future<void> _edit() => _commit(() async {
    final saved = await Navigator.of(context).push<Map<String, String>>(MaterialPageRoute(builder: (_) => CreateGameScreen(
      onSave: (data) async {
        final raw = DatabaseStore.editedGamePgn(const PgnGame(tags: {}, moves: '', raw: ''),
          white: data['white']!, black: data['black']!, event: data['event']!, date: data['date']!,
          result: data['result']!, moves: data['moves']!);
        final parsed = PgnGame.parseAll(raw);
        if (parsed.length != 1) throw const FormatException('Una sola partida');
        await _archive.addGames(parsed);
      })));
    if (mounted && saved != null) { setState(() => _message = 'Partida guardada.'); await _load(); }
  });

  Future<void> _selectPlayer() async {
    _running++;
    try {
      final selected = await Navigator.of(context).push<ArchivePlayer>(MaterialPageRoute(
        builder: (_) => _PlayerDirectory(archive: _archive)));
      if (mounted && selected != null) {
        setState(() { _player = selected.name; _selection.clear(); });
        await _load();
      }
    } finally { await _finish(); }
  }

  Future<void> _remove() => _commit(() async {
    final removed = await _archive.setGamesRemoved(Set.of(_selection), removed: true);
    if (!mounted) return;
    setState(() { _undo = removed; _selection.clear(); _selecting = false;
      _message = '${removed.length} partidas retiradas.'; });
    await _load();
  });

  Future<void> _restore() => _commit(() async {
    await _archive.setGamesRemoved(_undo, removed: false);
    if (!mounted) return;
    setState(() { _undo = {}; _message = 'Partidas restauradas.'; });
    await _load();
  });

  Future<void> _stats() => _commit(() async {
    final counts = await _archive.resultCounts(player: _player);
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (context) => AlertDialog(
      title: Text(_player == null ? 'Resultados' : 'Resultados · $_player'), scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final (label, value) in [('Ganan blancas', '1-0'), ('Tablas', '1/2-1/2'),
          ('Ganan negras', '0-1'), ('Sin resultado', '*')]) Text('$label: ${counts[value] ?? 0}')]),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cerrar'))]));
  });

  Future<void> _removed() => _commit(() async {
    final restored = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _RemovedGames(archive: _archive)));
    if (mounted && restored == true) await _load();
  });

  Future<void> _tag() async {
    final ids = Set<int>.of(_selection);
    final label = await showDialog<String>(context: context,
      builder: (_) => const WorkspaceNameDialog(title: 'Etiquetar partidas'));
    if (!mounted || label == null) return;
    await _commit(() async {
      final count = await _archive.tagGames(ids, label);
      if (mounted) setState(() => _message = 'Etiqueta aplicada a $count partidas.');
    });
  }

  Future<void> _normalize() async {
    final player = _player;
    if (player == null) return;
    final label = await showDialog<String>(context: context,
      builder: (_) => WorkspaceNameDialog(title: 'Unificar nombre de jugador', initial: player));
    if (!mounted || label == null || label == player) return;
    await _commit(() async {
      final count = await _archive.normalizePlayer(player, label);
      if (!mounted) return;
      setState(() { _player = label; _message = '$count partidas actualizadas.'; });
      await _load();
    });
  }

  Future<void> _duplicates() => _commit(() async {
    final duplicates = await _archive.exactDuplicates();
    if (!mounted) return;
    setState(() { _selection..clear()..addAll(duplicates); _selecting = duplicates.isNotEmpty;
      if (duplicates.isNotEmpty) { _player = null; _result = null; _fen = null; }
      _message = duplicates.isEmpty ? 'No se encontraron duplicados exactos.' :
        '${duplicates.length} duplicados exactos seleccionados. Se conserva la primera copia.'; });
    if (duplicates.isNotEmpty) await _load();
  });

  void _clearFilters() {
    setState(() { _player = null; _result = null; _fen = null; });
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _player != null || _result != null || _fen != null;
    final loaded = _state is _Loaded<_BrowserPage>;
    final locked = _committing || widget.externalBusy;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 8, 0), child: Wrap(spacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (!_selecting) ...[
            WorkspaceIcon('Nueva partida', Icons.add_circle_outline, _committing ? null : _edit),
            WorkspaceIcon('Jugadores', Icons.people_outline, _committing ? null : _selectPlayer),
            PopupMenuButton<String>(tooltip: 'Filtrar por resultado', enabled: !_committing,
              icon: const ExcludeSemantics(child: Icon(Icons.filter_list)),
              onSelected: (value) { setState(() => _result = value.isEmpty ? null : value); unawaited(_load()); },
              itemBuilder: (_) => const [PopupMenuItem(value: '', child: Text('Cualquier resultado')),
                PopupMenuItem(value: '1-0', child: Text('Ganan blancas')),
                PopupMenuItem(value: '0-1', child: Text('Ganan negras')),
                PopupMenuItem(value: '1/2-1/2', child: Text('Tablas')),
                PopupMenuItem(value: '*', child: Text('Sin resultado'))]),
            WorkspaceIcon('Estadísticas', Icons.bar_chart_outlined, _committing ? null : _stats),
            WorkspaceIcon('Seleccionar partidas', Icons.checklist_outlined, !loaded || _committing ? null : _switchSelect),
            WorkspaceIcon('Gestionar base', Icons.more_horiz, _committing ? null : widget.onArchiveMenu),
          ] else ...[
            WorkspaceIcon('Salir de selección', Icons.close, _committing ? null : _switchSelect),
            Semantics(liveRegion: true, child: Text('${_selection.length} ${_selection.length == 1 ? 'seleccionada' : 'seleccionadas'}')),
            WorkspaceIcon('Copiar selección', Icons.copy_outlined, _selection.isEmpty || _committing ? null :
              () => widget.onTransfer(widget.database, Set.of(_selection), move: false, skipDuplicates: false)),
            WorkspaceIcon('Mover selección', Icons.move_to_inbox_outlined, _selection.isEmpty || _committing ? null :
              () => widget.onTransfer(widget.database, Set.of(_selection), move: true, skipDuplicates: false)),
            WorkspaceIcon('Etiquetar selección', Icons.label_outline, _selection.isEmpty || _committing ? null : _tag),
            WorkspaceIcon('Retirar selección', Icons.delete_outline, _selection.isEmpty || _committing ? null : _remove),
          ],
        ])),
      if (filtered) WorkspaceNotice([
        if (_player != null) _player!, if (_result != null) 'Resultado $_result', if (_fen != null) 'Posición del tablero',
      ].join(' · '), action: Wrap(children: [
        if (_player != null) WorkspaceIcon('Unificar nombre de jugador', Icons.edit_note_outlined, _committing ? null : _normalize),
        TextButton(onPressed: _clearFilters, child: const Text('Quitar filtros')),
      ])),
      if (_committing) const LinearProgressIndicator(semanticsLabel: 'Actualizando base'),
      if (_message case final message?) WorkspaceNotice(message, action: _undo.isNotEmpty ?
        TextButton(onPressed: _committing ? null : _restore, child: const Text('Deshacer')) : null),
      Expanded(child: switch (_state) {
        _Loading<_BrowserPage>() => WorkspaceNotice(_fen == null ? 'Cargando partidas…' : 'Preparando búsqueda por posición…'),
        _LoadError<_BrowserPage>() => WorkspaceNotice('No se pudieron cargar las partidas.',
          action: TextButton(onPressed: _load, child: const Text('Reintentar'))),
        _Loaded<_BrowserPage>(:final data) when data.games.isEmpty => WorkspaceNotice(
          filtered ? 'Ninguna partida coincide con los filtros.' : 'Esta base aún no tiene partidas.',
          action: TextButton(onPressed: filtered ? _clearFilters : _edit, child: Text(filtered ? 'Ver todas' : 'Añadir partida'))),
        _Loaded<_BrowserPage>(:final data) => _WorkspaceGames(key: ValueKey(data.games.first.index),
          database: widget.database, games: data.games, selecting: _selecting, selected: _selection,
          enabled: !locked, onToggle: _toggle, onOpen: _openGame),
      }),
      if (_state case _Loaded<_BrowserPage>(:final data))
        Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (data.games.isNotEmpty) ...[
            WorkspaceIcon('Página anterior', Icons.chevron_left, !data.previous || _committing ? null :
              () => _load(from: data.games.first.index, reverse: true,
                first: (data.first - _size).clamp(1, data.first))),
            Semantics(liveRegion: true, label: 'Partidas ${data.first} a ${data.first + data.games.length - 1}',
              child: ExcludeSemantics(child: Text('${data.first}–${data.first + data.games.length - 1}'))),
            WorkspaceIcon('Página siguiente', Icons.chevron_right, !data.next || _committing ? null :
              () => _load(from: data.games.last.index, first: data.first + data.games.length)),
            WorkspaceIcon('Duplicados exactos', Icons.find_in_page_outlined, _committing ? null : _duplicates),
          ],
          WorkspaceIcon('Partidas retiradas', Icons.restore_from_trash_outlined, _committing ? null : _removed),
        ]),
    ]);
  }
}

class _WorkspaceGames extends StatelessWidget {
  const _WorkspaceGames({required this.database, required this.games, required this.selecting,
    required this.selected, required this.enabled, required this.onToggle, required this.onOpen, super.key});
  final RecentDatabase database;
  final List<IndexedGameSummary> games;
  final Set<int> selected;
  final bool selecting, enabled;
  final ValueChanged<int> onToggle, onOpen;

  @override
  Widget build(BuildContext context) => ListView.separated(itemCount: games.length,
    separatorBuilder: (_, _) => const Divider(height: 1), itemBuilder: (context, index) {
      final game = games[index];
      final id = game.index;
      final name = '${game.white} – ${game.black}';
      final checked = selected.contains(id);
      final ids = checked ? Set<int>.of(selected) : {id};
      final row = ListTile(key: ValueKey(id), minTileHeight: 56, selected: checked,
        leading: selecting ? Semantics(label: 'Seleccionar $name', child: Checkbox(value: checked,
          onChanged: enabled ? (_) => onToggle(id) : null)) : const ExcludeSemantics(child: Icon(Icons.format_list_numbered)),
        title: Text(name), subtitle: Text('${game.result} · ${game.event}'),
        trailing: selecting ? null : const ExcludeSemantics(child: Icon(Icons.chevron_right)),
        onTap: enabled ? () => (selecting ? onToggle : onOpen)(id) : null);
      if (!enabled) return row;
      return LongPressDraggable<WorkspaceSelection>(key: ValueKey((database.path, id)),
        hapticFeedbackOnStart: false, maxSimultaneousDrags: 1, data: (source: database.path, ids: ids),
        feedback: ExcludeSemantics(child: Material(child: Chip(
          avatar: const Icon(Icons.copy_all_outlined), label: Text('${ids.length} partidas')))), child: row);
    });
}

class _RemovedGames extends StatefulWidget {
  const _RemovedGames({required this.archive});
  final SqliteGameArchive archive;

  @override
  State<_RemovedGames> createState() => _RemovedGamesState();
}

class _RemovedGamesState extends State<_RemovedGames> {
  _Load<List<IndexedGameSummary>> _state = const _Loading();
  int? _after;

  @override
  void initState() { super.initState(); unawaited(_fetch()); }

  Future<void> _fetch() async {
    setState(() => _state = const _Loading());
    try {
      final data = await widget.archive.removedGames(after: _after);
      if (mounted) setState(() => _state = _Loaded(data));
    } catch (_) { if (mounted) setState(() => _state = const _LoadError()); }
  }

  Future<void> _restore(int id) async {
    final nav = Navigator.of(context);
    setState(() => _state = const _Loading());
    try {
      await widget.archive.setGamesRemoved({id}, removed: false);
      if (mounted) nav.pop(true);
    } catch (_) { if (mounted) setState(() => _state = const _LoadError()); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Partidas retiradas')),
    body: SafeArea(child: switch (_state) {
      _Loading<List<IndexedGameSummary>>() => const WorkspaceNotice('Consultando partidas…'),
      _LoadError<List<IndexedGameSummary>>() => WorkspaceNotice('No se pudo completar la operación.',
        action: TextButton(onPressed: _fetch, child: const Text('Reintentar'))),
      _Loaded<List<IndexedGameSummary>>(data: []) => const WorkspaceNotice('No hay partidas retiradas.'),
      _Loaded<List<IndexedGameSummary>>(:final data) => ListView.builder(itemCount: data.length,
        itemBuilder: (context, i) {
          if (i == 50) return TextButton(onPressed: () { _after = data[49].index; unawaited(_fetch()); },
            child: const Text('Ver más'));
          final game = data[i];
          return ListTile(title: Text('${game.white} – ${game.black}'), subtitle: Text(game.event),
            trailing: WorkspaceIcon('Restaurar partida', Icons.restore, () => _restore(game.index)));
        }),
    }));
}

class _PlayerDirectory extends StatefulWidget {
  const _PlayerDirectory({required this.archive});
  final SqliteGameArchive archive;
  @override
  State<_PlayerDirectory> createState() => _PlayerDirectoryState();
}

class _PlayerDirectoryState extends State<_PlayerDirectory> {
  static const _size = 50;
  _Load<List<ArchivePlayer>> _state = const _Loading();
  final _cursors = <String>[];
  String _query = '';
  int _request = 0;

  @override
  void initState() { super.initState(); unawaited(_fetch()); }

  Future<void> _fetch() async {
    final request = ++_request;
    setState(() => _state = const _Loading());
    try {
      final data = await widget.archive.players(query: _query, after: _cursors.lastOrNull, limit: _size + 1);
      if (mounted && request == _request) setState(() => _state = _Loaded(data));
    } catch (_) {
      if (mounted && request == _request) setState(() => _state = const _LoadError());
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Jugadores')),
    body: SafeArea(child: Column(children: [
      Padding(padding: const EdgeInsets.all(12), child: SearchBar(hintText: 'Buscar por nombre',
        leading: const ExcludeSemantics(child: Icon(Icons.search)),
        onSubmitted: (value) { _query = value; _cursors.clear(); unawaited(_fetch()); })),
      Expanded(child: switch (_state) {
        _Loading<List<ArchivePlayer>>() => const WorkspaceNotice('Cargando jugadores…'),
        _LoadError<List<ArchivePlayer>>() => WorkspaceNotice('No se pudo cargar el índice de jugadores.',
          action: TextButton(onPressed: _fetch, child: const Text('Reintentar'))),
        _Loaded<List<ArchivePlayer>>(data: []) => const WorkspaceNotice('No se encontraron jugadores.'),
        _Loaded<List<ArchivePlayer>>(:final data) => ListView.builder(itemCount: data.length.clamp(0, _size),
          itemBuilder: (context, index) {
            final player = data[index];
            return ListTile(minTileHeight: 52, title: Text(player.name), subtitle: Text('${player.games} partidas'),
              trailing: const ExcludeSemantics(child: Icon(Icons.chevron_right)),
              onTap: () => Navigator.of(context).pop(player));
          }),
      }),
      if (_state case _Loaded<List<ArchivePlayer>>(:final data))
        Wrap(children: [
          WorkspaceIcon('Jugadores anteriores', Icons.chevron_left, _cursors.isEmpty ? null : () {
            _cursors.removeLast(); unawaited(_fetch());
          }),
          WorkspaceIcon('Más jugadores', Icons.chevron_right, data.length <= _size ? null : () {
            _cursors.add(data[_size - 1].name); unawaited(_fetch());
          }),
        ]),
    ])));
}
