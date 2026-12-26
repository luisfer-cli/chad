import 'dart:io';

import 'package:chad/models/pgn_database.dart';
import 'package:chad/services/woodpecker_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late String databasePath;
  late WoodpeckerStore store;
  const one = PgnGame(tags: {}, moves: '1. e4', raw: '[Event "Uno"]\n\n1. e4 *');
  const two = PgnGame(tags: {}, moves: '1. d4', raw: '[Event "Dos"]\n\n1. d4 *');
  final today = DateTime(2026, 3, 1);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('woodpecker_test_');
    databasePath = '${directory.path}/woodpecker.db';
    store = WoodpeckerStore(factory: databaseFactoryFfi, databasePath: databasePath);
  });
  tearDown(() async {
    await store.close();
    await databaseFactoryFfi.deleteDatabase(databasePath);
    await directory.delete(recursive: true);
  });

  test('guarda progreso de conjuntos independientes y evita contar dos veces', () async {
    final id = await store.create('Táctica', [one, two], 30, now: today);
    final other = await store.create('Finales', [two], 15, now: today);
    expect(await store.nextProblem(id), one.raw);
    expect(await store.complete(id, 0, 0, now: today), isTrue);
    expect(await store.complete(id, 0, 0, now: today), isFalse);
    expect(await store.nextProblem(id), two.raw);
    var sets = await store.all(now: today);
    expect(sets.firstWhere((item) => item.id == id).plan.completed, 1);
    expect(sets.firstWhere((item) => item.id == id).doneToday, 1);
    expect(sets.firstWhere((item) => item.id == other).plan.completed, 0);
    await store.close();
    sets = await store.all(now: today);
    expect(sets.firstWhere((item) => item.id == id).plan.completed, 1);
    expect(await store.complete(id, 0, 1, now: today), isTrue);
    await store.nextRound(id, now: DateTime(2026, 3, 2));
    final round = (await store.all(now: today)).firstWhere((item) => item.id == id);
    expect(round.plan.duration, 15);
    expect(round.plan.completed, 0);
    expect(await store.nextProblem(id), one.raw);
    await store.delete(id);
    expect((await store.all()).single.id, other);
  });

  test('rechaza problemas incompletos y no deja conjuntos parciales', () async {
    const invalid = PgnGame(tags: {}, moves: '', raw: '[Event "Vacío"]\n\n*');
    await expectLater(store.create('Inválido', [one, invalid], 30), throwsFormatException);
    const illegal = PgnGame(tags: {}, moves: '', raw: '[Event "Ilegal"]\n\n1. e4 (1. e5) *');
    await expectLater(store.create('Inválido', [one, illegal], 30), throwsFormatException);
    expect(await store.all(), isEmpty);
  });
}
