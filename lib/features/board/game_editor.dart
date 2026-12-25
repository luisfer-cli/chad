import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../../models/board_annotations.dart';
import '../../services/position_search.dart';
import 'annotation_list.dart';
import 'chess_board.dart';

enum _BoardTool { move, arrow, square }

class _Node {
  _Node(this.position, this.pgn, {this.parent, this.san = '', this.ply = 0});
  final chess.Position position;
  final chess.PgnNode<chess.PgnNodeData> pgn;
  final _Node? parent;
  final String san;
  final int ply;
  final children = <_Node>[];
}

/// Allows a host to add a validated engine line without rebuilding the editor.
class GameEditorController {
  bool Function(String, List<String>)? _addLine;

  bool addEngineLine(String fen, List<String> uciMoves) => _addLine?.call(fen, uciMoves) ?? false;
}

/// Navigates the complete PGN tree and optionally adds legal continuations.
class GameEditor extends StatefulWidget {
  const GameEditor({required this.onChanged, this.initialPgn, this.initialFen, this.readOnly = false,
    this.onPositionChanged, this.onPgnChanged, this.controller, super.key});
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onPgnChanged;
  final GameEditorController? controller;
  final ValueChanged<chess.Position>? onPositionChanged;
  final String? initialPgn;
  final String? initialFen;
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
  _BoardTool _tool = _BoardTool.move;
  chess.CommentShapeColor _color = chess.CommentShapeColor.green;

