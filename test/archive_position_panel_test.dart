import 'package:chad/features/library/sqlite_archive_pane.dart';
import 'package:chad/services/database_store.dart';
import 'package:chad/services/pgn_offset_index.dart';
import 'package:chad/services/sqlite_game_archive.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _entry = RecentDatabase(name: 'Prueba', path: 'prueba.chad', isNative: true);

void main() {
  testWidgets('el tablero lateral filtra por una jugada y permite volver a la posición previa', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _TestStore();
    await tester.pumpWidget(MaterialApp(home: SqliteArchivePane(database: _entry, store: store,
      revision: 0, onTransfer: (_, _, {required move, required skipDuplicates}) async {}, onArchiveMenu: () {})));
    await tester.pump();
    await tester.tap(find.byTooltip('Abrir tablero lateral'));
    await tester.pump();
    await tester.pump();
    final start = chess.Chess.initial;
    expect(store.archive.references, [start.fen]);
    expect(find.text('2 partidas con estos filtros'), findsOneWidget);
    expect(find.text('Tablas 1 (50 %)'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('board-square-e2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('board-square-e4')));
    await tester.pump();
    await tester.pump();
    expect(store.archive.references.last, start.play(start.parseSan('e4')!).fen);
    expect(find.text('1 partida con estos filtros'), findsOneWidget);
    expect(find.text('Con e4 – Rival'), findsOneWidget);

    await tester.tap(find.byTooltip('Posición anterior'));
    await tester.pump();
    await tester.pump();
    expect(store.archive.references.last, start.fen);
    expect(find.text('2 partidas con estos filtros'), findsOneWidget);
  });
}

class _TestStore extends DatabaseStore {
  final archive = _TestArchive();
  @override
  SqliteGameArchive openArchive(RecentDatabase source) => archive;
}

class _TestArchive extends SqliteGameArchive {
  _TestArchive() : super(_entry.path);
  final references = <String>[];

  @override
  Future<void> close() async {}

  @override
  Future<void> ensurePositions({void Function(double)? onProgress, bool Function()? isCancelled}) async {}

  @override
  Future<List<IndexedGameSummary>> findGames({int? from, bool reverse = false,
      String? player, String? result, String? fen, int limit = 51}) async => [
    if (fen == null || fen == chess.Chess.initial.fen)
      const IndexedGameSummary(index: 0, white: 'Salida inicial', black: 'Rival', event: 'Prueba', result: '1/2-1/2'),
    const IndexedGameSummary(index: 1, white: 'Con e4', black: 'Rival', event: 'Prueba', result: '0-1'),
  ];

  @override
  Future<Map<String, Object>> positionReference(String fen, {String? player, String? result}) async {
    references.add(fen);
    final initial = fen == chess.Chess.initial.fen;
    const e4 = {'1-0': 0, '1/2-1/2': 0, '0-1': 1, '*': 0};
    return {'matchCount': initial ? 2 : 1,
      'results': {...e4, '1/2-1/2': initial ? 1 : 0}, 'skipped': 0,
      'continuations': <String, int>{if (initial) 'e4': 1},
      'continuationResults': <String, Map<String, int>>{if (initial) 'e4': e4}};
  }
}
