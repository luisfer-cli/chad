import 'package:chad/features/board/game_editor.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const pgn = '[Event "Prueba"]\n[Result "*"]\n\n1. e4 {comentario} e5 (1... c5) 2. Nf3 *';

  testWidgets('permite navegar por las variantes de una partida existente', (tester) async {
    chess.Position? selected;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, readOnly: true, onChanged: (_) {},
        onPositionChanged: (position) => selected = position),
    ))));
    await tester.ensureVisible(find.text('1. e4'));
    await tester.tap(find.text('1. e4'));
    await tester.pumpAndSettle();
    expect(find.text('1... e5'), findsOneWidget);
    expect(find.text('1... c5'), findsOneWidget);
    await tester.ensureVisible(find.text('1... c5'));
    await tester.tap(find.text('1... c5'));
    await tester.pumpAndSettle();
    expect(selected, isNotNull);
    expect(selected!.board.pieceAt(chess.Square.parse('c5')!), isNotNull);
  });

  testWidgets('la navegación no modifica el PGN', (tester) async {
    String? changed;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, onChanged: (value) => changed = value),
    ))));
    await tester.ensureVisible(find.text('1. e4'));
    await tester.tap(find.text('1. e4'));
    await tester.pumpAndSettle();
    expect(changed, isNull);
  });
}
