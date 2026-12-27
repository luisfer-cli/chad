// ignore: deprecated_member_use
import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show compute;

import 'features/analysis/game_review_screen.dart';
import 'features/board/free_board_screen.dart';
import 'features/library/create_game_screen.dart';
import 'features/library/game_filter_screen.dart';
import 'features/library/game_statistics_screen.dart';
import 'features/library/indexed_database_screen.dart';
import 'features/library/library_overview.dart';
import 'features/library/game_list_widgets.dart';
import 'features/library/saved_filters_screen.dart';
import 'features/library/trash_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/profile/profile_screen.dart';
import 'models/pgn_database.dart';
import 'models/game_filter.dart';
import 'services/database_store.dart';
import 'services/app_settings.dart';
import 'services/saved_game_filters.dart';
import 'theme/app_theme.dart';
import 'services/position_search_task.dart';
import 'services/game_search_task.dart';
import 'services/duplicate_search.dart';
import 'services/repertoire_store.dart';
import 'services/review_progress.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = AppSettings();
  try { await settings.load(); } catch (_) { /* Use defaults if local preferences are unavailable. */ }
  runApp(ChadApp(settings: settings));
}

class ChadApp extends StatefulWidget {
  const ChadApp({this.repertoireLoader, this.settings, this.databaseStore, super.key});
  final Future<List<RepertoireItem>> Function()? repertoireLoader;
  final AppSettings? settings;
  final DatabaseStore? databaseStore;

  @override
  State<ChadApp> createState() => _ChadAppState();
}

class _ChadAppState extends State<ChadApp> {
  late final AppSettings _settings;
  @override
  void initState() {
    super.initState();
    _settings = widget.settings ?? AppSettings();
    if (widget.settings == null) _settings.load().catchError((_) {});
  }

  @override
  void dispose() {
    if (widget.settings == null) _settings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SettingsScope(settings: _settings,
    child: AnimatedBuilder(animation: _settings, builder: (context, _) => MaterialApp(
      title: 'CHAD', debugShowCheckedModeBanner: false,
      theme: AppTheme.light(_settings.accent), darkTheme: AppTheme.dark(_settings.accent), themeMode: _settings.themeMode,
      home: ChadHomePage(repertoireLoader: widget.repertoireLoader, databaseStore: widget.databaseStore),
    )),
  );
}

class ChadHomePage extends StatefulWidget {
  const ChadHomePage({this.repertoireLoader, this.databaseStore, super.key});
  final Future<List<RepertoireItem>> Function()? repertoireLoader;
  final DatabaseStore? databaseStore;

  @override
  State<ChadHomePage> createState() => _ChadHomePageState();
}

class _ChadHomePageState extends State<ChadHomePage> {
  late final _store = widget.databaseStore ?? DatabaseStore();
  final _tabs = <PgnDatabase>[];
  List<RecentDatabase> _recent = const [];
  String? _openingRecent;
  bool _importing = false;
  bool _cancelImport = false;
  double? _importProgress;
  int _selectedTab = 0;
  int _section = 0;
  bool _showDatabase = false;
  LibraryLoadStatus _libraryStatus = LibraryLoadStatus.loading;
  String? _error;
  String? _positionFilter;

  @override
  void initState() {
    super.initState();
    _refreshRecent();
  }

  Future<void> _refreshRecent() async {
    try {
      final recent = await _store.recentSummaries(includeNative: true);
      if (mounted) setState(() {
        _recent = recent;
        _libraryStatus = LibraryLoadStatus.ready;
      });
    } catch (_) {
      if (mounted) setState(() => _libraryStatus = LibraryLoadStatus.failed);
    }
  }

