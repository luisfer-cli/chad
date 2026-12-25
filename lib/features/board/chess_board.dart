import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import 'annotation_overlay.dart';

/// A single board shared by the editor, analysis board and game review.
class ChessBoard extends StatelessWidget {
  const ChessBoard({required this.position, this.flipped = false, this.selected,
    this.onSquare, this.shapes = const [], this.legalTargets = const {}, super.key});

  final chess.Position position;
  final bool flipped;
  final int? selected;
  final ValueChanged<int>? onSquare;
  final List<chess.PgnCommentShape> shapes;
  final Set<int> legalTargets;

  static const _icons = <String, FaIconData>{
    'k': FontAwesomeIcons.chessKing, 'q': FontAwesomeIcons.chessQueen,
    'r': FontAwesomeIcons.chessRook, 'b': FontAwesomeIcons.chessBishop,
    'n': FontAwesomeIcons.chessKnight, 'p': FontAwesomeIcons.chessPawn,
  };
  static const _names = <String, String>{
    'k': 'rey', 'q': 'dama', 'r': 'torre', 'b': 'alfil',
    'n': 'caballo', 'p': 'peón',
  };

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: (MediaQuery.sizeOf(context).height * 0.65).clamp(0.0, 640.0)),
      child: AspectRatio(
        aspectRatio: 1,
        child: Stack(fit: StackFit.expand, children: [
        GridView.builder(
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 64,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8),
          itemBuilder: (context, visual) {
            final row = visual ~/ 8;
            final col = visual % 8;
            final file = flipped ? 7 - col : col;
            final rank = flipped ? row : 7 - row;
            final index = rank * 8 + file;
            final piece = position.board.pieceAt(chess.Square(index));
            final key = piece?.fenChar[0].toLowerCase();
            final coordinate = '${'abcdefgh'[file]}${rank + 1}';
            final description = piece == null ? 'vacía' :
                '${_names[key]} ${piece.color == chess.Side.white ? 'blanco' : 'negro'}';
            final light = (row + col).isEven;
            return Semantics(
              button: onSquare != null,
              selected: selected == index,
              label: '$coordinate, $description${legalTargets.contains(index) ? ', destino legal' : ''}',
              child: Material(
                color: selected == index ? const Color(0xFFD5B95C) :
                    light ? const Color(0xFFE9E4D4) : const Color(0xFF64816D),
                child: InkWell(
                  onTap: onSquare == null ? null : () => onSquare!(index),
                  child: LayoutBuilder(builder: (context, constraints) => Stack(children: [
                    if (legalTargets.contains(index)) Center(child: ExcludeSemantics(child: DecoratedBox(
                      decoration: BoxDecoration(shape: BoxShape.circle,
                        color: piece == null ? const Color(0x99303C30) : Colors.transparent,
                        border: piece == null ? null : Border.all(color: const Color(0xCC303C30), width: 3)),
                      child: SizedBox(width: constraints.maxWidth * (piece == null ? .25 : .86),
                        height: constraints.maxHeight * (piece == null ? .25 : .86)),
                    ))),
                    if (piece != null) Center(child: ExcludeSemantics(child: FaIcon(
                      _icons[key], size: constraints.maxWidth * .65,
                      color: piece.color == chess.Side.white ? const Color(0xFFFFF9EA) : const Color(0xFF17251E),
                      shadows: const [Shadow(color: Colors.black54, blurRadius: 2)],
                    ))),
                    if (selected == index) const Positioned.fill(child: IgnorePointer(
                      child: DecoratedBox(decoration: BoxDecoration(border: Border.fromBorderSide(
                        BorderSide(color: Color(0xFF17251E), width: 3)))))),
                    if (col == 0) Positioned(top: 1, left: 2, child: ExcludeSemantics(child: Text('${rank + 1}',
                      style: TextStyle(fontSize: 10, color: light ? const Color(0xFF17251E) : Colors.white)))),
                    if (row == 7) Positioned(bottom: 0, right: 2, child: ExcludeSemantics(child: Text('abcdefgh'[file],
                      style: TextStyle(fontSize: 10, color: light ? const Color(0xFF17251E) : Colors.white)))),
                  ])),
                ),
              ),
            );
          },
        ),
        if (shapes.isNotEmpty) AnnotationOverlay(shapes: shapes, flipped: flipped),
        ]),
      ),
    ),
  );
}
