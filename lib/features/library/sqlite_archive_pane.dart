import 'dart:async';

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../../models/pgn_database.dart';
import '../../services/database_store.dart';
import '../../services/duplicate_pgn_merge.dart';
import '../../services/full_game_analysis.dart' show FullGameSpeed;
import '../../services/full_game_analysis_queue.dart';
import '../../services/saved_archive_filters.dart';
import '../../services/pgn_offset_index.dart';
import '../../services/sqlite_game_archive.dart';
import '../analysis/game_review_screen.dart';
import '../analysis/opening_explorer_screen.dart';
import '../analysis/opening_reference_results.dart';
import 'archive_position_panel.dart';
import 'archive_saved_filters_dialog.dart';
import 'duplicate_merge_screen.dart';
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
typedef _ReviewEntry = ({int id, PgnGame game, int? previous, int? next});

class _SqliteArchivePaneState extends State<SqliteArchivePane> {
  static const _size = 50;
  late final _archive = widget.store.openArchive(widget.database);
  _Load<_BrowserPage> _state = const _Loading();
  final _selection = <int>{};
  String? _player, _result, _fen;
  final _trail = <chess.Position>[chess.Chess.initial];
  int _positionIndex = 0;
  bool _sideOpen = false;
  OpeningReferenceResults? _reference;
  Future<void>? _positionsBuild;
  double? _positionProgress;
  int _request = 0, _running = 0;
  bool _selecting = false, _committing = false;
  String? _message;
  Set<int> _undo = {};
  ArchiveMergeUndo? _mergeUndo;
  bool get _hasFilters => _player != null || _result != null || _fen != null;

  chess.Position get _boardPosition => _trail[_positionIndex];

  @override
  void initState() { super.initState(); _setExternalPosition(widget.position); unawaited(_load()); }