  Future<void> _openRecent(RecentDatabase database) async {
    if (_openingRecent != null || _importing) return;
    final existing = _tabs.indexWhere((tab) => tab.path == database.path);
    if (existing >= 0) { _open(_tabs[existing]); return; }
    if (database.isNative || (database.prefersIndexed && _positionFilter == null)) {
      final edit = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => IndexedDatabaseScreen(database: database, allowFullOpen: !database.isNative,
          store: _store, onLibraryChanged: _refreshRecent),
      ));
      if (!mounted || database.isNative || edit != true || _openingRecent != null || _importing) return;
    }
    await _openEditable(database);
  }

  Future<void> _openEditable(RecentDatabase database) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _openingRecent = database.path);
    try {
      final loaded = await _store.openRecent(database);
      if (mounted) {
        setState(() => _recent = [for (final item in _recent)
          if (item.path == loaded.path) RecentDatabase(name: item.name, path: item.path,
            gameCount: loaded.games.length, sizeBytes: item.sizeBytes) else item]);
        _open(loaded);
      }
    } catch (_) {
      if (mounted) messenger.showSnackBar(const SnackBar(
        content: Text('No se pudo abrir la base. Comprueba que el archivo siga disponible.')));
    } finally {
      if (mounted) setState(() => _openingRecent = null);
    }
  }

  Future<void> _browseIndexed(List<RecentDatabase> databases) async {
    final selected = await showDialog<RecentDatabase>(context: context, builder: (context) => SimpleDialog(
      title: const Text('Explorar base indexada'),
      children: [for (final item in databases) SimpleDialogOption(
        onPressed: () => Navigator.pop(context, item), child: Text(item.name))],
    ));
    if (!mounted || selected == null) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => IndexedDatabaseScreen(
      database: selected, store: _store, onLibraryChanged: _refreshRecent)));
  }

  Future<void> _openTrash() async {
    final restored = await Navigator.of(context).push<PgnDatabase>(
      MaterialPageRoute(builder: (_) => const TrashScreen()));
    if (!mounted || restored == null) return;
    _open(restored);
    await _refreshRecent();
  }

  void _showOverview() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _showDatabase = false);
  }

  void _open(PgnDatabase database) {
    final existing = _tabs.indexWhere((tab) => tab.path == database.path);
    setState(() {
      _selectedTab = existing < 0 ? _tabs.length : existing;
      if (existing < 0) { _tabs.add(database); } else { _tabs[existing] = database; }
      _showDatabase = true;
      _section = 0;
    });
  }

  Future<void> _createDatabase() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: const Text('Nueva base PGN'),
      content: TextField(controller: controller, autofocus: true,
          decoration: const InputDecoration(labelText: 'Nombre')),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Crear'))],
    ));
    controller.dispose();
    if (name == null || name.trim().isEmpty) return;
    try {
      final database = await _store.createDatabase(name);
      await _refreshRecent();
      if (mounted) _open(database);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo crear la base. Comprueba el nombre e inténtalo de nuevo.');
    }
  }

  Future<void> _import() async {
    if (_importing || _openingRecent != null) return;
    setState(() {
      _error = null;
      _cancelImport = false;
      _importProgress = null;
      _importing = true;
    });
    RecentDatabase? imported;
    try {
      imported = await _store.importPgn(
        isCancelled: () => _cancelImport || !mounted,
        onProgress: (progress) {
          if (mounted && !_cancelImport) setState(() => _importProgress = progress);
        },
      );
      if (imported != null && mounted) await _refreshRecent();
    } on FormatException {
      if (mounted) setState(() => _error = 'Importa un PGN no vacío y codificado en UTF-8.');
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo importar la base. Comprueba el archivo e inténtalo de nuevo.');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
    if (mounted && imported != null && !_cancelImport && _section == 0 && !_showDatabase) {
      await _openRecent(imported);
    }
  }

  Future<void> _openProfile() async {
    final database = await Navigator.of(context).push<PgnDatabase>(
      MaterialPageRoute(builder: (_) => const ProfileScreen()));
    if (!mounted) return;
    await _refreshRecent();
    if (mounted && database != null) _open(database);
  }

  @override
  Widget build(BuildContext context) {
    final viewingDatabase = _section == 0 && _showDatabase && _tabs.isNotEmpty;
    final libraryOpenPaths = {for (final database in _tabs) database.path};
    final libraryDatabases = [
      for (final database in _tabs) RecentDatabase(name: database.name,
        path: database.path, gameCount: database.games.length),
      for (final database in _recent)
        if (!libraryOpenPaths.contains(database.path) && (_positionFilter == null || !database.isNative)) database,
    ];
    final canOpen = !_importing && _openingRecent == null;
    final size = MediaQuery.sizeOf(context);
    // A tall window keeps bottom navigation, even when its width is tablet-sized.
    final wide = size.width >= 600 && size.width > size.height;
    // Leave room for complete labels and grow with the user's text size while
    // preserving space for the current module on smaller landscape windows.
    final labelScale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 3.0);
    final railWidth = wide ? (180.0 * labelScale).clamp(180.0, size.width * .45).toDouble() : 0.0;
    final railHeight = 450.0 * labelScale;
    return PopScope<void>(
      canPop: !viewingDatabase,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && viewingDatabase) _showOverview();
      },
      child: Scaffold(
      appBar: AppBar(
        leading: viewingDatabase ? IconButton(
          tooltip: 'Volver a bases', onPressed: _showOverview,
          icon: const ExcludeSemantics(child: BackButtonIcon()),
        ) : null,
        title: Text(switch (_section) {
          1 => 'Tablero',
          2 => 'Ajustes',
          _ => viewingDatabase ? 'Partidas' : 'CHAD',
        }),
      ),
      body: Column(children: [
        if (_openingRecent != null)
          Semantics(label: 'Abriendo PGN', child: const LinearProgressIndicator()),
        Expanded(child: Row(children: [
        SizedBox(width: wide ? railWidth : 0, child: wide ? LayoutBuilder(builder: (context, constraints) =>
          SingleChildScrollView(child: SizedBox(
          height: constraints.maxHeight < railHeight ? railHeight : constraints.maxHeight,
          child: NavigationRail(
          minWidth: railWidth,
          selectedIndex: _section,
          labelType: NavigationRailLabelType.all,
          onDestinationSelected: (index) => setState(() => _section = index),
          destinations: const [
            NavigationRailDestination(icon: Icon(Icons.library_books_outlined),
              selectedIcon: Icon(Icons.library_books), label: Text('Biblioteca')),
            NavigationRailDestination(icon: Icon(Icons.grid_4x4), label: Text('Tablero')),
            NavigationRailDestination(icon: Icon(Icons.settings_outlined), label: Text('Ajustes')),
          ],
        )))) : null),
        Expanded(child: IndexedStack(index: _section, children: [
        SafeArea(top: false, bottom: wide, child: IndexedStack(
          index: _showDatabase && _tabs.isNotEmpty ? 1 : 0,
          children: [
            LibraryOverview(databases: libraryDatabases, openPaths: libraryOpenPaths,
              onRefresh: _refreshRecent, onOpen: canOpen ? _openRecent : null,
              onImport: canOpen ? _import : null, onCreate: canOpen ? _createDatabase : null,
              importActivity: _importing ? PgnImportActivity(
                progress: _importProgress,
                cancelling: _cancelImport,
                onCancel: () => setState(() => _cancelImport = true),
              ) : null,
              onIndexed: () => _browseIndexed(libraryDatabases), onTrash: _openTrash,
              openingPath: _openingRecent,
              loadStatus: _libraryStatus, actionError: _error,
              searchingPosition: _positionFilter != null),
            if (_tabs.isNotEmpty) Stack(fit: StackFit.expand, children: [
              for (final database in _tabs) Positioned.fill(
                key: ValueKey(database.path),
                child: Visibility(
                  maintainState: true,
                  visible: database.path == _tabs[_selectedTab].path,
                  child: GameListScreen(database: database,
                    active: viewingDatabase && database.path == _tabs[_selectedTab].path,
                    positionFilter: _positionFilter,
                    onClearPosition: () => setState(() => _positionFilter = null),
                    onPositionChanged: (fen) => setState(() => _positionFilter = fen),
                    onDatabaseChanged: _updateOpenDatabase,
                    onOtherDatabaseChanged: _updateOpenDatabase,
                    onDatabaseAction: (action) => _databaseAction(action, database),
                  ),
                ),
              ),
            ]),
          ],
        )),
        FreeBoardScreen(onSearchPosition: (fen) => setState(() {
          _positionFilter = fen;
          _showDatabase = _tabs.isNotEmpty;
          _section = 0;
        }), onSaved: (database) {
          final index = _tabs.indexWhere((tab) => tab.path == database.path);
          if (index >= 0) setState(() => _tabs[index] = database);
          _refreshRecent();
        }),
        SettingsScreen(onOpenProfile: _openProfile),
      ])),
      ])),
      ]),
      bottomNavigationBar: wide ? null : NavigationBar(
        selectedIndex: _section,
        onDestinationSelected: (index) => setState(() => _section = index),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.library_books_outlined),
              selectedIcon: Icon(Icons.library_books), label: 'Biblioteca'),
          NavigationDestination(icon: Icon(Icons.grid_4x4), label: 'Tablero'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Ajustes'),
        ],
      ),
    ));
  }

  Future<void> _databaseAction(String action, PgnDatabase database) async {
    final index = _tabs.indexWhere((item) => item.path == database.path);
    if (index < 0) return;
    if (action == 'close') {
      setState(() {
        _tabs.removeAt(index);
        if (_tabs.isEmpty) { _selectedTab = 0; }
        else if (index < _selectedTab) { _selectedTab--; }
        else if (_selectedTab >= _tabs.length) { _selectedTab = _tabs.length - 1; }
        _showDatabase = false;
      });
      return;
    }
    if (action == 'info') {
      try {
        final info = await _store.databaseInfo(database);
        if (!mounted) return;
        await showDialog<void>(context: context, builder: (context) => AlertDialog(
          title: Text(database.name),
          content: SelectableText('${database.path}\n${database.games.length} partidas · ${info.size} bytes\nModificada: ${info.modified.toLocal()}'),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar'))],
        ));
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo consultar la base.')));
      }
      return;
    }
    if (action == 'delete') {
      final confirm = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Eliminar base'),
        content: Text('${database.name} se moverá a la papelera. Sus copias de seguridad se conservan.'),
        actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Eliminar'))],
      ));
      if (confirm != true || !mounted) return;
      try {
        final deleted = await _store.deleteDatabase(database);
        if (!mounted) return;
        await _databaseAction('close', database);
        await _refreshRecent();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: const Text('Base movida a la papelera.'),
          action: SnackBarAction(label: 'Deshacer', onPressed: () async {
            try {
              final restored = await _store.restoreDeletedDatabase(deleted);
              if (!mounted) return;
              _open(restored);
              await _refreshRecent();
            } catch (_) {
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('No se pudo restaurar. Comprueba la papelera y el nombre de la base.')));
            }
          })));
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo eliminar. La base puede haber cambiado.')));
      }
      return;
    }
    if (action != 'rename' && action != 'duplicate') return;
    final controller = TextEditingController(text: action == 'rename' ? database.name : 'Copia de ${database.name}');
    final name = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: Text(action == 'rename' ? 'Renombrar base' : 'Duplicar base'),
      content: TextField(controller: controller, autofocus: true, decoration: const InputDecoration(labelText: 'Nombre')),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Guardar'))],
    ));
    controller.dispose();
    if (name == null || name.trim().isEmpty || !mounted) return;
    try {
      final updated = action == 'rename' ? await _store.renameDatabase(database, name) :
          await _store.duplicateDatabase(database, name);
      if (!mounted) return;
      if (action == 'rename') {
        final current = _tabs.indexWhere((item) => item.path == database.path);
        if (current >= 0) setState(() => _tabs[current] = updated);
      } else {
        _open(updated);
      }
      await _refreshRecent();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No se pudo guardar. Comprueba el nombre y que la base no haya cambiado.')));
    }
  }

  void _updateOpenDatabase(PgnDatabase updated) {
    final index = _tabs.indexWhere((item) => item.path == updated.path);
    if (index >= 0) {
      setState(() {
        _tabs[index] = updated;
        _recent = [for (final item in _recent)
          if (item.path == updated.path) RecentDatabase(name: item.name, path: item.path,
            gameCount: updated.games.length) else item];
      });
    }
  }

}

