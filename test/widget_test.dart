import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:chad/main.dart';
import 'package:chad/features/board/chess_board.dart';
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

  testWidgets('los nombres de navegación caben en una línea en horizontal', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(720, 360);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ChadApp(repertoireLoader: () async => []));
    await advanceUi(tester);
    final rail = find.byType(NavigationRail);
    expect(tester.getSize(rail).width, greaterThanOrEqualTo(112));
    for (final label in ['Biblioteca', 'Tablero', 'Repertorio', 'Ajustes']) {
      final text = find.descendant(of: rail, matching: find.text(label));
      final richText = find.descendant(of: text, matching: find.byType(RichText));
      final paragraph = tester.renderObject<RenderParagraph>(richText.first);
      expect(paragraph.size.height, lessThanOrEqualTo(paragraph.preferredLineHeight * 1.1), reason: label);
    }
  });

  testWidgets('el perfil se abre desde la navegación principal', (tester) async {
    await tester.pumpWidget(ChadApp(repertoireLoader: () async => []));
    await advanceUi(tester);
    await tester.tap(find.byTooltip('Perfil'));
    await advanceUi(tester);
    expect(find.text('Usuario de Lichess'), findsOneWidget);
    expect(find.text('Usuario de Chess.com'), findsOneWidget);
  });

  testWidgets('el tablero y sus controles caben en horizontal', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(720, 360);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ChadApp(repertoireLoader: () async => []));
    await advanceUi(tester);
    await tester.tap(find.text('Tablero'));
    await advanceUi(tester);
    final board = tester.getRect(find.byType(ChessBoard));
    final next = tester.getRect(find.byTooltip('Siguiente'));
    expect(board.bottom, lessThanOrEqualTo(360));
    expect(next.bottom, lessThanOrEqualTo(360));
    expect(tester.getRect(find.byTooltip('Mover piezas')).left, greaterThan(board.left));
    await tester.tap(find.bySemanticsLabel('e2, peón blanco'));
    await advanceUi(tester);
    await tester.tap(find.bySemanticsLabel('e4, vacía, destino legal'));
    await advanceUi(tester);
    expect(find.text('1. e4'), findsOneWidget);
    tester.view.physicalSize = const Size(360, 720);
    await advanceUi(tester);
    expect(find.bySemanticsLabel('e4, peón blanco'), findsOneWidget);
    expect(find.text('1. e4'), findsOneWidget);
  });

  testWidgets('la navegación de tableta vertical permanece abajo al rotar', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ChadApp(repertoireLoader: () async => []));
    await advanceUi(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    await tester.tap(find.text('Tablero'));
    await advanceUi(tester);
    tester.view.physicalSize = const Size(1200, 800);
    await advanceUi(tester);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.bySemanticsLabel('e2, peón blanco'), findsOneWidget);
    tester.view.physicalSize = const Size(800, 1200);
    await advanceUi(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.bySemanticsLabel('e2, peón blanco'), findsOneWidget);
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
