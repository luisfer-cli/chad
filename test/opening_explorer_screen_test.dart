import 'dart:io';

import 'package:chad/features/analysis/opening_explorer_screen.dart';
import 'package:chad/features/board/chess_board.dart';
import 'package:chad/features/board/eco_label.dart';
import 'package:chad/models/eco_openings.dart';
import 'package:chad/services/database_store.dart';
import 'package:chad/services/pgn_offset_index.dart';
import 'package:chad/services/sqlite_game_archive.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('el tablero muestra el código y el nombre de la última apertura conocida', (tester) async {
    final catalog = Future.value(EcoOpenings.fromTsv(File('assets/openings/eco.tsv').readAsStringSync()));
    chess.Position position = chess.Chess.initial;
    for (final san in ['e4', 'c5']) { position = position.play(position.parseSan(san)!); }
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: EcoLabel(positions: [position], catalogFuture: catalog))));
    await tester.pump();
    expect(find.text('B20 · Sicilian Defense'), findsOneWidget);
  });

  testWidgets('abre Referencia como modal y permite volver al tablero', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: _ReferenceHost()));
    await tester.tap(find.text('Abrir referencia'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Elegir base de referencia'), findsOneWidget);
    expect(find.byType(ChessBoard), findsOneWidget);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Posición anterior')).onPressed, isNull);
    await tester.tap(find.byTooltip('Cerrar referencia'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('consulta las partidas de una jugada sin mover la posición de referencia', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _ReferenceStore();
    await tester.pumpWidget(MaterialApp(home: _ReferenceHost(store: store, database: _reference)));
    await tester.tap(find.text('Abrir referencia'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('3 partidas en esta posición'), findsOneWidget);
    final move = find.widgetWithText(TextButton, 'e4');
    expect(find.text('Tablas 1 (33 %)'), findsWidgets);
    await tester.scrollUntilVisible(move.hitTestable(), 120, scrollable: find.byType(Scrollable).first);
    await tester.pump();
    expect(move.hitTestable(), findsOneWidget);
    await tester.tap(move);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('Partidas con e4'), findsOneWidget);
    expect(find.text('Blanca — Negro'), findsOneWidget);
    expect(store.archive.query, (chess.Chess.initial.fen, 'e4'));
    expect(store.archive.positions, [chess.Chess.initial.fen]);
  });

  testWidgets('mantiene los controles visibles en horizontal con texto grande', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(700, 350);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final media = MediaQueryData.fromView(tester.view).copyWith(
      textScaler: const TextScaler.linear(2), boldText: true, disableAnimations: true);
    await tester.pumpWidget(MediaQuery(data: media,
      child: MaterialApp(theme: ThemeData.dark(useMaterial3: true),
        home: _ReferenceHost(store: _ReferenceStore(), database: _reference))));
    await tester.tap(find.text('Abrir referencia'));
    await tester.pump();
    await tester.pump();
    final close = find.byTooltip('Cerrar referencia');
    expect(tester.getSize(close).shortestSide, greaterThanOrEqualTo(48));
    final play = find.byTooltip('Jugar e4 en el explorador');
    await tester.scrollUntilVisible(play, 110, scrollable: find.byType(Scrollable).first);
    expect(tester.getBottomRight(play).dx, lessThanOrEqualTo(700));
    expect(close.hitTestable(), findsOneWidget);
  });
}

const _reference = RecentDatabase(name: 'Base de prueba', path: 'prueba.chad', isNative: true);

class _ReferenceHost extends StatelessWidget {
  const _ReferenceHost({this.store, this.database});
  final DatabaseStore? store;
  final RecentDatabase? database;

  @override
  Widget build(BuildContext context) => Scaffold(body: Center(child: TextButton(
    onPressed: () => OpeningExplorerScreen.show(context, initialPosition: chess.Chess.initial,
      store: store, initialReference: database), child: const Text('Abrir referencia'))));
}

class _ReferenceStore extends DatabaseStore {
  final archive = _ReferenceArchive();

  @override
  SqliteGameArchive openArchive(RecentDatabase source) => archive;
}

class _ReferenceArchive extends SqliteGameArchive {
  _ReferenceArchive() : super('prueba.chad');
  final positions = <String>[];
  (String, String)? query;

  @override
  Future<void> close() async {}

  @override
  Future<void> ensurePositions({void Function(double)? onProgress, bool Function()? isCancelled}) async {}

  @override
  Future<Map<String, Object>> explore(String fen) async {
    positions.add(fen);
    const results = {'1-0': 2, '1/2-1/2': 1, '0-1': 0, '*': 0};
    return {'matchCount': 3, 'results': results, 'skipped': 0,
      'continuations': {'e4': 3}, 'continuationResults': {'e4': results}};
  }

  @override
  Future<List<IndexedGameSummary>> continuationGames(String fen, String san,
      {int after = -1, int limit = 51}) async {
    query = (fen, san);
    return const [IndexedGameSummary(index: 0, white: 'Blanca', black: 'Negro', event: 'Prueba', result: '1-0')];
  }
}