class _ReviewNavigator extends StatefulWidget {
  const _ReviewNavigator({required this.database, required this.indexes,
    required this.initialIndex, this.initialFen});
  final PgnDatabase database;
  final List<int> indexes;
  final int initialIndex;
  final String? initialFen;

  @override
  State<_ReviewNavigator> createState() => _ReviewNavigatorState();
}

class _ReviewNavigatorState extends State<_ReviewNavigator> {
  late int _cursor = widget.indexes.indexOf(widget.initialIndex);
  late String? _initialFen = widget.initialFen;

  void _navigate(int offset) {
    setState(() { _cursor += offset; _initialFen = null; });
    ReviewProgress.save(widget.database, widget.indexes[_cursor], null);
  }

  @override
  Widget build(BuildContext context) {
    final index = widget.indexes[_cursor];
    return GameReviewScreen(
      key: ValueKey(index), game: widget.database.games[index], initialFen: _initialFen,
      onPositionChanged: (fen) => ReviewProgress.save(widget.database, index, fen),
      onPreviousGame: _cursor > 0 ? () => _navigate(-1) : null,
      onNextGame: _cursor + 1 < widget.indexes.length ? () => _navigate(1) : null,
      gameNumber: _cursor + 1, gameCount: widget.indexes.length,
    );
  }
}

/// A lazy view of original game indexes; does not duplicate the entire list.
class _IndexedGames extends ListBase<(int, PgnGame)> {
  _IndexedGames(this._games);
  final List<PgnGame> _games;
  @override
  int get length => _games.length;
  @override
  set length(int value) => throw UnsupportedError('Lista de solo lectura');
  @override
  (int, PgnGame) operator [](int index) => (index, _games[index]);
  @override
  void operator []=(int index, (int, PgnGame) value) => throw UnsupportedError('Lista de solo lectura');
}

class GameListScreen extends StatefulWidget {
  const GameListScreen({required this.database, required this.onDatabaseChanged,
    this.onOtherDatabaseChanged, this.onDatabaseAction, this.active = true,
    this.positionFilter, this.onClearPosition, this.onPositionChanged, super.key});
  final PgnDatabase database;
  final bool active;
  final ValueChanged<PgnDatabase> onDatabaseChanged;
  final ValueChanged<PgnDatabase>? onOtherDatabaseChanged;
  final ValueChanged<String>? onDatabaseAction;
  final String? positionFilter;
  final VoidCallback? onClearPosition;
  final ValueChanged<String?>? onPositionChanged;

  @override
  State<GameListScreen> createState() => _GameListScreenState();
}

class _GameListScreenState extends State<GameListScreen> {
  String _query = '';
  final _searchController = TextEditingController();
  GameFilter _filter = const GameFilter();
  String _sort = 'original';
  bool _sortDescending = false;
  bool _selecting = false;
  bool _busy = false;
  String? _partialWarning;
  ReviewProgress? _reviewProgress;
  final Set<int> _selected = {};
  Future<Map<String, Object>>? _positionResults;
  Set<int>? _positionMatches;
  final Map<String, Map<String, Object>> _positionCache = {};
  PositionSearchTask? _positionTask;
  double _positionProgress = 0;
  bool _positionCancelled = false;
  late List<(int, PgnGame)> _visibleGames;
  GameSearchTask? _gameTask;
  Timer? _searchDebounce;
  bool _searching = false;
  bool _searchIncomplete = false;
  double _searchProgress = 0;
  List<(int, PgnGame)>? _positionFilteredCache;
  List<(int, PgnGame)>? _positionCacheGames;
  Map<String, Object>? _positionCacheData;
  bool _pendingGameRefresh = false;
  bool _pendingPositionRefresh = false;

