import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/database_store.dart';
import '../../services/sqlite_game_archive.dart';
import '../analysis/analysis_library_pane.dart';
import '../board/free_board_screen.dart';
import '../profile/profile_screen.dart';
import '../settings/settings_screen.dart';
import 'sqlite_archive_pane.dart';
import 'workspace_controls.dart';

class WorkspaceHome extends StatefulWidget {
  const WorkspaceHome({this.store, super.key});
  final DatabaseStore? store;

  @override
  State<WorkspaceHome> createState() => _WorkspaceHomeState();
}

class _WorkspaceHomeState extends State<WorkspaceHome> {
  late final _store = widget.store ?? DatabaseStore();
  final _tabs = <RecentDatabase>[];
  final _revisions = <String, int>{};
  final _positions = <String, String>{};
  List<RecentDatabase>? _catalog;
  int _section = 0;
  bool _openedAnalysis = false;
  String? _active;
  String? _pendingFen;
  String? _operation, _message;
  double? _progress;
  int? _processedGames, _totalGames;
  final _gameProgressClock = Stopwatch();
  bool _catalogFailed = false, _cancellable = false, _cancelling = false;
  Future<void> Function()? _undo;

  @override
  void initState() { super.initState(); unawaited(_refresh()); }

  Future<void> _refresh() async {
    try {
      final catalog = await _store.workspaceCatalog(includePgn: true);
      if (mounted) setState(() { _catalog = catalog; _catalogFailed = false; });
    } catch (_) { if (mounted) setState(() => _catalogFailed = true); }
  }

