import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:chad/main.dart';
import 'package:chad/features/board/chess_board.dart';
import 'package:chad/models/pgn_database.dart';
import 'package:chad/services/pgn_offset_index.dart';
import 'package:chad/services/sqlite_game_archive.dart';
import 'package:chad/services/database_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NavigationStore extends DatabaseStore {
  static const first = RecentDatabase(name: 'Archivo Uno', path: '/uno.chad', isNative: true);
  static const second = RecentDatabase(name: 'Archivo Dos', path: '/dos.chad', isNative: true);
  final opens = <String>[];
  final transfers = <(String, String, Set<int>, bool)>[];
  final saved = <String>[];
  @override
  Future<List<RecentDatabase>> recentSummaries({bool includeNative = false}) async =>
    includeNative ? [first, second] : [];
  @override
  SqliteGameArchive openArchive(RecentDatabase database) {
    opens.add(database.path);
    return _NavigationArchive(database.path, database == first ? 'Ana' : 'Beto', transfers, saved);
  }
}

class _NavigationArchive extends SqliteGameArchive {
  _NavigationArchive(super.filename, this.playerName, this.transfers, this.saved);
  final String playerName;
  final List<(String, String, Set<int>, bool)> transfers;
  final List<String> saved;
  @override
  Future<PgnGame> readGame(int ordinal) async => PgnGame.parseAll(
    '[Event "Torneo"]\n[White "$playerName"]\n[Black "Rival"]\n\n1. e4 *').single;
  @override
  Future<void> updateGame(int ordinal, {required String expectedRaw, required String replacement}) async {
    saved.add(replacement);
  }
  @override
  Future<int> transferTo(SqliteGameArchive destination, {Set<int>? ids,
      bool move = false, bool skipDuplicates = false}) async {
    transfers.add((filename, destination.filename, ids ?? {}, move));
    return ids?.length ?? 0;
  }
  @override
  Future<List<IndexedGameSummary>> findGames({int? from, bool reverse = false,
      String? player, String? result, String? fen, int limit = 51}) async => [
    IndexedGameSummary(index: 0, white: playerName, black: 'Rival', event: 'Torneo', result: '*'),
  ];
  @override
  Future<List<ArchivePlayer>> players({String query = '', String? after, int limit = 51}) async =>
    [(name: playerName, games: 1)];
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
    for (final label in ['Biblioteca', 'Tablero', 'Análisis', 'Ajustes']) {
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
    await tester.tap(find.text('Archivo Uno'));
    await advanceUi(tester);
    await tester.tap(find.byTooltip('Jugadores'));
    await advanceUi(tester);
    await tester.tap(find.text('Ana'));
    await advanceUi(tester);
    expect(find.text('Quitar filtros'), findsOneWidget);
    await tester.tap(find.byTooltip('Volver a bases'));
    await advanceUi(tester);
    await tester.tap(find.text('Archivo Dos'));
    await advanceUi(tester);
    expect(find.text('Beto – Rival'), findsOneWidget);
    expect(find.text('Quitar filtros'), findsNothing);
    await tester.tap(find.text('Archivo Uno'));
    await advanceUi(tester);
    expect(find.text('Ana – Rival'), findsOneWidget);
    expect(find.text('Quitar filtros'), findsOneWidget);
    expect(store.opens, ['/uno.chad', '/dos.chad']);
  });

  testWidgets('las acciones de biblioteca se distinguen de las de una base', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ChadApp(databaseStore: _NavigationStore()));
    await advanceUi(tester);
    expect(find.byTooltip('Importar PGN'), findsOneWidget);
    expect(find.byTooltip('Nueva base'), findsOneWidget);
    expect(find.byTooltip('Papelera de bases'), findsOneWidget);
    expect(find.byTooltip('Jugadores'), findsNothing);
    await tester.tap(find.text('Archivo Uno'));
    await advanceUi(tester);
    expect(find.byTooltip('Importar PGN'), findsNothing);
    expect(find.byTooltip('Jugadores'), findsOneWidget);
    expect(find.byTooltip('Gestionar base'), findsOneWidget);
    await tester.tap(find.byTooltip('Seleccionar partidas'));
    await advanceUi(tester);
    await tester.tap(find.text('Ana – Rival'));
    await advanceUi(tester);
    expect(find.text('1 seleccionada'), findsOneWidget);
    expect(find.byTooltip('Copiar selección'), findsOneWidget);
    expect(find.byTooltip('Mover selección'), findsOneWidget);
  });

  testWidgets('abrir una partida permite editar y guardar sin un botón de lápiz', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _NavigationStore();
    await tester.pumpWidget(ChadApp(databaseStore: store));
    await advanceUi(tester);
    await tester.tap(find.text('Archivo Uno'));
    await advanceUi(tester);
    expect(find.text('1–1'), findsOneWidget);
    expect(find.byTooltip('Editar Ana – Rival'), findsNothing);
    await tester.tap(find.text('Ana – Rival'));
    await advanceUi(tester);
    await tester.tap(find.bySemanticsLabel('d2, peón blanco'));
    await advanceUi(tester);
    await tester.tap(find.bySemanticsLabel('d4, vacía, destino legal'));
    await advanceUi(tester);
    await tester.tap(find.byTooltip('Guardar cambios'));
    await advanceUi(tester);
    expect(store.saved.single, contains('d4'));
    expect(find.text('Cambios guardados.'), findsOneWidget);
  });

  testWidgets('arrastrar a otra pestaña copia sin mover la partida', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(540, 880);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _NavigationStore();
    await tester.pumpWidget(ChadApp(databaseStore: store));
    await advanceUi(tester);
    await tester.tap(find.text('Archivo Uno'));
    await advanceUi(tester);
    await tester.tap(find.byTooltip('Volver a bases'));
    await advanceUi(tester);
    await tester.tap(find.text('Archivo Dos'));
    await advanceUi(tester);
    await tester.tap(find.text('Archivo Uno'));
    await advanceUi(tester);
    final target = tester.getCenter(find.text('Archivo Dos'));
    final gesture = await tester.startGesture(tester.getCenter(find.text('Ana – Rival')));
    await tester.pump(const Duration(milliseconds: 700));
    await gesture.moveTo(target);
    await tester.pump();
    expect(find.text('Copiar aquí'), findsOneWidget);
    await gesture.up();
    await advanceUi(tester);
    final (from, to, ids, moved) = store.transfers.single;
    expect((from, to, moved), ('/uno.chad', '/dos.chad', false));
    expect(ids, {0});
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
