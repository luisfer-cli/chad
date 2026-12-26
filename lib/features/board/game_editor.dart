import 'dart:math' as math;

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../models/board_annotations.dart';
import '../../services/position_search.dart';
import 'annotation_list.dart';
import 'chess_board.dart';

enum _BoardTool { move, arrow, square }

class _EditorSnapshot {
  const _EditorSnapshot(this.pgn, this.path);
  final String pgn;
  final List<int> path;
}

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
    this.onPositionChanged, this.onPgnChanged, this.controller,
    this.toolbarActions = const [], this.analysis, this.engineMove, super.key});
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onPgnChanged;
  final GameEditorController? controller;
  final ValueChanged<chess.Position>? onPositionChanged;
  final String? initialPgn;
  final String? initialFen;
  final bool readOnly;
  final List<Widget> toolbarActions;
  final Widget? analysis;
  final String? engineMove;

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
  final List<_EditorSnapshot> _history = [];
  int _historyIndex = 0;
  int _treeRevision = 0;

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
    _history.add(_snapshot());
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
    return '$number${node.parent!.position.turn == chess.Side.white ? '.' : '...'} ${node.san}${_rating(node)}';
  }

  static const _ratings = <int, String>{1: '!', 2: '?', 3: '!!', 4: '??', 5: '!?', 6: '?!'};

  String _rating(_Node node) {
    final nags = (node.pgn as chess.PgnChildNode<chess.PgnNodeData>).data.nags ?? const <int>[];
    return nags.where(_ratings.containsKey).map((nag) => _ratings[nag]!).join();
  }

  void _setRating(int rating) {
    if (_current.parent == null || widget.readOnly || _invalid) return;
    final data = (_current.pgn as chess.PgnChildNode<chess.PgnNodeData>).data;
    setState(() {
      data.nags = [...?data.nags?.where((nag) => !_ratings.containsKey(nag)), if (rating != 0) rating];
    });
    _notifyChanged();
  }

  Future<void> _showComments() async {
    final comments = <(int, String)>[];
    for (var i = 0; i < _comments.length; i++) {
      final text = _comments[i].replaceAll(RegExp(r'\[%[^\]]+\]'), '').trim();
      if (text.isNotEmpty) comments.add((i, text));
    }
    if (comments.isEmpty) return;
    final edit = await showDialog<int>(context: context, builder: (context) => AlertDialog(
      title: const Text('Comentarios'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final (index, text) in comments) ListTile(
          title: Text(text),
          trailing: widget.readOnly || _invalid ? null : IconButton(
            tooltip: 'Editar comentario', icon: const Icon(Icons.edit_outlined),
            onPressed: () => Navigator.pop(context, index)),
        ),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar'))],
    ));
    if (mounted && edit != null) await _editComment(edit);
  }

  List<int> _currentPath() {
    final path = <int>[];
    for (var node = _current; node.parent != null; node = node.parent!) {
      path.insert(0, node.parent!.children.indexOf(node));
    }
    return path;
  }

  _EditorSnapshot _snapshot() => _EditorSnapshot(_game.makePgn(), _currentPath());

  void _go(_Node node) {
    setState(() { _current = node; _selected = null; });
    if (_history.isNotEmpty) {
      _history[_historyIndex] = _EditorSnapshot(_history[_historyIndex].pgn, _currentPath());
    }
    widget.onPositionChanged?.call(node.position);
  }

  void _restoreHistory(int index) {
    final snapshot = _history[index];
    final parsed = chess.PgnGame.parsePgn(snapshot.pgn);
    final game = chess.PgnGame(headers: parsed.headers, moves: parsed.moves, comments: List.of(parsed.comments));
    setState(() {
      _game = game;
      _root = _Node(chess.PgnGame.startingPosition(game.headers), game.moves);
      _loadChildren(_root);
      _current = _root;
      for (final childIndex in snapshot.path) {
        if (childIndex < 0 || childIndex >= _current.children.length) break;
        _current = _current.children[childIndex];
      }
      _selected = null;
      _historyIndex = index;
      _treeRevision++;
    });
    widget.onPositionChanged?.call(_current.position);
    _publishChanged();
  }

  List<String> get _comments => _current.parent == null ? _game.comments :
      (_current.pgn as chess.PgnChildNode<chess.PgnNodeData>).data.comments ?? const [];

  void _notifyChanged() {
    final snapshot = _snapshot();
    if (_history[_historyIndex].pgn != snapshot.pgn) {
      _history.removeRange(_historyIndex + 1, _history.length);
      _history.add(snapshot);
      if (_history.length > 100) _history.removeAt(0);
      _historyIndex = _history.length - 1;
      setState(() => _treeRevision++);
    }
    _publishChanged();
  }

  void _publishChanged() {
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

  Future<void> _deleteBranch(_Node node) async {
    final parent = node.parent;
    if (parent == null) return;
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Eliminar variante'),
      content: Text('Se eliminará ${_moveText(node)} y todas sus continuaciones.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Eliminar')),
      ],
    ));
    if (!mounted || confirmed != true) return;
    var containsCurrent = false;
    for (_Node? cursor = _current; cursor != null; cursor = cursor.parent) {
      if (identical(cursor, node)) { containsCurrent = true; break; }
    }
    setState(() {
      parent.children.remove(node);
      parent.pgn.children.remove(node.pgn);
      if (containsCurrent) _current = parent;
      _selected = null;
    });
    if (containsCurrent) widget.onPositionChanged?.call(parent.position);
    _notifyChanged();
  }

  void _promoteBranch(_Node node) {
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

  Future<void> _moveActions(_Node node) async {
    final action = await showModalBottomSheet<String>(context: context, builder: (context) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(title: Text(_moveText(node))),
        if (node.parent!.children.first != node)
          ListTile(leading: const Icon(Icons.vertical_align_top), title: const Text('Hacer principal'),
            onTap: () => Navigator.pop(context, 'promote')),
        ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Eliminar variante'),
          onTap: () => Navigator.pop(context, 'delete')),
      ]),
    ));
    if (!mounted) return;
    if (action == 'promote') _promoteBranch(node);
    if (action == 'delete') await _deleteBranch(node);
  }

  void _goLast() {
    var node = _current;
    while (node.children.isNotEmpty) {
      node = node.children.first;
    }
    _go(node);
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
    final shapes = BoardAnnotations.read(_comments);
    final legalTargets = <int>{};
    if (_selected != null && _tool == _BoardTool.move && !widget.readOnly && !_invalid) {
      for (var index = 0; index < 64; index++) {
        if (_current.position.isLegal(chess.NormalMove(from: chess.Square(_selected!), to: chess.Square(index)))) {
          legalTargets.add(index);
        }
      }
    }
    final toolbar = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (!widget.readOnly && !_invalid) ...[
          IconButton(tooltip: 'Deshacer', onPressed: _historyIndex > 0 ? () => _restoreHistory(_historyIndex - 1) : null,
            icon: const Icon(Icons.undo)),
          IconButton(tooltip: 'Rehacer', onPressed: _historyIndex + 1 < _history.length ? () => _restoreHistory(_historyIndex + 1) : null,
            icon: const Icon(Icons.redo)),
        ],
        if (!widget.readOnly && !_invalid) ...[
          IconButton(tooltip: 'Añadir comentario', onPressed: _addComment,
            icon: const Icon(Icons.add_comment_outlined)),
          PopupMenuButton<int>(
            tooltip: 'Calificar jugada', enabled: _current.parent != null,
            icon: const Icon(Icons.grade_outlined), onSelected: _setRating,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 3, child: Text('!!  Brillante')),
              PopupMenuItem(value: 1, child: Text('!  Buena')),
              PopupMenuItem(value: 5, child: Text('!?  Interesante')),
              PopupMenuItem(value: 6, child: Text('?!  Dudosa')),
              PopupMenuItem(value: 2, child: Text('?  Error')),
              PopupMenuItem(value: 4, child: Text('??  Error grave')),
              PopupMenuItem(value: 0, child: Text('Quitar calificación')),
            ],
          ),
        ],
        IconButton(tooltip: 'Ver comentarios',
          onPressed: _comments.any((comment) => comment.replaceAll(RegExp(r'\[%[^\]]+\]'), '').trim().isNotEmpty)
            ? _showComments : null,
          icon: const Icon(Icons.comment)),
        ...widget.toolbarActions,
      ]),
    ]);
    chess.NormalMove? engineMove;
    if (widget.engineMove != null) {
      try {
        final move = chess.NormalMove.fromUci(widget.engineMove!);
        if (_current.position.isLegal(move)) engineMove = move;
      } catch (_) { /* Ignore invalid or stale engine output. */ }
    }
    final suggestedMove = engineMove;
    final details = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.analysis != null) widget.analysis!,
      if (shapes.isNotEmpty) AnnotationList(shapes: shapes,
        onRemove: widget.readOnly || _invalid ? null : _toggleShape),

      const SizedBox(height: 8),
      Card(key: const ValueKey('move-tree-panel'), clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(constraints: BoxConstraints(maxHeight: math.min(MediaQuery.sizeOf(context).height * .35, 320)),
          child: _MoveTreePanel(root: _root, current: _current, revision: _treeRevision,
            moveText: _moveText, onSelect: _go,
            onActions: widget.readOnly || _invalid ? null : _moveActions))),
      if (!widget.readOnly && !_invalid && _current.parent != null)
        Align(alignment: AlignmentDirectional.centerStart, child: IconButton(
          tooltip: 'Opciones de la jugada', onPressed: () => _moveActions(_current),
          icon: const Icon(Icons.more_horiz))),
    ]);
    return LayoutBuilder(builder: (context, constraints) {
      final window = MediaQuery.sizeOf(context);
      final padding = MediaQuery.paddingOf(context);
      // A large portrait window is still better served by a full-width board.
      // Split only when this editor has enough horizontal room relative to height.
      final wide = constraints.maxWidth >= 480 && constraints.maxWidth > window.height;
      // Keep room for four 48px navigation targets and the turn indicator.
      final boardWidth = math.min(constraints.maxWidth * 0.55,
        math.max(224.0, math.min(window.height * 0.65, 640.0)));
      final sidebarHeight = math.max(0.0, window.height - padding.vertical - kToolbarHeight - 32);
      final boardLimit = math.max(0.0, window.height - padding.vertical - kToolbarHeight - 112);
      final board = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          label: suggestedMove == null ? null : 'Stockfish sugiere ${suggestedMove.from.name} a ${suggestedMove.to.name}',
          child: ChessBoard(position: _current.position, flipped: _flipped, selected: _selected,
          maxSide: wide ? boardLimit : null,
          shapes: [
            ...shapes,
            if (suggestedMove != null) chess.PgnCommentShape(color: chess.CommentShapeColor.blue,
              from: suggestedMove.from, to: suggestedMove.to),
          ], legalTargets: legalTargets,
          onSquare: widget.readOnly || _invalid ? null : _tap)),
        Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
          IconButton(tooltip: 'Ir al inicio', onPressed: _current.parent == null ? null : () => _go(_root),
            icon: const Icon(Icons.first_page)),
          IconButton(tooltip: 'Anterior', onPressed: _current.parent == null ? null : () => _go(_current.parent!),
            icon: const Icon(Icons.chevron_left)),
          Semantics(label: _current.position.turn == chess.Side.white ? 'Juegan blancas' : 'Juegan negras',
            child: Container(width: 16, height: 16, margin: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(shape: BoxShape.circle,
                color: _current.position.turn == chess.Side.white ? Colors.white : Colors.black,
                border: Border.all(color: Theme.of(context).colorScheme.outline))),
          ),
          IconButton(tooltip: 'Siguiente', onPressed: _current.children.isEmpty ? null : () => _go(_current.children.first),
            icon: const Icon(Icons.chevron_right)),
          IconButton(tooltip: 'Ir al final de la línea', onPressed: _current.children.isEmpty ? null : _goLast,
            icon: const Icon(Icons.last_page)),
          ]),
          Wrap(alignment: WrapAlignment.center, children: [
            if (!widget.readOnly && !_invalid)
              for (final option in [
                (_BoardTool.move, 'Mover piezas', Icons.touch_app_outlined),
                (_BoardTool.arrow, 'Dibujar flecha', Icons.north_east),
                (_BoardTool.square, 'Marcar casilla', Icons.crop_square),
              ])
                IconButton(
                  tooltip: option.$2, isSelected: _tool == option.$1,
                  onPressed: () => setState(() { _tool = option.$1; _selected = null; }),
                  icon: Icon(option.$3),
                  selectedIcon: Icon(option.$3, color: Theme.of(context).colorScheme.primary),
                ),
            IconButton(tooltip: 'Girar tablero', onPressed: () => setState(() => _flipped = !_flipped),
              icon: const Icon(Icons.rotate_90_degrees_ccw)),
          ]),
        ]),
        if (!widget.readOnly && !_invalid && _tool != _BoardTool.move) ...[
          DropdownButton<chess.CommentShapeColor>(value: _color,
            items: const [
              DropdownMenuItem(value: chess.CommentShapeColor.green, child: Text('Verde')),
              DropdownMenuItem(value: chess.CommentShapeColor.red, child: Text('Rojo')),
              DropdownMenuItem(value: chess.CommentShapeColor.yellow, child: Text('Amarillo')),
              DropdownMenuItem(value: chess.CommentShapeColor.blue, child: Text('Azul')),
            ], onChanged: (value) { if (value != null) setState(() => _color = value); }),
          Text(_tool == _BoardTool.arrow ? 'Toca el origen y después el destino de la flecha.' :
            'Toca una casilla para marcarla o quitar la marca.'),
        ]
      ]);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_invalid) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text(
          'No se pudo interpretar toda la partida. El tablero es de solo lectura para proteger el PGN original.')),
        if (wide)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: boardWidth, child: board),
            const SizedBox(width: 12),
            Expanded(child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: sidebarHeight),
              child: SingleChildScrollView(child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch, children: [toolbar, details],
              )),
            )),
          ])
        else Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [toolbar, board, details]),
        )),
      ]);
    });
  }
}