  void _activate(RecentDatabase database) {
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      final index = _tabs.indexWhere((tab) => tab.path == database.path);
      if (index < 0) { _tabs.add(database); } else { _tabs[index] = database; }
      if (_pendingFen case final fen?) _positions[database.path] = fen;
      _pendingFen = null;
      _section = 0;
      _active = database.path;
    });
  }

  void _showCatalog() => setState(() => _active = null);

  void _closeTab(String filename) => setState(() {
    final index = _tabs.indexWhere((tab) => tab.path == filename);
    if (index < 0) return;
    _tabs.removeAt(index);
    _positions.remove(filename);
    if (_active == filename) _active = _tabs.isEmpty ? null : _tabs[index.clamp(0, _tabs.length - 1)].path;
  });

  Future<void> _run(String label, Future<void> Function() action, {bool cancellable = false}) async {
    if (_operation != null) return;
    setState(() { _operation = label; _cancellable = cancellable; _cancelling = false;
      _progress = null; _processedGames = null; _totalGames = null;
      _gameProgressClock.stop(); _gameProgressClock.reset(); _message = null; _undo = null; });
    try { await action(); }
    on ArchiveOperationCancelled { if (mounted) setState(() => _message = 'Operación cancelada.'); }
    on FormatException { if (mounted) setState(() => _message = 'Comprueba el nombre o que el archivo sea un PGN válido en UTF-8.'); }
    catch (_) { if (mounted) setState(() => _message = 'No se pudo completar la operación. Comprueba la base y el espacio libre.'); }
    finally { if (mounted) setState(() => _operation = null); }
  }

  bool get _cancelled => !mounted || _cancelling;
  void _updateProgress(double value) {
    if (mounted && (_progress == null || value >= _progress! + .01 || value == 1)) {
      setState(() => _progress = value);
    }
  }

  void _updateGameProgress(int count, int? total) {
    if (_cancelled || (count == _processedGames && total == _totalGames)) return;
    if (_processedGames != null && total == _totalGames && count != total &&
        _gameProgressClock.elapsedMilliseconds < 500) return;
    _gameProgressClock.reset();
    _gameProgressClock.start();
    setState(() { _processedGames = count; _totalGames = total; });
  }

  String _operationLabel(String fallback) {
    if (_cancelling) return 'Cancelando…';
    final count = _processedGames;
    if (count == null) return fallback;
    final total = _totalGames;
    if (total != null) return 'Importando PGN… $count de $total partidas procesadas.';
    return 'Leyendo PGN… $count ${count == 1 ? 'partida detectada' : 'partidas detectadas'}.';
  }

  Future<void> _finishImport(RecentDatabase database) async {
    await _refresh();
    if (!mounted) return;
    _activate(database);
    if (database.gameCount case final count?) {
      setState(() => _message = '$count ${count == 1 ? 'partida importada' : 'partidas importadas'}.');
    }
  }

  Future<void> _open(RecentDatabase entry) async {
    if (_operation != null) return;
    if (entry.isNative) { _activate(entry); return; }
    await _run('Leyendo PGN…', () async {
      final opened = await _store.openLegacyPgn(entry, onProgress: _updateProgress,
        onGameProgress: _updateGameProgress, isCancelled: () => _cancelled);
      await _finishImport(opened);
    }, cancellable: true);
  }

  Future<void> _import() => _run('Preparando importación PGN…', () async {
    final archive = await _store.pickWorkspacePgn(onProgress: _updateProgress,
      onGameProgress: _updateGameProgress, isCancelled: () => _cancelled);
    if (archive != null) await _finishImport(archive);
  }, cancellable: true);

  Future<void> _new({RecentDatabase? copyOf}) async {
    final name = await showDialog<String>(context: context,
      builder: (_) => WorkspaceNameDialog(title: copyOf == null ? 'Nueva base' : 'Duplicar base',
        initial: copyOf == null ? '' : '${copyOf.name} copia'));
    if (!mounted || name == null) return;
    await _run(copyOf == null ? 'Creando base…' : 'Duplicando base…', () async {
      final database = await _store.newWorkspace(name, copyOf: copyOf);
      await _refresh();
      _activate(database);
    });
  }

  Future<void> _transfer(RecentDatabase source, Set<int>? games, {required bool move,
      required bool skipDuplicates, RecentDatabase? destination}) async {
    final target = destination ?? await showDialog<RecentDatabase>(context: context,
      builder: (_) => WorkspaceDestinationDialog(title: games == null ? 'Combinar con otra base' :
        move ? 'Mover a…' : 'Copiar a…', databases: [for (final archive in _catalog ?? <RecentDatabase>[])
          if (archive.isNative && archive.path != source.path) archive]));
    if (!mounted || target == null) return;
    await _run(move ? 'Moviendo partidas…' : 'Copiando partidas…', () async {
      final from = _store.openArchive(source);
      final to = _store.openArchive(target);
      try {
        final count = await from.transferTo(to, ids: games, move: move, skipDuplicates: skipDuplicates);
        if (mounted) setState(() {
          _revisions[target.path] = (_revisions[target.path] ?? 0) + 1;
          if (move) _revisions[source.path] = (_revisions[source.path] ?? 0) + 1;
          _message = count == 0 ? 'No se añadieron partidas.' :
            '${move ? 'Traslado' : 'Copia'} a ${target.name}: $count ${count == 1 ? 'partida' : 'partidas'}.';
        });
      } finally { try { await to.close(); } finally { await from.close(); } }
    });
  }

  void _drop(WorkspaceSelection selection, RecentDatabase target) {
    for (final source in _tabs) {
      if (source.path == selection.source && source.path != target.path) {
        unawaited(_transfer(source, selection.ids, move: false, skipDuplicates: false, destination: target));
        break;
      }
    }
  }

  Future<void> _manage(RecentDatabase database) async {
    if (_operation != null) return;
    final action = await showDialog<_Manage>(context: context, builder: (_) => _ArchiveMenu(database));
    if (!mounted || action == null) return;
    switch (action) {
      case _Manage.rename:
        final name = await showDialog<String>(context: context,
          builder: (_) => WorkspaceNameDialog(title: 'Renombrar base', initial: database.name));
        if (!mounted || name == null) return;
        await _run('Guardando nombre…', () async {
          final renamed = await _store.renameWorkspace(database, name);
          await _refresh();
          _activate(renamed);
        });
      case _Manage.duplicate: await _new(copyOf: database);
      case _Manage.merge: await _transfer(database, null, move: false, skipDuplicates: true);
      case _Manage.export:
        await _run('Preparando PGN…', () async {
          final saved = await _store.saveWorkspacePgn(database);
          if (mounted && saved) setState(() => _message = 'PGN exportado.');
        });
      case _Manage.trash:
        await _run('Enviando a la papelera…', () async {
          await _store.trashWorkspace(database, removed: true);
          if (!mounted) return;
          _closeTab(database.path);
          await _refresh();
          if (mounted) setState(() { _message = '${database.name} en la papelera.';
            _undo = () async { await _store.trashWorkspace(database, removed: false); await _refresh(); }; });
        });
    }
  }

  Future<void> _trash() => _run('Consultando papelera…', () async {
    final entries = await _store.workspaceTrash();
    if (!mounted) return;
    final selected = await showDialog<RecentDatabase>(context: context,
      builder: (_) => WorkspaceDestinationDialog(title: 'Restaurar desde la papelera', databases: entries,
        emptyMessage: 'No hay bases en la papelera.'));
    if (selected != null) { await _store.trashWorkspace(selected, removed: false); await _refresh(); }
  });

  Future<void> _profile() async {
    final opened = await Navigator.of(context).push<RecentDatabase>(MaterialPageRoute(
      builder: (_) => ProfileScreen(store: _store)));
    if (!mounted) return;
    await _refresh();
    if (!mounted) return;
    setState(() { for (final tab in _tabs) { _revisions[tab.path] = (_revisions[tab.path] ?? 0) + 1; } });
    if (opened != null) _activate(opened);
  }

  void _searchPosition(String fen) => setState(() { _pendingFen = fen; _section = 0; _active = null; });

  int get _activeIndex => _tabs.indexWhere((tab) => tab.path == _active);

  void _selectSection(int section) => setState(() {
    _section = section;
    if (section == 2) _openedAnalysis = true;
  });

  void _databaseChanged(RecentDatabase database) {
    setState(() => _revisions[database.path] = (_revisions[database.path] ?? 0) + 1);
    unawaited(_refresh());
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final rail = size.width >= 600 && size.width > size.height;
    final active = _activeIndex;
    final busy = _operation != null;
    final library = _WorkspaceLibrary(catalog: _catalog, failed: _catalogFailed, tabs: _tabs,
      activeIndex: active, busy: busy, pendingPosition: _pendingFen != null, onCancelPosition: () => setState(() => _pendingFen = null),
      onRefresh: _refresh, onImport: _import, onNew: _new, onTrash: _trash, onOpen: _open, onClose: _closeTab,
      onDrop: _drop, onShowCatalog: _showCatalog, panes: [for (final db in _tabs)
        SqliteArchivePane(key: ValueKey(db.path), database: db, store: _store, revision: _revisions[db.path] ?? 0,
          position: _positions[db.path], externalBusy: busy, onTransfer: _transfer, onArchiveMenu: () => _manage(db))]);
    final sections = IndexedStack(index: _section, children: [library,
      TickerMode(enabled: _section == 1, child: FreeBoardScreen(onSearchPosition: _searchPosition,
        onWorkspaceSaved: _databaseChanged)),
      if (_openedAnalysis) AnalysisLibraryPane(store: _store, onCopied: _databaseChanged,
        onBrowseLibrary: () => _selectSection(0)) else const SizedBox.shrink(),
      SettingsScreen(onOpenProfile: _profile),
    ]);
    return PopScope(canPop: _section != 0 || active < 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || active < 0 || _section != 0) return;
        // Close the nested archive's compact drawer before leaving the base.
        if (ModalRoute.of(context)?.willHandlePopInternally ?? false) {
          Navigator.of(context).pop();
        } else { _showCatalog(); }
      },
      child: Scaffold(
        appBar: AppBar(title: Text(switch (_section) { 1 => 'Tablero', 2 => 'Análisis', 3 => 'Ajustes', _ => 'CHAD' })),
        body: SafeArea(top: false, bottom: rail, child: Stack(fit: StackFit.expand, children: [
          Row(children: [
            if (rail) _WorkspaceRail(section: _section, onSection: _selectSection),
            // Preserve the board and open tabs when the navigation changes on rotation.
            Expanded(key: const ValueKey('workspace-sections'), child: sections),
          ]),
          if (_operation case final operation?) PositionedDirectional(top: 0, start: 0, end: 0,
            child: _WorkspaceFeedback(label: _operationLabel(operation), busy: true,
              progress: _progress, action: !_cancellable ? null : TextButton(
                onPressed: _cancelling ? null : () => setState(() => _cancelling = true),
                child: const Text('Cancelar')))),
          if (_message case final message?) PositionedDirectional(bottom: 0, start: 0, end: 0,
            child: _WorkspaceFeedback(label: message, action: Wrap(children: [
              if (_undo case final undo?) TextButton(onPressed: () => unawaited(_run('Restaurando…', undo)),
                child: const Text('Deshacer')),
              TextButton(onPressed: () => setState(() { _message = null; _undo = null; }), child: const Text('Cerrar aviso')),
            ]))),
        ])),
        bottomNavigationBar: rail ? null : NavigationBar(selectedIndex: _section,
          onDestinationSelected: _selectSection, destinations: const [
            NavigationDestination(icon: Icon(Icons.library_books_outlined), label: 'Biblioteca'),
            NavigationDestination(icon: Icon(Icons.grid_4x4), label: 'Tablero'),
            NavigationDestination(icon: Icon(Icons.analytics_outlined), label: 'Análisis'),
            NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Ajustes'),
          ]),
      ));
  }
}

