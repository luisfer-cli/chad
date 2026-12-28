import 'package:chad/features/board/game_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final layouts = <(String, Size, bool, double)>[
    ('teléfono vertical', const Size(390, 844), false, 1),
    ('teléfono horizontal', const Size(720, 360), true, 1),
    ('horizontal compacto', const Size(568, 320), true, 1),
    ('tableta vertical', const Size(800, 1200), false, 1),
    ('tableta vertical grande', const Size(1024, 1366), false, 1),
    ('tableta horizontal', const Size(1280, 800), true, 1),
    ('tableta vertical con texto grande', const Size(800, 1200), false, 2),
    ('horizontal con texto grande', const Size(720, 360), true, 2),
  ];

  testWidgets('conserva la partida al rotar una tableta', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(onChanged: (_) {}),
    ))));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('e2, peón blanco'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('e4, vacía, destino legal'));
    await tester.pump();
    expect(find.bySemanticsLabel('e4, peón blanco'), findsOneWidget);
    tester.view.physicalSize = const Size(1200, 800);
    await tester.pump();
    expect(find.bySemanticsLabel('e4, peón blanco'), findsOneWidget);
    expect(find.text('1. e4'), findsOneWidget);
  });

  testWidgets('el análisis lateral se desplaza sin mover las flechas', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(720, 360);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(onChanged: (_) {}, initialPgn: '[Event "Prueba"]\n\n1. e4 e5 *',
        analysis: const SizedBox(height: 580, child: Align(alignment: Alignment.bottomCenter,
          child: Text('Última línea del análisis')))),
    ))));
    await tester.pump();
    final next = find.byTooltip('Siguiente');
    final previous = find.byTooltip('Anterior');
    final dock = tester.getRect(next);
    final sidebar = find.byKey(const ValueKey('board-sidebar-scroll'));
    final analysis = find.text('Última línea del análisis');
    final oldY = tester.getTopLeft(analysis).dy;
    // Drag from the actions, away from the independently scrollable move tree.
    await tester.dragFrom(tester.getCenter(find.byTooltip('Ocultar jugadas')), const Offset(0, -120));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getTopLeft(analysis).dy, lessThan(oldY));
    expect(tester.getRect(next), dock);
    expect(sidebar, findsOneWidget);
    await tester.tap(next);
    await tester.pump();
    expect(find.bySemanticsLabel('e4, peón blanco'), findsOneWidget);
    await tester.tap(previous);
    await tester.pump();
    expect(find.bySemanticsLabel('e2, peón blanco'), findsOneWidget);
  });

  testWidgets('la lista sigue la jugada activa y el código ECO no cambia de lugar', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(720, 360);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final moves = List.generate(24, (i) => '${i + 1}. ${i.isEven ? 'Nf3 Nf6' : 'Ng1 Ng8'}').join(' ');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: GameEditor(initialPgn: '[Event "Seguimiento"]\n\n$moves *', onChanged: (_) {}),
    ))));
    await tester.pump();
    final eco = find.byKey(const ValueKey('eco-value'));
    final origin = tester.getTopLeft(eco);
    final scroll = tester.widget<SingleChildScrollView>(find.byKey(const ValueKey('move-tree-list'))).controller!;
    expect(scroll.offset, 0);
    await tester.tap(find.byTooltip('Ir al final de la línea'));
    await tester.pump();
    await tester.pump();
    expect(scroll.offset, greaterThan(0));
    expect(tester.getTopLeft(eco), origin);
    expect(tester.widget<Text>(eco).data, matches(r'^(—|[A-E]\d{2} · .+)$'));
    await tester.tap(find.byTooltip('Ir al inicio'));
    await tester.pump();
    await tester.pump();
    expect(scroll.offset, 0);
    expect(tester.getTopLeft(eco), origin);
  });

  for (final (name, size, split, scale) in layouts) {
    testWidgets('distribuye correctamente: $name', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(body: SingleChildScrollView(
          child: GameEditor(onChanged: (_) {}),
        )),
      ));
      await tester.pump();
      final board = tester.getRect(find.byType(GridView));
      final tools = tester.getRect(find.byTooltip('Mover piezas'));
      final editControl = tester.getRect(find.byTooltip('Edición del PGN'));
      final navigation = tester.getRect(find.byTooltip('Ir al inicio'));
      final previous = tester.getRect(find.byTooltip('Anterior'));
      final next = tester.getRect(find.byTooltip('Siguiente'));
      final end = tester.getRect(find.byTooltip('Ir al final de la línea'));
      expect(board.width, closeTo(board.height, 0.1));
      expect(board.width, lessThanOrEqualTo(size.width));
      for (final button in [navigation, previous, next, end]) {
        expect(button.width, greaterThanOrEqualTo(48));
        expect(button.height, greaterThanOrEqualTo(48));
        expect(button.center.dy, closeTo(previous.center.dy, 0.1));
      }
      expect(next.left, closeTo(previous.right, 0.1));
      if (split) {
        expect(editControl.left, greaterThanOrEqualTo(board.right));
        expect(tools.left, greaterThanOrEqualTo(board.right));
        expect(navigation.left, greaterThanOrEqualTo(board.right));
        expect(next.bottom, lessThanOrEqualTo(size.height));
        expect(next.center.dy, greaterThan(size.height * .60));
      } else {
        expect(tools.top, greaterThanOrEqualTo(board.bottom));
        expect(navigation.top, greaterThanOrEqualTo(board.bottom));
        expect(editControl.top, closeTo(tools.top, 0.1));
        if (size.width >= 800) {
          expect(board.width, greaterThanOrEqualTo(600));
          expect(tools.top, closeTo(navigation.top, 0.1));
        }
      }
    });
  }
}