class _MoveTreePanel extends StatefulWidget {
  const _MoveTreePanel({required this.root, required this.current, required this.revision,
    required this.moveText, required this.onSelect, this.onActions});
  final _Node root, current;
  final int revision;
  final String Function(_Node) moveText;
  final ValueChanged<_Node> onSelect;
  final ValueChanged<_Node>? onActions;

  @override
  State<_MoveTreePanel> createState() => _MoveTreePanelState();
}

class _MoveTreePanelState extends State<_MoveTreePanel> {
  final _scroll = ItemScrollController();
  final _positions = ItemPositionsListener.create();
  late List<(_Node, _Node?, int)> _rows;
  late Map<_Node, int> _indexes;

  @override
  void initState() {
    super.initState();
    _updateRows();
  }

  @override
  void didUpdateWidget(covariant _MoveTreePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed = oldWidget.revision != widget.revision || !identical(oldWidget.root, widget.root);
    if (changed) _updateRows();
    if (changed || !identical(oldWidget.current, widget.current)) _ensureCurrentVisible();
  }

  List<(_Node, _Node?, int)> _flatten(_Node root) {
    final rows = <(_Node, _Node?, int)>[];
    final pending = <(_Node, int)>[];
    if (root.children.isNotEmpty) pending.add((root.children.first, 0));
    while (pending.isNotEmpty) {
      final (first, depth) = pending.removeLast();
      final white = first.parent!.position.turn == chess.Side.white;
      final second = white && first.children.isNotEmpty ? first.children.first : null;
      rows.add((first, second, depth));
      final last = second ?? first;
      if (last.children.isNotEmpty) pending.add((last.children.first, depth));
      if (second != null) {
        for (final alternate in first.children.skip(1).toList().reversed) {
          pending.add((alternate, depth + 1));
        }
      }
      if (identical(first, first.parent!.children.first)) {
        for (final alternate in first.parent!.children.skip(1).toList().reversed) {
          pending.add((alternate, depth + 1));
        }
      }
    }
    return rows;
  }

