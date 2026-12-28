import 'dart:math' as math;

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/semantics.dart';

import '../../models/board_annotations.dart';
import '../../models/move_grade.dart';
import '../../models/pgn_database.dart';
import '../../services/app_settings.dart';
import '../../services/position_search.dart';
import '../../theme/board_colors.dart';
import 'chess_board.dart';
import 'eco_label.dart';
import 'marked_move_text.dart';

part 'game_editor_layout.dart';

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

  MoveGrade? get grade => switch (pgn) {
    chess.PgnChildNode<chess.PgnNodeData>(:final data) => MoveGrade.fromNags(data.nags),
    _ => null,
  };

  chess.Square? get destination {
    final before = parent?.position;
    final move = before?.parseSan(san);
    if (before == null || move == null) return null;
    if (move is chess.NormalMove && before.board.pieceAt(move.from)?.role == chess.Role.king &&
        before.board.pieceAt(before.normalizeMove(move).to)?.color == before.turn) {
      return position.board.kingOf(before.turn) ?? move.to;
    }
    return move.to;
  }
}

/// Lets a host add an engine line or navigate to a position in the PGN tree.
class GameEditorController {
  bool Function(String, List<String>)? _addLine;
  bool Function(int)? _seek;
  bool Function(String)? _follow;
  bool Function(String? Function(String))? _apply;

  bool addEngineLine(String fen, List<String> uciMoves) => _addLine?.call(fen, uciMoves) ?? false;
  bool seekMainline(int ply) => _seek?.call(ply) ?? false;
  bool followContinuation(String uci) => _follow?.call(uci) ?? false;
  bool applyPgnPatch(String? Function(String) transform) => _apply?.call(transform) ?? false;
}

/// Navigates the complete PGN tree and optionally adds legal continuations.
class GameEditor extends StatefulWidget {
  const GameEditor({required this.onChanged, this.initialPgn, this.initialFen, this.readOnly = false,
    this.onPositionChanged, this.onPgnChanged, this.controller, this.onMainlineChanged,
    this.toolbarActions = const [], this.analysis, this.engineMove, this.viewportHeight, super.key});
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onPgnChanged;
  final GameEditorController? controller;
  final ValueChanged<chess.Position>? onPositionChanged;
  /// Null means the current position is in a variation.
  final ValueChanged<int?>? onMainlineChanged;
  final String? initialPgn;
  final String? initialFen;
  final bool readOnly;
  final List<Widget> toolbarActions;
  final Widget? analysis;
  final String? engineMove;
  /// Space reported by a scrollable host, whose children have no height limit.
  final double? viewportHeight;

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
  bool _localHideMoves = false;
  _BoardTool _tool = _BoardTool.move;
  chess.CommentShapeColor _color = chess.CommentShapeColor.green;
  final _paletteLink = LayerLink();
  OverlayEntry? _colorPalette;
  final List<_EditorSnapshot> _history = [];
  int _historyIndex = 0;
  int _treeRevision = 0;
  late final bool Function(String, List<String>) _lineHandler = _addEngineLine;
  late final bool Function(int) _seekHandler = _seekMainline;
  late final bool Function(String) _followHandler = _followContinuation;
  late final bool Function(String? Function(String)) _applyHandler = _applyPgnPatch;