class _WorkspaceFeedback extends StatelessWidget {
  const _WorkspaceFeedback({required this.label, this.progress, this.action, this.busy = false});
  final String label;
  final double? progress;
  final Widget? action;
  final bool busy;

  @override
  Widget build(BuildContext context) => Material(elevation: 3,
    color: Theme.of(context).colorScheme.surfaceContainerHigh,
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      WorkspaceNotice(label, action: action),
      if (busy) LinearProgressIndicator(value: progress, semanticsLabel: 'Operación en curso'),
    ]));
}

enum _Manage { rename, duplicate, merge, export, trash }

class _ArchiveMenu extends StatelessWidget {
  const _ArchiveMenu(this.database);
  final RecentDatabase database;
  @override
  Widget build(BuildContext context) => SimpleDialog(title: Text(database.name), children: [
    for (final (action, icon, label) in const [
      (_Manage.rename, Icons.edit_outlined, 'Renombrar'), (_Manage.duplicate, Icons.copy_all_outlined, 'Duplicar base'),
      (_Manage.merge, Icons.merge_type, 'Combinar sin duplicados exactos'), (_Manage.export, Icons.download_outlined, 'Exportar PGN'),
      (_Manage.trash, Icons.delete_outline, 'Enviar a la papelera'),
    ]) ListTile(leading: ExcludeSemantics(child: Icon(icon)), title: Text(label), minTileHeight: 48,
      onTap: () => Navigator.of(context).pop(action)),
  ]);
}

