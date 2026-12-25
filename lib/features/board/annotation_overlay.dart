import 'dart:math' as math;

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

class AnnotationOverlay extends StatelessWidget {
  const AnnotationOverlay({required this.shapes, required this.flipped, super.key});
  final List<chess.PgnCommentShape> shapes;
  final bool flipped;

  @override
  Widget build(BuildContext context) => IgnorePointer(child: ExcludeSemantics(
    child: CustomPaint(painter: _AnnotationPainter(shapes, flipped), size: Size.infinite),
  ));
}

class _AnnotationPainter extends CustomPainter {
  _AnnotationPainter(this.shapes, this.flipped);
  final List<chess.PgnCommentShape> shapes;
  final bool flipped;

  Color _color(chess.CommentShapeColor color) => switch (color) {
    chess.CommentShapeColor.green => const Color(0xC000853D),
    chess.CommentShapeColor.red => const Color(0xD0CF2525),
    chess.CommentShapeColor.yellow => const Color(0xE0C58B00),
    chess.CommentShapeColor.blue => const Color(0xD00065C8),
  };

  Offset _center(chess.Square square, Size size) {
    final file = 'abcdefgh'.indexOf(square.name[0]);
    final rank = int.parse(square.name[1]) - 1;
    final col = flipped ? 7 - file : file;
    final row = flipped ? rank : 7 - rank;
    return Offset((col + .5) * size.width / 8, (row + .5) * size.height / 8);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cell = math.min(size.width, size.height) / 8;
    for (final shape in shapes) {
      final from = _center(shape.from, size);
      final to = _center(shape.to, size);
      final paint = Paint()..color = _color(shape.color)..strokeCap = StrokeCap.round;
      if (shape.from == shape.to) {
        paint..style = PaintingStyle.stroke..strokeWidth = cell * .09;
        canvas.drawCircle(from, cell * .38, paint);
      } else {
        final delta = to - from;
        final direction = delta / delta.distance;
        final end = to - direction * cell * .13;
        final base = end - direction * cell * .28;
        final perpendicular = Offset(-direction.dy, direction.dx);
        paint..style = PaintingStyle.stroke..strokeWidth = cell * .13;
        canvas.drawLine(from, base, paint);
        paint.style = PaintingStyle.fill;
        canvas.drawPath(Path()..moveTo(end.dx, end.dy)
          ..lineTo((base + perpendicular * cell * .18).dx, (base + perpendicular * cell * .18).dy)
          ..lineTo((base - perpendicular * cell * .18).dx, (base - perpendicular * cell * .18).dy)
          ..close(), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AnnotationPainter oldDelegate) =>
      oldDelegate.shapes != shapes || oldDelegate.flipped != flipped;
}
