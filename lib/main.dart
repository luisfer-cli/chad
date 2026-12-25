// ignore: deprecated_member_use
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'features/analysis/game_review_screen.dart';
import 'features/analysis/repertoire_screen.dart';
import 'features/board/free_board_screen.dart';
import 'features/library/create_game_screen.dart';
import 'features/settings/settings_screen.dart';
import 'models/pgn_database.dart';
import 'services/database_store.dart';
import 'services/app_settings.dart';
import 'theme/app_theme.dart';
import 'services/position_search.dart';
import 'services/repertoire_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = AppSettings();
  try { await settings.load(); } catch (_) { /* Use defaults if local preferences are unavailable. */ }
  runApp(ChadApp(settings: settings));
}

class ChadApp extends StatefulWidget {
  const ChadApp({this.repertoireLoader, this.settings, super.key});
  final Future<List<RepertoireItem>> Function()? repertoireLoader;
  final AppSettings? settings;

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
      home: ChadHomePage(repertoireLoader: widget.repertoireLoader),
    )),
  );
}

class ChadHomePage extends StatefulWidget {
  const ChadHomePage({this.repertoireLoader, super.key});
  final Future<List<RepertoireItem>> Function()? repertoireLoader;

  @override
  State<ChadHomePage> createState() => _ChadHomePageState();
}