class _WorkspaceRail extends StatelessWidget {
  const _WorkspaceRail({required this.section, required this.onSection});
  final int section;
  final ValueChanged<int> onSection;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    final minimum = 344 * (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 3.0);
    return SingleChildScrollView(child: SizedBox(
      height: box.maxHeight > minimum ? box.maxHeight : minimum.toDouble(), child: NavigationRail(
      selectedIndex: section, onDestinationSelected: onSection, minWidth: 112, labelType: NavigationRailLabelType.all,
      destinations: const [
        NavigationRailDestination(icon: Icon(Icons.library_books_outlined), label: Text('Biblioteca')),
        NavigationRailDestination(icon: Icon(Icons.grid_4x4), label: Text('Tablero')),
        NavigationRailDestination(icon: Icon(Icons.analytics_outlined), label: Text('Análisis')),
        NavigationRailDestination(icon: Icon(Icons.settings_outlined), label: Text('Ajustes')),
      ],
    )));
  });
}

class _WorkspaceLibrary extends StatelessWidget {
  const _WorkspaceLibrary({required this.catalog, required this.failed, required this.tabs,
    required this.activeIndex, required this.busy, required this.pendingPosition, required this.onCancelPosition,
    required this.onRefresh, required this.onImport, required this.onNew, required this.onTrash,
    required this.onOpen, required this.onClose, required this.onDrop, required this.onShowCatalog, required this.panes});
  final List<RecentDatabase>? catalog;
  final List<RecentDatabase> tabs;
  final List<Widget> panes;
  final int activeIndex;
  final bool failed, busy, pendingPosition;
  final Future<void> Function() onRefresh;
  final VoidCallback onImport, onNew, onTrash, onShowCatalog, onCancelPosition;
  final ValueChanged<RecentDatabase> onOpen;
  final ValueChanged<String> onClose;
  final void Function(WorkspaceSelection, RecentDatabase) onDrop;