  @override
  void initState() {
    super.initState();
    widget.controller?._addLine = _addEngineLine;
    try {
      final parsed = chess.PgnGame.parsePgn(widget.initialPgn ?? '');
      _game = chess.PgnGame(headers: parsed.headers, moves: parsed.moves,
        comments: List.of(parsed.comments));
      _root = _Node(chess.PgnGame.startingPosition(_game.headers), _game.moves);
      _loadChildren(_root);
    } catch (_) {
      final parsed = chess.PgnGame.parsePgn('');
      _game = chess.PgnGame(headers: parsed.headers, moves: parsed.moves, comments: []);
      _root = _Node(chess.Chess.initial, _game.moves);
      _invalid = true;
    }
    _current = _root;
    final fen = widget.initialFen;
    if (fen != null) {
      final pending = <_Node>[_root];
      while (pending.isNotEmpty) {
        final node = pending.removeLast();
        if (positionKey(node.position.fen) == positionKey(fen)) { _current = node; break; }
        pending.addAll(node.children.reversed);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onPositionChanged?.call(_current.position);
      });
    }
  }

  @override
  void didUpdateWidget(covariant GameEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._addLine = null;
      widget.controller?._addLine = _addEngineLine;
    }
  }

  @override
  void dispose() {
    widget.controller?._addLine = null;
    super.dispose();
  }

  bool _addEngineLine(String fen, List<String> moves) {
    if (widget.readOnly || _invalid || _current.position.fen != fen || moves.isEmpty) return false;
    var position = _current.position;
    final parsed = <(chess.Position, String)>[];
    try {
      for (final uci in moves) {
        final move = chess.NormalMove.fromUci(uci);
        if (!position.isLegal(move)) return false;
        final (next, san) = position.makeSan(move);
        parsed.add((next, san));
        position = next;
      }
    } catch (_) {
      return false;
    }
    var node = _current;
    var changed = false;
    setState(() {
      for (final (next, san) in parsed) {
        final matches = node.children.where((child) => child.san == san);
        if (matches.isNotEmpty) {
          node = matches.first;
        } else {
          final pgnNode = chess.PgnChildNode(chess.PgnNodeData(san: san));
          node.pgn.children.add(pgnNode);
          final child = _Node(next, pgnNode, parent: node, san: san, ply: node.ply + 1);
          node.children.add(child);
          node = child;
          changed = true;
        }
      }
    });
    if (changed) _notifyChanged();
    return true;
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

  Future<void> _openTree() async {
    final selected = await Navigator.of(context).push<_Node>(MaterialPageRoute(
      builder: (_) => _MoveTreeScreen(root: _root, current: _current, moveText: _moveText)));
    if (mounted && selected != null) _go(selected);
  }

  List<String> get _comments => _current.parent == null ? _game.comments :
      (_current.pgn as chess.PgnChildNode<chess.PgnNodeData>).data.comments ?? const [];

  void _notifyChanged() {
    final pgn = _game.makePgn();
    final separator = pgn.indexOf('\n\n');
    final moves = (separator < 0 ? pgn : pgn.substring(separator + 2)).trim()
        .replaceFirst(RegExp(r'\s*(1-0|0-1|1/2-1/2|\*)\s*$'), '');
    widget.onChanged(moves);
    widget.onPgnChanged?.call(pgn);
  }

  Future<void> _addComment() async {
    final comment = await showDialog<String>(context: context,
      builder: (_) => const _CommentDialog());
    if (!mounted || comment == null || comment.trim().isEmpty) return;
    final text = comment.trim().replaceAll('{', '').replaceAll('}', '');
    if (text.isEmpty) return;
    setState(() {
      if (_current.parent == null) {
        _game.comments.add(text);
      } else {
        final data = (_current.pgn as chess.PgnChildNode<chess.PgnNodeData>).data;
        data.comments = [...?data.comments, text];
      }
    });
    _notifyChanged();
  }

  Future<void> _editComment(int index) async {
    final original = _comments[index];
    final directives = RegExp(r'\[%[^\]]+\]').allMatches(original).map((m) => m.group(0)!).toList();
    final prose = original.replaceAll(RegExp(r'\[%[^\]]+\]'), '').trim();
    final comment = await showDialog<String>(context: context,
      builder: (_) => _CommentDialog(initialText: prose));
    if (!mounted || comment == null) return;
    final text = comment.trim().replaceAll('{', '').replaceAll('}', '');
    final replacement = [if (text.isNotEmpty) text, ...directives].join(' ');
    final updated = List<String>.of(_comments);
    if (replacement.isEmpty) { updated.removeAt(index); } else { updated[index] = replacement; }
    setState(() {
      if (_current.parent == null) {
        _game.comments..clear()..addAll(updated);
      } else {
        (_current.pgn as chess.PgnChildNode<chess.PgnNodeData>).data.comments = updated;
      }
    });
    _notifyChanged();
  }

  Future<void> _deleteBranch() async {
    final node = _current;
    final parent = node.parent;
    if (parent == null) return;
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Eliminar variante'),
      content: Text('Se eliminará ${_moveText(node)} y todas sus continuaciones. Guarda el repertorio para confirmar el cambio.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Eliminar')),
      ],
    ));
    if (!mounted || confirmed != true) return;
    setState(() {
      parent.children.remove(node);
      parent.pgn.children.remove(node.pgn);
      _current = parent;
      _selected = null;
    });
    widget.onPositionChanged?.call(parent.position);
    _notifyChanged();
  }

  void _promoteBranch() {
    final node = _current;
    final parent = node.parent;
    if (parent == null || parent.children.first == node) return;
    setState(() {
      parent.children.remove(node);
      parent.children.insert(0, node);
      final pgn = node.pgn as chess.PgnChildNode<chess.PgnNodeData>;
      parent.pgn.children.remove(pgn);
      parent.pgn.children.insert(0, pgn);
    });
    _notifyChanged();
  }

  void _toggleShape(chess.PgnCommentShape shape) {
    final updated = BoardAnnotations.toggle(_comments, shape);
    setState(() {
      if (_current.parent == null) {
        _game.comments..clear()..addAll(updated);
      } else {
        (_current.pgn as chess.PgnChildNode<chess.PgnNodeData>).data.comments = updated;
      }
      _selected = null;
    });
    _notifyChanged();
  }

  Future<void> _tap(int index) async {
    if (widget.readOnly || _invalid) return;
    if (_tool == _BoardTool.square) {
      final square = chess.Square(index);
      _toggleShape(chess.PgnCommentShape(color: _color, from: square, to: square));
      return;
    }
    if (_tool == _BoardTool.arrow) {
      if (_selected == null) {
        setState(() => _selected = index);
      } else if (_selected == index) {
        setState(() => _selected = null);
      } else {
        _toggleShape(chess.PgnCommentShape(color: _color,
          from: chess.Square(_selected!), to: chess.Square(index)));
      }
      return;
    }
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
        _notifyChanged();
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
    final shapes = BoardAnnotations.read(_comments);
    final legalTargets = <int>{};
    if (_selected != null && _tool == _BoardTool.move && !widget.readOnly && !_invalid) {
      for (var index = 0; index < 64; index++) {
        if (_current.position.isLegal(chess.NormalMove(from: chess.Square(_selected!), to: chess.Square(index)))) {
          legalTargets.add(index);
        }
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_invalid) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text(
        'No se pudo interpretar toda la partida. El tablero es de solo lectura para proteger el PGN original.')),
      Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (!widget.readOnly && !_invalid)
          for (final option in [(_BoardTool.move, 'Mover'), (_BoardTool.arrow, 'Flecha'), (_BoardTool.square, 'Casilla')])
            ChoiceChip(label: Text(option.$2), selected: _tool == option.$1,
              onSelected: (_) => setState(() { _tool = option.$1; _selected = null; })),
        IconButton(tooltip: 'Girar tablero', onPressed: () => setState(() => _flipped = !_flipped),
          icon: const Icon(Icons.rotate_90_degrees_ccw)),
      ]),
      if (!widget.readOnly && !_invalid) ...[
        if (_tool != _BoardTool.move) ...[
          DropdownButton<chess.CommentShapeColor>(value: _color,
            items: const [
              DropdownMenuItem(value: chess.CommentShapeColor.green, child: Text('Verde')),
              DropdownMenuItem(value: chess.CommentShapeColor.red, child: Text('Rojo')),
              DropdownMenuItem(value: chess.CommentShapeColor.yellow, child: Text('Amarillo')),
              DropdownMenuItem(value: chess.CommentShapeColor.blue, child: Text('Azul')),
            ], onChanged: (value) { if (value != null) setState(() => _color = value); }),
          Text(_tool == _BoardTool.arrow ? 'Toca el origen y después el destino de la flecha.' :
            'Toca una casilla para marcarla o quitar la marca.'),
        ],
      ],
      ChessBoard(position: _current.position, flipped: _flipped, selected: _selected,
        shapes: shapes, legalTargets: legalTargets,
        onSquare: widget.readOnly || _invalid ? null : _tap),
      if (shapes.isNotEmpty) AnnotationList(shapes: shapes,
        onRemove: widget.readOnly || _invalid ? null : _toggleShape),
      for (var i = 0; i < _comments.length; i++)
        if (_comments[i].replaceAll(RegExp(r'\[%[^\]]+\]'), '').trim().isNotEmpty)
          Row(children: [
            Expanded(child: Text(_comments[i].replaceAll(RegExp(r'\[%[^\]]+\]'), '').trim())),
            if (!widget.readOnly && !_invalid) IconButton(tooltip: 'Editar comentario',
              onPressed: () => _editComment(i), icon: const Icon(Icons.edit_outlined)),
          ]),
      if (!widget.readOnly && !_invalid) Align(alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(onPressed: _addComment, icon: const Icon(Icons.comment_outlined),
          label: const Text('Añadir comentario'))),
      Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        IconButton(tooltip: 'Anterior', onPressed: _current.parent == null ? null : () => _go(_current.parent!),
          icon: const Icon(Icons.chevron_left)),
        IconButton(tooltip: 'Siguiente', onPressed: _current.children.isEmpty ? null : () => _go(_current.children.first),
          icon: const Icon(Icons.chevron_right)),
        Text('${_current.position.turn == chess.Side.white ? 'Turno de blancas' : 'Turno de negras'} · ${_current.ply} medias jugadas'),
      ]),
      if (!widget.readOnly && !_invalid && _current.parent != null)
        Wrap(spacing: 8, children: [
          TextButton.icon(onPressed: _current.parent!.children.first == _current ? null : _promoteBranch,
            icon: const Icon(Icons.vertical_align_top), label: const Text('Hacer principal')),
          TextButton.icon(onPressed: _deleteBranch, icon: const Icon(Icons.delete_outline),
            label: const Text('Eliminar variante')),
        ]),
      Text('Recorrido', style: Theme.of(context).textTheme.titleMedium),
      if (_root.children.isNotEmpty) Align(alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(onPressed: _openTree, icon: const Icon(Icons.account_tree_outlined),
          label: const Text('Ver árbol completo'))),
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

