import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:chad/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory databaseDirectory;
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    databaseDirectory = await Directory.systemTemp.createTemp('chad_widget_test_');
    await databaseFactory.setDatabasesPath(databaseDirectory.path);
  });
  tearDownAll(() async {
    await databaseFactory.deleteDatabase('${databaseDirectory.path}/repertoire.db');
    await databaseDirectory.delete(recursive: true);
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('muestra la identidad de CHAD', (tester) async {
    await tester.pumpWidget(const ChadApp());

    expect(find.text('Chess Advanced Databases'), findsOneWidget);
    expect(find.text('CHAD'), findsOneWidget);
  });

  testWidgets('conserva el análisis al cambiar de sección', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const ChadApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tablero'));
    await tester.pumpAndSettle();
    final pawn = find.bySemanticsLabel('e2, peón blanco');
    await tester.ensureVisible(pawn);
    await tester.tap(pawn);
    await tester.pumpAndSettle();
    final destination = find.bySemanticsLabel('e4, vacía, destino legal');
    await tester.ensureVisible(destination);
    await tester.tap(destination);
    await tester.pumpAndSettle();
    expect(find.text('1. e4'), findsOneWidget);
    await tester.tap(find.text('Biblioteca'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tablero'));
    await tester.pumpAndSettle();
    expect(find.text('1. e4'), findsOneWidget);
  });
}
