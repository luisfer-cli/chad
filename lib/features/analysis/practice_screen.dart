import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../../models/pgn_database.dart';
import '../board/chess_board.dart';

/// Replays the recorded main line, not a claim that other moves are bad.
class PracticeScreen extends StatefulWidget {
  const PracticeScreen({required this.game, this.initialSide = chess.Side.white, super.key});
  final PgnGame game;
  final chess.Side initialSide;
  @override
  State<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends State<PracticeScreen> {
  final _moves = <chess.Move>[];
  final _sans = <String>[];
  late chess.Position _initial;
  late chess.Position _position;
  chess.Side _side = chess.Side.white;
  int _index = 0;
  int? _selected;
  bool _hint = false;
  bool _invalid = false;
  String _message = 'Reproduce la línea principal de la partida.';

  @override
  void initState() {
    super.initState();
    _side = widget.initialSide;
    try {
      final parsed = chess.PgnGame.parsePgn(widget.game.raw);
      _initial = chess.PgnGame.startingPosition(parsed.headers);
      var position = _initial;
      for (final node in parsed.moves.mainline()) {
        final move = position.parseSan(node.san);
        if (move == null || !position.isLegal(move)) { _invalid = true; break; }
        _moves.add(move); _sans.add(node.san); position = position.play(move);
      }
    } catch (_) { _initial = chess.Chess.initial; _invalid = true; }
    _position = _initial;
    _advanceOpponent();
  }

  void _advanceOpponent() {
    while (_index < _moves.length && _position.turn != _side) {
      _position = _position.play(_moves[_index++]);
    }
  }

  void _restart(chess.Side side) {
    setState(() {
      _side = side; _position = _initial; _index = 0; _selected = null; _hint = false;
      _message = 'Reproduce la línea principal de la partida.';
      _advanceOpponent();
    });
  }

  Future<void> _tap(int index) async {
    if (_invalid || _index >= _moves.length) return;
    if (_selected == null) {
      if (_position.board.pieceAt(chess.Square(index))?.color == _side) setState(() => _selected = index);
      return;
    }
    var move = chess.NormalMove(from: chess.Square(_selected!), to: chess.Square(index));
    final piece = _position.board.pieceAt(move.from);
    if (piece?.role == chess.Role.pawn && (index ~/ 8 == 0 || index ~/ 8 == 7) &&
        _position.isLegal(move.withPromotion(chess.Role.queen))) {
      final role = await showDialog<chess.Role>(context: context, builder: (context) => SimpleDialog(
        title: const Text('Elegir promoción'), children: [
          for (final option in [(chess.Role.queen, 'Dama'), (chess.Role.rook, 'Torre'),
            (chess.Role.bishop, 'Alfil'), (chess.Role.knight, 'Caballo')])
            SimpleDialogOption(onPressed: () => Navigator.pop(context, option.$1), child: Text(option.$2)),
        ]));
      if (!mounted || role == null) return;
      move = move.withPromotion(role);
    }
    setState(() {
      if (_position.isLegal(move) && _position.normalizeMove(move) == _position.normalizeMove(_moves[_index])) {
        _position = _position.play(move); _index++; _advanceOpponent();
        _message = _index == _moves.length ? 'Línea completada.' : 'Correcto. Continúa con la siguiente jugada.';
        _hint = false;
      } else {
        _message = 'Esa no es la jugada registrada. Inténtalo de nuevo o pide una pista.';
      }
      _selected = null;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Practicar partida')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Text('${widget.game.white} – ${widget.game.black}', style: Theme.of(context).textTheme.titleLarge),
      const Text('Practica la línea principal; otras jugadas pueden ser igualmente buenas.'),
      Wrap(spacing: 8, children: [
        ChoiceChip(label: const Text('Blancas'), selected: _side == chess.Side.white,
          onSelected: (_) => _restart(chess.Side.white)),
        ChoiceChip(label: const Text('Negras'), selected: _side == chess.Side.black,
          onSelected: (_) => _restart(chess.Side.black)),
      ]),
      if (_invalid) const Text('La línea contiene jugadas que no se pudieron interpretar. No se puede practicar.'),
      if (!_invalid && _moves.isEmpty) const Text('La partida no contiene jugadas para practicar.'),
      ChessBoard(position: _position, flipped: _side == chess.Side.black, selected: _selected,
        onSquare: _invalid || _moves.isEmpty || _index >= _moves.length ? null : _tap),
      const SizedBox(height: 12),
      Semantics(liveRegion: true, child: Text(_message)),
      Text('Progreso: $_index / ${_moves.length} medias jugadas'),
      if (_hint && _index < _sans.length) Text('Pista: ${_sans[_index]}'),
      Wrap(spacing: 8, children: [
        OutlinedButton.icon(onPressed: _invalid || _index >= _moves.length ? null : () => setState(() => _hint = true),
          icon: const Icon(Icons.lightbulb_outline), label: const Text('Mostrar pista')),
        OutlinedButton.icon(onPressed: () => _restart(_side), icon: const Icon(Icons.restart_alt),
          label: const Text('Reiniciar')),
      ]),
    ]),
  );
}
