import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../../services/repertoire_store.dart';
import '../board/game_editor.dart';
import 'game_review_screen.dart';

/// Edits a private repertoire copy; the source library game is not changed.
class RepertoireEditorScreen extends StatefulWidget {
  const RepertoireEditorScreen({required this.item, super.key});
  final RepertoireItem item;

  @override
  State<RepertoireEditorScreen> createState() => _RepertoireEditorScreenState();
}

class _RepertoireEditorScreenState extends State<RepertoireEditorScreen> {
  final _store = RepertoireStore();
  final _editor = GameEditorController();
  late String _pgn;
  bool _dirty = false;
  bool _saving = false;
  chess.Position? _position;

  @override
  void initState() {
    super.initState();
    _pgn = widget.item.raw;
    try {
      final game = chess.PgnGame.parsePgn(_pgn);
      _position = chess.PgnGame.startingPosition(game.headers);
    } catch (_) {
      _position = null;
    }
  }

  Future<void> _save() async {
    if (_saving || !_dirty) return;
    final pgn = _pgn;
    setState(() => _saving = true);
    try {
      await _store.updatePgn(widget.item.id, pgn);
      if (!mounted) return;
      setState(() { _dirty = _pgn != pgn; });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Repertorio guardado.')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No se pudo guardar. Vuelve a intentarlo antes de salir.')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool> _confirmExit() async {
    if (_saving) return false;
    if (!_dirty) return true;
    return await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Cambios sin guardar'),
      content: const Text('Si sales, perderás los cambios del repertorio.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Seguir editando')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Descartar')),
      ],
    )) == true;
  }

  @override
  Widget build(BuildContext context) => WillPopScope(
    onWillPop: _confirmExit,
    child: Scaffold(
      appBar: AppBar(title: const Text('Editar repertorio'), actions: [
        TextButton(onPressed: _dirty && !_saving ? _save : null,
          child: Text(_saving ? 'Guardando…' : 'Guardar')),
      ]),
      body: ListView(padding: const EdgeInsets.all(8), children: [
        Text(widget.item.side == 'white' ? 'Repertorio de blancas' : 'Repertorio de negras',
          style: Theme.of(context).textTheme.titleMedium),
        const Text('Vuelve a una posición y juega otra continuación para crear una variante.'),
        StockfishPanel(position: _position ?? chess.Chess.initial, available: _position != null,
          onUseLine: (fen, moves) {
            final added = _editor.addEngineLine(fen, moves);
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(added
              ? 'Línea incorporada. Guarda el repertorio para conservarla.'
              : 'No se pudo incorporar la línea en esta posición.')));
          },
          builder: (context, toggle, analysis, engineMove) => GameEditor(
            initialPgn: widget.item.raw, controller: _editor, onChanged: (_) {},
            onPositionChanged: (position) => setState(() => _position = position),
            onPgnChanged: (pgn) {
              setState(() { _pgn = pgn; _dirty = true; });
            },
            toolbarActions: [if (_position != null) toggle],
            analysis: _position == null ? null : analysis,
            engineMove: engineMove,
          )),
      ]),
    ),
  );
}
