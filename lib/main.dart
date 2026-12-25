// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'features/analysis/game_review_screen.dart';
import 'features/board/free_board_screen.dart';
import 'features/library/create_game_screen.dart';
import 'features/settings/settings_screen.dart';
import 'models/pgn_database.dart';
import 'services/database_store.dart';

void main() => runApp(const ChadApp());

class ChadApp extends StatelessWidget {
  const ChadApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'CHAD',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF2D7652),
            brightness: Brightness.dark,
          ),
          useMaterial3: true,
        ),
        home: const ChadHomePage(),
      );
}

class ChadHomePage extends StatefulWidget {
  const ChadHomePage({super.key});

  @override
  State<ChadHomePage> createState() => _ChadHomePageState();
}

class _ChadHomePageState extends State<ChadHomePage> {
  final _store = DatabaseStore();
  final _tabs = <PgnDatabase>[];
  List<PgnDatabase> _recent = const [];
  int _selectedTab = 0;
  int _section = 0;
  bool _loading = true;
  String? _error;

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
      body: IndexedStack(index: _section, children: [
        hasDatabase ? _databaseWorkspace() : _libraryHome(),
        FreeBoardScreen(onSaved: (database) {
          final index = _tabs.indexWhere((tab) => tab.path == database.path);
          if (index >= 0) setState(() => _tabs[index] = database);
          _refreshRecent();
        }),
        const SettingsScreen(),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _section,
        onDestinationSelected: (index) => setState(() => _section = index),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.library_books_outlined),
              selectedIcon: Icon(Icons.library_books), label: 'Biblioteca'),
          NavigationDestination(icon: Icon(Icons.grid_4x4), label: 'Tablero'),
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
            const Text('Tus partidas, organizadas y listas para explorar.'),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _import,
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('Importar base PGN'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _createDatabase,
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('Crear base nueva'),
            ),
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
          database: database,
          onDatabaseChanged: (updated) => setState(() => _tabs[_selectedTab] = updated),
        )),
      ],
    );
  }
}

class GameListScreen extends StatefulWidget {
  const GameListScreen({required this.database, required this.onDatabaseChanged, super.key});
  final PgnDatabase database;
  final ValueChanged<PgnDatabase> onDatabaseChanged;

  @override
  State<GameListScreen> createState() => _GameListScreenState();
}

class _GameListScreenState extends State<GameListScreen> {
  String _query = '';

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
      return '${game.white} ${game.black} ${game.event} ${game.result}'
          .toLowerCase().contains(query);
    }).toList();
    return Column(
      children: [
        ListTile(
          title: Text(widget.database.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(tooltip: 'Combinar otra base', icon: const Icon(Icons.merge_type),
              onPressed: _mergeDatabase),
            IconButton(
            tooltip: 'Exportar PGN', icon: const Icon(Icons.ios_share),
            onPressed: () => DatabaseStore().exportDatabase(widget.database),
            ),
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
              prefixIcon: Icon(Icons.search), hintText: 'Buscar jugadores o evento'),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        Expanded(
          child: games.isEmpty
              ? const Center(child: Text('No hay partidas que coincidan.'))
              : ListView.builder(
                  itemCount: games.length,
                  itemBuilder: (context, index) {
                    final game = games[index];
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
                        builder: (_) => GameReviewScreen(game: game),
                      )),
                    );
                  },
                ),
        ),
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
