import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/pgn_database.dart';
import '../../models/board_import.dart';
import '../../services/database_store.dart';
import '../../services/profile_games_client.dart';
import '../analysis/game_review_screen.dart';
import '../analysis/opening_explorer_screen.dart';
import 'game_editor.dart';

enum _ImportSource { clipboard, lichess, chessCom }

class FreeBoardScreen extends StatefulWidget {
  const FreeBoardScreen({this.onSaved, this.onSearchPosition, this.createProfileClient, super.key});
  final ValueChanged<PgnDatabase>? onSaved;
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
    try {
      final store = DatabaseStore();
      final recent = await store.recentSummaries();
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
      PgnDatabase database;
      if (choice.isEmpty) {
        final controller = TextEditingController(text: 'Partida libre');
        final name = await showDialog<String>(context: context, builder: (context) => AlertDialog(
          title: const Text('Nueva base PGN'),
          content: TextField(controller: controller, decoration: const InputDecoration(labelText: 'Nombre de la base')),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Crear'))],
        ));
        controller.dispose();
        if (!mounted || name == null || name.trim().isEmpty) return;
        database = await store.createDatabase(name.trim());
      } else {
        database = await store.openRecent(recent.firstWhere((item) => item.path == choice));
        if (!mounted) return;
      }
      final today = DateTime.now().toIso8601String().substring(0, 10).replaceAll('-', '.');
      final savedMoves = _moves;
      final savedPgn = _importedPgn;
      final updated = savedPgn != null ? await store.appendPgn(database, savedPgn) :
        await store.addGame(database, white: 'Blancas', black: 'Negras',
          event: 'Tablero libre', date: today, result: '*', moves: savedMoves);
      widget.onSaved?.call(updated);
      if (mounted) {
        if (_moves == savedMoves && _importedPgn == savedPgn) setState(() => _dirty = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Partida guardada en ${updated.name}.')));
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No se pudo guardar la partida. Comprueba la base e inténtalo de nuevo.')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(8), children: [
    StockfishPanel(position: _position, builder: (context, toggle, analysis, engineMove) =>
      Card(margin: EdgeInsets.zero, child: Padding(padding: const EdgeInsets.all(8), child: GameEditor(
        key: ValueKey(_editorVersion),
        initialPgn: _initialPgn,
        onChanged: (moves) => setState(() { _moves = moves; _dirty = true; }),
        onPgnChanged: (pgn) { if (_initialPgn != null) setState(() => _importedPgn = pgn); },
        onPositionChanged: (position) => setState(() => _position = position),
        analysis: analysis,
        engineMove: engineMove,
        toolbarActions: [
          toggle,
          PopupMenuButton<_ImportSource>(
            tooltip: _importing ? 'Importando…' : 'Importar al tablero',
            enabled: !_saving && !_importing, icon: const Icon(Icons.file_download_outlined),
            onSelected: _import,
            itemBuilder: (_) => const [
              PopupMenuItem(value: _ImportSource.clipboard, child: Text('Portapapeles (PGN o FEN)')),
              PopupMenuItem(value: _ImportSource.lichess, child: Text('Última partida de Lichess')),
              PopupMenuItem(value: _ImportSource.chessCom, child: Text('Última partida de Chess.com')),
            ],
          ),
          IconButton(tooltip: 'Nueva posición', onPressed: _saving || _importing ? null : _newBoard,
            icon: const Icon(Icons.restart_alt)),
          IconButton(tooltip: _saving ? 'Guardando…' : 'Guardar partida',
            onPressed: (_moves.isEmpty && _importedPgn == null) || _saving || _importing ? null : _saveGame,
            icon: const Icon(Icons.save_outlined)),
          IconButton(tooltip: 'Explorador de aperturas',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => OpeningExplorerScreen(initialPosition: _position))),
            icon: const Icon(Icons.account_tree_outlined)),
          if (widget.onSearchPosition != null) IconButton(
            tooltip: 'Buscar posición en biblioteca',
            onPressed: () => widget.onSearchPosition!(_position.fen),
            icon: const Icon(Icons.search)),
        ],
      )))),
  ]);
}