  @override
  void initState() {
    super.initState();
    _visibleGames = _allGames();
    _loadReviewProgress();
    _startPositionSearch();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _gameTask?.cancel();
    _positionTask?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant GameListScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final databaseChanged = oldWidget.database != widget.database;
    final positionChanged = oldWidget.positionFilter != widget.positionFilter;
    if (databaseChanged) {
      _gameTask?.cancel();
      _positionTask?.cancel();
      _selected.clear(); _selecting = false; _partialWarning = null;
      _positionCache.clear();
      _reviewProgress = null;
      _visibleGames = [];
      _pendingGameRefresh = true;
      _pendingPositionRefresh = true;
    }
    if (positionChanged) {
      _pendingPositionRefresh = true;
      if (!widget.active) _positionTask?.cancel();
    }
    if (!widget.active) return;
    if (_pendingGameRefresh) {
      _pendingGameRefresh = false;
      _loadReviewProgress();
      _startGameSearch();
    }
    if (_pendingPositionRefresh) {
      _pendingPositionRefresh = false;
      _startPositionSearch();
    }
  }

  Future<void> _loadReviewProgress() async {
    final database = widget.database;
    final progress = await ReviewProgress.load(database);
    if (mounted && identical(widget.database, database)) setState(() => _reviewProgress = progress);
  }