  void _updateRows() {
    _rows = _flatten(widget.root);
    _indexes = {widget.root: 0};
    for (var i = 0; i < _rows.length; i++) {
      _indexes[_rows[i].$1] = i + 1;
      final second = _rows[i].$2;
      if (second != null) _indexes[second] = i + 1;
    }
  }

  int _currentIndex() => _indexes[widget.current] ?? 0;

  void _ensureCurrentVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.isAttached) return;
      final index = _currentIndex();
      final visible = _positions.itemPositions.value.any((item) =>
        item.index == index && item.itemLeadingEdge >= 0 && item.itemTrailingEdge <= 1);
      if (!visible) _scroll.jumpTo(index: index, alignment: 0.15);
    });
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Árbol de jugadas',
    child: ScrollablePositionedList.builder(
      key: const ValueKey('move-tree-list'),
      itemScrollController: _scroll, itemPositionsListener: _positions,
      shrinkWrap: true, initialScrollIndex: _currentIndex(),
      itemCount: _rows.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) return _TreeMoveButton(
          label: 'Inicio', fullLabel: 'Inicio', selected: identical(widget.root, widget.current),
          onTap: () => widget.onSelect(widget.root));
        final (first, second, depth) = _rows[index - 1];
        return _MoveTreeRow(first: first, second: second, depth: depth, current: widget.current,
          moveText: widget.moveText, onSelect: widget.onSelect, onActions: widget.onActions);
      },
    ),
  );
}