  @override
  Widget build(BuildContext context) => Column(children: [
    if (tabs.isNotEmpty) _WorkspaceTabStrip(tabs: tabs, activeIndex: activeIndex, enabled: !busy,
      onShowCatalog: onShowCatalog, onOpen: onOpen, onClose: onClose, onDrop: onDrop),
    Expanded(child: LayoutBuilder(builder: (context, box) {
      final split = box.maxWidth >= 840;
      final directory = _WorkspaceCatalog(entries: catalog, failed: failed, enabled: !busy,
        pendingPosition: pendingPosition, onCancelPosition: onCancelPosition,
        onRefresh: onRefresh, onImport: onImport, onNew: onNew, onTrash: onTrash,
        onOpen: onOpen, onDrop: onDrop, openPaths: tabs.map((item) => item.path).toSet());
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (split) Expanded(flex: 1, child: directory),
        if (split) const VerticalDivider(width: 1),
        Expanded(key: const ValueKey('workspace-pages'), flex: 2,
          child: IndexedStack(index: activeIndex + 1, children: [
            split ? const WorkspaceNotice('Abre una base para ver sus partidas.') : directory, ...panes,
          ])),
      ]);
    })),
  ]);
}

class _WorkspaceTabStrip extends StatelessWidget {
  const _WorkspaceTabStrip({required this.tabs, required this.activeIndex, required this.enabled,
    required this.onShowCatalog, required this.onOpen, required this.onClose, required this.onDrop});
  final List<RecentDatabase> tabs;
  final int activeIndex;
  final bool enabled;
  final VoidCallback onShowCatalog;
  final ValueChanged<RecentDatabase> onOpen;
  final ValueChanged<String> onClose;
  final void Function(WorkspaceSelection, RecentDatabase) onDrop;

  @override
  Widget build(BuildContext context) => Material(color: Theme.of(context).colorScheme.surfaceContainerLow,
    child: Row(children: [
      WorkspaceIcon('Volver a bases', Icons.folder_open_outlined, onShowCatalog),
      Expanded(child: SingleChildScrollView(scrollDirection: Axis.horizontal,
        child: Row(children: [for (var i = 0; i < tabs.length; i++)
          _WorkspaceDropTarget(key: ValueKey(tabs[i].path), database: tabs[i], enabled: enabled, onDrop: onDrop,
            child: Padding(padding: const EdgeInsetsDirectional.only(end: 6), child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 245),
              child: ChoiceChip(selected: i == activeIndex, showCheckmark: false, label: Text(tabs[i].name),
                avatar: const ExcludeSemantics(child: Icon(Icons.storage_outlined)),
                onSelected: enabled ? (_) => onOpen(tabs[i]) : null)))),
        ]))),
      Semantics(button: true, child: PopupMenuButton<String>(tooltip: 'Administrar pestañas',
        enabled: enabled, icon: const ExcludeSemantics(child: Icon(Icons.more_horiz)), onSelected: onClose,
        itemBuilder: (_) => [for (final tab in tabs)
          PopupMenuItem(value: tab.path, child: Text('Cerrar ${tab.name}'))])),
    ]));
}