  Future<void> _openReview(int index, {String? initialFen}) async {
    final database = widget.database;
    final indexes = _visibleGames.where((item) =>
      widget.positionFilter == null || _positionMatches?.contains(item.$1) == true)
      .map((item) => item.$1).toList();
    if (!indexes.contains(index)) indexes.insert(0, index);
    await ReviewProgress.save(database, index, initialFen);
    if (!mounted || !identical(widget.database, database)) return;
    setState(() => _reviewProgress = ReviewProgress(index, initialFen));
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _ReviewNavigator(
      database: database, indexes: indexes, initialIndex: index, initialFen: initialFen,
    )));
    if (mounted && identical(widget.database, database)) await _loadReviewProgress();
  }

  List<(int, PgnGame)> _allGames() => _IndexedGames(widget.database.games);

  void _startGameSearch() {
    _searchDebounce?.cancel();
    _gameTask?.cancel();
    _gameTask = null;
    _searchProgress = 0;
    _searchIncomplete = false;
    if (_query.trim().isEmpty && !_filter.active && _sort == 'original' && !_sortDescending) {
      setState(() { _visibleGames = _allGames(); _searching = false; });
      return;
    }
    final database = widget.database;
    late final GameSearchTask task;
    task = GameSearchTask.fromParsed(games: database.games,
      filter: _filter, query: _query, sort: _sort, descending: _sortDescending, onProgress: (progress) {
        if (mounted && identical(_gameTask, task)) setState(() => _searchProgress = progress);
      });
    _gameTask = task;
    setState(() => _searching = true);
    task.result.then<void>((indexes) {
      if (!mounted || !identical(_gameTask, task) || widget.database != database) return;
      setState(() {
        _visibleGames = indexes.map((index) => (index, database.games[index])).toList();
        _searching = false;
      });
    }, onError: (Object error, StackTrace _) {
      if (!mounted || !identical(_gameTask, task) || error is GameSearchCancelled) return;
      setState(() { _searching = false; _searchIncomplete = true; });
    });
  }

  void _queueGameSearch(String value) {
    _searchDebounce?.cancel();
    _gameTask?.cancel();
    _gameTask = null;
    setState(() { _query = value; _searching = true; _searchIncomplete = false; _searchProgress = 0; });
    _searchDebounce = Timer(const Duration(milliseconds: 300), _startGameSearch);
  }

  void _cancelGameSearch() {
    _searchDebounce?.cancel();
    _gameTask?.cancel();
    setState(() { _gameTask = null; _searching = false; _searchIncomplete = true; });
  }

  List<(int, PgnGame)> _filterPosition(List<(int, PgnGame)> games, Map<String, Object>? data) {
    if (data == null) return games;
    if (identical(_positionCacheGames, games) && identical(_positionCacheData, data) && _positionFilteredCache != null) {
      return _positionFilteredCache!;
    }
    final indexes = (data['matches'] as List<int>).toSet();
    _positionCacheGames = games;
    _positionCacheData = data;
    return _positionFilteredCache = games.where((entry) => indexes.contains(entry.$1)).toList();
  }

  void _startPositionSearch() {
    final fen = widget.positionFilter;
    _positionTask?.cancel();
    _positionTask = null;
    _positionFilteredCache = null;
    _positionCacheGames = null;
    _positionCacheData = null;
    _positionMatches = null;
    _positionProgress = 0;
    _positionCancelled = false;
    if (fen == null) { _positionResults = null; return; }
    final cached = _positionCache[fen];
    if (cached != null) {
      _positionMatches = (cached['matches'] as List<int>).toSet();
      _positionResults = Future.value(cached);
      return;
    }
    late final PositionSearchTask task;
    task = PositionSearchTask(fen: fen, games: widget.database.games.map((game) => game.raw).toList(),
      onProgress: (progress) {
        if (mounted && identical(_positionTask, task)) setState(() => _positionProgress = progress);
      });
    _positionTask = task;
    final pending = task.result;
    _positionResults = pending;
    pending.then<void>((result) {
      if (mounted && identical(_positionResults, pending)) {
        setState(() {
          if (_positionCache.length >= 8) _positionCache.remove(_positionCache.keys.first);
          _positionCache[fen] = result;
          _positionMatches = (result['matches'] as List<int>).toSet();
        });
      }
    }, onError: (Object _, StackTrace __) {});
  }

  Future<void> _restoreBackup() async {
    try {
      final store = DatabaseStore();
      final backups = await store.backups(widget.database);
      if (!mounted) return;
      if (backups.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No hay copias anteriores de esta base.')));
        return;
      }
      final selected = await showDialog<int>(context: context, builder: (context) => SimpleDialog(
        title: const Text('Restaurar copia de seguridad'),
        children: [for (var i = 0; i < backups.length; i++) SimpleDialogOption(
          onPressed: () => Navigator.pop(context, i),
          child: Text(DateTime.fromMicrosecondsSinceEpoch(
            int.tryParse(backups[i].uri.pathSegments.last.replaceFirst('.pgn', '')) ?? 0,
            isUtc: true).toLocal().toString().substring(0, 19)),
        )],
      ));
      if (selected == null || !mounted) return;
      final confirm = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('¿Restaurar esta copia?'),
        content: const Text('La base actual se guardará como copia de seguridad antes de restaurar.'),
        actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Restaurar'))],
      ));
      if (confirm != true || !mounted) return;
      final updated = await store.restoreBackup(widget.database, backups[selected]);
      if (!mounted) return;
      widget.onDatabaseChanged(updated);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copia restaurada.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo restaurar la copia.')));
    }
  }

  Future<void> _mergeDatabase() async {
    if (_busy) return;
    final List<RecentDatabase> candidates;
    try {
      candidates = (await DatabaseStore().recentSummaries())
          .where((database) => database.path != widget.database.path).toList();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudieron cargar las bases.')));
      return;
    }
    if (!mounted) return;
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No hay otra base disponible.')));
      return;
    }
    final source = await showDialog<RecentDatabase>(context: context, builder: (context) => SimpleDialog(
      title: const Text('Combinar desde'),
      children: candidates.map((database) => SimpleDialogOption(
        onPressed: () => Navigator.pop(context, database),
        child: Text(database.gameCount == null ? database.name : '${database.name} · ${database.gameCount} partidas'),
      )).toList(),
    ));
    if (source == null || !mounted) return;
    final skip = await showDialog<bool>(context: context, builder: (context) => SimpleDialog(
      title: const Text('Combinar partidas'), children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(context, true), child: const Text('Omitir duplicados exactos')),
        SimpleDialogOption(onPressed: () => Navigator.pop(context, false), child: const Text('Conservar todos')),
      ],
    ));
    if (skip == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final store = DatabaseStore();
      final loaded = await store.openRecent(source);
      if (!mounted) return;
      final updated = await store.merge(widget.database, loaded, skipExactDuplicates: skip);
      if (!mounted) return;
      widget.onDatabaseChanged(updated);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Base combinada: ${updated.games.length} partidas.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo combinar. Vuelve a abrir las bases.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportDatabase() async {
    try { await DatabaseStore().exportDatabase(widget.database); }
    catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo exportar la base.')));
    }
  }

  Future<void> _gameAction(String action, PgnGame game) async {
    final store = DatabaseStore();
    if (action == 'edit') {
      final data = await Navigator.of(context).push<Map<String, String>>(
        MaterialPageRoute(builder: (_) => CreateGameScreen(game: game)),
      );
      if (data == null || !mounted) return;
      try {
        final updated = await store.updateGame(widget.database, game,
          white: data['white']!, black: data['black']!, event: data['event']!,
          date: data['date']!, result: data['result']!, moves: data['moves']!);
        if (mounted) widget.onDatabaseChanged(updated);
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo guardar la partida.')));
      }
      return;
    }
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Eliminar partida'),
      content: Text('¿Eliminar ${game.white} – ${game.black}?'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Eliminar'))],
    ));
    if (confirmed != true || !mounted) return;
    final database = widget.database;
    final index = database.games.indexOf(game);
    if (index < 0) return;
    try {
      final (updated, backup) = await store.removeGamesWithUndo(database, {index});
      if (!mounted) return;
      widget.onDatabaseChanged(updated);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: const Text('Partida eliminada.'),
        action: backup == null ? null : SnackBarAction(label: 'Deshacer', onPressed: () async {
          try {
            final restored = await store.restoreBackup(updated, backup);
            if (mounted) widget.onDatabaseChanged(restored);
          } catch (_) {
            if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('No se pudo deshacer. Revisa las copias de seguridad.')));
          }
        })));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo eliminar la partida.')));
    }
  }

  void _cancelPositionSearch() {
    _positionTask?.cancel();
    setState(() { _positionTask = null; _positionResults = null; _positionMatches = null; _positionCancelled = true; });
    widget.onClearPosition?.call();
  }

  Future<void> _editFilters() async {
    final result = await Navigator.of(context).push<GameFilter>(MaterialPageRoute(
      builder: (_) => GameFilterScreen(initial: _filter)));
    if (mounted && result != null) {
      setState(() => _filter = result);
      _startGameSearch();
    }
  }

  Future<void> _saveFilter() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: const Text('Guardar filtro'),
      content: TextField(controller: controller, autofocus: true, decoration: const InputDecoration(labelText: 'Nombre')),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Guardar'))],
    ));
    controller.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    try {
      final store = SavedGameFilters();
      final filters = await store.load();
      filters.add(SavedGameFilter(name: name, filter: _filter, query: _query, sort: _sort,
        descending: _sortDescending, fen: widget.positionFilter));
      await store.save(filters);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Filtro guardado.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo guardar el filtro.')));
    }
  }

  Future<void> _loadFilter() async {
    final saved = await Navigator.of(context).push<SavedGameFilter>(MaterialPageRoute(builder: (_) => const SavedFiltersScreen()));
    if (!mounted || saved == null) return;
    setState(() {
      _filter = saved.filter;
      _query = saved.query;
      _searchController.text = saved.query;
      _sort = saved.sort;
      _sortDescending = saved.descending;
    });
    widget.onPositionChanged?.call(saved.fen);
    _startGameSearch();
  }

  Future<void> _selectDuplicates() async {
    if (_busy) return;
    final database = widget.database;
    final mode = await showDialog<String>(context: context, builder: (context) => SimpleDialog(
      title: const Text('Detectar duplicados'),
      children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(context, 'exact'),
          child: const Text('PGN idéntico')),
        SimpleDialogOption(onPressed: () => Navigator.pop(context, 'game'),
          child: const Text('Mismos jugadores, fecha y jugadas principales')),
        const Padding(padding: EdgeInsets.all(16), child: Text(
          'La segunda opción puede incluir partidas con distintas anotaciones o variantes. Revisa cada candidata antes de eliminar.')),
      ],
    ));
    if (!mounted || mode == null || widget.database != database) return;
    setState(() => _busy = true);
    try {
      final duplicates = await compute(mode == 'exact' ? findExactDuplicateIndexes : findGameDuplicateCandidates,
        database.games.map((game) => game.raw).toList());
      if (!mounted || widget.database != database) return;
      if (duplicates.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se encontraron duplicados con estos criterios.')));
        return;
      }
      setState(() {
        _selected..clear()..addAll(duplicates);
        _selecting = true;
        _query = '';
        _searchController.clear();
        _filter = const GameFilter();
      });
      if (widget.positionFilter != null) widget.onClearPosition?.call();
      _startGameSearch();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Posibles duplicados seleccionados. Revisa las partidas antes de eliminar.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudieron buscar duplicados.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _chooseName(String title, List<String> names) => showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(width: 400, height: 360, child: ListView.builder(
        shrinkWrap: true, itemCount: names.length,
        itemBuilder: (context, index) => ListTile(title: Text(names[index]),
          onTap: () => Navigator.pop(context, names[index])),
      )),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar'))],
    ),
  );

  Future<void> _normalizeNames() async {
    if (_busy) return;
    final database = widget.database;
    final players = await showDialog<bool>(context: context, builder: (context) => SimpleDialog(
      title: const Text('Unificar nombres'),
      children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(context, true), child: const Text('Jugadores')),
        SimpleDialogOption(onPressed: () => Navigator.pop(context, false), child: const Text('Torneos')),
      ],
    ));
    if (!mounted || players == null || widget.database != database) return;
    final tags = players ? ['White', 'Black'] : ['Event'];
    final names = <String>{};
    for (final game in database.games) {
      for (final tag in tags) {
        final name = game.tags[tag];
        if (name != null && name.trim().isNotEmpty && name != '?' && !name.contains(RegExp(r'["\\\r\n]'))) names.add(name);
      }
    }
    final sorted = names.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    if (sorted.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Se necesitan al menos dos nombres distintos.')));
      return;
    }
    final from = await _chooseName('Nombre que se reemplazará', sorted);
    if (!mounted || from == null || widget.database != database) return;
    final to = await _chooseName('Nombre que se conservará', sorted.where((name) => name != from).toList());
    if (!mounted || to == null || widget.database != database) return;
    final count = database.games.where((game) => tags.any((tag) => game.tags[tag] == from)).length;
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text('Actualizar $count partidas'),
      content: Text('Reemplazar «$from» por «$to». Se creará una copia de seguridad. Comprueba que sean la misma persona o torneo.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Unificar'))],
    ));
    if (!mounted || confirmed != true || widget.database != database) return;
    setState(() => _busy = true);
    try {
      final store = DatabaseStore();
      final (updated, backup) = await store.normalizeNames(database, players: players, from: from, to: to);
      if (!mounted) return;
      widget.onDatabaseChanged(updated);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$count partidas actualizadas.'),
        action: backup == null ? null : SnackBarAction(label: 'Deshacer', onPressed: () async {
          try {
            final restored = await store.restoreBackup(updated, backup);
            if (mounted) widget.onDatabaseChanged(restored);
          } catch (_) {
            if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('No se pudo deshacer. Revisa las copias de seguridad.')));
          }
        })));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No se pudo actualizar. Comprueba que la base no haya cambiado.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _bulkAction(String action) async {
    if (_selected.isEmpty || _busy || _searching || _searchIncomplete || _partialWarning != null) return;
    final indexes = Set<int>.of(_selected);
    final database = widget.database;
    if (action == 'delete') {
      final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: Text('Eliminar ${indexes.length} partidas'),
        content: const Text('Se creará una copia de seguridad de la base antes de eliminar.'),
        actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Eliminar'))],
      ));
      if (confirmed != true || !mounted) return;
    }
    List<String>? labels;
    if (action == 'labels') {
      final initial = indexes.length == 1 ? database.games[indexes.first].tags['CHADTags'] ?? '' : '';
      final controller = TextEditingController(text: initial);
      final entered = await showDialog<String>(context: context, builder: (context) => AlertDialog(
        title: Text('Etiquetar ${indexes.length} partidas'),
        content: TextField(controller: controller, autofocus: true,
          decoration: const InputDecoration(labelText: 'Etiquetas separadas por comas',
            helperText: 'Se guardan en el PGN y sustituyen las anteriores.', helperMaxLines: 2)),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Aplicar'))],
      ));
      controller.dispose();
      if (entered == null || !mounted) return;
      labels = entered.split(',').map((item) => item.trim()).where((item) => item.isNotEmpty).toList();
    }
    PgnDatabase? target;
    if (action == 'copy' || action == 'move') {
      try {
        final store = DatabaseStore();
        final choices = (await store.recentSummaries()).where((item) => item.path != database.path).toList();
        if (!mounted) return;
        if (choices.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No hay otra base disponible.')));
          return;
        }
        final selected = await showDialog<RecentDatabase>(context: context, builder: (context) => SimpleDialog(
          title: Text(action == 'move' ? 'Mover a' : 'Copiar a'),
          children: [for (final item in choices) SimpleDialogOption(
            onPressed: () => Navigator.pop(context, item), child: Text(item.name))],
        ));
        if (selected == null || !mounted) return;
        setState(() => _busy = true);
        try {
          target = await store.openRecent(selected);
        } finally {
          if (mounted) setState(() => _busy = false);
        }
        if (!mounted) return;
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudieron cargar las bases.')));
        return;
      }
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final store = DatabaseStore();
      if (action == 'delete') {
        final (updated, backup) = await store.removeGamesWithUndo(database, indexes);
        if (!mounted) return;
        widget.onDatabaseChanged(updated);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('${indexes.length} partidas eliminadas.'),
          action: backup == null ? null : SnackBarAction(label: 'Deshacer', onPressed: () async {
            try {
              final restored = await store.restoreBackup(updated, backup);
              if (mounted) widget.onDatabaseChanged(restored);
            } catch (_) {
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('No se pudo deshacer: la base pudo haber cambiado. Revisa las copias.')));
            }
          }),
        ));
      } else if (action == 'labels') {
        final (updated, backup) = await store.setGameLabels(database, indexes, labels!);
        if (!mounted) return;
        widget.onDatabaseChanged(updated);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: const Text('Etiquetas guardadas en el PGN.'),
          action: backup == null ? null : SnackBarAction(label: 'Deshacer', onPressed: () async {
            try {
              final restored = await store.restoreBackup(updated, backup);
              if (mounted) widget.onDatabaseChanged(restored);
            } catch (_) {
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo deshacer. Revisa las copias.')));
            }
          })));
      } else if (action == 'copy') {
        final updated = await store.copyGames(database, target!, indexes);
        if (!mounted) return;
        widget.onOtherDatabaseChanged?.call(updated);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${indexes.length} partidas copiadas.')));
      } else if (action == 'move') {
        final (remaining, copied) = await store.moveGames(database, target!, indexes);
        if (!mounted) return;
        widget.onDatabaseChanged(remaining);
        widget.onOtherDatabaseChanged?.call(copied);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${indexes.length} partidas movidas.')));
      } else if (action == 'export') {
        await store.exportDatabase(database, indexes: indexes);
      }
      if (mounted) setState(() { _selecting = false; _selected.clear(); });
    } on PartialMoveException catch (partial) {
      if (mounted) {
        widget.onOtherDatabaseChanged?.call(partial.target);
        setState(() {
          _partialWarning = 'Se copió a ${partial.target.name}, pero no se confirmó la eliminación. Recarga y revisa ambas bases antes de repetir.';
          _selecting = false;
          _selected.clear();
        });
      }
    } on FormatException {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Comprueba las etiquetas y que las partidas tengan cabecera Event.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No se pudo completar. Comprueba si alguna base cambió y vuelve a abrirla.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addGame() async {
    final database = widget.database;
    final messenger = ScaffoldMessenger.of(context);
    final data = await Navigator.of(context).push<Map<String, String>>(
      MaterialPageRoute(builder: (_) => const CreateGameScreen()));
    if (data == null || !mounted || !identical(database, widget.database)) return;
    setState(() => _busy = true);
    try {
      final updated = await DatabaseStore().addGame(database,
        white: data['white']!, black: data['black']!, event: data['event']!,
        date: data['date']!, result: data['result']!, moves: data['moves']!);
      if (!mounted) return;
      widget.onDatabaseChanged(updated);
      messenger.showSnackBar(const SnackBar(content: Text('Partida agregada a la base PGN.')));
    } catch (_) {
      if (mounted) messenger.showSnackBar(const SnackBar(
        content: Text('No se pudo guardar la partida. Comprueba que la base esté disponible.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _manageDatabase(String action) {
    switch (action) {
      case 'merge': _mergeDatabase();
      case 'export': _exportDatabase();
      case 'restore': _restoreBackup();
      case 'duplicates': _selectDuplicates();
      case 'normalize': _normalizeNames();
      default: widget.onDatabaseAction?.call(action);
    }
  }

  bool get _hasSearch => _query.trim().isNotEmpty || _filter.active || widget.positionFilter != null;

  void _clearSearch() {
    _searchController.clear();
    setState(() { _query = ''; _filter = const GameFilter(); });
    if (widget.positionFilter != null) widget.onClearPosition?.call();
    _startGameSearch();
  }

  @override
  Widget build(BuildContext context) {
    final games = _visibleGames;
    final database = widget.database;
    return Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: libraryContentWidth),
      child: FutureBuilder<Map<String, Object>>(
        future: _positionResults,
        builder: (context, snapshot) {
          final waiting = _positionResults != null && snapshot.connectionState != ConnectionState.done;
          final failed = _positionResults != null && snapshot.hasError && !waiting;
          final data = waiting || failed || _positionResults == null ? null : snapshot.data;
          final filtered = _filterPosition(games, data);
          final canSelect = !_busy && !_searching && !_searchIncomplete && !waiting && !failed &&
            (widget.positionFilter == null || _positionMatches != null);
          return CustomScrollView(
            primary: false,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
            SliverPadding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 24),
              sliver: SliverMainAxisGroup(slivers: [
                SliverToBoxAdapter(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  DatabaseListHeader(name: database.name, total: database.games.length,
                    onAdd: _busy || _selecting ? null : _addGame,
                    onStatistics: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => GameStatisticsScreen(database: database))),
                    onSelect: _busy || _selecting || database.games.isEmpty ? null : () => setState(() {
                      _selecting = true;
                      _selected.clear();
                    }),
                    hasManagement: widget.onDatabaseAction != null,
                    onAction: _busy ? null : _manageDatabase),
                  const SizedBox(height: 12),
                  GameSearchControls(controller: _searchController, onQueryChanged: _queueGameSearch,
                    onFilter: _editFilters, filtersActive: _filter.active,
                    onClear: _hasSearch ? _clearSearch : null,
                    onSavedFilterAction: (action) { if (action == 'save') { _saveFilter(); } else { _loadFilter(); } },
                    sort: _sort, descending: _sortDescending,
                    onSort: (value) { setState(() => _sort = value); _startGameSearch(); },
                    onReverseSort: () { setState(() => _sortDescending = !_sortDescending); _startGameSearch(); }),
                  if (_reviewProgress case final progress? when !_selecting)
                    Card.outlined(child: Semantics(button: true, child: ListTile(
                      leading: const ExcludeSemantics(child: Icon(Icons.bookmark_outline)),
                      title: const Text('Continuar revisión'),
                      subtitle: Text('${database.games[progress.index].white} – ${database.games[progress.index].black}'),
                      onTap: () => _openReview(progress.index, initialFen: progress.fen),
                    ))),
                  if (_selecting) GameSelectionBar(count: _selected.length,
                    onSelectVisible: canSelect && filtered.isNotEmpty ? () => setState(() {
                      _selected.addAll(filtered.map((item) => item.$1));
                    }) : null,
                    onAction: canSelect && _selected.isNotEmpty ? _bulkAction : null,
                    onCancel: _busy ? null : () => setState(() { _selecting = false; _selected.clear(); })),
                  if (_busy) Semantics(label: 'Procesando cambios', child: const LinearProgressIndicator()),
                  if (_searching) LibraryNotice(text: 'Buscando… Se muestran los resultados anteriores.',
                    action: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      LinearProgressIndicator(value: _searchProgress == 0 ? null : _searchProgress),
                      TextButton(onPressed: _cancelGameSearch, child: const Text('Cancelar búsqueda')),
                    ])),
                  if (_searchIncomplete) LibraryNotice(text: 'Búsqueda incompleta; se muestran los resultados anteriores.',
                    action: TextButton(onPressed: _startGameSearch, child: const Text('Reintentar'))),
                  if (_partialWarning case final warning?) LibraryNotice(text: warning,
                    action: TextButton(onPressed: _reloadDatabase, child: const Text('Recargar'))),
                  if (widget.positionFilter != null) LibraryNotice(
                    text: _positionCancelled ? 'Búsqueda de posición cancelada' : 'Filtro activo: posición del tablero',
                    action: TextButton(onPressed: widget.onClearPosition, child: const Text('Quitar filtro de posición'))),
                  if (data != null) PositionResultsCard(data: data),
                  const SizedBox(height: 12),
                  if (!waiting && !failed) Semantics(liveRegion: !_searching && !_searchIncomplete,
                    child: LibraryHeading(_hasSearch && !_searching && !_searchIncomplete
                      ? '${filtered.length} ${filtered.length == 1 ? 'coincidencia' : 'coincidencias'}'
                      : 'Lista de partidas')),
                ])),
                if (waiting) SliverToBoxAdapter(child: LibraryNotice(text: 'Buscando posición…',
                  action: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    LinearProgressIndicator(value: _positionProgress),
                    TextButton(onPressed: _cancelPositionSearch, child: const Text('Cancelar búsqueda de posición')),
                  ])))
                else if (failed) SliverToBoxAdapter(child: LibraryNotice(text: 'No se pudo buscar la posición.',
                  action: TextButton(onPressed: () => setState(_startPositionSearch), child: const Text('Reintentar'))))
                else if (filtered.isEmpty && !_searching && !_searchIncomplete)
                  SliverToBoxAdapter(child: LibraryNotice(
                    text: database.games.isEmpty ? 'Esta base aún no contiene partidas.' : 'No hay partidas que coincidan con la búsqueda.',
                    action: database.games.isNotEmpty && _hasSearch
                      ? TextButton(onPressed: _clearSearch, child: const Text('Ver todas las partidas')) : null,
                  ))
                else SliverList.builder(itemCount: filtered.length, itemBuilder: (context, index) {
                  final (originalIndex, game) = filtered[index];
                  return GameListRow(key: ValueKey(originalIndex), game: game,
                    selected: _selecting ? _selected.contains(originalIndex) : null,
                    onToggle: canSelect ? (value) => setState(() {
                      if (value == true) { _selected.add(originalIndex); } else { _selected.remove(originalIndex); }
                    }) : null,
                    onOpen: () => _openReview(originalIndex, initialFen: widget.positionFilter),
                    onAction: _busy ? null : (action) => _gameAction(action, game));
                }),
              ]),
            ),
          ]);
        },
      ),
    ));
  }

  Future<void> _reloadDatabase() async {
    final database = widget.database;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final updated = await DatabaseStore().reloadDatabase(database);
      if (mounted && identical(widget.database, database)) widget.onDatabaseChanged(updated);
    } catch (_) {
      if (mounted) messenger.showSnackBar(const SnackBar(content: Text('No se pudo recargar la base.')));
    }
  }
}