  @override
  void didUpdateWidget(covariant SqliteArchivePane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision || oldWidget.position != widget.position) {
      if (oldWidget.position != widget.position) _setExternalPosition(widget.position);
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

  Future<void> _ensurePositions() => _positionsBuild ??= _buildPositions();

  Future<void> _buildPositions() async {
    try {
      await _archive.ensurePositions(isCancelled: () => !mounted, onProgress: (value) {
        if (mounted && _fen != null && (_positionProgress == null || value >= _positionProgress! + .02)) {
          setState(() => _positionProgress = value);
        }
      });
    } finally { _positionsBuild = null; }
  }

  Future<void> _load({int? from, bool reverse = false, int first = 1, bool refreshReference = false}) async {
    final request = ++_request;
    final fen = _fen, player = _player, result = _result;
    final cached = from == null || refreshReference ? null : _reference;
    setState(() { _state = const _Loading(); _reference = cached;
      if (_positionsBuild == null) _positionProgress = null; });
    _running++;
    try {
      if (fen != null) await _ensurePositions();
      if (!mounted || request != _request) return;
      final rows = await _archive.findGames(from: from, reverse: reverse,
        player: player, result: result, fen: fen, limit: _size + 1);
      if (!mounted || request != _request) return;
      final reference = cached ?? (fen == null ? null : OpeningReferenceResults.fromArchive(
        await _archive.positionReference(fen, player: player, result: result)));
      final more = rows.length > _size;
      final pageRows = rows.take(_size);
      if (!mounted || request != _request) return;
      setState(() {
        _reference = reference;
        _state = _Loaded((games: reverse ? pageRows.toList().reversed.toList() : pageRows.toList(),
          first: first, previous: reverse ? more : from != null, next: reverse ? from != null : more,
          cursor: from, reverse: reverse));
      });
    } catch (_) {
      if (mounted && request == _request) setState(() => _state = const _LoadError());
    } finally { await _finish(); }
  }

  Future<void> _commit(Future<void> Function() change, {bool resetUndo = true}) async {
    if (_committing || widget.externalBusy) return;
    setState(() {
      _committing = true;
      _message = null;
      if (resetUndo) { _undo = {}; _mergeUndo = null; }
    });
    _running++;
    try { await change(); }
    catch (_) { if (mounted) setState(() => _message = 'No se pudo completar la operación. Vuelve a intentarlo.'); }
    finally {
      if (mounted) setState(() => _committing = false);
      await _finish();
    }
  }

  void _setExternalPosition(String? fen) {
    chess.Position position = chess.Chess.initial;
    if (fen != null) {
      try { position = chess.PgnGame.startingPosition({'SetUp': '1', 'FEN': fen}); }
      catch (_) { fen = null; }
    }
    _trail..clear()..add(position);
    _positionIndex = 0;
    _fen = fen;
  }

  void _updatePositionFilter(String? fen) {
    setState(() { _fen = fen; _selection.clear(); _selecting = false; });
    unawaited(_load());
  }

  void _movePosition(chess.Move move) {
    if (!_boardPosition.isLegal(move)) return;
    final next = _boardPosition.play(move);
    _trail..removeRange(_positionIndex + 1, _trail.length)..add(next);
    _positionIndex++;
    _updatePositionFilter(next.fen);
  }

  void _playContinuation(String san) {
    final move = _boardPosition.parseSan(san);
    if (move != null) _movePosition(move);
  }

  void _stepPosition(int step) {
    _positionIndex += step;
    _updatePositionFilter(_boardPosition.fen);
  }

  void _resetPosition() {
    _trail..clear()..add(chess.Chess.initial);
    _positionIndex = 0;
    _updatePositionFilter(_boardPosition.fen);
  }

  void _showPositions(ScaffoldState scaffold, bool wide) {
    if (wide && _sideOpen) { setState(() => _sideOpen = false); return; }
    if (_fen == null) _updatePositionFilter(_boardPosition.fen);
    if (wide) { setState(() => _sideOpen = true); }
    else { scaffold.openEndDrawer(); }
  }

  void _switchSelect() => setState(() { _selecting = !_selecting; _selection.clear(); });
  void _toggle(int id) => setState(() {
    _selecting = true;
    if (!_selection.remove(id)) _selection.add(id);
  });

  Future<void> _openGame(int id) => _commit(() async {
    final navigator = Navigator.of(context);
    final fen = _fen, player = _player, result = _result;
    final expected = <int, String>{};
    var changed = false;

    Future<_ReviewEntry> load(int id) async {
      _running++;
      try {
        final game = await _archive.readGame(id);
        expected[id] = game.raw;
        final previous = await _archive.findGames(from: id, reverse: true,
          player: player, result: result, fen: fen, limit: 1);
        final next = await _archive.findGames(from: id, player: player, result: result, fen: fen, limit: 1);
        return (id: id, game: game, previous: previous.firstOrNull?.index, next: next.firstOrNull?.index);
      } finally { await _finish(); }
    }

    final first = await load(id);
    if (!mounted) return;
    await navigator.push<void>(MaterialPageRoute(builder: (routeContext) => _ArchiveReviewSession(
      first: first, load: load,
      review: (entry, previous, next) => GameReviewScreen(key: ValueKey(entry.id), game: entry.game,
        initialFen: fen, noteIdentity: '${widget.database.path}:${entry.id}',
        onPreviousGame: previous, onNextGame: next,
        onReference: (position) => OpeningExplorerScreen.show(routeContext,
          initialPosition: position, store: widget.store, initialReference: widget.database),
        onSavePgn: (raw) async {
          final replacement = PgnGame.parseAll(raw).single.raw;
          await _archive.updateGame(entry.id, expectedRaw: expected[entry.id]!, replacement: replacement);
          expected[entry.id] = replacement;
          changed = true;
        }),
    )));
    if (mounted && changed) await _load();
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
  }, resetUndo: false);

  Future<void> _stats() => _commit(() async {
    final fen = _fen, player = _player, result = _result;
    ReferenceOutcomes outcomes;
    if (fen == null) {
      final counts = await _archive.resultCounts(player: player, result: result);
      final unknown = counts.entries.where((entry) => !const {'1-0', '1/2-1/2', '0-1'}.contains(entry.key))
        .fold(0, (sum, entry) => sum + entry.value);
      outcomes = ReferenceOutcomes({...counts, '*': unknown});
    } else {
      final cached = _reference;
      if (cached != null) { outcomes = cached.outcomes; }
      else {
        await _ensurePositions();
        final stats = await _archive.positionReference(fen, player: player, result: result);
        outcomes = ReferenceOutcomes(stats['results'] as Map<String, int>);
      }
    }
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (context) => AlertDialog(
      title: const Text('Resultados del listado'), scrollable: true,
      content: SizedBox(width: 360, child: Column(mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${outcomes.total} ${outcomes.total == 1 ? 'partida' : 'partidas'} con los filtros actuales'),
          const SizedBox(height: 12),
          ReferenceOutcomeBar(outcomes: outcomes),
        ])),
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

  Future<void> _savedFilters() => _commit(() async {
    final store = SavedArchiveFilters(widget.database.path);
    final filters = await store.load();
    if (!mounted) return;
    final choice = await showDialog<ArchiveFilterChoice>(context: context, builder: (_) =>
      ArchiveSavedFiltersDialog(filters: filters, canSave: _hasFilters));
    if (!mounted || choice == null) return;
    switch (choice.action) {
      case ArchiveFilterAction.save:
        final name = await showDialog<String>(context: context, builder: (_) => const WorkspaceNameDialog(title: 'Guardar filtro'));
        if (!mounted || name == null) return;
        await store.save(SavedArchiveFilter(name, player: _player, result: _result, fen: _fen));
        if (mounted) setState(() => _message = 'Filtro guardado.');
      case ArchiveFilterAction.apply:
        final selected = choice.filter!;
        setState(() {
          _player = selected.player;
          _result = selected.result;
          if (selected.fen == null) { _fen = null; } else { _setExternalPosition(selected.fen); }
          _selection.clear();
          _selecting = false;
        });
        await _load();
      case ArchiveFilterAction.remove:
        await store.remove(choice.filter!.name);
        if (mounted) setState(() => _message = 'Filtro retirado.');
    }
  });

  Future<void> _queueSelection() => _commit(() async {
    final ids = _selection.toList()..sort();
    final queue = FullGameAnalysisQueue.instance;
    if (ids.length > queue.available) {
      setState(() => _message = 'Espacio en la cola: ${queue.available} partidas.');
      return;
    }
    final speed = await showDialog<FullGameSpeed>(context: context, builder: (_) => const _BatchSpeedDialog());
    if (!mounted || speed == null) return;
    final games = <PgnGame>[];
    for (final id in ids) { games.add(await _archive.readGame(id)); }
    if (!mounted) return;
    queue.add(games, speed);
    setState(() {
      _selection.clear();
      _selecting = false;
      _message = '${games.length} en la cola de Análisis.';
    });
  });

  Future<void> _mergeSelected() => _commit(() async {
    final navigator = Navigator.of(context);
    final ids = _selection.toList()..sort();
    if (ids.length != 2) return;
    final original = await _archive.readGame(ids[0]);
    final copy = await _archive.readGame(ids[1]);
    final preview = DuplicateMergePreview.create(original, copy);
    if (!mounted) return;
    if (preview == null) {
      setState(() => _message = 'Las dos copias no coinciden en partida o datos.');
      return;
    }
    final confirmed = await navigator.push<bool>(MaterialPageRoute(builder: (_) => DuplicateMergeScreen(
      title: '${original.white} – ${original.black}', preview: preview)));
    if (confirmed != true || !mounted) return;
    final undo = await _archive.mergeDuplicateGames(keeper: ids[0], duplicate: ids[1],
      expectedKeeper: original.raw, expectedDuplicate: copy.raw, merged: preview.pgn);
    if (!mounted) return;
    setState(() { _mergeUndo = undo; _selection.clear(); _selecting = false; _message = 'Copias fusionadas.'; });
    await _load();
  });

  Future<void> _undoMerge() => _commit(() async {
    final undo = _mergeUndo;
    if (undo == null) return;
    await _archive.undoDuplicateMerge(undo);
    if (!mounted) return;
    setState(() { _mergeUndo = null; _message = 'Fusión deshecha.'; });
    await _load();
  }, resetUndo: false);

  void _clearFilters() {
    setState(() { _player = null; _result = null; _fen = null; });
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _hasFilters;
    final loaded = _state is _Loaded<_BrowserPage>;
    final locked = _committing || widget.externalBusy;
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 600;
      final panelWidth = (constraints.maxWidth * .45).clamp(280.0, 384.0).toDouble();
      final panel = Builder(builder: (context) => ArchivePositionPanel(
        position: _boardPosition, line: _trail.take(_positionIndex + 1).toList().reversed.toList(),
        filtered: _fen != null, loading: _state is _Loading<_BrowserPage>,
        failed: _state is _LoadError<_BrowserPage>, progress: _positionProgress, reference: _reference,
        onClose: () { if (wide) { setState(() => _sideOpen = false); } else { Scaffold.of(context).closeEndDrawer(); } },
        onMove: _movePosition, onPlay: _playContinuation, onRetry: _load,
        onPrevious: _positionIndex > 0 ? () => _stepPosition(-1) : null,
        onNext: _positionIndex < _trail.length - 1 ? () => _stepPosition(1) : null,
        onReset: _boardPosition.fen == chess.Chess.initial.fen && _trail.length == 1 ? null : _resetPosition,
        onToggleFilter: () => _updatePositionFilter(_fen == null ? _boardPosition.fen : null),
      ));
      return Scaffold(primary: false, endDrawerEnableOpenDragGesture: !locked,
        onEndDrawerChanged: (open) { if (open && _fen == null) _updatePositionFilter(_boardPosition.fen); },
        endDrawer: wide ? null : Drawer(width: (constraints.maxWidth * .92).clamp(0.0, 380.0).toDouble(), child: panel),
        body: Builder(builder: (context) {
          final list = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
            WorkspaceIcon('Filtros guardados', Icons.bookmark_border, locked ? null : _savedFilters),
            WorkspaceIcon('Estadísticas', Icons.bar_chart_outlined, locked ? null : _stats),
            WorkspaceIcon(wide && _sideOpen ? 'Ocultar tablero lateral' : 'Abrir tablero lateral',
              Icons.view_sidebar_outlined, locked ? null : () => _showPositions(Scaffold.of(context), wide)),
            WorkspaceIcon('Seleccionar partidas', Icons.checklist_outlined, !loaded || _committing ? null : _switchSelect),
            WorkspaceIcon('Gestionar base', Icons.more_horiz, _committing ? null : widget.onArchiveMenu),
          ] else ...[
            WorkspaceIcon('Salir de selección', Icons.close, _committing ? null : _switchSelect),
            Semantics(liveRegion: true, child: Text('${_selection.length} ${_selection.length == 1 ? 'seleccionada' : 'seleccionadas'}')),
            WorkspaceIcon('Copiar selección', Icons.copy_outlined, _selection.isEmpty || _committing ? null :
              () => widget.onTransfer(widget.database, Set.of(_selection), move: false, skipDuplicates: false)),
            WorkspaceIcon('Mover selección', Icons.move_to_inbox_outlined, _selection.isEmpty || _committing ? null :
              () => widget.onTransfer(widget.database, Set.of(_selection), move: true, skipDuplicates: false)),
            if (_state case _Loaded<_BrowserPage>(:final data))
              WorkspaceIcon('Seleccionar página', Icons.select_all, locked ? null : () => setState(
                () => _selection.addAll(data.games.map((game) => game.index)))),
            WorkspaceIcon('Enviar a la cola de análisis', Icons.analytics_outlined,
              _selection.isEmpty || locked ? null : _queueSelection),
            WorkspaceIcon('Fusionar dos copias', Icons.merge_type, _selection.length != 2 || locked ? null : _mergeSelected),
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
      if (_message case final message?) WorkspaceNotice(message, action: _undo.isNotEmpty || _mergeUndo != null ?
        TextButton(onPressed: _committing ? null : (_mergeUndo != null ? _undoMerge : _restore), child: const Text('Deshacer')) : null),
      Expanded(child: switch (_state) {
        _Loading<_BrowserPage>() => const LinearProgressIndicator(semanticsLabel: 'Cargando partidas'),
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
          return Row(children: [
            Expanded(child: list),
            if (wide && _sideOpen) ...[
              const VerticalDivider(width: 1),
              SizedBox(width: panelWidth, child: panel),
            ],
          ]);
        }));
    });
  }
}

class _BatchSpeedDialog extends StatelessWidget {
  const _BatchSpeedDialog();

  @override
  Widget build(BuildContext context) => SimpleDialog(title: const Text('Análisis por lote'), children: [
    for (final speed in FullGameSpeed.values) ListTile(minTileHeight: 48, title: Text(speed.label),
      onTap: () => Navigator.pop(context, speed)),
  ]);
}

class _ArchiveReviewSession extends StatefulWidget {
  const _ArchiveReviewSession({required this.first, required this.load, required this.review});
  final _ReviewEntry first;
  final Future<_ReviewEntry> Function(int) load;
  final Widget Function(_ReviewEntry entry, VoidCallback? previous, VoidCallback? next) review;

  @override
  State<_ArchiveReviewSession> createState() => _ArchiveReviewSessionState();
}

class _ArchiveReviewSessionState extends State<_ArchiveReviewSession> {
  late _ReviewEntry _entry = widget.first;
  bool _loading = false;

  Future<void> _go(int id) async {
    if (_loading) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _loading = true);
    try {
      final entry = await widget.load(id);
      if (mounted) setState(() => _entry = entry);
    } catch (_) {
      if (mounted) messenger.showSnackBar(const SnackBar(content: Text('No se pudo abrir la partida.')));
    } finally { if (mounted) setState(() => _loading = false); }
  }

  VoidCallback? _open(int? id) => id == null || _loading ? null : () => unawaited(_go(id));

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
    ExcludeFocus(excluding: _loading, child: IgnorePointer(ignoring: _loading,
      child: widget.review(_entry, _open(_entry.previous), _open(_entry.next)))),
    if (_loading) const Align(alignment: AlignmentDirectional.topCenter,
      child: LinearProgressIndicator(semanticsLabel: 'Cargando partida')),
  ]);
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
        title: Text(name), subtitle: Text('${displayGameResult(game.result)} · ${game.event}'),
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
