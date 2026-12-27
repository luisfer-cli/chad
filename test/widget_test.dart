import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:chad/main.dart';
import 'package:chad/features/board/chess_board.dart';
import 'package:chad/models/pgn_database.dart';
import 'package:chad/services/database_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NavigationStore extends DatabaseStore {
  final first = PgnDatabase(name: 'uno.pgn', path: '/uno.pgn', games: PgnGame.parseAll(
    '[Event "Uno"]\n[White "Ana"]\n\n1. e4 *'));
  final second = PgnDatabase(name: 'dos.pgn', path: '/dos.pgn', games: PgnGame.parseAll(
    '[Event "Dos"]\n[White "Beto"]\n\n1. d4 *'));
  int opens = 0;
  @override
  Future<List<RecentDatabase>> recentSummaries({bool includeNative = false}) async => [
    const RecentDatabase(name: 'uno.pgn', path: '/uno.pgn'),
  ];
  @override
  Future<PgnDatabase> openRecent(RecentDatabase database) async {
    if (database.path == second.path) return second;
    opens++;
    return first;
  }
  @override
  Future<RecentDatabase?> importPgn({void Function(double)? onProgress,
    bool Function()? isCancelled}) async => RecentDatabase(name: second.name, path: second.path);
}

void main() {
  Future<void> advanceUi(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('muestra la identidad de CHAD', (tester) async {
    await tester.pumpWidget(ChadApp(repertoireLoader: () async => []));

    expect(find.text('Chess Advanced Databases'), findsNothing);
    expect(find.text('Tu biblioteca'), findsNothing);
    expect(find.byTooltip('Nueva base'), findsOneWidget);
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
    expect(find.text('Repertorio'), findsNothing);
    expect(find.text('Problemas'), findsNothing);
    for (final label in ['Biblioteca', 'Tablero', 'Ajustes']) {
      final text = find.descendant(of: rail, matching: find.text(label));
      final richText = find.descendant(of: text, matching: find.byType(RichText));
      final paragraph = tester.renderObject<RenderParagraph>(richText.first);
      expect(paragraph.size.height, lessThanOrEqualTo(paragraph.preferredLineHeight * 1.1), reason: label);
    }
  });

  testWidgets('al cambiar de base se conserva el filtro de cada pestaña', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _NavigationStore();
    await tester.pumpWidget(ChadApp(repertoireLoader: () async => [], databaseStore: store));
    await advanceUi(tester);
    await tester.tap(find.text('uno.pgn'));
    await advanceUi(tester);
    await tester.enterText(find.byType(TextField).first, 'Ana');
    await tester.pump();
    await tester.tap(find.byTooltip('Volver a bases'));
    await advanceUi(tester);
    await tester.tap(find.text('Importar PGN'));
    await advanceUi(tester);
    expect(find.text('dos.pgn'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await advanceUi(tester);
    expect(find.text('Bases · 2'), findsOneWidget);
    await tester.tap(find.text('uno.pgn'));
    await advanceUi(tester);
    expect(find.text('Ana'), findsOneWidget);
    expect(store.opens, 1);
  });

  testWidgets('las acciones de biblioteca se distinguen de las de una base', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ChadApp(databaseStore: _NavigationStore()));
    await advanceUi(tester);
    expect(find.text('Importar PGN'), findsOneWidget);
    expect(find.byTooltip('Nueva base'), findsOneWidget);
    expect(find.text('Buscar partidas'), findsNothing);
    await tester.tap(find.byTooltip('Herramientas de biblioteca'));
    await advanceUi(tester);
    expect(find.text('Explorar base indexada'), findsOneWidget);
    expect(find.text('Papelera de bases'), findsOneWidget);
    await tester.tapAt(const Offset(8, 300));
    await advanceUi(tester);
    await tester.ensureVisible(find.text('uno.pgn'));
    await tester.tap(find.text('uno.pgn'));
    await advanceUi(tester);
    expect(find.text('Importar PGN'), findsNothing);
    expect(find.text('Buscar partidas'), findsOneWidget);
    expect(find.byTooltip('Gestionar base'), findsOneWidget);
    await tester.tap(find.byTooltip('Estadísticas'));
    await advanceUi(tester);
    expect(find.text('Estadísticas'), findsOneWidget);
  });

  testWidgets('el perfil se abre desde ajustes', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ChadApp(repertoireLoader: () async => []));
    await advanceUi(tester);
    expect(find.byTooltip('Perfil'), findsNothing);
    await tester.tap(find.text('Ajustes'));
    await advanceUi(tester);
    await tester.tap(find.text('Perfil y cuentas'));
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
