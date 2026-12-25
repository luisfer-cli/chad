import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:chad/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> advanceUi(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('muestra la identidad de CHAD', (tester) async {
    await tester.pumpWidget(ChadApp(repertoireLoader: () async => []));

    expect(find.text('Chess Advanced Databases'), findsOneWidget);
    expect(find.text('CHAD'), findsOneWidget);
  });

  testWidgets('conserva el análisis al cambiar de sección', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ChadApp(repertoireLoader: () async => []));
    await advanceUi(tester);
    await tester.tap(find.text('Tablero'));
    await advanceUi(tester);
    final pawn = find.bySemanticsLabel('e2, peón blanco');
    await tester.ensureVisible(pawn);
    await tester.tap(pawn);
    await advanceUi(tester);
    final destination = find.bySemanticsLabel('e4, vacía, destino legal');
    await tester.ensureVisible(destination);
    await tester.tap(destination);
    await advanceUi(tester);
    expect(find.text('1. e4'), findsOneWidget);
    await tester.tap(find.text('Biblioteca'));
    await advanceUi(tester);
    await tester.tap(find.text('Tablero'));
    await advanceUi(tester);
    expect(find.text('1. e4'), findsOneWidget);
  });
}
