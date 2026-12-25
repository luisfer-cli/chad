import 'package:chad/features/analysis/practice_screen.dart';
import 'package:chad/models/pgn_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('practica la línea principal y responde por el otro bando', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final game = PgnGame.parseAll('[Event "Prueba"]\n[White "A"]\n[Black "B"]\n\n1. e4 e5 2. Nf3 *').single;
    await tester.pumpWidget(MaterialApp(home: PracticeScreen(game: game)));
    await tester.tap(find.bySemanticsLabel('e2, peón blanco'));
    await tester.tap(find.bySemanticsLabel('e4, vacía'));
    await tester.pumpAndSettle();
    expect(find.text('Progreso: 2 / 3 medias jugadas'), findsOneWidget);
    expect(find.bySemanticsLabel('e5, peón negro'), findsOneWidget);
    await tester.tap(find.text('Mostrar pista'));
    await tester.pumpAndSettle();
    expect(find.text('Pista: Nf3'), findsOneWidget);
  });
}
