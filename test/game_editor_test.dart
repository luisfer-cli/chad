import 'package:chad/features/board/game_editor.dart';
import 'package:chad/models/board_annotations.dart';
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

  testWidgets('muestra las marcas asociadas a cada posición', (tester) async {
    const annotated = '[Event "Prueba"]\n[Result "*"]\n\n'
        '{[%csl Ra1]} 1. e4 {[%cal Ge2e4]} e5 *';
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: annotated, readOnly: true, onChanged: (_) {}),
    ))));
    expect(find.text('Casilla a1, marca roja'), findsOneWidget);
    await tester.ensureVisible(find.text('1. e4'));
    await tester.tap(find.text('1. e4'));
    await tester.pumpAndSettle();
    expect(find.text('Casilla a1, marca roja'), findsNothing);
    expect(find.text('Flecha verde de e2 a e4'), findsOneWidget);
  });

  testWidgets('crea y guarda una marca en la posición inicial', (tester) async {
    String? changed;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(onChanged: (value) => changed = value),
    ))));
    await tester.tap(find.text('Casilla'));
    await tester.pumpAndSettle();
    final square = find.bySemanticsLabel('e4, vacía');
    await tester.ensureVisible(square);
    await tester.tap(square);
    await tester.pumpAndSettle();
    expect(changed, contains('[%csl Ge4]'));
    final parsed = chess.PgnGame.parsePgn('[Event "Prueba"]\n\n$changed *');
    expect(BoardAnnotations.read(parsed.comments).single.from.name, 'e4');
  });

  testWidgets('crea, gira y elimina una flecha sin perder comentarios', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? changed;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, onChanged: (value) => changed = value),
    ))));
    await tester.tap(find.text('1. e4'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Flecha'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('e2, vacía'));
    await tester.tap(find.bySemanticsLabel('e4, peón blanco'));
    await tester.pumpAndSettle();
    expect(changed, contains('[%cal Ge2e4]'));
    expect(changed, contains('comentario'));
    expect(find.text('Flecha verde de e2 a e4'), findsOneWidget);
    await tester.tap(find.byTooltip('Girar tablero'));
    await tester.pumpAndSettle();
    expect(find.text('Flecha verde de e2 a e4'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Quitar Flecha verde de e2 a e4'));
    await tester.tap(find.byTooltip('Quitar Flecha verde de e2 a e4'));
    await tester.pumpAndSettle();
    expect(changed, isNot(contains('[%cal Ge2e4]')));
    expect(changed, contains('comentario'));
  });

  testWidgets('abre una coincidencia en una variante', (tester) async {
    final initial = chess.Chess.initial;
    final e4 = initial.play(initial.parseSan('e4')!);
    final c5 = e4.play(e4.parseSan('c5')!);
    chess.Position? current;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, initialFen: c5.fen, readOnly: true,
        onChanged: (_) {}, onPositionChanged: (position) => current = position),
    ))));
    await tester.pump();
    expect(current?.fen, c5.fen);
    expect(find.text('1... c5'), findsOneWidget);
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
