import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../../models/repertoire_training.dart';
import '../../services/repertoire_store.dart';
import '../board/chess_board.dart';

class RepertoirePracticeScreen extends StatefulWidget {
  const RepertoirePracticeScreen({required this.item, super.key});
  final RepertoireItem item;

  @override
  State<RepertoirePracticeScreen> createState() => _RepertoirePracticeScreenState();
}

class _RepertoirePracticeScreenState extends State<RepertoirePracticeScreen> {
  final _store = RepertoireStore();
  RepertoireTraining? _training;
  int? _selected;
  List<String> _hint = [];
  bool _saving = false;
  bool _saved = false;
  String _message = 'Juega cualquier continuación registrada.';

  @override
  void initState() {
    super.initState();
    _restart();
  }

  void _restart() {
    try {
      _training = RepertoireTraining.fromPgn(widget.item.raw,
        widget.item.side == 'white' ? chess.Side.white : chess.Side.black);
      _message = _training!.complete
          ? 'No hay jugadas de este bando para practicar en esta línea.'
          : 'Juega cualquier continuación registrada.';
    } catch (_) {
      _training = null;
      _message = 'No se pudo interpretar el repertorio completo. Revísalo antes de practicar.';
    }
    _selected = null;
    _hint = [];
    _saved = false;
  }

  Future<void> _saveReview() async {
    final training = _training;
    if (training == null || !training.canGrade || _saving || _saved) return;
    setState(() { _saving = true; _message = 'Guardando resultado del repaso…'; });
    try {
      await _store.grade(widget.item.id, remembered: training.remembered);
      if (!mounted) return;
      setState(() {
        _saved = true;
        _message = training.remembered
            ? 'Línea completada sin errores ni pistas. Próximo repaso programado.'
            : 'Línea completada con errores o pistas. Repaso programado para mañana.';
      });
    } catch (_) {
      if (mounted) setState(() => _message = 'No se pudo guardar el repaso. Inténtalo de nuevo.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _tap(int index) async {
    final training = _training;
    if (training == null || training.complete) return;
    final position = training.current.position;
    if (_selected == null) {
      if (position.board.pieceAt(chess.Square(index))?.color == training.side) {
        setState(() => _selected = index);
      }
      return;
    }
    var move = chess.NormalMove(from: chess.Square(_selected!), to: chess.Square(index));
    final piece = position.board.pieceAt(move.from);
    if (piece?.role == chess.Role.pawn && (index ~/ 8 == 0 || index ~/ 8 == 7) &&
        position.isLegal(move.withPromotion(chess.Role.queen))) {
      final role = await showDialog<chess.Role>(context: context, builder: (context) => SimpleDialog(
        title: const Text('Elegir promoción'), children: [
          for (final option in [(chess.Role.queen, 'Dama'), (chess.Role.rook, 'Torre'),
            (chess.Role.bishop, 'Alfil'), (chess.Role.knight, 'Caballo')])
            SimpleDialogOption(onPressed: () => Navigator.pop(context, option.$1), child: Text(option.$2)),
        ]));
      if (!mounted || role == null) return;
      move = move.withPromotion(role);
    }
    final correct = training.play(move);
    setState(() {
      _selected = null;
      _hint = [];
      _message = correct ? 'Correcto. Continúa con la siguiente jugada.' :
          'La jugada no está registrada en esta posición. Inténtalo de nuevo.';
    });
    if (training.canGrade) await _saveReview();
  }

  @override
  Widget build(BuildContext context) {
    final training = _training;
    return Scaffold(
      appBar: AppBar(title: const Text('Practicar repertorio')),
      body: ListView(padding: const EdgeInsets.all(8), children: [
        Text(widget.item.side == 'white' ? 'Blancas' : 'Negras', style: Theme.of(context).textTheme.titleMedium),
        const Text('Se acepta cualquier continuación registrada. El rival elige entre sus respuestas guardadas.'),
        if (training != null) ...[
          ChessBoard(position: training.current.position, flipped: training.side == chess.Side.black,
            selected: _selected, onSquare: training.complete ? null : _tap),
          Text('Jugadas practicadas: ${training.userMoves} · Errores: ${training.mistakes} · Pistas: ${training.hints}'),
        ],
        Semantics(liveRegion: true, child: Text(_message)),
        if (_hint.isNotEmpty) Text('Continuaciones: ${_hint.join(', ')}'),
        Wrap(spacing: 8, children: [
          OutlinedButton.icon(onPressed: training == null || training.complete || _hint.isNotEmpty ? null :
            () => setState(() => _hint = training.hint()),
            icon: const Icon(Icons.lightbulb_outline), label: const Text('Mostrar pista')),
          if (training?.canGrade == true && !_saved && !_saving)
            OutlinedButton(onPressed: _saveReview, child: const Text('Reintentar guardar')),
          OutlinedButton.icon(onPressed: _saving || (training?.canGrade == true && !_saved) ? null :
            () => setState(_restart), icon: const Icon(Icons.restart_alt), label: const Text('Otra línea')),
        ]),
      ]),
    );
  }
}
