import 'dart:convert';
import 'dart:io';

import 'package:chad/services/repertoire_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late String databasePath;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('chad_repertoire_test_');
    databasePath = '${directory.path}/repertoire.db';
  });
  tearDown(() async {
    await databaseFactoryFfi.deleteDatabase(databasePath);
    await directory.delete(recursive: true);
  });

  test('migra el repertorio anterior una sola vez y conserva el respaldo', () async {
    final legacy = jsonEncode([{'id': 'old', 'raw': '1. e4 *', 'side': 'white',
      'due': '2025-01-01T00:00:00.000Z', 'intervalDays': 3}]);
    SharedPreferences.setMockInitialValues({'repertoire_items_v1': legacy});
    final store = RepertoireStore(factory: databaseFactoryFfi, databasePath: databasePath);
    final item = (await store.all()).single;
    expect(item.id, 'old');
    expect(item.intervalDays, 3);
    expect((await SharedPreferences.getInstance()).getString('repertoire_items_v1'), legacy);
    await store.remove(item.id);
    final reopened = RepertoireStore(factory: databaseFactoryFfi, databasePath: databasePath);
    expect(await reopened.all(), isEmpty);
  });

  test('una migración inválida se revierte y puede reintentarse', () async {
    SharedPreferences.setMockInitialValues({'repertoire_items_v1': jsonEncode([
      {'id': 'old', 'raw': '1. d4 *', 'side': 'black',
        'due': '2025-01-01T00:00:00.000Z', 'intervalDays': 1},
      {'id': 'broken'},
    ])});
    final store = RepertoireStore(factory: databaseFactoryFfi, databasePath: databasePath);
    await expectLater(store.all(), throwsA(isA<TypeError>()));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('repertoire_items_v1', jsonEncode([
      {'id': 'old', 'raw': '1. d4 *', 'side': 'black',
        'due': '2025-01-01T00:00:00.000Z', 'intervalDays': 1},
    ]));
    expect((await store.all()).single.raw, '1. d4 *');
  });

  test('actualiza solo la copia del repertorio y conserva el repaso', () async {
    final store = RepertoireStore(factory: databaseFactoryFfi, databasePath: databasePath);
    final now = DateTime.utc(2025, 1, 1);
    await store.add('[Event "Estudio"]\n\n1. e4 *', 'white', now: now);
    final item = (await store.all()).single;
    await store.grade(item.id, remembered: true, now: now);
    const updated = '[Event "Estudio"]\n\n1. e4 (1. d4 {idea}) e5 *';
    await store.updatePgn(item.id, updated);
    final saved = (await store.all()).single;
    expect(saved.raw, updated);
    expect(saved.side, 'white');
    expect(saved.intervalDays, 1);
    expect(saved.due, now.add(const Duration(days: 1)));
    final connection = await databaseFactoryFfi.openDatabase(databasePath);
    await connection.close();
    final reopened = RepertoireStore(factory: databaseFactoryFfi, databasePath: databasePath);
    expect((await reopened.all()).single.raw, updated);
    await expectLater(reopened.updatePgn('inexistente', updated), throwsStateError);
    expect((await reopened.all()).single.raw, updated);
  });

  test('importa múltiples partidas y omite duplicados por bando', () async {
    final store = RepertoireStore(factory: databaseFactoryFfi, databasePath: databasePath);
    expect(await store.addMany(['1. e4 *', '1. d4 *', '1. e4 *'], 'white'), 2);
    expect(await store.addMany(['1. e4 *'], 'black'), 1);
    await expectLater(store.addMany(['1. Nf3 *', ''], 'white'), throwsFormatException);
    expect(await store.all(), hasLength(3));
  });

  test('exporta y restaura repertorios con fechas de repaso', () async {
    final store = RepertoireStore(factory: databaseFactoryFfi, databasePath: databasePath);
    final now = DateTime.utc(2025, 1, 1);
    await store.add('[Event "Prueba"]\n\n1. e4 {idea} *', 'white', now: now);
    final original = (await store.all()).single;
    await store.grade(original.id, remembered: true, now: now);
    final backup = await store.exportBackup();
    await store.remove(original.id);
    await store.restoreBackup(backup);
    final restored = (await store.all()).single;
    expect(restored.raw, original.raw);
    expect(restored.due, now.add(const Duration(days: 1)));
    expect(restored.intervalDays, 1);
    await expectLater(store.restoreBackup('{"format":"chad-repertoire","version":1,"items":[{}]}'),
      throwsA(anything));
    expect((await store.all()).single.id, original.id);
  });

  test('rechaza actualizaciones de estudios inexistentes', () async {
    final store = RepertoireStore(factory: databaseFactoryFfi, databasePath: databasePath);
    const updated = '1. e4 *';
    await expectLater(store.updatePgn('inexistente', updated), throwsStateError);
    expect(await store.all(), isEmpty);
  });

  test('guarda repertorios por bando y programa los repasos', () async {
    final store = RepertoireStore(factory: databaseFactoryFfi, databasePath: databasePath);
    final now = DateTime.utc(2025, 1, 1);
    expect(await store.add('1. e4 *', 'white', now: now), isTrue);
    expect(await store.add('1. e4 *', 'white', now: now), isFalse);
    expect(await store.add('1. e4 *', 'black', now: now), isTrue);
    final first = (await store.all()).first;
    await store.grade(first.id, remembered: true, now: now);
    expect((await store.all()).first.due, now.add(const Duration(days: 1)));
    await store.grade(first.id, remembered: true, now: now);
    expect((await store.all()).first.intervalDays, 3);
    await store.grade(first.id, remembered: false, now: now);
    expect((await store.all()).first.intervalDays, 1);
    await store.remove(first.id);
    expect(await store.all(), hasLength(1));
  });
}
