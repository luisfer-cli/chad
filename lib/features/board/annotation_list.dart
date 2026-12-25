import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

/// Textual equivalent of board overlays; also offers an accessible remove action.
class AnnotationList extends StatelessWidget {
  const AnnotationList({required this.shapes, this.onRemove, super.key});
  final List<chess.PgnCommentShape> shapes;
  final ValueChanged<chess.PgnCommentShape>? onRemove;

  String _description(chess.PgnCommentShape shape) {
    final color = switch (shape.color) {
      chess.CommentShapeColor.green => 'verde',
      chess.CommentShapeColor.red => 'roja',
      chess.CommentShapeColor.yellow => 'amarilla',
      chess.CommentShapeColor.blue => 'azul',
    };
    return shape.from == shape.to ? 'Casilla ${shape.from.name}, marca $color' :
        'Flecha $color de ${shape.from.name} a ${shape.to.name}';
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text('Marcas de esta posición', style: Theme.of(context).textTheme.titleSmall),
    Wrap(spacing: 8, children: [
      for (final shape in shapes)
        InputChip(label: Text(_description(shape)),
          deleteButtonTooltipMessage: 'Quitar ${_description(shape)}',
          onDeleted: onRemove == null ? null : () => onRemove!(shape)),
    ]),
  ]);
}
