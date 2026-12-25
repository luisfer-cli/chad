import 'package:chad/main.dart';
import 'package:chad/models/pgn_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('permite seleccionar ocurrencias de partidas sin confundir duplicados', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const game = '[Event "Prueba"]\n[White "Ana"]\n[Black "Luis"]\n\n1. e4 *';
    final database = PgnDatabase(name: 'prueba.pgn', path: '/sin-uso.pgn', games: PgnGame.parseAll('$game\n\n$game'));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: GameListScreen(
      database: database, onDatabaseChanged: (_) {},
    ))));
    await tester.tap(find.byTooltip('Opciones de la base'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Seleccionar partidas'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(Checkbox), findsNWidgets(2));
    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    expect(find.text('1 seleccionadas'), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, isTrue);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).last).value, isFalse);
  });
}
