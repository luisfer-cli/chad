import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../analysis/game_review_screen.dart';
import 'chess_board.dart';
import '../../services/database_store.dart';

class FreeBoardScreen extends StatefulWidget {
  const FreeBoardScreen({super.key});

  @override
  State<FreeBoardScreen> createState() => _FreeBoardScreenState();
}

class _FreeBoardScreenState extends State<FreeBoardScreen> {
  chess.Position _position = chess.Chess.initial;
  int? _selected;
  bool _flipped = false;
  final _history = <String>[];
  final _positions = <chess.Position>[chess.Chess.initial];
  int _ply = 0;

  Future<void> _saveGame() async {
    final controller = TextEditingController(text: 'Partida libre');
    final name = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: const Text('Guardar partida'),
      content: TextField(controller: controller, decoration: const InputDecoration(labelText: 'Nombre de la base')),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Guardar'))],
    ));
    controller.dispose();
    if (name == null || name.trim().isEmpty || !mounted) return;
    try {
      final store = DatabaseStore();
      final database = await store.createDatabase(name.trim());
      final today = DateTime.now().toIso8601String().substring(0, 10).replaceAll('-', '.');
      await store.addGame(database, white: 'Blancas', black: 'Negras',
        event: 'Tablero libre', date: today, result: '*',
        moves: _history.asMap().entries.map((entry) =>
          '${entry.key ~/ 2 + 1}${entry.key.isEven ? '.' : '...'} ${entry.value}').join(' '));
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Partida guardada en ${database.name}.')));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo guardar: $error')));
    }
  }

  void _tap(int index) {
    setState(() {
      if (_selected == null) {
        final piece = _position.board.pieceAt(chess.Square(index));
        if (piece?.color == _position.turn) _selected = index;
        return;
      }
      final move = chess.NormalMove(from: chess.Square(_selected!), to: chess.Square(index));
      if (_position.isLegal(move)) {
        final (next, san) = _position.makeSan(move);
        if (_ply < _history.length) {
          _history.removeRange(_ply, _history.length);
          _positions.removeRange(_ply + 1, _positions.length);
        }
        _history.add(san);
        _positions.add(next);
        _ply++;
        _position = next;
        _selected = null;
      } else {
        final piece = _position.board.pieceAt(chess.Square(index));
        _selected = piece?.color == _position.turn ? index : null;
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(12), children: [
        ListTile(
          title: const Text('Espacio de análisis'),
          subtitle: Text('${_position.turn == chess.Side.white ? 'Juegan blancas' : 'Juegan negras'} · $_ply / ${_history.length} medias jugadas'),
          trailing: IconButton(tooltip: 'Girar', onPressed: () => setState(() => _flipped = !_flipped),
              icon: const Icon(Icons.rotate_90_degrees_ccw)),
        ),
        ChessBoard(position: _position, flipped: _flipped, selected: _selected, onSquare: _tap),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(tooltip: 'Posición inicial', onPressed: _ply == 0 ? null : () => setState(() { _ply = 0; _position = _positions[_ply]; _selected = null; }), icon: const Icon(Icons.first_page)),
          IconButton(tooltip: 'Jugada anterior', onPressed: _ply == 0 ? null : () => setState(() { _ply--; _position = _positions[_ply]; _selected = null; }), icon: const Icon(Icons.chevron_left)),
          Text('$_ply / ${_history.length}'),
          IconButton(tooltip: 'Jugada siguiente', onPressed: _ply == _history.length ? null : () => setState(() { _ply++; _position = _positions[_ply]; _selected = null; }), icon: const Icon(Icons.chevron_right)),
          IconButton(tooltip: 'Última jugada', onPressed: _ply == _history.length ? null : () => setState(() { _ply = _history.length; _position = _positions[_ply]; _selected = null; }), icon: const Icon(Icons.last_page)),
        ]),
        Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
          OutlinedButton.icon(onPressed: () => setState(() {
            _position = chess.Chess.initial; _selected = null; _history.clear();
            _positions..clear()..add(chess.Chess.initial); _ply = 0;
          }), icon: const Icon(Icons.restart_alt), label: const Text('Nueva posición')),
          OutlinedButton.icon(onPressed: _history.isEmpty ? null : _saveGame,
            icon: const Icon(Icons.save_outlined), label: const Text('Guardar partida')),

        ]),
        const SizedBox(height: 16),
        StockfishPanel(key: ValueKey(_position.fen), position: _position),
        if (_history.isNotEmpty) Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(spacing: 4, children: [
            for (final entry in _history.asMap().entries)
              ActionChip(label: Text('${entry.key ~/ 2 + 1}${entry.key.isEven ? '.' : '...'} ${entry.value}'),
                onPressed: () => setState(() { _ply = entry.key + 1; _position = _positions[_ply]; _selected = null; })),
          ]),
        ),
      ]);
}
