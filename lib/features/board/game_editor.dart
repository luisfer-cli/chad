import 'dart:math' as math;

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../../models/board_annotations.dart';
import '../../services/position_search.dart';
import '../../theme/board_colors.dart';
import 'chess_board.dart';
import 'eco_label.dart';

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
  bool _hideFuture = false;
  _BoardTool _tool = _BoardTool.move;
  chess.CommentShapeColor _color = chess.CommentShapeColor.green;
  final _arrowLink = LayerLink();
  final _squareLink = LayerLink();
  OverlayEntry? _colorPalette;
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
    _colorPalette?.remove();
    _colorPalette?.dispose();
    super.dispose();
  }

  void _selectTool(_BoardTool tool) {
    final closePalette = tool == _tool && _colorPalette != null;
    _colorPalette?.remove();
    _colorPalette?.dispose();
    _colorPalette = null;
    setState(() { _tool = tool; _selected = null; });
    if (tool == _BoardTool.move || closePalette) return;
    final link = tool == _BoardTool.arrow ? _arrowLink : _squareLink;
    _colorPalette = OverlayEntry(builder: (context) => Positioned(
      left: 0, top: 0,
      child: CompositedTransformFollower(
        link: link, showWhenUnlinked: false,
        targetAnchor: Alignment.topCenter, followerAnchor: Alignment.bottomCenter,
        offset: const Offset(0, -4),
        child: _AnnotationPalette(color: _color, onSelect: (color) {
          setState(() => _color = color);
          _colorPalette?.markNeedsBuild();
        }),
      ),
    ));
    Overlay.of(context).insert(_colorPalette!);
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
        IconButton(
          tooltip: _hideFuture ? 'Mostrar jugadas siguientes' : 'Ocultar jugadas siguientes',
          isSelected: _hideFuture,
          onPressed: () => setState(() => _hideFuture = !_hideFuture),
          icon: const Icon(Icons.visibility_outlined),
          selectedIcon: const Icon(Icons.visibility_off),
        ),
        ...widget.toolbarActions,
      ]),
    ]);
    chess.NormalMove? engineMove;
    if (!_hideFuture && widget.engineMove != null) {
      try {
        final move = chess.NormalMove.fromUci(widget.engineMove!);
        if (_current.position.isLegal(move)) engineMove = move;
      } catch (_) { /* Ignore invalid or stale engine output. */ }
    }
    final suggestedMove = engineMove;
    final details = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      Card(key: const ValueKey('move-tree-panel'), clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(constraints: BoxConstraints(maxHeight: math.min(MediaQuery.sizeOf(context).height * .18, 160)),
          child: _MoveTreePanel(root: _root, current: _current, revision: _treeRevision,
            moveText: _moveText, onSelect: _go, hideFuture: _hideFuture,
            onActions: widget.readOnly || _invalid ? null : _moveActions))),
      if (!_hideFuture && widget.analysis != null) widget.analysis!,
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
      // Reserve space for the navigation controls when their central actions wrap.
      final boardLimit = math.max(0.0, window.height - padding.vertical - kToolbarHeight - 168);
      final topPlayer = _game.headers[_flipped ? 'White' : 'Black'];
      final bottomPlayer = _game.headers[_flipped ? 'Black' : 'White'];
      final board = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (topPlayer != null && topPlayer.trim().isNotEmpty)
          Text(topPlayer, style: Theme.of(context).textTheme.labelSmall),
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
        if (bottomPlayer != null && bottomPlayer.trim().isNotEmpty)
          Text(bottomPlayer, style: Theme.of(context).textTheme.labelSmall),
        EcoLabel(positions: [
          for (_Node? node = _current; node != null; node = node.parent) node.position,
        ]),
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          IconButton(tooltip: 'Anterior', onPressed: _current.parent == null ? null : () => _go(_current.parent!),
            icon: const Icon(Icons.chevron_left)),
          Expanded(child: Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
          IconButton(tooltip: 'Ir al inicio', onPressed: _current.parent == null ? null : () => _go(_root),
            icon: const Icon(Icons.first_page)),
          Semantics(label: _current.position.turn == chess.Side.white ? 'Juegan blancas' : 'Juegan negras',
            child: Container(width: 16, height: 16, margin: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(shape: BoxShape.circle,
                color: _current.position.turn == chess.Side.white ? Colors.white : Colors.black,
                border: Border.all(color: Theme.of(context).colorScheme.outline))),
          ),
          IconButton(tooltip: 'Ir al final de la línea', onPressed: _hideFuture || _current.children.isEmpty ? null : _goLast,
            icon: const Icon(Icons.last_page)),
            if (!widget.readOnly && !_invalid)
              for (final option in [
                (_BoardTool.move, 'Mover piezas', Icons.touch_app_outlined),
                (_BoardTool.arrow, 'Dibujar flecha', Icons.north_east),
                (_BoardTool.square, 'Marcar casilla', Icons.crop_square),
              ])
                CompositedTransformTarget(
                  link: option.$1 == _BoardTool.arrow ? _arrowLink :
                    option.$1 == _BoardTool.square ? _squareLink : LayerLink(),
                  child: IconButton(
                    tooltip: option.$2, isSelected: _tool == option.$1,
                    onPressed: () => _selectTool(option.$1),
                    icon: Icon(option.$3),
                    selectedIcon: Icon(option.$3, color: Theme.of(context).colorScheme.primary),
                  ),
                ),
            IconButton(tooltip: 'Girar tablero', onPressed: () => setState(() => _flipped = !_flipped),
              icon: const Icon(Icons.rotate_90_degrees_ccw)),
          ])),
          IconButton(tooltip: 'Siguiente', onPressed: _hideFuture || _current.children.isEmpty ? null : () => _go(_current.children.first),
            icon: const Icon(Icons.chevron_right)),
        ]),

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

