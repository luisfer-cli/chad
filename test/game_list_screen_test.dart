import 'package:chad/main.dart';
import 'package:chad/models/pgn_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('navega entre partidas visibles y protege anotaciones sin guardar', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const source = '[Event "Uno"]\n[White "Ana"]\n[Black "Luis"]\n\n1. e4 *\n\n'
      '[Event "Dos"]\n[White "Eva"]\n[Black "Pablo"]\n\n1. d4 *';
    final database = PgnDatabase(name: 'prueba.pgn', path: '/navegacion.pgn', games: PgnGame.parseAll(source));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: GameListScreen(
      database: database, onDatabaseChanged: (_) {},
    ))));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Ana – Luis'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('1/2'), findsOneWidget);
    await tester.tap(find.byTooltip('Partida siguiente'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Eva – Pablo'), findsOneWidget);
    expect(find.text('2/2'), findsOneWidget);
    await tester.tap(find.byTooltip('Nota personal'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byType(TextField).last, 'Nota sin guardar');
    await tester.tap(find.text('Aplicar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byTooltip('Partida anterior'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Cambios sin guardar'), findsOneWidget);
    await tester.tap(find.text('Seguir editando'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('2/2'), findsOneWidget);
  });

  for (final size in [const Size(320, 680), const Size(720, 360)]) {
    testWidgets('las acciones caben con texto grande en $size', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final database = PgnDatabase(name: 'Colección de partidas de entrenamiento',
        path: '/coleccion.pgn', games: PgnGame.parseAll(
          '[Event "Torneo de entrenamiento"]\n[White "Ana Rodríguez"]\n[Black "Luis Fernández"]\n\n1. e4 *'));
      await tester.pumpWidget(Builder(builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2), boldText: true),
        child: MaterialApp(home: Scaffold(body: GameListScreen(database: database,
          onDatabaseChanged: (_) {}))),
      )));
      await tester.pump();
      final add = find.byTooltip('Agregar partida');
      final manage = find.byTooltip('Gestionar base');
      await tester.ensureVisible(add);
      await tester.pump();
      expect(tester.getSize(add).height, greaterThanOrEqualTo(44));
      await tester.ensureVisible(manage);
      await tester.pump();
      expect(tester.getSize(manage).width, lessThanOrEqualTo(size.width - 32));
      expect(tester.getRect(manage).center.dy, inInclusiveRange(0, size.height));
      await tester.tap(manage);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Combinar otra base'), findsOneWidget);
    });
  }

  testWidgets('permite seleccionar ocurrencias de partidas sin confundir duplicados', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const game = '[Event "Prueba"]\n[White "Ana"]\n[Black "Luis"]\n\n1. e4 *';
    final database = PgnDatabase(name: 'prueba.pgn', path: '/sin-uso.pgn', games: PgnGame.parseAll('$game\n\n$game'));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: GameListScreen(
      database: database, onDatabaseChanged: (_) {},
    ))));
    await tester.tap(find.byTooltip('Seleccionar partidas'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(Checkbox), findsNWidgets(2));
    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    expect(find.text('1 partida seleccionada'), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, isTrue);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).last).value, isFalse);
  });
}
