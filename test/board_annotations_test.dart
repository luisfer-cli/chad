import 'package:chad/models/board_annotations.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter_test/flutter_test.dart';

void main() {
  final arrow = chess.PgnCommentShape(color: chess.CommentShapeColor.green,
      from: chess.Square.parse('e2')!, to: chess.Square.parse('e4')!);
  final marked = chess.PgnCommentShape(color: chess.CommentShapeColor.red,
      from: chess.Square.parse('d5')!, to: chess.Square.parse('d5')!);

  test('lee flechas y casillas de varios comentarios', () {
    final shapes = BoardAnnotations.read(['Idea [%cal Ge2e4, Bc1g5]', '[%csl Rd5]']);
    expect(shapes, containsAll([arrow, marked]));
    expect(shapes.length, 3);
  });

  test('añade y quita una marca sin alterar texto ni otros comandos', () {
    final comments = ['Plan [%clk 0:03:00] [%cal Ge2e4,Rd1d8] final', '[%csl Rd5]'];
    final without = BoardAnnotations.toggle(comments, arrow);
    expect(without.first, 'Plan [%clk 0:03:00] [%cal Rd1d8] final');
    expect(without.last, comments.last);
    final restored = BoardAnnotations.toggle(without, arrow);
    expect(BoardAnnotations.read(restored), containsAll([arrow, marked]));
    expect(restored.first, without.first);
  });

  test('no interpreta ni elimina directivas mal formadas', () {
    final comments = ['[%cal Ge2e9,foo] [%csl Re4]'];
    expect(BoardAnnotations.read(comments).length, 1);
    expect(BoardAnnotations.toggle(comments, arrow).first, comments.first);
  });
}
