import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../models/move_grade.dart';
import '../../theme/board_motion.dart';
import '../../theme/board_colors.dart';
import 'annotation_overlay.dart';
import 'board_transition.dart';
import 'marked_move_text.dart';

typedef BoardMoveMark = ({chess.Square square, MoveGrade grade});

/// A single board shared by the editor, analysis board and game review.
class ChessBoard extends StatefulWidget {
  const ChessBoard({required this.position, this.flipped = false, this.selected,
    this.onSquare, this.shapes = const [], this.legalTargets = const {}, this.maxSide,
    this.showCoordinates = true, this.moveMark, super.key});

  final chess.Position position;
  final bool flipped, showCoordinates;
  final int? selected;
  final ValueChanged<int>? onSquare;
  final List<chess.PgnCommentShape> shapes;
  final Set<int> legalTargets;
  final double? maxSide;
  final BoardMoveMark? moveMark;

  @override
  State<ChessBoard> createState() => _ChessBoardState();
}

class _ChessBoardState extends State<ChessBoard> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  List<BoardPieceMotion> _motions = const [];
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: BoardMotion.moveDuration)
      ..addStatusListener(_onMotionStatus);
  }

  void _onMotionStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted && _motions.isNotEmpty) {
      setState(() => _motions = const []);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion && _controller.isAnimating) {
      _controller.stop();
      _motions = const [];
    }
  }

  @override
  void didUpdateWidget(covariant ChessBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.flipped != widget.flipped) {
      _controller.stop();
      _motions = const [];
      return;
    }
    if (identical(oldWidget.position, widget.position) || oldWidget.position.fen == widget.position.fen) return;
    _controller.stop();
    _motions = const [];
    if (_reduceMotion) return;
    try {
      _motions = boardTransition(oldWidget.position, widget.position);
      if (_motions.isNotEmpty) _controller.forward(from: 0);
    } catch (_) {
      // Unrecognized or non-adjacent positions still render correctly, without motion.
      _motions = const [];
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: (widget.maxSide ?? MediaQuery.sizeOf(context).height * 0.65).clamp(0.0, 640.0)),
      child: AspectRatio(aspectRatio: 1, child: LayoutBuilder(builder: (context, constraints) {
        final cell = constraints.maxWidth / 8;
        final movingDestinations = _motions.map((motion) => motion.to).toSet();
        return Stack(fit: StackFit.expand, children: [
          GridView.builder(
            physics: const NeverScrollableScrollPhysics(),
            itemCount: 64,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8),
            itemBuilder: (context, visual) {
              final row = visual ~/ 8;
              final col = visual % 8;
              final file = widget.flipped ? 7 - col : col;
              final rank = widget.flipped ? row : 7 - row;
              final index = rank * 8 + file;
              final square = chess.Square(index);
              return _BoardSquare(
                position: widget.position, square: square, row: row, col: col,
                showCoordinates: widget.showCoordinates,
                selected: widget.selected == index,
                legalTarget: widget.legalTargets.contains(index),
                hidePiece: movingDestinations.contains(square),
                onTap: widget.onSquare == null ? null : () => widget.onSquare!(index),
              );
            },
          ),
          if (widget.shapes.isNotEmpty) AnnotationOverlay(shapes: widget.shapes, flipped: widget.flipped),
          if (_motions.isNotEmpty) Positioned.fill(child: IgnorePointer(child: ExcludeSemantics(
            child: Stack(clipBehavior: Clip.none, children: [for (final motion in _motions)
              _MovingPiece(motion: motion, animation: _controller, flipped: widget.flipped, cell: cell),
            ]),
          ))),
          if (widget.moveMark case final mark?)
            _BoardGradeMarker(key: ValueKey(mark), mark: mark, flipped: widget.flipped, cell: cell),
        ]);
      })),
    ),
  );
}

class _BoardGradeMarker extends StatelessWidget {
  const _BoardGradeMarker({required this.mark, required this.flipped, required this.cell, super.key});
  final BoardMoveMark mark;
  final bool flipped;
  final double cell;

  @override
  Widget build(BuildContext context) {
    final col = flipped ? 7 - mark.square % 8 : mark.square % 8;
    final row = flipped ? mark.square ~/ 8 : 7 - mark.square ~/ 8;
    final reduced = MediaQuery.disableAnimationsOf(context) || !TickerMode.of(context);
    final badge = MarkedMoveText(mark.grade.glyph, grade: mark.grade,
      style: Theme.of(context).textTheme.labelMedium,
      semanticsLabel: '${mark.grade.label} (${mark.grade.glyph}) en ${mark.square.name}');
    return Positioned(
      top: row * cell,
      left: col == 0 ? 0 : null,
      right: col == 0 ? null : (7 - col) * cell,
      child: IgnorePointer(key: ValueKey('board-grade-${mark.square.name}'), child: reduced ? badge :
        TweenAnimationBuilder<double>(tween: Tween(begin: .84, end: 1),
          duration: BoardMotion.gradeDuration, curve: BoardMotion.moveCurve, child: badge,
          builder: (_, scale, child) => Transform.scale(scale: scale, child: child))),
    );
  }
}

