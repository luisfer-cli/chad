import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../../models/pgn_database.dart';
import '../../services/database_store.dart';
import '../analysis/game_review_screen.dart';
import 'game_editor.dart';

class FreeBoardScreen extends StatefulWidget {
  const FreeBoardScreen({this.onSaved, this.onSearchPosition, super.key});
  final ValueChanged<PgnDatabase>? onSaved;
  final ValueChanged<String>? onSearchPosition;

  @override
  State<FreeBoardScreen> createState() => _FreeBoardScreenState();
}

class _FreeBoardScreenState extends State<FreeBoardScreen> {
  chess.Position _position = chess.Chess.initial;
  String _moves = '';
  int _editorVersion = 0;
  bool _dirty = false;
  bool _saving = false;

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
    setState(() { _editorVersion++; _position = chess.Chess.initial; _moves = ''; _dirty = false; });
  }

  Future<void> _saveGame() async {
    setState(() => _saving = true);
    try {
      final store = DatabaseStore();
      final recent = await store.recent();
      if (!mounted) return;
      final choice = await showDialog<String>(context: context, builder: (context) => SimpleDialog(
        title: const Text('Guardar en una base'),
        children: [
          for (final database in recent) SimpleDialogOption(
            onPressed: () => Navigator.pop(context, database.path),
            child: Text('${database.name} · ${database.games.length} partidas')),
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
        database = recent.firstWhere((item) => item.path == choice);
      }
      final today = DateTime.now().toIso8601String().substring(0, 10).replaceAll('-', '.');
      final savedMoves = _moves;
      final updated = await store.addGame(database, white: 'Blancas', black: 'Negras',
        event: 'Tablero libre', date: today, result: '*', moves: savedMoves);
      widget.onSaved?.call(updated);
      if (mounted) {
        if (_moves == savedMoves) setState(() => _dirty = false);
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
        onChanged: (moves) => setState(() { _moves = moves; _dirty = true; }),
        onPositionChanged: (position) => setState(() => _position = position),
        analysis: analysis,
        engineMove: engineMove,
        toolbarActions: [
          toggle,
          IconButton(tooltip: 'Nueva posición', onPressed: _saving ? null : _newBoard,
            icon: const Icon(Icons.restart_alt)),
          IconButton(tooltip: _saving ? 'Guardando…' : 'Guardar partida',
            onPressed: _moves.isEmpty || _saving ? null : _saveGame,
            icon: const Icon(Icons.save_outlined)),
          if (widget.onSearchPosition != null) IconButton(
            tooltip: 'Buscar posición en biblioteca',
            onPressed: () => widget.onSearchPosition!(_position.fen),
            icon: const Icon(Icons.search)),
        ],
      )))),
  ]);
}
