import 'package:chad/features/analysis/opening_explorer_screen.dart';
import 'package:chad/features/board/chess_board.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('muestra la posición inicial y permite elegir una base de referencia', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: OpeningExplorerScreen(initialPosition: chess.Chess.initial)));
    await tester.pump();
    expect(find.text('Elegir base de referencia'), findsOneWidget);
    expect(find.byType(ChessBoard), findsOneWidget);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Posición anterior')).onPressed, isNull);
  });
}