class GameDetailScreen extends StatelessWidget {
  const GameDetailScreen({required this.game, super.key});
  final PgnGame game;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Partida')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text('${game.white} – ${game.black}',
              style: Theme.of(context).textTheme.titleLarge),
          Text('${game.event} · ${game.result}'),
          const SizedBox(height: 16),
          const BoardScreen(compact: true),
          const SizedBox(height: 16),
          Text('Notación PGN', style: Theme.of(context).textTheme.titleMedium),
          SelectableText(game.moves.isEmpty ? 'Sin jugadas' : game.moves),
          const SizedBox(height: 16),
          TextField(
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(
              border: OutlineInputBorder(), labelText: 'Anotación personal'),
          ),
        ]),
      );
}

class BoardScreen extends StatefulWidget {
  const BoardScreen({this.compact = false, super.key});
  final bool compact;

  @override
  State<BoardScreen> createState() => _BoardScreenState();
}

class _BoardScreenState extends State<BoardScreen> {
  static const _startingPosition = <String>[
    '♜','♞','♝','♛','♚','♝','♞','♜',
    '♟','♟','♟','♟','♟','♟','♟','♟',
    '','','','','','','','',
    '','','','','','','','',
    '','','','','','','','',
    '','','','','','','','',
    '♙','♙','♙','♙','♙','♙','♙','♙',
    '♖','♘','♗','♕','♔','♗','♘','♖',
  ];
  late List<String> _squares = List.of(_startingPosition);
  int? _selected;
  bool _flipped = false;
  int _moveNumber = 0;