class _MoveTreeRow extends StatelessWidget {
  const _MoveTreeRow({required this.first, required this.second, required this.depth, required this.current,
    required this.moveText, required this.onSelect, this.onActions});
  final _Node first, current;
  final _Node? second;
  final int depth;
  final String Function(_Node) moveText;
  final ValueChanged<_Node> onSelect;
  final ValueChanged<_Node>? onActions;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    final indent = math.min(depth * 16.0, math.max(0.0, constraints.maxWidth - 120));
    return Padding(padding: EdgeInsetsDirectional.only(start: indent),
      child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (depth > 0) Icon(Icons.subdirectory_arrow_right, semanticLabel: 'Variante nivel $depth'),
        if (depth * 16.0 > indent) Text('$depth'),
        _TreeMoveButton(label: moveText(first), fullLabel: moveText(first), selected: identical(first, current),
          onTap: () => onSelect(first), onLongPress: onActions == null ? null : () => onActions!(first)),
        if (second != null) _TreeMoveButton(label: moveText(second!).split(' ').last,
          fullLabel: moveText(second!), selected: identical(second, current),
          onTap: () => onSelect(second!), onLongPress: onActions == null ? null : () => onActions!(second!)),
      ]));
  });
}

class _TreeMoveButton extends StatelessWidget {
  const _TreeMoveButton({required this.label, required this.fullLabel, required this.selected,
    required this.onTap, this.onLongPress});
  final String label, fullLabel;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true, selected: selected, label: fullLabel,
    hint: onLongPress == null ? null : 'Mantén pulsado para ver opciones',
    child: Material(
      color: selected ? Theme.of(context).colorScheme.secondaryContainer : Colors.transparent,
      child: InkWell(onTap: onTap, onLongPress: onLongPress,
        child: ConstrainedBox(constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: ExcludeSemantics(child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(label),
              if (selected) const Icon(Icons.check, size: 18),
            ]))),
        ),
      ),
    ),
  );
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
