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
      final editControl = tester.getRect(find.byTooltip('Deshacer'));
      final navigation = tester.getRect(find.byTooltip('Ir al inicio'));
      expect(board.width, closeTo(board.height, 0.1));
      expect(board.width, lessThanOrEqualTo(size.width));
      expect(tools.top, greaterThanOrEqualTo(board.bottom));
      expect(navigation.top, greaterThanOrEqualTo(board.bottom));
      if (split) {
        expect(editControl.left, greaterThanOrEqualTo(board.right));
        expect(tester.getRect(find.byTooltip('Siguiente')).bottom, lessThanOrEqualTo(size.height));
      } else {
        expect(editControl.bottom, lessThanOrEqualTo(board.top));
        if (size.width >= 800) {
          expect(board.width, greaterThanOrEqualTo(600));
          expect(tools.top, closeTo(navigation.top, 0.1));
        }
      }
    });
  }
}