  void _tapSquare(int square) {
    setState(() {
      if (_selected == null) {
        if (_squares[square].isNotEmpty) _selected = square;
      } else if (_selected == square) {
        _selected = null;
      } else {
        _squares[square] = _squares[_selected!];
        _squares[_selected!] = '';
        _selected = null;
        _moveNumber++;
      }
    });
  }

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: widget.compact ? MainAxisSize.min : MainAxisSize.max,
        children: [
          if (!widget.compact) ListTile(
            title: const Text('Tablero de análisis'),
            subtitle: Text('Posición inicial · movimiento $_moveNumber'),
            trailing: IconButton(
              tooltip: 'Girar tablero',
              onPressed: () => setState(() => _flipped = !_flipped),
              icon: const Icon(Icons.rotate_90_degrees_ccw),
            ),
          ),
          AspectRatio(
            aspectRatio: 1,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                itemCount: 64,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 8),
                itemBuilder: (context, visualIndex) {
                  final row = visualIndex ~/ 8;
                  final col = visualIndex % 8;
                  final index = _flipped ? 63 - visualIndex : visualIndex;
                  final light = (row + col).isEven;
                  return GestureDetector(
                    onTap: () => _tapSquare(index),
                    child: Container(
                      decoration: BoxDecoration(
                        color: _selected == index
                            ? Colors.amber.withValues(alpha: 0.75)
                            : light ? const Color(0xFFEEEED2) : const Color(0xFF769656),
                      ),
                      alignment: Alignment.center,
                      child: FittedBox(
                        child: Text(_squares[index], style: TextStyle(
                          fontSize: 40,
                          color: '♙♖♘♗♕♔'.contains(_squares[index])
                              ? Colors.white : const Color(0xFF202020),
                          shadows: const [Shadow(blurRadius: 2, color: Colors.black54)],
                        )),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          if (!widget.compact) Wrap(spacing: 8, children: [
            OutlinedButton.icon(
              onPressed: () => setState(() {
                _squares = List.of(_startingPosition);
                _selected = null;
                _moveNumber = 0;
              }),
              icon: const Icon(Icons.restart_alt), label: const Text('Reiniciar')),
            OutlinedButton.icon(
              onPressed: () => setState(() => _selected = null),
              icon: const Icon(Icons.clear), label: const Text('Limpiar selección')),
          ]),
          if (!widget.compact)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Tablero interactivo preliminar: las jugadas legales y la navegación PGN se añadirán en el módulo de ajedrez.'),
            ),
        ],
      );
}
