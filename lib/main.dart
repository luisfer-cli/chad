// ignore: deprecated_member_use
import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show compute;

import 'features/analysis/game_review_screen.dart';
import 'features/analysis/repertoire_screen.dart';
import 'features/analysis/woodpecker_screen.dart';
import 'features/board/free_board_screen.dart';
import 'features/library/create_game_screen.dart';
import 'features/library/game_filter_screen.dart';
import 'features/library/indexed_database_screen.dart';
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
  int _selectedTab = 0;
  int _section = 0;
  int _repertoireRefresh = 0;
  bool _loading = true;
  String? _error;
  String? _positionFilter;

  @override
  void initState() {
    super.initState();
    _refreshRecent();
  }

  Future<void> _refreshRecent() async {
    try {
      final recent = await _store.recentSummaries();
      if (mounted) setState(() { _recent = recent; _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _error = '$error'; _loading = false; });
    }
  }

  Future<void> _openRecent(RecentDatabase database) async {
    if (_openingRecent != null || _importing) return;
    final existing = _tabs.indexWhere((tab) => tab.path == database.path);
    if (existing >= 0) { _open(_tabs[existing]); return; }
    setState(() => _openingRecent = database.path);
    try {
      final loaded = await _store.openRecent(database);
      if (mounted) {
        setState(() => _recent = [for (final item in _recent)
          if (item.path == loaded.path) RecentDatabase(name: item.name, path: item.path,
            gameCount: loaded.games.length) else item]);
        _open(loaded);
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No se pudo abrir la base. Comprueba que el archivo siga disponible.')));
    } finally {
      if (mounted) setState(() => _openingRecent = null);
    }
  }

  Future<void> _browseIndexed() async {
    if (_recent.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Importa una base PGN primero.')));
      return;
    }
    final selected = await showDialog<RecentDatabase>(context: context, builder: (context) => SimpleDialog(
      title: const Text('Explorar base indexada'),
      children: [for (final item in _recent) SimpleDialogOption(
        onPressed: () => Navigator.pop(context, item), child: Text(item.name))],
    ));
    if (!mounted || selected == null) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => IndexedDatabaseScreen(database: selected)));
  }

  Future<void> _chooseRecentDatabase() async {
    final choices = _recent.where((item) => !_tabs.any((tab) => tab.path == item.path)).toList();
    if (choices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No hay otras bases recientes. Importa o crea una base.')));
      return;
    }
    final selected = await showDialog<RecentDatabase>(context: context, builder: (context) => SimpleDialog(
      title: const Text('Abrir otra base'),
      children: [for (final item in choices) SimpleDialogOption(
        onPressed: () => Navigator.pop(context, item), child: Text(item.name))],
    ));
    if (selected != null && mounted) await _openRecent(selected);
  }

  void _open(PgnDatabase database) {
    final existing = _tabs.indexWhere((tab) => tab.path == database.path);
    setState(() {
      _selectedTab = existing < 0 ? _tabs.length : existing;
      if (existing < 0) { _tabs.add(database); } else { _tabs[existing] = database; }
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
      _open(database);
    } catch (error) {
      if (mounted) setState(() => _error = 'No se pudo crear la base: $error');
    }
  }

  Future<void> _import() async {
    if (_importing || _openingRecent != null) return;
    setState(() { _error = null; _importing = true; });
    try {
      final database = await _store.importPgn();
      if (database != null) {
        await _refreshRecent();
        _open(database);
      }
    } on FormatException {
      if (mounted) setState(() => _error = 'No se pudo importar el archivo. Comprueba que sea un PGN codificado en UTF-8.');
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo importar la base. Comprueba el archivo e inténtalo de nuevo.');
    } finally {
      if (mounted) setState(() => _importing = false);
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
    final hasDatabase = _tabs.isNotEmpty && _selectedTab < _tabs.length;
    final size = MediaQuery.sizeOf(context);
    // A tall window keeps bottom navigation, even when its width is tablet-sized.
    final wide = size.width >= 600 && size.width > size.height;
    // Leave room for complete labels and grow with the user's text size while
    // preserving space for the current module on smaller landscape windows.
    final labelScale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 3.0);
    final railWidth = wide ? (180.0 * labelScale).clamp(180.0, size.width * .45).toDouble() : 0.0;
    final railHeight = 450.0 * labelScale;
    return Scaffold(
      appBar: AppBar(
        title: Text(_section == 1 ? 'Tablero' : 'CHAD'),
        actions: [
          if (_section == 0) IconButton(
            tooltip: 'Importar PGN',
            onPressed: _import,
            icon: const Icon(Icons.file_open_outlined),
          ),
          if (_section == 0) IconButton(tooltip: 'Explorar base indexada',
            onPressed: _browseIndexed, icon: const Icon(Icons.view_list)),
          if (_section == 0 && hasDatabase) IconButton(
            tooltip: 'Abrir otra base reciente', onPressed: _chooseRecentDatabase,
            icon: const Icon(Icons.library_add_outlined)),
        ],
      ),
      body: Column(children: [
        if (_importing || _openingRecent != null)
          Semantics(label: 'Abriendo PGN', child: const LinearProgressIndicator()),
        Expanded(child: Row(children: [
        SizedBox(width: wide ? railWidth : 0, child: wide ? LayoutBuilder(builder: (context, constraints) =>
          SingleChildScrollView(child: SizedBox(
          height: constraints.maxHeight < railHeight ? railHeight : constraints.maxHeight,
          child: NavigationRail(
          minWidth: railWidth,
          selectedIndex: _section,
          labelType: NavigationRailLabelType.all,
          onDestinationSelected: (index) => setState(() {
            _section = index;
            if (index == 2) _repertoireRefresh++;
          }),
          destinations: const [
            NavigationRailDestination(icon: Icon(Icons.library_books_outlined),
              selectedIcon: Icon(Icons.library_books), label: Text('Biblioteca')),
            NavigationRailDestination(icon: Icon(Icons.grid_4x4), label: Text('Tablero')),
            NavigationRailDestination(icon: Icon(Icons.school_outlined), label: Text('Repertorio')),
            NavigationRailDestination(icon: Icon(Icons.psychology_outlined), label: Text('Problemas')),
            NavigationRailDestination(icon: Icon(Icons.settings_outlined), label: Text('Ajustes')),
          ],
        )))) : null),
        Expanded(child: IndexedStack(index: _section, children: [
        hasDatabase ? _databaseWorkspace() : _libraryHome(),
        FreeBoardScreen(onSearchPosition: (fen) => setState(() {
          _positionFilter = fen;
          _section = 0;
        }), onSaved: (database) {
          final index = _tabs.indexWhere((tab) => tab.path == database.path);
          if (index >= 0) setState(() => _tabs[index] = database);
          _refreshRecent();
        }),
        RepertoireScreen(refreshToken: _repertoireRefresh, loadItems: widget.repertoireLoader),
        const WoodpeckerScreen(),
        SettingsScreen(onOpenProfile: _openProfile),
      ])),
      ])),
      ]),
      bottomNavigationBar: wide ? null : NavigationBar(
        selectedIndex: _section,
        onDestinationSelected: (index) => setState(() {
          _section = index;
          if (index == 2) _repertoireRefresh++;
        }),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.library_books_outlined),
              selectedIcon: Icon(Icons.library_books), label: 'Biblioteca'),
          NavigationDestination(icon: Icon(Icons.grid_4x4), label: 'Tablero'),
          NavigationDestination(icon: Icon(Icons.school_outlined), label: 'Repertorio'),
          NavigationDestination(icon: Icon(Icons.psychology_outlined), label: 'Problemas'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Ajustes'),
        ],
      ),
    );
  }

  Widget _libraryHome() => RefreshIndicator(
        onRefresh: _refreshRecent,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Chess Advanced Databases',
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            if (_positionFilter != null) const Text('Abre una base para buscar la posición.'),
            Wrap(children: [
              IconButton(tooltip: 'Importar base PGN', onPressed: _import,
                icon: const Icon(Icons.file_open_outlined)),
              IconButton(tooltip: 'Crear base nueva', onPressed: _createDatabase,
                icon: const Icon(Icons.create_new_folder_outlined)),
              IconButton(tooltip: 'Papelera de bases', onPressed: () async {
                final restored = await Navigator.of(context).push<PgnDatabase>(
                  MaterialPageRoute(builder: (_) => const TrashScreen()));
                if (!mounted || restored == null) return;
                _open(restored);
                await _refreshRecent();
              }, icon: const Icon(Icons.restore_from_trash_outlined)),
            ]),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 24),
            Text('Abiertas recientemente', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (_loading)
              const Center(child: Padding(
                padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
            else if (_recent.isEmpty)
              const Card(child: Padding(
                padding: EdgeInsets.all(18),
                child: Text('Todavía no hay bases PGN. Importa un archivo para empezar.'),
              ))
            else
              ..._recent.map((database) => Card(
                    child: ListTile(
                      leading: const Icon(Icons.storage),
                      title: Text(database.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(_openingRecent == database.path ? 'Abriendo base…' :
                        database.gameCount == null ? 'Abrir base' : '${database.gameCount} partidas'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _openingRecent == null ? () => _openRecent(database) : null,
                    ),
                  )),
          ],
        ),
      );

  Future<void> _databaseAction(String action, PgnDatabase database) async {
    final index = _tabs.indexWhere((item) => item.path == database.path);
    if (index < 0) return;
    if (action == 'close') {
      setState(() {
        _tabs.removeAt(index);
        if (_tabs.isEmpty) { _selectedTab = 0; }
        else if (index < _selectedTab) { _selectedTab--; }
        else if (_selectedTab >= _tabs.length) { _selectedTab = _tabs.length - 1; }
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

  Widget _databaseWorkspace() {
    return Column(
      children: [
        if (_tabs.length > 1)
          SizedBox(
            height: 52,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: _tabs.length,
              itemBuilder: (context, index) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: InputChip(
                  label: Text(_tabs[index].name, maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  selected: index == _selectedTab,
                  onSelected: (_) => setState(() => _selectedTab = index),
                  onDeleted: () => setState(() {
                    _tabs.removeAt(index);
                    if (_tabs.isEmpty) { _selectedTab = 0; }
                    else if (_selectedTab >= _tabs.length) { _selectedTab = _tabs.length - 1; }
                    else if (index < _selectedTab) { _selectedTab--; }
                  }),
                ),
              ),
            ),
          ),
        Expanded(child: IndexedStack(index: _selectedTab, children: [
          for (final database in _tabs)
            GameListScreen(
              key: ValueKey(database.path),
              database: database, active: identical(database, _tabs[_selectedTab]),
              positionFilter: _positionFilter,
              onClearPosition: () => setState(() => _positionFilter = null),
              onPositionChanged: (fen) => setState(() => _positionFilter = fen),
              onDatabaseChanged: _updateOpenDatabase,
              onOtherDatabaseChanged: _updateOpenDatabase,
              onDatabaseAction: (action) => _databaseAction(action, database),
            ),
        ])),
      ],
    );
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

  @override
  Widget build(BuildContext context) {
    final games = _visibleGames;
    return LayoutBuilder(builder: (context, constraints) => Column(
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.48),
          child: SingleChildScrollView(child: Column(children: [
        ListTile(
          title: Text(widget.database.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(tooltip: 'Seleccionar partidas', icon: const Icon(Icons.checklist),
              onPressed: _busy || _selecting ? null : () => setState(() { _selecting = true; _selected.clear(); })),
            IconButton(tooltip: 'Combinar otra base', icon: const Icon(Icons.merge_type),
              onPressed: _mergeDatabase),
            PopupMenuButton<String>(tooltip: 'Opciones de la base',
              onSelected: (action) {
                if (action == 'export') { _exportDatabase(); }
                if (action == 'restore') { _restoreBackup(); }
                if (action == 'select') { setState(() { _selecting = true; _selected.clear(); }); }
                if (action == 'duplicates') { _selectDuplicates(); }
                if (action == 'normalize') { _normalizeNames(); }
                if (['info', 'rename', 'duplicate', 'close', 'delete'].contains(action)) {
                  widget.onDatabaseAction?.call(action);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'export', child: Text('Exportar PGN')),
                const PopupMenuItem(value: 'restore', child: Text('Restaurar copia de seguridad')),
                const PopupMenuItem(value: 'select', child: Text('Seleccionar partidas')),
                const PopupMenuItem(value: 'duplicates', child: Text('Detectar duplicados')),
                const PopupMenuItem(value: 'normalize', child: Text('Unificar jugadores o torneos')),
                if (widget.onDatabaseAction != null) ...const [
                  PopupMenuItem(value: 'info', child: Text('Información')),
                  PopupMenuItem(value: 'rename', child: Text('Renombrar base')),
                  PopupMenuItem(value: 'duplicate', child: Text('Duplicar base')),
                  PopupMenuItem(value: 'close', child: Text('Cerrar base')),
                  PopupMenuItem(value: 'delete', child: Text('Eliminar base')),
                ],
              ]),
            IconButton(
            tooltip: 'Agregar partida',
            icon: const Icon(Icons.add_circle_outline),
            onPressed: () async {
              final data = await Navigator.of(context).push<Map<String, String>>(
                  MaterialPageRoute(builder: (_) => const CreateGameScreen()));
              if (data == null) return;
              try {
                final updated = await DatabaseStore().addGame(widget.database,
                  white: data['white']!, black: data['black']!, event: data['event']!,
                  date: data['date']!, result: data['result']!, moves: data['moves']!);
                widget.onDatabaseChanged(updated);
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Partida agregada a la base PGN.')));
              } catch (error) {
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Error al guardar: $error')));
              }
            },
            ),
          ]),
          subtitle: Text('${widget.database.games.length} partidas'),
          leading: const Icon(Icons.storage),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: _searchController,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search), hintText: 'Buscar en la biblioteca'),
            onChanged: _queueGameSearch,
          ),
        ),
        Wrap(alignment: WrapAlignment.start, crossAxisAlignment: WrapCrossAlignment.center, children: [
          IconButton(tooltip: 'Filtros avanzados', onPressed: _editFilters,
            isSelected: _filter.active, icon: const Icon(Icons.filter_alt_outlined),
            selectedIcon: const Icon(Icons.filter_alt)),
          PopupMenuButton<String>(tooltip: 'Filtros guardados', icon: const Icon(Icons.bookmark_outline),
            onSelected: (action) { if (action == 'save') _saveFilter(); if (action == 'load') _loadFilter(); },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'save', child: Text('Guardar filtro actual')),
              PopupMenuItem(value: 'load', child: Text('Abrir filtros guardados')),
            ]),
          PopupMenuButton<String>(tooltip: 'Ordenar partidas', icon: const Icon(Icons.sort),
            onSelected: (value) { setState(() => _sort = value); _startGameSearch(); }, itemBuilder: (_) => const [
              PopupMenuItem(value: 'original', child: Text('Orden original')),
              PopupMenuItem(value: 'white', child: Text('Blancas')),
              PopupMenuItem(value: 'black', child: Text('Negras')),
              PopupMenuItem(value: 'event', child: Text('Evento')),
              PopupMenuItem(value: 'site', child: Text('Lugar')),
              PopupMenuItem(value: 'round', child: Text('Ronda')),
              PopupMenuItem(value: 'eco', child: Text('ECO')),
              PopupMenuItem(value: 'whiteElo', child: Text('Elo blancas')),
              PopupMenuItem(value: 'blackElo', child: Text('Elo negras')),
              PopupMenuItem(value: 'date', child: Text('Fecha')),
              PopupMenuItem(value: 'result', child: Text('Resultado')),
            ]),
          IconButton(tooltip: _sortDescending ? 'Orden descendente; cambiar a ascendente' : 'Orden ascendente; cambiar a descendente',
            onPressed: () { setState(() => _sortDescending = !_sortDescending); _startGameSearch(); },
            icon: Icon(_sortDescending ? Icons.arrow_downward : Icons.arrow_upward)),
          if (_filter.active) TextButton(onPressed: () {
            setState(() => _filter = const GameFilter());
            _startGameSearch();
          }, child: const Text('Quitar filtros')),
        ]),
        if (_reviewProgress != null && !_selecting)
          ListTile(
            leading: const Icon(Icons.bookmark_outline),
            title: const Text('Continuar revisión'),
            subtitle: Text('${widget.database.games[_reviewProgress!.index].white} – ${widget.database.games[_reviewProgress!.index].black}'),
            onTap: () => _openReview(_reviewProgress!.index, initialFen: _reviewProgress!.fen),
          ),
        if (_selecting) Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('${_selected.length} seleccionadas')),
          TextButton(onPressed: _busy || _searching || _searchIncomplete ||
            (widget.positionFilter != null && _positionMatches == null) ? null :
            () => setState(() => _selected.addAll(games.where((item) =>
              _positionMatches == null || _positionMatches!.contains(item.$1)).map((item) => item.$1))),
            child: const Text('Seleccionar visibles')),
          IconButton(tooltip: 'Etiquetar selección', onPressed: _busy || _searching || _searchIncomplete || _selected.isEmpty ? null : () => _bulkAction('labels'),
            icon: const Icon(Icons.label_outline)),
          IconButton(tooltip: 'Copiar selección', onPressed: _busy || _searching || _searchIncomplete || _selected.isEmpty ? null : () => _bulkAction('copy'),
            icon: const Icon(Icons.copy_outlined)),
          IconButton(tooltip: 'Mover selección', onPressed: _busy || _searching || _searchIncomplete || _selected.isEmpty ? null : () => _bulkAction('move'),
            icon: const Icon(Icons.drive_file_move_outline)),
          IconButton(tooltip: 'Exportar selección', onPressed: _busy || _searching || _searchIncomplete || _selected.isEmpty ? null : () => _bulkAction('export'),
            icon: const Icon(Icons.file_upload_outlined)),
          IconButton(tooltip: 'Eliminar selección', onPressed: _busy || _searching || _searchIncomplete || _selected.isEmpty ? null : () => _bulkAction('delete'),
            icon: const Icon(Icons.delete_outline)),
          IconButton(tooltip: 'Cancelar selección', onPressed: _busy ? null : () => setState(() { _selecting = false; _selected.clear(); }),
            icon: const Icon(Icons.close)),
        ]),
        if (_busy) const LinearProgressIndicator(),
        if (_searching) Card(child: Column(children: [
          const Text('Buscando… Se muestran los resultados anteriores.'),
          LinearProgressIndicator(value: _searchProgress == 0 ? null : _searchProgress),
          TextButton(onPressed: _cancelGameSearch, child: const Text('Cancelar búsqueda')),
        ])),
        if (_searchIncomplete) Card(child: ListTile(
          title: const Text('Búsqueda incompleta; se muestran los resultados anteriores.'),
          trailing: TextButton(onPressed: _startGameSearch, child: const Text('Reintentar')),
        )),
        if (_partialWarning != null) Card(child: ListTile(
          title: Text(_partialWarning!),
          trailing: TextButton(onPressed: () async {
            try {
              final updated = await DatabaseStore().reloadDatabase(widget.database);
              if (mounted) widget.onDatabaseChanged(updated);
            } catch (_) {
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo recargar la base.')));
            }
          }, child: const Text('Recargar')),
        )),
        if (widget.positionFilter != null) ListTile(
          leading: const Icon(Icons.filter_alt_outlined),
          title: Text(_positionCancelled ? 'Búsqueda de posición cancelada' : 'Filtrando por la posición del tablero'),
          subtitle: const Text('Incluye variantes; ignora los contadores del FEN.'),
          trailing: IconButton(tooltip: 'Quitar filtro de posición', onPressed: widget.onClearPosition,
            icon: const Icon(Icons.close)),
        ),
          ])),
        ),
        Expanded(child: FutureBuilder<Map<String, Object>>(
          future: _positionResults,
          builder: (context, snapshot) {
            if (_positionResults != null && snapshot.connectionState != ConnectionState.done) {
              return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Buscando posición…'),
                Padding(padding: const EdgeInsets.all(16), child: LinearProgressIndicator(value: _positionProgress)),
                TextButton(onPressed: _cancelPositionSearch, child: const Text('Cancelar búsqueda')),
              ]));
            }
            if (_positionResults != null && snapshot.hasError) {
              return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('No se pudo buscar la posición.'),
                TextButton(onPressed: () => setState(_startPositionSearch), child: const Text('Reintentar')),
              ]));
            }
            final data = _positionResults == null ? null : snapshot.data;
            final indexes = data?['matches'] as List<int>?;
            final filtered = _filterPosition(games, data);
            final continuations = (data?['continuations'] as Map<String, int>?) ?? {};
            final results = (data?['results'] as Map<String, int>?) ?? {};
            final skipped = (data?['skipped'] as int?) ?? 0;
            return ListView.builder(
              itemCount: filtered.length + (data == null ? 0 : 1) + (filtered.isEmpty ? 1 : 0),
              itemBuilder: (context, index) {
                if (data != null && index == 0) {
                  final lines = continuations.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
                  return Card(child: Padding(padding: const EdgeInsets.all(16), child:
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${indexes!.length} partidas con esta posición', style: Theme.of(context).textTheme.titleMedium),
                      Text('Resultados de la posición: ${results['1-0']} blancas · ${results['0-1']} negras · ${results['1/2-1/2']} tablas · ${results['*']} sin resultado'),
                      if (lines.isNotEmpty) Text('Continuaciones: ${lines.map((e) => '${e.key} (${e.value})').join(' · ')}'),
                      if (skipped > 0) Text('$skipped partidas o ramas no se pudieron interpretar por completo.'),
                    ])));
                }
                final gameIndex = index - (data == null ? 0 : 1);
                if (filtered.isEmpty) return const Padding(padding: EdgeInsets.all(24),
                  child: Text('No hay partidas que coincidan con los filtros.'));
                final (originalIndex, game) = filtered[gameIndex];
                return ListTile(
                  selected: _selecting && _selected.contains(originalIndex),
                  leading: _selecting ? Checkbox(value: _selected.contains(originalIndex),
                    onChanged: _busy ? null : (value) => setState(() {
                      if (value == true) { _selected.add(originalIndex); } else { _selected.remove(originalIndex); }
                    })) : CircleAvatar(child: Text(game.result == '1/2-1/2' ? '½–½' : game.result,
                      semanticsLabel: game.result == '1/2-1/2' ? 'Tablas' : game.result)),
                  title: Text('${game.white} – ${game.black}'),
                  subtitle: Text(game.tags['CHADTags']?.isNotEmpty == true
                    ? '${game.event}\n${game.tags['CHADTags']}' : game.event),
                  trailing: _selecting ? null : PopupMenuButton<String>(
                    onSelected: (action) => _gameAction(action, game),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Editar')),
                      PopupMenuItem(value: 'delete', child: Text('Eliminar')),
                    ],
                  ),
                  onTap: _selecting ? (_busy ? null : () => setState(() {
                    if (!_selected.add(originalIndex)) _selected.remove(originalIndex);
                  })) : () => _openReview(originalIndex, initialFen: widget.positionFilter),
                );
              },
            );
          },
        )),
      ],
    ));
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