class _BoardSquare extends StatelessWidget {
  const _BoardSquare({required this.position, required this.square, required this.row, required this.col,
    required this.selected, required this.legalTarget, required this.hidePiece,
    required this.showCoordinates, this.onTap});
  final chess.Position position;
  final chess.Square square;
  final int row, col;
  final bool selected, legalTarget, hidePiece, showCoordinates;
  final VoidCallback? onTap;

  static const _names = <String, String>{
    'k': 'rey', 'q': 'dama', 'r': 'torre', 'b': 'alfil', 'n': 'caballo', 'p': 'peón',
  };

  @override
  Widget build(BuildContext context) {
    final piece = position.board.pieceAt(square);
    final key = piece?.fenChar.toLowerCase();
    final description = piece == null ? 'vacía' :
        '${_names[key]} ${piece.color == chess.Side.white ? 'blanco' : 'negro'}';
    final light = (row + col).isEven;
    // Standalone boards in tests and host applications may use a plain ThemeData.
    final colors = Theme.of(context).extension<BoardColors>() ?? BoardColors.fallback;
    return Semantics(
      button: onTap != null, selected: selected,
      label: '${square.name}, $description${legalTarget ? ', destino legal' : ''}',
      child: Material(
        key: ValueKey('board-square-${square.name}'),
        color: selected ? colors.selectedSquare : light ? colors.lightSquare : colors.darkSquare,
        child: InkWell(onTap: onTap, child: LayoutBuilder(builder: (context, constraints) => Stack(children: [
          if (legalTarget) Center(child: ExcludeSemantics(child: DecoratedBox(
            decoration: BoxDecoration(shape: BoxShape.circle,
              color: piece == null ? BoardColors.legalDot : Colors.transparent,
              border: piece == null ? null : Border.all(color: BoardColors.legalOutline, width: 3)),
            child: SizedBox(width: constraints.maxWidth * (piece == null ? .25 : .86),
              height: constraints.maxHeight * (piece == null ? .25 : .86)),
          ))),
          if (piece != null && !hidePiece) Center(child: ExcludeSemantics(
            child: _PieceImage(piece: piece, size: constraints.maxWidth * .9))),
          if (selected) const Positioned.fill(child: IgnorePointer(
            child: DecoratedBox(decoration: BoxDecoration(border: Border.fromBorderSide(
              BorderSide(color: BoardColors.selectionOutline, width: 3)))))),
          if (showCoordinates && col == 0) Positioned(top: 1, left: 2, child: ExcludeSemantics(child: Text('${square ~/ 8 + 1}',
            style: const TextStyle(fontSize: 10, color: BoardColors.coordinateInk)))),
          if (showCoordinates && row == 7) Positioned(bottom: 0, right: 2, child: ExcludeSemantics(child: Text(square.name[0],
            style: const TextStyle(fontSize: 10, color: BoardColors.coordinateInk)))),
        ]))),
      ),
    );
  }
}

class _PieceImage extends StatelessWidget {
  const _PieceImage({required this.piece, required this.size});
  final chess.Piece piece;
  final double size;

  @override
  Widget build(BuildContext context) {
    final side = piece.color == chess.Side.white ? 'w' : 'b';
    final role = piece.role.letter.toUpperCase();
    return SvgPicture.asset('assets/pieces/cburnett/$side$role.svg', width: size, height: size);
  }
}

class _MovingPiece extends StatelessWidget {
  const _MovingPiece({required this.motion, required this.animation, required this.flipped, required this.cell});
  final BoardPieceMotion motion;
  final Animation<double> animation;
  final double cell;
  final bool flipped;

  Offset _point(chess.Square square) {
    final file = square % 8;
    final rank = square ~/ 8;
    return Offset((flipped ? 7 - file : file) * cell, (flipped ? rank : 7 - rank) * cell);
  }

  @override
  Widget build(BuildContext context) {
    final from = _point(motion.from);
    final to = _point(motion.to);
    return Positioned(
      left: from.dx, top: from.dy, width: cell, height: cell,
      child: AnimatedBuilder(animation: animation,
        child: RepaintBoundary(key: ValueKey('piece-motion-${motion.from.name}-${motion.to.name}'),
          child: Center(child: _PieceImage(piece: motion.piece, size: cell * .9))),
        builder: (context, child) => Transform.translate(
          offset: (to - from) * BoardMotion.moveCurve.transform(animation.value), child: child,
        ),
      ),
    );
  }
}