class _ChadHomePageState extends State<ChadHomePage> {
  final _store = DatabaseStore();
  final _tabs = <PgnDatabase>[];
  List<PgnDatabase> _recent = const [];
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
      final recent = await _store.recent();
      if (mounted) setState(() { _recent = recent; _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _error = '$error'; _loading = false; });
    }
  }

  void _open(PgnDatabase database) {
    final existing = _tabs.indexWhere((tab) => tab.path == database.path);
    setState(() {
      _selectedTab = existing < 0 ? _tabs.length : existing;
      if (existing < 0) _tabs.add(database);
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
    setState(() => _error = null);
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
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasDatabase = _tabs.isNotEmpty && _selectedTab < _tabs.length;
    final wide = MediaQuery.sizeOf(context).width >= 600;
    return Scaffold(
      appBar: AppBar(
        title: Text(_section == 1 ? 'Tablero' : 'CHAD'),
        actions: [
          if (_section == 0) IconButton(
            tooltip: 'Importar PGN',
            onPressed: _import,
            icon: const Icon(Icons.file_open_outlined),
          ),
        ],
      ),
      body: Row(children: [
        SizedBox(width: wide ? 80 : 0, child: wide ? LayoutBuilder(builder: (context, constraints) =>
          SingleChildScrollView(child: SizedBox(
          height: constraints.maxHeight < 360 ? 360 : constraints.maxHeight,
          child: NavigationRail(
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
        const SettingsScreen(),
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
                      subtitle: Text('${database.games.length} partidas'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _open(database),
                    ),
                  )),
          ],
        ),
      );

  Widget _databaseWorkspace() {
    final database = _tabs[_selectedTab];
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
        Expanded(child: GameListScreen(
          key: ValueKey(database.path),
          database: database,
          positionFilter: _positionFilter,
          onClearPosition: () => setState(() => _positionFilter = null),
          onDatabaseChanged: (updated) => setState(() => _tabs[_selectedTab] = updated),
        )),
      ],
    );
  }
}

class GameListScreen extends StatefulWidget {
  const GameListScreen({required this.database, required this.onDatabaseChanged,
    this.positionFilter, this.onClearPosition, super.key});
  final PgnDatabase database;
  final ValueChanged<PgnDatabase> onDatabaseChanged;
  final String? positionFilter;
  final VoidCallback? onClearPosition;

  @override
  State<GameListScreen> createState() => _GameListScreenState();
}

class _GameListScreenState extends State<GameListScreen> {
  String _query = '';
  Future<Map<String, Object>>? _positionResults;

  @override
  void initState() { super.initState(); _startPositionSearch(); }

  @override
  void didUpdateWidget(covariant GameListScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.positionFilter != widget.positionFilter || oldWidget.database != widget.database) {
      _startPositionSearch();
    }
  }

  void _startPositionSearch() {
    final fen = widget.positionFilter;
    _positionResults = fen == null ? null : compute(searchPosition,
      {'fen': fen, 'games': widget.database.games.map((game) => game.raw).toList()});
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
    final candidates = (await DatabaseStore().recent())
        .where((database) => database.path != widget.database.path).toList();
    if (!mounted || candidates.isEmpty) return;
    final source = await showDialog<PgnDatabase>(context: context, builder: (context) => SimpleDialog(
      title: const Text('Combinar desde'),
      children: candidates.map((database) => SimpleDialogOption(
        onPressed: () => Navigator.pop(context, database),
        child: Text('${database.name} · ${database.games.length} partidas'),
      )).toList(),
    ));
    if (source == null || !mounted) return;
    final updated = await DatabaseStore().merge(widget.database, source);
    widget.onDatabaseChanged(updated);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Base combinada: ${updated.games.length} partidas.')));
  }

  Future<void> _gameAction(String action, PgnGame game) async {
    final store = DatabaseStore();
    if (action == 'edit') {
      final data = await Navigator.of(context).push<Map<String, String>>(
        MaterialPageRoute(builder: (_) => CreateGameScreen(game: game)),
      );
      if (data == null || !mounted) return;
      final updated = await store.updateGame(widget.database, game,
        white: data['white']!, black: data['black']!, event: data['event']!,
        date: data['date']!, result: data['result']!, moves: data['moves']!);
      widget.onDatabaseChanged(updated);
      return;
    }
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Eliminar partida'),
      content: Text('¿Eliminar ${game.white} – ${game.black}?'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Eliminar'))],
    ));
    if (confirmed != true || !mounted) return;
    final updated = await store.removeGame(widget.database, game);
    widget.onDatabaseChanged(updated);
  }

  @override
  Widget build(BuildContext context) {
    final games = widget.database.games.where((game) {
      final query = _query.toLowerCase();
      return '${game.white} ${game.black} ${game.event} ${game.result} ${game.tags['Date'] ?? ''} ${game.tags['ECO'] ?? ''} ${game.tags['Opening'] ?? ''}'
          .toLowerCase().contains(query);
    }).toList();
    return Column(
      children: [
        ListTile(
          title: Text(widget.database.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(tooltip: 'Combinar otra base', icon: const Icon(Icons.merge_type),
              onPressed: _mergeDatabase),
            PopupMenuButton<String>(tooltip: 'Opciones de la base',
              onSelected: (action) {
                if (action == 'export') { DatabaseStore().exportDatabase(widget.database); }
                if (action == 'restore') { _restoreBackup(); }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'export', child: Text('Exportar PGN')),
                PopupMenuItem(value: 'restore', child: Text('Restaurar copia de seguridad')),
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
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search), hintText: 'Buscar en la biblioteca'),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        if (widget.positionFilter != null) ListTile(
          leading: const Icon(Icons.filter_alt_outlined),
          title: const Text('Filtrando por la posición del tablero'),
          subtitle: const Text('Incluye variantes; ignora los contadores del FEN.'),
          trailing: IconButton(tooltip: 'Quitar filtro de posición', onPressed: widget.onClearPosition,
            icon: const Icon(Icons.close)),
        ),
        Expanded(child: FutureBuilder<Map<String, Object>>(
          future: _positionResults,
          builder: (context, snapshot) {
            if (_positionResults != null && snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('No se pudo buscar la posición.'),
                TextButton(onPressed: () => setState(_startPositionSearch), child: const Text('Reintentar')),
              ]));
            }
            final data = _positionResults == null ? null : snapshot.data;
            final indexes = (data?['matches'] as List<int>?)?.toSet();
            final allowed = indexes == null ? null : indexes.map((i) => widget.database.games[i]).toSet();
            final filtered = allowed == null ? games : games.where(allowed.contains).toList();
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
                final game = filtered[gameIndex];
                return ListTile(
                  leading: CircleAvatar(child: Text(game.result)),
                  title: Text('${game.white} – ${game.black}'),
                  subtitle: Text(game.event),
                  trailing: PopupMenuButton<String>(
                    onSelected: (action) => _gameAction(action, game),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Editar')),
                      PopupMenuItem(value: 'delete', child: Text('Eliminar')),
                    ],
                  ),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => GameReviewScreen(game: game, initialFen: widget.positionFilter),
                  )),
                );
              },
            );
          },
        )),
      ],
    );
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
