import 'package:chad/features/board/game_editor.dart';
import 'package:chad/features/board/chess_board.dart';
import 'package:chad/models/board_annotations.dart';
import 'package:chad/models/move_grade.dart';
import 'package:chad/services/app_settings.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _openEditMenu(WidgetTester tester, {bool readOnly = false}) async {
  final menu = find.byTooltip(readOnly ? 'Comentarios' : 'Edición del PGN');
  await tester.ensureVisible(menu);
  await tester.tap(menu);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

Future<void> _editAction(WidgetTester tester, String text, {bool readOnly = false}) async {
  await _openEditMenu(tester, readOnly: readOnly);
  await tester.tap(find.text(text));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  const pgn = '[Event "Prueba"]\n[Result "*"]\n\n1. e4 {comentario} e5 (1... c5) 2. Nf3 *';

  testWidgets('modo oculto permite avanzar y se conserva al cambiar de partida', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final settings = AppSettings();
    addTearDown(settings.dispose);
    Widget editor(String source) => SettingsScope(settings: settings, child: MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: GameEditor(key: ValueKey(source),
        initialPgn: source, onChanged: (_) {}, analysis: const Text('Análisis del motor')))),
    ));
    await tester.pumpWidget(editor(pgn));
    expect(find.text('('), findsOneWidget);
    await tester.tap(find.byTooltip('Ocultar jugadas'));
    await tester.pump();
    expect(find.byKey(const ValueKey('move-tree-panel')), findsNothing);
    expect(find.text('Análisis del motor'), findsNothing);
    await tester.tap(find.byTooltip('Siguiente'));
    await tester.pump();
    expect(find.bySemanticsLabel('e4, peón blanco'), findsOneWidget);
    expect(find.textContaining('1. e4'), findsNothing);
    await tester.tap(find.byTooltip('Ir al final de la línea'));
    await tester.pump();
    expect(find.bySemanticsLabel('f3, caballo blanco'), findsOneWidget);
    await tester.pumpWidget(editor('1. d4 d5 1/2-1/2'));
    expect(find.byTooltip('Mostrar jugadas'), findsOneWidget);
    expect(find.text('½-½'), findsNothing);
    await tester.tap(find.byTooltip('Mostrar jugadas'));
    await tester.pump();
    expect(find.text('1. d4'), findsOneWidget);
    expect(find.text('½-½'), findsOneWidget);
    expect(find.text('Análisis del motor'), findsOneWidget);
  });

  testWidgets('jugadas compactas y motor debajo conservan navegación accesible', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, readOnly: true, onChanged: (_) {},
        analysis: const Text('Análisis del motor')),
    ))));
    final tree = find.byKey(const ValueKey('move-tree-panel'));
    expect(find.text('Inicio'), findsNothing);
    expect(tester.getTopLeft(find.text('Análisis del motor')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(tree).dy));
    await tester.ensureVisible(find.text('1. e4'));
    await tester.tap(find.text('1. e4'));
    await tester.pump();
    final selected = find.byWidgetPredicate((widget) => widget is Semantics &&
      widget.properties.label == '1. e4' && widget.properties.selected == true);
    expect(selected, findsOneWidget);
    expect(find.descendant(of: selected, matching: find.byIcon(Icons.check)), findsNothing);
    expect(tester.getSize(selected).height, greaterThanOrEqualTo(44));
    final start = find.byWidgetPredicate((widget) => widget is Semantics &&
      widget.properties.label == 'Inicio' && widget.properties.button == true);
    expect(find.descendant(of: start, matching: find.byIcon(Icons.first_page)), findsOneWidget);
    await tester.tap(start);
    await tester.pump();
    expect(find.byWidgetPredicate((widget) => widget is Semantics &&
      widget.properties.label == 'Inicio' && widget.properties.selected == true), findsOneWidget);
  });

  testWidgets('el atajo de variantes abre una rama sin buscarla en la lista', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    chess.Position? position;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, readOnly: true, onChanged: (_) {},
        onPositionChanged: (value) => position = value),
    ))));
    await tester.tap(find.byTooltip('Siguiente'));
    await tester.pump();
    await tester.tap(find.byTooltip('Elegir variante'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('c5'));
    await tester.pump();
    expect(position?.board.pieceAt(chess.Square.parse('c5')!), isNotNull);
  });

  testWidgets('permite navegar por las variantes de una partida existente', (tester) async {
    chess.Position? selected;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, readOnly: true, onChanged: (_) {},
        onPositionChanged: (position) => selected = position),
    ))));
    await tester.ensureVisible(find.text('1. e4'));
    await tester.tap(find.text('1. e4'));
    await tester.pumpAndSettle();
    expect(find.text('e5'), findsOneWidget);
    expect(find.text('1... c5'), findsOneWidget);
    await tester.ensureVisible(find.text('1... c5'));
    await tester.tap(find.text('1... c5'));
    await tester.pumpAndSettle();
    expect(selected, isNotNull);
    expect(selected!.board.pieceAt(chess.Square.parse('c5')!), isNotNull);
  });

  testWidgets('el árbol integrado permite navegar directamente a una variante', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    chess.Position? selected;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, readOnly: true, onChanged: (_) {},
        onPositionChanged: (position) => selected = position),
    ))));
    await tester.ensureVisible(find.text('1... c5'));
    await tester.tap(find.text('1... c5'));
    await tester.pumpAndSettle();
    expect(selected!.board.pieceAt(chess.Square.parse('c5')!), isNotNull);
  });

  testWidgets('muestra toda la línea y permite saltar a una jugada futura', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    chess.Position? selected;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, readOnly: true, onChanged: (_) {},
        onPositionChanged: (position) => selected = position),
    ))));
    expect(find.text('1. e4'), findsOneWidget);
    expect(find.text('e5'), findsOneWidget);
    expect(find.text('1... c5'), findsOneWidget);
    expect(find.text('2. Nf3'), findsOneWidget);
    await tester.ensureVisible(find.text('2. Nf3'));
    await tester.tap(find.text('2. Nf3'));
    await tester.pumpAndSettle();
    expect(selected!.board.pieceAt(chess.Square.parse('f3')!), isNotNull);
    expect(find.byWidgetPredicate((widget) => widget is Semantics &&
      widget.properties.label == '2. Nf3' && widget.properties.selected == true), findsOneWidget);
  });

  testWidgets('eliminar otra variante mantiene la posición actual', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    chess.Position? selected;
    String? updated;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, onChanged: (_) {}, onPgnChanged: (value) => updated = value,
        onPositionChanged: (position) => selected = position),
    ))));
    await tester.ensureVisible(find.text('2. Nf3'));
    await tester.tap(find.text('2. Nf3'));
    await tester.pumpAndSettle();
    final fen = selected!.fen;
    await tester.ensureVisible(find.text('1... c5'));
    await tester.longPress(find.text('1... c5'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar variante'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
    expect(selected!.fen, fen);
    expect(updated, isNot(contains('c5')));
    expect(find.text('2. Nf3'), findsOneWidget);
  });

  testWidgets('hacer principal una variante distinta conserva la posición seleccionada', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    chess.Position? selected;
    String? updated;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, onChanged: (_) {}, onPgnChanged: (value) => updated = value,
        onPositionChanged: (position) => selected = position),
    ))));
    await tester.ensureVisible(find.text('e5'));
    await tester.tap(find.text('e5'));
    await tester.pumpAndSettle();
    final fen = selected!.fen;
    await tester.ensureVisible(find.text('1... c5'));
    await tester.longPress(find.text('1... c5'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hacer principal'));
    await tester.pumpAndSettle();
    expect(selected!.fen, fen);
    expect(chess.PgnGame.parsePgn(updated!).moves.children.first.children.first.data.san, 'c5');
    expect(find.byWidgetPredicate((widget) => widget is Semantics &&
      widget.properties.label == '1... e5' && widget.properties.selected == true), findsOneWidget);
  });

  testWidgets('el árbol integrado muestra variantes y subvariantes entre paréntesis', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const tree = '[Event "Ramas"]\n\n1. e4 e5 (1... c5 2. Nf3 (2. Nc3) d6) 2. Nf3 *';
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: tree, readOnly: true, onChanged: (_) {}),
    ))));
    expect(find.text('1... c5'), findsOneWidget);
    expect(find.text('2. Nc3'), findsOneWidget);
    expect(find.text('('), findsNWidgets(2));
    expect(find.text(')'), findsNWidgets(2));
  });

  testWidgets('el árbol se desplaza a la posición actual en partidas largas', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final moves = List.generate(30, (index) => index.isEven
      ? '${index + 1}. Nf3 Nf6' : '${index + 1}. Ng1 Ng8').join(' ');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: '[Event "Larga"]\n\n$moves *', readOnly: true, onChanged: (_) {}),
    ))));
    await tester.ensureVisible(find.byTooltip('Ir al final de la línea'));
    await tester.tap(find.byTooltip('Ir al final de la línea'));
    await tester.pump();
    await tester.pump();
    expect(find.text('30. Ng1'), findsOneWidget);
    expect(find.byWidgetPredicate((widget) => widget is Semantics &&
      widget.properties.label == '30... Ng8' && widget.properties.selected == true), findsOneWidget);
  });

  testWidgets('el árbol largo se desplaza sin mover el tablero', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final moves = List.generate(30, (index) => index.isEven
      ? '${index + 1}. Nf3 Nf6' : '${index + 1}. Ng1 Ng8').join(' ');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: '[Event "Larga"]\n\n$moves *', readOnly: true, onChanged: (_) {}),
    ))));
    await tester.ensureVisible(find.byKey(const ValueKey('move-tree-panel')));
    await tester.pump();
    final boardTop = tester.getTopLeft(find.byType(ChessBoard)).dy;
    await tester.dragUntilVisible(find.text('30. Ng1'), find.byKey(const ValueKey('move-tree-list')),
      const Offset(0, -180), maxIteration: 30);
    expect(find.text('30. Ng1'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(ChessBoard)).dy, closeTo(boardTop, 0.1));
  });

  testWidgets('muestra las marcas asociadas a cada posición', (tester) async {
    const annotated = '[Event "Prueba"]\n[Result "*"]\n\n'
        '{[%csl Ra1]} 1. e4 {[%cal Ge2e4]} e5 *';
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: annotated, readOnly: true, onChanged: (_) {}),
    ))));
    var shapes = tester.widget<ChessBoard>(find.byType(ChessBoard)).shapes;
    expect(shapes.single.from.name, 'a1');
    expect(shapes.single.color, chess.CommentShapeColor.red);
    await tester.ensureVisible(find.text('1. e4'));
    await tester.tap(find.text('1. e4'));
    await tester.pumpAndSettle();
    shapes = tester.widget<ChessBoard>(find.byType(ChessBoard)).shapes;
    expect(shapes.single.from.name, 'e2');
    expect(shapes.single.to.name, 'e4');
  });

  testWidgets('la paleta flota sin desplazar las herramientas y permite elegir color', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? changed;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(onChanged: (value) => changed = value),
    ))));
    final tool = find.byTooltip('Marcar casilla');
    final before = tester.getTopLeft(tool);
    await tester.tap(tool);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(tool), before);
    expect(tester.getBottomLeft(find.byTooltip('Color Rojo')).dy, lessThanOrEqualTo(before.dy));
    await tester.tap(find.byTooltip('Color Rojo'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(tool), before);
    await tester.tap(find.bySemanticsLabel('e4, vacía'));
    await tester.pumpAndSettle();
    expect(changed, contains('[%csl Re4]'));
  });

  testWidgets('crea y guarda una marca en la posición inicial', (tester) async {
    String? changed;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(onChanged: (value) => changed = value),
    ))));
    await tester.tap(find.byTooltip('Marcar casilla'));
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
    await tester.tap(find.byTooltip('Dibujar flecha'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('e2, vacía'));
    await tester.tap(find.bySemanticsLabel('e4, peón blanco'));
    await tester.pumpAndSettle();
    expect(changed, contains('[%cal Ge2e4]'));
    expect(changed, contains('comentario'));
    expect(tester.widget<ChessBoard>(find.byType(ChessBoard)).shapes, hasLength(1));
    await tester.tap(find.byTooltip('Girar tablero'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChessBoard>(find.byType(ChessBoard)).shapes, hasLength(1));
    await tester.tap(find.bySemanticsLabel('e2, vacía'));
    await tester.tap(find.bySemanticsLabel('e4, peón blanco'));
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

  testWidgets('añade un comentario a la posición y conserva el PGN', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? updated;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, onChanged: (_) {}, onPgnChanged: (value) => updated = value),
    ))));
    await _editAction(tester, 'Añadir comentario');
    await tester.enterText(find.byType(TextField), 'Plan central');
    await tester.tap(find.text('Añadir'));
    await tester.pumpAndSettle();
    expect(updated, contains('Plan central'));
    expect(updated, contains('comentario'));
    expect(updated, contains('c5'));
  });

  testWidgets('edita un comentario sin perder marcas', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? updated;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: '[Event "Prueba"]\n\n{idea [%csl Ge4]} 1. e4 *',
        onChanged: (_) {}, onPgnChanged: (value) => updated = value),
    ))));
    expect(find.text('idea'), findsOneWidget);
    await _editAction(tester, 'Ver comentarios');
    await tester.tap(find.text('Editar comentario'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Nueva idea');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(updated, contains('Nueva idea'));
    expect(updated, contains('[%csl Ge4]'));
  });

  testWidgets('elimina una variante sin borrar la línea principal', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? updated;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, onChanged: (_) {}, onPgnChanged: (value) => updated = value),
    ))));
    await tester.ensureVisible(find.text('1. e4'));
    await tester.tap(find.text('1. e4'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('1... c5'));
    await tester.tap(find.text('1... c5'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1... c5'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar variante'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
    expect(updated, isNot(contains('c5')));
    expect(updated, contains('e5'));
    expect(updated, contains('comentario'));
  });

  testWidgets('incorpora la línea del motor sin perder variantes ni comentarios', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = GameEditorController();
    String? changed;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, controller: controller, onChanged: (_) {},
        onPgnChanged: (value) => changed = value),
    ))));
    final fen = chess.Chess.initial.fen;
    expect(controller.addEngineLine(fen, ['d2d4', 'd7d5']), isTrue);
    await tester.pump();
    expect(changed, contains('d4'));
    expect(changed, contains('d5'));
    expect(changed, contains('c5'));
    expect(changed, contains('comentario'));
    final before = changed;
    expect(controller.addEngineLine(fen, ['g1f3', 'e2e4']), isFalse);
    expect(changed, before);
    expect(controller.addEngineLine('$fen ', ['d2d4']), isFalse);
  });

  testWidgets('deshacer y rehacer conservan jugadas y descartan el futuro al crear otra línea', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String moves = '';
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(onChanged: (value) => moves = value),
    ))));
    await tester.tap(find.bySemanticsLabel('e2, peón blanco'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('e4, vacía, destino legal'));
    await tester.pumpAndSettle();
    expect(moves, contains('e4'));
    await _editAction(tester, 'Deshacer');
    expect(moves, isNot(contains('e4')));
    expect(find.bySemanticsLabel('e2, peón blanco'), findsOneWidget);
    await _editAction(tester, 'Rehacer');
    expect(moves, contains('e4'));
    await _editAction(tester, 'Deshacer');
    await tester.tap(find.bySemanticsLabel('d2, peón blanco'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('d4, vacía, destino legal'));
    await tester.pumpAndSettle();
    expect(moves, contains('d4'));
    await _openEditMenu(tester);
    final redoItem = find.ancestor(of: find.text('Rehacer'), matching: find.byType(PopupMenuItem<VoidCallback>));
    expect(tester.widget<PopupMenuItem<VoidCallback>>(redoItem).enabled, isFalse);
  });

  testWidgets('deshacer y rehacer también restauran calificaciones', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? updated;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, onChanged: (_) {}, onPgnChanged: (value) => updated = value),
    ))));
    await tester.ensureVisible(find.text('1. e4'));
    await tester.tap(find.text('1. e4'));
    await tester.pumpAndSettle();
    await _editAction(tester, 'Calificar jugada');
    await tester.tap(find.text('!!  Brillante'));
    await tester.pumpAndSettle();
    expect(chess.PgnGame.parsePgn(updated!).moves.children.first.data.nags, contains(3));
    await _editAction(tester, 'Deshacer');
    expect(chess.PgnGame.parsePgn(updated!).moves.children.first.data.nags ?? [], isNot(contains(3)));
    await _editAction(tester, 'Rehacer');
    expect(chess.PgnGame.parsePgn(updated!).moves.children.first.data.nags, contains(3));
  });

  testWidgets('la sugerencia del motor es temporal y no modifica el PGN', (tester) async {
    String? changed;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(engineMove: 'e2e4', onChanged: (value) => changed = value),
    ))));
    final board = tester.widget<ChessBoard>(find.byType(ChessBoard));
    expect(board.shapes.single.from.name, 'e2');
    expect(board.shapes.single.to.name, 'e4');
    expect(find.bySemanticsLabel('Stockfish sugiere e2 a e4'), findsOneWidget);
    expect(changed, isNull);
  });

  testWidgets('los comentarios se consultan desde la barra sin alterar el recorrido', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, readOnly: true, onChanged: (_) {}),
    ))));
    await tester.ensureVisible(find.text('1. e4'));
    await tester.tap(find.text('1. e4'));
    await tester.pumpAndSettle();
    await _editAction(tester, 'Ver comentarios', readOnly: true);
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('comentario')), findsOneWidget);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.text('1. e4'), findsOneWidget);
  });

  testWidgets('califica una jugada y conserva otros NAG del PGN', (tester) async {
    String? updated;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: '[Event "Prueba"]\n\n1. e4 \$14 e5 *',
        onChanged: (_) {}, onPgnChanged: (value) => updated = value),
    ))));
    await tester.ensureVisible(find.text('1. e4'));
    await tester.tap(find.text('1. e4'));
    await tester.pumpAndSettle();
    await _editAction(tester, 'Calificar jugada');
    await tester.tap(find.text('!!  Brillante'));
    await tester.pumpAndSettle();
    final game = chess.PgnGame.parsePgn(updated!);
    expect(game.moves.children.first.data.nags, containsAll([14, 3]));
    expect(find.text('1. e4!!'), findsOneWidget);
    await _editAction(tester, 'Calificar jugada');
    await tester.tap(find.text('Quitar calificación'));
    await tester.pumpAndSettle();
    expect(chess.PgnGame.parsePgn(updated!).moves.children.first.data.nags, [14]);
  });

  testWidgets('los extremos navegan hasta el inicio y el final de la línea', (tester) async {
    chess.Position? current;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, readOnly: true, onChanged: (_) {},
        onPositionChanged: (position) => current = position),
    ))));
    await tester.ensureVisible(find.byTooltip('Ir al final de la línea'));
    await tester.tap(find.byTooltip('Ir al final de la línea'));
    await tester.pumpAndSettle();
    expect(current!.board.pieceAt(chess.Square.parse('f3')!), isNotNull);
    await tester.tap(find.byTooltip('Ir al inicio'));
    await tester.pumpAndSettle();
    expect(current!.fen, chess.Chess.initial.fen);
  });

  testWidgets('una pulsación larga abre acciones de la jugada', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: pgn, onChanged: (_) {}),
    ))));
    await tester.ensureVisible(find.text('1. e4'));
    await tester.tap(find.text('1. e4'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('1. e4'));
    await tester.longPress(find.text('1. e4'));
    await tester.pumpAndSettle();
    expect(find.text('Eliminar variante'), findsOneWidget);
  });

  testWidgets('abre el FEN desde el turno de negras sin girar cada jugada', (tester) async {
    final initial = chess.Chess.initial;
    final fen = initial.play(initial.parseSan('e4')!).fen;
    final controller = GameEditorController();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: GameEditor(
      initialPgn: pgn, initialFen: fen, controller: controller, readOnly: true, onChanged: (_) {},
    )))));
    expect(tester.widget<ChessBoard>(find.byType(ChessBoard)).flipped, isTrue);
    expect(controller.seekMainline(2), isTrue);
    await tester.pump();
    expect(tester.widget<ChessBoard>(find.byType(ChessBoard)).position.turn, chess.Side.white);
    expect(tester.widget<ChessBoard>(find.byType(ChessBoard)).flipped, isTrue);
  });

  testWidgets('resalta un NAG en la notación y en el destino al jugar esa jugada', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: GameEditor(
      initialPgn: '1. e4? e5 *', readOnly: true, onChanged: (_) {},
    )))));
    final marker = find.byKey(const ValueKey('board-grade-e4'));
    expect(marker, findsNothing);
    await tester.tap(find.byTooltip('Siguiente'));
    await tester.pump();
    final board = tester.widget<ChessBoard>(find.byType(ChessBoard));
    expect(board.moveMark?.grade, MoveGrade.mistake);
    expect(find.descendant(of: marker, matching: find.text('?')), findsOneWidget);
    expect(find.text('1. e4?'), findsOneWidget);
    await tester.tap(find.byTooltip('Siguiente'));
    await tester.pump();
    expect(marker, findsNothing);
  });

  testWidgets('un parche de análisis se revierte entero con Deshacer', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = GameEditorController();
    String? current;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: GameEditor(
      initialPgn: pgn, controller: controller, onChanged: (_) {}, onPgnChanged: (raw) => current = raw,
    )))));
    expect(controller.applyPgnPatch((raw) => raw.replaceFirst('e4', 'e4 \$2')), isTrue);
    await tester.pump();
    expect(chess.PgnGame.parsePgn(current!).moves.children.first.data.nags, contains(2));
    await _editAction(tester, 'Deshacer');
    expect(chess.PgnGame.parsePgn(current!).moves.children.first.data.nags ?? [], isEmpty);
    expect(current, contains('comentario'));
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
