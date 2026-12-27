import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/pgn_database.dart';
import '../../models/board_import.dart';
import '../../services/database_store.dart';
import '../../services/profile_games_client.dart';
import '../../services/sqlite_game_archive.dart';
import '../library/workspace_controls.dart';
import '../analysis/game_review_screen.dart';
import '../analysis/opening_explorer_screen.dart';
import 'game_editor.dart';

enum _ImportSource { clipboard, lichess, chessCom }

class FreeBoardScreen extends StatefulWidget {
  const FreeBoardScreen({this.onWorkspaceSaved, this.onSearchPosition, this.createProfileClient, super.key});
  final ValueChanged<RecentDatabase>? onWorkspaceSaved;
  final ValueChanged<String>? onSearchPosition;
  final ProfileGamesClient Function()? createProfileClient;

  @override
  State<FreeBoardScreen> createState() => _FreeBoardScreenState();
}

class _FreeBoardScreenState extends State<FreeBoardScreen> {
  chess.Position _position = chess.Chess.initial;
  String _moves = '';
  String? _initialPgn;
  String? _importedPgn;
  int _editorVersion = 0;
  bool _dirty = false;
  bool _saving = false;
  bool _importing = false;

  Future<void> _newBoard() async {
    if (_dirty) {
      final discard = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('¿Descartar el análisis?'),
        content: const Text('Hay jugadas o marcas que aún no has guardado.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Seguir editando')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Descartar')),
        ],
      ));
      if (discard != true || !mounted) return;
    }
    setState(() {
      _editorVersion++; _position = chess.Chess.initial; _moves = '';
      _initialPgn = null; _importedPgn = null; _dirty = false;
    });
  }

  Future<void> _import(_ImportSource source) async {
    if (_importing || _saving) return;
    setState(() => _importing = true);
    ProfileGamesClient? client;
    try {
      String? text;
      if (source == _ImportSource.clipboard) {
        text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
        if (text == null || text.trim().isEmpty) throw const FormatException('El portapapeles está vacío.');
      } else {
        final prefs = await SharedPreferences.getInstance();
        final key = source == _ImportSource.lichess ? 'profile_lichess_username' : 'profile_chesscom_username';
        final username = prefs.getString(key)?.trim() ?? '';
        if (username.isEmpty) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Configura primero el usuario correspondiente en Perfil.')));
          return;
        }
        client = widget.createProfileClient?.call() ?? ProfileGamesClient();
        text = source == _ImportSource.lichess
          ? await client.lichess(username, latestOnly: true)
          : await client.latestChessCom(username);
        if (text == null || text.trim().isEmpty) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('No se encontraron partidas públicas para ese usuario.')));
          return;
        }
      }
      late final BoardImport imported;
      try {
        imported = BoardImport.parse(text);
      } catch (_) {
        throw const FormatException('Partida o posición no válida.');
      }
      if (!mounted) return;
      if (_dirty) {
        final discard = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
          title: const Text('¿Reemplazar el análisis?'),
          content: const Text('Hay jugadas o marcas sin guardar. La importación reemplazará el tablero actual.'),
          actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Reemplazar'))],
        ));
        if (!mounted || discard != true) return;
      }
      setState(() {
        _editorVersion++; _initialPgn = imported.pgn; _importedPgn = imported.pgn;
        _position = imported.position; _moves = ''; _dirty = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Partida importada al tablero.')));
    } on ProfileDownloadException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(switch (error.failure) {
        ProfileDownloadFailure.notFound => 'No se encontró el usuario configurado.',
        ProfileDownloadFailure.rateLimited => 'Demasiadas solicitudes. Inténtalo más tarde.',
        ProfileDownloadFailure.invalidUser => 'El usuario configurado en Perfil no es válido.',
        _ => 'No se pudo descargar la partida. Inténtalo de nuevo.',
      })));
    } on FormatException {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No se pudo importar. Usa una sola partida PGN válida o una posición FEN.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No se pudo importar. Comprueba la conexión y vuelve a intentarlo.')));
    } finally {
      client?.close();
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _saveGame() async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final store = DatabaseStore();
      final recent = await store.workspaceCatalog();
      if (!mounted) return;
      final choice = await showDialog<String>(context: context, builder: (context) => SimpleDialog(
        title: const Text('Guardar en una base'),
        children: [
          for (final database in recent) SimpleDialogOption(
            onPressed: () => Navigator.pop(context, database.path),
            child: Text(database.gameCount == null ? database.name :
              '${database.name} · ${database.gameCount} partidas')),
          SimpleDialogOption(onPressed: () => Navigator.pop(context, ''),
            child: const Text('Crear una base nueva')),
        ],
      ));
      if (!mounted || choice == null) return;
      final today = DateTime.now().toIso8601String().substring(0, 10).replaceAll('-', '.');
      final savedMoves = _moves;
      final savedPgn = _importedPgn;
      final raw = savedPgn ?? DatabaseStore.editedGamePgn(const PgnGame(tags: {}, moves: '', raw: ''),
        white: 'Blancas', black: 'Negras', event: 'Tablero libre', date: today, result: '*', moves: savedMoves);
      final games = PgnGame.parseAll(raw);
      if (games.length != 1) throw const FormatException('Se esperaba una partida.');
      final RecentDatabase database;
      if (choice.isEmpty) {
        final name = await showDialog<String>(context: context,
          builder: (_) => const WorkspaceNameDialog(title: 'Nueva base', initial: 'Partida libre'));
        if (!mounted || name == null) return;
        database = await store.newWorkspace(name, games: games);
      } else {
        database = recent.firstWhere((item) => item.path == choice);
        final archive = store.openArchive(database);
        try { await archive.addGames(games); } finally { await archive.close(); }
      }
      if (mounted) {
        widget.onWorkspaceSaved?.call(database);
        if (_moves == savedMoves && _importedPgn == savedPgn) setState(() => _dirty = false);
        messenger.showSnackBar(SnackBar(content: Text('Partida guardada en ${database.name}.')));
      }
    } catch (_) {
      if (mounted) messenger.showSnackBar(const SnackBar(
        content: Text('No se pudo guardar la partida. Comprueba la base e inténtalo de nuevo.')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, viewport) =>
    ListView(padding: EdgeInsets.zero, children: [
    StockfishPanel(position: _position, builder: (context, toggle, analysis, engineMove) =>
      Card(margin: EdgeInsets.zero, child: Padding(padding: const EdgeInsets.all(8), child: GameEditor(
        key: ValueKey(_editorVersion),
        initialPgn: _initialPgn,
        viewportHeight: viewport.hasBoundedHeight ? viewport.maxHeight - 16 : null,
        onChanged: (moves) => setState(() { _moves = moves; _dirty = true; }),
        onPgnChanged: (pgn) { if (_initialPgn != null) setState(() => _importedPgn = pgn); },
        onPositionChanged: (position) => setState(() => _position = position),
        analysis: analysis,
        engineMove: engineMove,
        toolbarActions: [
          toggle,
          IconButton(tooltip: _saving ? 'Guardando…' : 'Guardar partida',
            onPressed: (_moves.isEmpty && _importedPgn == null) || _saving || _importing ? null : _saveGame,
            icon: const ExcludeSemantics(child: Icon(Icons.save_outlined))),
          PopupMenuButton<_ImportSource>(
            tooltip: _importing ? 'Importando…' : 'Importar al tablero',
            enabled: !_saving && !_importing,
            icon: const ExcludeSemantics(child: Icon(Icons.file_open_outlined)),
            onSelected: _import,
            itemBuilder: (_) => const [
              PopupMenuItem(value: _ImportSource.clipboard, child: Text('Portapapeles (PGN o FEN)')),
              PopupMenuItem(value: _ImportSource.lichess, child: Text('Última partida de Lichess')),
              PopupMenuItem(value: _ImportSource.chessCom, child: Text('Última partida de Chess.com')),
            ],
          ),
          IconButton(tooltip: 'Referencia de aperturas',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => OpeningExplorerScreen(initialPosition: _position))),
            icon: const ExcludeSemantics(child: Icon(Icons.account_tree_outlined))),
          if (widget.onSearchPosition != null) IconButton(
            tooltip: 'Buscar posición en biblioteca',
            onPressed: () => widget.onSearchPosition!(_position.fen),
            icon: const ExcludeSemantics(child: Icon(Icons.search))),
          IconButton(tooltip: 'Nueva posición', onPressed: _saving || _importing ? null : _newBoard,
            icon: const ExcludeSemantics(child: Icon(Icons.restart_alt))),
        ],
      )))),
  ]));
}