class _MoveTreeScreen extends StatelessWidget {
  const _MoveTreeScreen({required this.root, required this.current, required this.moveText});
  final _Node root;
  final _Node current;
  final String Function(_Node) moveText;

  @override
  Widget build(BuildContext context) {
    final rows = <(_Node, int)>[];
    final pending = <(_Node, int)>[(root, 0)];
    while (pending.isNotEmpty) {
      final row = pending.removeLast();
      rows.add(row);
      for (final child in row.$1.children.reversed) {
        pending.add((child, row.$2 + 1));
      }
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Árbol de jugadas')),
      body: ListView.builder(itemCount: rows.length, itemBuilder: (context, index) {
        final (node, depth) = rows[index];
        return Padding(
          padding: EdgeInsetsDirectional.only(start: (depth.clamp(0, 4) * 16).toDouble()),
          child: ListTile(
            title: Text(node.parent == null ? 'Inicio' : moveText(node)),
            subtitle: depth > 4 ? Text('Nivel $depth') : null,
            selected: identical(node, current),
            trailing: identical(node, current) ? const Icon(Icons.check, semanticLabel: 'Posición actual') : null,
            onTap: () => Navigator.pop(context, node),
          ),
        );
      }),
    );
  }
}

class _CommentDialog extends StatefulWidget {
  const _CommentDialog({this.initialText = ''});
  final String initialText;

  @override
  State<_CommentDialog> createState() => _CommentDialogState();
}

class _CommentDialogState extends State<_CommentDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Comentario de la posición'),
    content: TextField(controller: _controller, autofocus: true, minLines: 2, maxLines: 5,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(labelText: 'Comentario')),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
      FilledButton(onPressed: () => Navigator.pop(context, _controller.text), child: Text(
        widget.initialText.isEmpty ? 'Añadir' : 'Guardar')),
    ],
  );
}