class _AnnotationPalette extends StatelessWidget {
  const _AnnotationPalette({required this.color, required this.onSelect});
  final chess.CommentShapeColor color;
  final ValueChanged<chess.CommentShapeColor> onSelect;

  @override
  Widget build(BuildContext context) => Material(
    elevation: 4,
    borderRadius: BorderRadius.circular(12),
    color: Theme.of(context).colorScheme.surfaceContainerHigh,
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      for (final option in [
        (chess.CommentShapeColor.green, 'Verde'),
        (chess.CommentShapeColor.red, 'Rojo'),
        (chess.CommentShapeColor.yellow, 'Amarillo'),
        (chess.CommentShapeColor.blue, 'Azul'),
      ])
        IconButton(
          tooltip: 'Color ${option.$2}',
          isSelected: color == option.$1,
          onPressed: () => onSelect(option.$1),
          icon: Icon(color == option.$1 ? Icons.check_circle : Icons.circle,
            color: BoardColors.annotation(option.$1)),
        ),
    ]),
  );
}

class _MoveTreePanel extends StatelessWidget {
  const _MoveTreePanel({required this.root, required this.current, required this.revision,
    required this.moveText, required this.onSelect, required this.hideFuture, this.onActions});
  final _Node root, current;
  final int revision;
  final bool hideFuture;
  final String Function(_Node) moveText;
  final ValueChanged<_Node> onSelect;
  final ValueChanged<_Node>? onActions;

  @override
  Widget build(BuildContext context) {
    final path = <_Node>{};
    for (var node = current; node.parent != null; node = node.parent!) {
      path.add(node);
    }
    final items = <Widget>[
      _TreeMoveButton(fullLabel: 'Inicio', icon: Icons.first_page,
        selected: identical(root, current), onTap: () => onSelect(root)),
    ];

    void addLine(_Node node, {bool variation = false}) {
      if (variation) items.add(const Text('('));
      var first = true;
      while (true) {
        if (hideFuture && !path.contains(node)) break;
        final white = node.parent!.position.turn == chess.Side.white;
        final full = moveText(node);
        final label = white || first ? full : full.substring(full.indexOf(' ') + 1);
        final move = node;
        items.add(_TreeMoveButton(label: label, fullLabel: full,
          selected: identical(move, current), onTap: () {
            if (identical(move, current) && onActions != null) {
              onActions!(move);
            } else {
              onSelect(move);
            }
          },
          onLongPress: onActions == null ? null : () => onActions!(move)));
        if (!hideFuture && identical(node, node.parent!.children.first)) {
          for (final alternate in node.parent!.children.skip(1)) {
            addLine(alternate, variation: true);
          }
        }
        if (node.children.isEmpty) break;
        node = hideFuture
          ? node.children.firstWhere((child) => path.contains(child), orElse: () => node.children.first)
          : node.children.first;
        first = false;
      }
      if (variation) items.add(const Text(')'));
    }

    if (root.children.isNotEmpty) {
      if (hideFuture) {
        final start = root.children.where(path.contains);
        if (start.isNotEmpty) addLine(start.first);
      } else {
        addLine(root.children.first);
      }
    }
    return Semantics(label: 'Árbol de jugadas', child: SingleChildScrollView(
      key: const ValueKey('move-tree-list'),
      child: Padding(padding: const EdgeInsets.all(4),
        child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: items)),
    ));
  }
}

class _TreeMoveButton extends StatelessWidget {
  const _TreeMoveButton({this.label, this.icon, required this.fullLabel, required this.selected,
    required this.onTap, this.onLongPress});
  final String? label;
  final IconData? icon;
  final String fullLabel;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true, selected: selected, label: fullLabel,
    hint: onLongPress == null ? null : selected
      ? 'Pulsa para ver opciones de la jugada' : 'Mantén pulsado para ver opciones',
    child: Material(
      color: Colors.transparent,
      child: InkWell(onTap: onTap, onLongPress: onLongPress,
        child: ConstrainedBox(constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Center(widthFactor: 1, heightFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: selected ? Theme.of(context).colorScheme.secondaryContainer : Colors.transparent,
                border: selected ? Border.all(color: Theme.of(context).colorScheme.onSecondaryContainer) : null,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: ExcludeSemantics(child: icon == null ? Text(label!) : Icon(icon, size: 20))),
            )),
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