  @override
  void initState() {
    super.initState();
    _attachController(widget.controller);
    try {
      final source = widget.initialPgn ?? '';
      final parsed = chess.PgnGame.parsePgn(source);
      final headers = Map<String, String>.of(parsed.headers);
      // dartchess can miss a draw in the movetext when there is no Result tag.
      if (headers['Result'] == '*' && source.contains('1/2-1/2') &&
          PgnGame.parseAll(source).firstOrNull?.result == '1/2-1/2') {
        headers['Result'] = '1/2-1/2';
      }
      _game = chess.PgnGame(headers: headers, moves: parsed.moves,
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
      final key = positionKey(fen);
      _Node? fallback;
      final pending = <_Node>[_root];
      while (pending.isNotEmpty) {
        final node = pending.removeLast();
        final candidate = node.position.fen;
        if (candidate == fen) { fallback = node; break; }
        if (fallback == null && positionKey(candidate) == key) fallback = node;
        pending.addAll(node.children.reversed);
      }
      _current = fallback ?? _root;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onPositionChanged?.call(_current.position);
      });
    }
    // Orient once when entering a PGN/FEN. Navigating and manually flipping
    // the board do not auto-rotate it on every half-move.
    _flipped = _current.position.turn == chess.Side.black;
    _history.add(_snapshot());
  }

  @override
  void didUpdateWidget(covariant GameEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _detachController(oldWidget.controller);
      _attachController(widget.controller);
    }
  }

  void _attachController(GameEditorController? controller) {
    controller?._addLine = _lineHandler;
    controller?._seek = _seekHandler;
    controller?._follow = _followHandler;
    controller?._apply = _applyHandler;
  }

  void _detachController(GameEditorController? controller) {
    if (identical(controller?._addLine, _lineHandler)) controller?._addLine = null;
    if (identical(controller?._seek, _seekHandler)) controller?._seek = null;
    if (identical(controller?._follow, _followHandler)) controller?._follow = null;
    if (identical(controller?._apply, _applyHandler)) controller?._apply = null;
  }

  bool _seekMainline(int ply) {
    if (ply < 0) return false;
    var node = _root;
    for (var i = 0; i < ply; i++) {
      final child = node.children.firstOrNull;
      if (child == null) return false;
      node = child;
    }
    _go(node);
    return true;
  }

  bool _followContinuation(String uci) {
    final position = _current.position;
    for (final node in _current.children) {
      final move = position.parseSan(node.san);
      if (move != null && position.normalizeMove(move).uci == uci) {
        _go(node);
        return true;
      }
    }
    return false;
  }

  @override
  void dispose() {
    _detachController(widget.controller);
    _dismissPalette();
    super.dispose();
  }

  void _dismissPalette() {
    _colorPalette?.remove();
    _colorPalette?.dispose();
    _colorPalette = null;
  }

  void _selectTool(_BoardTool tool) {
    final closePalette = tool == _tool && _colorPalette != null;
    _dismissPalette();
    setState(() { _tool = tool; _selected = null; });
    if (tool == _BoardTool.move || closePalette) return;
    _colorPalette = OverlayEntry(builder: (context) => Positioned(
      left: 0, top: 0,
      child: CompositedTransformFollower(
        link: _paletteLink, showWhenUnlinked: false,
        targetAnchor: Alignment.topCenter, followerAnchor: Alignment.bottomCenter,
        offset: const Offset(0, -4),
        child: _AnnotationPalette(color: _color, onSelect: (color) {
          setState(() => _color = color);
          _dismissPalette();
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
    return '$number${node.parent!.position.turn == chess.Side.white ? '.' : '...'} ${node.san}${node.grade?.glyph ?? ''}';
  }

  void _setRating(int rating) {
    if (_current.parent == null || widget.readOnly || _invalid) return;
    final data = (_current.pgn as chess.PgnChildNode<chess.PgnNodeData>).data;
    setState(() {
      data.nags = [...?data.nags?.where((nag) => nag < 1 || nag > 6), if (rating != 0) rating];
    });
    _notifyChanged();
  }

  static final _commentDirective = RegExp(r'\[%[^\]]+\]');

  List<(int, String)> get _positionNotes {
    final comments = _comments;
    return [for (final (index, raw) in comments.indexed)
      if (raw.replaceAll(_commentDirective, '').trim() case final text when text.isNotEmpty)
        (index, text)];
  }

  Future<void> _showComments() async {
    final node = _current;
    final notes = _positionNotes;
    if (notes.isEmpty) return;
    final hideMoves = SettingsScope.maybeOf(context)?.hideMoves ?? _localHideMoves;
    final edit = await showDialog<int>(context: context, builder: (_) => _PositionComments(
      position: node.parent == null ? 'Posición inicial' : hideMoves ? null : _moveText(node),
      comments: notes, editable: !widget.readOnly && !_invalid,
    ));
    if (mounted && identical(node, _current) && edit != null) await _editComment(edit);
  }

  Future<void> _rateCurrentMove() async {
    final node = _current;
    final rating = await showDialog<int>(context: context, builder: (_) => const _MoveRatingDialog());
    if (mounted && identical(node, _current) && rating != null) _setRating(rating);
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
    final path = _currentPath();
    if (_history.isNotEmpty) {
      _history[_historyIndex] = _EditorSnapshot(_history[_historyIndex].pgn, path);
    }
    widget.onPositionChanged?.call(node.position);
    widget.onMainlineChanged?.call(path.every((index) => index == 0) ? node.ply : null);
  }

  bool _applyPgnPatch(String? Function(String) transform) {
    if (widget.readOnly || _invalid) return false;
    final before = _snapshot();
    final String? updated;
    try { updated = transform(before.pgn); }
    catch (_) { return false; }
    final patched = updated;
    if (patched == null || patched == before.pgn) return false;
    setState(() => _loadSnapshot(_EditorSnapshot(patched, before.path)));
    widget.onPositionChanged?.call(_current.position);
    _notifyChanged();
    return true;
  }

  void _loadSnapshot(_EditorSnapshot snapshot) {
    final parsed = chess.PgnGame.parsePgn(snapshot.pgn);
    final game = chess.PgnGame(headers: parsed.headers, moves: parsed.moves, comments: List.of(parsed.comments));
    _game = game;
    _root = _Node(chess.PgnGame.startingPosition(game.headers), game.moves);
    _loadChildren(_root);
    _current = _root;
    for (final childIndex in snapshot.path) {
      if (childIndex < 0 || childIndex >= _current.children.length) break;
      _current = _current.children[childIndex];
    }
    _selected = null;
  }

  void _restoreHistory(int index) {
    setState(() {
      _loadSnapshot(_history[index]);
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
    final node = _current;
    final comment = await showDialog<String>(context: context,
      builder: (_) => const _CommentDialog());
    if (!mounted || !identical(node, _current) || widget.readOnly || comment == null) return;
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
    final node = _current;
    final original = _comments[index];
    final directives = _commentDirective.allMatches(original).map((m) => m.group(0)!);
    final prose = original.replaceAll(_commentDirective, '').trim();
    final comment = await showDialog<String>(context: context,
      builder: (_) => _CommentDialog(initialText: prose));
    if (!mounted || !identical(node, _current) || widget.readOnly || comment == null) return;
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
        ListTile(title: Align(alignment: AlignmentDirectional.centerStart,
          child: MarkedMoveText(_moveText(node), grade: node.grade))),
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
    _dismissPalette();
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
    final editable = !widget.readOnly && !_invalid;
    final previous = _current.parent;
    final next = _current.children.firstOrNull;
    final settings = SettingsScope.maybeOf(context);
    final hideMoves = settings?.hideMoves ?? _localHideMoves;
    final notes = _positionNotes;
    final grade = hideMoves ? null : _current.grade;
    final destination = grade == null ? null : _current.destination;
    final toolbar = _EditorActions(hostActions: widget.toolbarActions, hideMoves: hideMoves,
      onToggleMoves: () {
        if (settings != null) {
          settings.setHideMoves(!hideMoves);
        } else {
          setState(() => _localHideMoves = !hideMoves);
        }
      },
      variations: hideMoves ? const [] : _current.children, onVariation: _go);
    chess.NormalMove? engineMove;
    if (!hideMoves && widget.engineMove != null) {
      try {
        final move = chess.NormalMove.fromUci(widget.engineMove!);
        if (_current.position.isLegal(move)) engineMove = move;
      } catch (_) { /* Ignore invalid or stale engine output. */ }
    }
    return _EditorLayout(
      toolbar: toolbar, invalid: _invalid, viewportHeight: widget.viewportHeight,
      navigation: _MoveNavigation(onFirst: previous == null ? null : () => _go(_root),
        onPrevious: previous == null ? null : () => _go(previous),
        onNext: next == null ? null : () => _go(next), onLast: next == null ? null : _goLast),
      tools: _BoardTools(editable: editable, selected: _tool, paletteLink: _paletteLink,
        onTool: _selectTool, onFlip: () => setState(() => _flipped = !_flipped),
        editing: editable || notes.isNotEmpty ? _PgnEditMenu(
          onUndo: editable && _historyIndex > 0 ? () => _restoreHistory(_historyIndex - 1) : null,
          onRedo: editable && _historyIndex + 1 < _history.length ? () => _restoreHistory(_historyIndex + 1) : null,
          onComment: editable ? _addComment : null,
          onRate: editable && previous != null ? _rateCurrentMove : null,
          onRead: notes.isEmpty ? null : _showComments,
        ) : null),
      topPlayer: _game.headers[_flipped ? 'White' : 'Black'],
      bottomPlayer: _game.headers[_flipped ? 'Black' : 'White'],
      status: _PositionStatus(turn: _current.position.turn,
        move: previous == null || hideMoves ? null : _moveText(_current), grade: grade),
      board: _EditorBoard(position: _current.position, flipped: _flipped, selected: _selected,
        legalTargets: legalTargets, shapes: shapes, suggestedMove: engineMove, onSquare: editable ? _tap : null,
        moveMark: grade != null && destination != null ? (square: destination, grade: grade) : null),
      eco: EcoLabel(positions: [
        for (_Node? node = _current; node != null; node = node.parent) node.position,
      ]),
      details: _EditorDetails(
        moveTree: hideMoves ? null : _MoveTreePanel(root: _root, current: _current, revision: _treeRevision,
          moveText: _moveText, onSelect: _go, result: _game.headers['Result'],
          onActions: editable ? _moveActions : null),
        comments: hideMoves || notes.isEmpty ? null : _InlinePositionNotes(notes: notes, onRead: _showComments),
        analysis: hideMoves ? null : widget.analysis),
    );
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

class _MoveTreePanel extends StatefulWidget {
  const _MoveTreePanel({required this.root, required this.current, required this.revision,
    required this.moveText, required this.onSelect, this.result, this.onActions});
  final _Node root, current;
  final int revision;
  final String? result;
  final String Function(_Node) moveText;
  final ValueChanged<_Node> onSelect;
  final ValueChanged<_Node>? onActions;

  @override
  State<_MoveTreePanel> createState() => _MoveTreePanelState();
}

class _MoveTreePanelState extends State<_MoveTreePanel> {
  final _scroll = ScrollController();
  BuildContext? _activeContext;

  @override
  void initState() { super.initState(); _revealActive(); }

  @override
  void didUpdateWidget(covariant _MoveTreePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.current != widget.current || oldWidget.revision != widget.revision) _revealActive();
  }

  void _revealActive() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !_scroll.hasClients) return;
    if (identical(widget.current, widget.root)) {
      final start = _scroll.position.minScrollExtent;
      if (_scroll.offset != start) _scroll.jumpTo(start);
      return;
    }
    final anchor = _activeContext;
    if (anchor == null || !anchor.mounted) return;
    final target = anchor.findRenderObject();
    if (target == null || !target.attached) return;
    final viewport = RenderAbstractViewport.maybeOf(target);
    if (viewport == null) return;
    final top = viewport.getOffsetToReveal(target, 0).offset;
    final bottom = viewport.getOffsetToReveal(target, 1).offset;
    final old = _scroll.offset;
    final next = top < old ? top : bottom > old ? bottom : old;
    final offset = next.clamp(_scroll.position.minScrollExtent, _scroll.position.maxScrollExtent).toDouble();
    if (offset != old) _scroll.jumpTo(offset);
  });

  @override
  void dispose() { _scroll.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final root = widget.root, current = widget.current;
    final onActions = widget.onActions;
    final items = <Widget>[
      _TreeMoveButton(fullLabel: 'Inicio', icon: Icons.first_page,
        onAnchor: identical(root, current) ? (context) => _activeContext = context : null,
        selected: identical(root, current), onTap: () => widget.onSelect(root)),
    ];

    void addLine(_Node node, {bool variation = false}) {
      if (variation) items.add(const Text('('));
      var first = true;
      while (true) {
        final white = node.parent!.position.turn == chess.Side.white;
        final full = widget.moveText(node);
        final label = white || first ? full : full.substring(full.indexOf(' ') + 1);
        final move = node;
        items.add(_TreeMoveButton(key: ObjectKey(move), label: label, fullLabel: full, grade: move.grade,
          onAnchor: identical(move, current) ? (context) => _activeContext = context : null,
          selected: identical(move, current), onTap: () {
            if (identical(move, current) && onActions != null) {
              onActions(move);
            } else {
              widget.onSelect(move);
            }
          },
          onLongPress: onActions == null ? null : () => onActions(move)));
        if (identical(node, node.parent!.children.first)) {
          for (final alternate in node.parent!.children.skip(1)) {
            addLine(alternate, variation: true);
          }
        }
        if (node.children.isEmpty) break;
        node = node.children.first;
        first = false;
      }
      if (variation) items.add(const Text(')'));
    }

    if (root.children.isNotEmpty) addLine(root.children.first);
    if (widget.result case '1-0' || '0-1' || '1/2-1/2') {
      items.add(_MoveTreeResult(widget.result!));
    }
    return Semantics(label: 'Árbol de jugadas', child: SingleChildScrollView(
      key: const ValueKey('move-tree-list'), controller: _scroll,
      child: Padding(padding: const EdgeInsets.all(4),
        child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: items)),
    ));
  }
}

class _TreeMoveButton extends StatelessWidget {
  const _TreeMoveButton({this.label, this.icon, required this.fullLabel, required this.selected,
    required this.onTap, this.onLongPress, this.onAnchor, this.grade, super.key});
  final MoveGrade? grade;
  final String? label;
  final IconData? icon;
  final String fullLabel;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final ValueChanged<BuildContext>? onAnchor;

  @override
  Widget build(BuildContext context) {
    onAnchor?.call(context);
    return Semantics(
    button: true, selected: selected, label: fullLabel, value: grade?.label,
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
                child: ExcludeSemantics(child: icon == null ? MarkedMoveText(label!, grade: grade) : Icon(icon, size: 20))),
            )),
        ),
      ),
    ),
    );
  }
}

class _PositionComments extends StatelessWidget {
  const _PositionComments({required this.position, required this.comments, required this.editable});
  final String? position;
  final List<(int, String)> comments;
  final bool editable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(scrollable: true,
      title: Text(position == null ? 'Comentarios' : 'Comentarios · $position'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (index, text) in comments) Card.filled(
          child: Padding(padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 12, 12), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              SelectableText(text, style: theme.textTheme.bodyLarge),
              if (editable) Align(alignment: AlignmentDirectional.centerEnd, child: TextButton.icon(
                onPressed: () => Navigator.pop(context, index),
                icon: const ExcludeSemantics(child: Icon(Icons.edit_outlined)),
                label: const Text('Editar comentario'),
              )),
            ],
          )),
        ),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar'))],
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
