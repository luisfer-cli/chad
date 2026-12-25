import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import 'chess_board.dart';

class _Node {
  _Node(this.position, this.pgn, {this.parent, this.san = '', this.ply = 0});
  final chess.Position position;
  final chess.PgnNode<chess.PgnNodeData> pgn;
  final _Node? parent;
  final String san;
  final int ply;
  final children = <_Node>[];
}

/// Navigates the complete PGN tree and optionally adds legal continuations.
class GameEditor extends StatefulWidget {
  const GameEditor({required this.onChanged, this.initialPgn, this.readOnly = false,
    this.onPositionChanged, super.key});
  final ValueChanged<String> onChanged;
  final ValueChanged<chess.Position>? onPositionChanged;
  final String? initialPgn;
  final bool readOnly;

  @override
  State<GameEditor> createState() => _GameEditorState();
}

class _GameEditorState extends State<GameEditor> {
  late chess.PgnGame<chess.PgnNodeData> _game;
  late _Node _root;
  late _Node _current;
  int? _selected;
  bool _flipped = false;
  bool _invalid = false;

  @override
  void initState() {
    super.initState();
    try {
      _game = chess.PgnGame.parsePgn(widget.initialPgn ?? '');
      _root = _Node(chess.PgnGame.startingPosition(_game.headers), _game.moves);
      _loadChildren(_root);
    } catch (_) {
      _game = chess.PgnGame.parsePgn('');
      _root = _Node(chess.Chess.initial, _game.moves);
      _invalid = true;
    }
    _current = _root;
  }

  void _loadChildren(_Node parent) {
    for (final child in parent.pgn.children) {
      final move = parent.position.parseSan(child.data.san);
      if (move == null || !parent.position.isLegal(move)) {
        _invalid = true;
        continue;
      }
      final node = _Node(parent.position.play(move), child, parent: parent,
        san: child.data.san, ply: parent.ply + 1);
      parent.children.add(node);
      _loadChildren(node);
    }
  }

  String _moveText(_Node node) {
    // FEN positions may start with black to move or at a later move number.
    final fenParts = node.parent!.position.fen.split(' ');
    final number = fenParts.length > 5 ? fenParts[5] : '${(node.ply + 1) ~/ 2}';
    return '$number${node.parent!.position.turn == chess.Side.white ? '.' : '...'} ${node.san}';
  }

  void _go(_Node node) {
    setState(() { _current = node; _selected = null; });
    widget.onPositionChanged?.call(node.position);
  }

  Future<void> _tap(int index) async {
    if (widget.readOnly || _invalid) return;
    final position = _current.position;
    if (_selected == null) {
      if (position.board.pieceAt(chess.Square(index))?.color == position.turn) {
        setState(() => _selected = index);
      }
      return;
    }
    var move = chess.NormalMove(from: chess.Square(_selected!), to: chess.Square(index));
    final piece = position.board.pieceAt(chess.Square(_selected!));
    final isPromotion = piece?.role == chess.Role.pawn && (index ~/ 8 == 0 || index ~/ 8 == 7);
    if (isPromotion && position.isLegal(move.withPromotion(chess.Role.queen))) {
      final role = await showDialog<chess.Role>(context: context, builder: (context) => SimpleDialog(
        title: const Text('Elegir promoción'),
        children: [
          for (final option in [(chess.Role.queen, 'Dama'), (chess.Role.rook, 'Torre'),
            (chess.Role.bishop, 'Alfil'), (chess.Role.knight, 'Caballo')])
            SimpleDialogOption(onPressed: () => Navigator.pop(context, option.$1), child: Text(option.$2)),
        ],
      ));
      if (!mounted || role == null) return;
      move = move.withPromotion(role);
    }
    if (position.isLegal(move)) {
      final (next, san) = position.makeSan(move);
      final existing = _current.children.where((node) => node.san == san);
      if (existing.isNotEmpty) {
        _go(existing.first);
      } else {
        final pgnNode = chess.PgnChildNode(chess.PgnNodeData(san: san));
        _current.pgn.children.add(pgnNode);
        final node = _Node(next, pgnNode, parent: _current, san: san, ply: _current.ply + 1);
        _current.children.add(node);
        _go(node);
        final pgn = _game.makePgn();
        final moves = pgn.substring(pgn.indexOf('\n\n') + 2).trim()
            .replaceFirst(RegExp(r'\s*(1-0|0-1|1/2-1/2|\*)\s*$'), '');
        widget.onChanged(moves);
      }
    } else {
      setState(() => _selected = position.board.pieceAt(chess.Square(index))?.color == position.turn ? index : null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final path = <_Node>[];
    for (var node = _current; node.parent != null; node = node.parent!) {
      path.insert(0, node);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(_current.position.turn == chess.Side.white ? 'Turno de blancas' : 'Turno de negras',
          style: Theme.of(context).textTheme.titleMedium)),
        IconButton(tooltip: 'Girar tablero', onPressed: () => setState(() => _flipped = !_flipped),
          icon: const Icon(Icons.rotate_90_degrees_ccw)),
      ]),
      if (_invalid) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text(
        'No se pudo interpretar toda la partida. El tablero es de solo lectura para proteger el PGN original.')),
      ChessBoard(position: _current.position, flipped: _flipped, selected: _selected,
        onSquare: widget.readOnly || _invalid ? null : _tap),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        OutlinedButton.icon(onPressed: _current.parent == null ? null : () => _go(_current.parent!),
          icon: const Icon(Icons.chevron_left), label: const Text('Anterior')),
        OutlinedButton.icon(onPressed: _current.children.isEmpty ? null : () => _go(_current.children.first),
          icon: const Icon(Icons.chevron_right), label: const Text('Siguiente')),
        Text('${_current.ply} medias jugadas'),
      ]),
      const SizedBox(height: 12),
      Text('Recorrido', style: Theme.of(context).textTheme.titleMedium),
      if (!widget.readOnly) const Text('Vuelve a una posición y juega otra pieza para crear una variante.'),
      Wrap(spacing: 4, children: [
        ActionChip(label: const Text('Inicio'), onPressed: () => _go(_root)),
        for (final node in path) ActionChip(label: Text(_moveText(node)), onPressed: () => _go(node)),
      ]),
      if (_current.children.isNotEmpty) ...[
        Text('Continuaciones', style: Theme.of(context).textTheme.titleMedium),
        Wrap(spacing: 4, children: [
          for (final node in _current.children) ActionChip(label: Text(_moveText(node)), onPressed: () => _go(node)),
        ]),
      ],
    ]);
  }
}