class _WorkspaceDropTarget extends StatelessWidget {
  const _WorkspaceDropTarget({required this.database, required this.enabled, required this.onDrop,
    required this.child, super.key});
  final RecentDatabase database;
  final bool enabled;
  final Widget child;
  final void Function(WorkspaceSelection, RecentDatabase) onDrop;

  @override
  Widget build(BuildContext context) => DragTarget<WorkspaceSelection>(
    onWillAcceptWithDetails: (details) => enabled && database.isNative && details.data.source != database.path,
    onAcceptWithDetails: (details) => onDrop(details.data, database),
    builder: (context, candidates, _) => candidates.isEmpty ? child : Material(
      color: Theme.of(context).colorScheme.secondaryContainer, child: Stack(alignment: Alignment.center, children: [
        ExcludeSemantics(child: Opacity(opacity: 0, child: child)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text('Copiar aquí',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).colorScheme.onSecondaryContainer))),
      ])),
  );
}

class _WorkspaceCatalog extends StatelessWidget {
  const _WorkspaceCatalog({required this.entries, required this.failed, required this.enabled,
    required this.pendingPosition, required this.onCancelPosition, required this.onRefresh,
    required this.onImport, required this.onNew, required this.onTrash, required this.onOpen,
    required this.onDrop, required this.openPaths});
  final List<RecentDatabase>? entries;
  final bool failed, enabled, pendingPosition;
  final Future<void> Function() onRefresh;
  final VoidCallback onImport, onNew, onTrash, onCancelPosition;
  final ValueChanged<RecentDatabase> onOpen;
  final void Function(WorkspaceSelection, RecentDatabase) onDrop;
  final Set<String> openPaths;

  @override
  Widget build(BuildContext context) => Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760),
    child: RefreshIndicator(onRefresh: onRefresh, child: CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(), slivers: [
        SliverToBoxAdapter(child: Padding(padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 8),
          child: Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Semantics(header: true, child: Text('Bases', style: Theme.of(context).textTheme.titleLarge)),
            WorkspaceIcon('Importar PGN', Icons.file_open_outlined, enabled ? onImport : null),
            WorkspaceIcon('Nueva base', Icons.create_new_folder_outlined, enabled ? onNew : null),
            WorkspaceIcon('Papelera de bases', Icons.delete_outline, enabled ? onTrash : null),
          ]))),
        if (pendingPosition) SliverToBoxAdapter(child: WorkspaceNotice('Elige una base para buscar.',
          action: TextButton(onPressed: onCancelPosition, child: const Text('Cancelar filtro')))),
        if (failed) SliverToBoxAdapter(child: WorkspaceNotice('No se pudo cargar la biblioteca.',
          action: TextButton(onPressed: onRefresh, child: const Text('Reintentar')))),
        if (entries case final items?)
          if (items.isEmpty && !failed) const SliverToBoxAdapter(child: WorkspaceNotice('Importa un PGN o crea tu primera base.'))
          else SliverList.builder(itemCount: items.length, itemBuilder: (context, index) {
            final entry = items[index];
            return _WorkspaceDropTarget(key: ValueKey(entry.path), database: entry, enabled: enabled,
              onDrop: onDrop, child: ListTile(minTileHeight: 56, title: Text(entry.name),
                leading: ExcludeSemantics(child: Icon(entry.isNative ? Icons.storage_outlined : Icons.description_outlined)),
                subtitle: !entry.isNative ? const Text('Importar partida') :
                  openPaths.contains(entry.path) ? const Text('Abierta') : null,
                trailing: const ExcludeSemantics(child: Icon(Icons.chevron_right)),
                onTap: enabled ? () => onOpen(entry) : null));
          }),
      ],
    ))));
}
