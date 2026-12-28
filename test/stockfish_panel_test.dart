import 'package:chad/features/analysis/stockfish_panel.dart';
import 'package:chad/services/stockfish_host.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('el panel conserva su tamaño al ceder Stockfish al análisis de partida', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => StockfishHost.setFullGameActive(false));
    SharedPreferences.setMockInitialValues({'stockfish_enabled': true});
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StockfishPanel(
      position: chess.Chess.initial, available: false,
      builder: (_, _, analysis, _) => ListView(children: [analysis]),
    ))));
    await tester.pump();
    final panel = find.byKey(const ValueKey('stockfish-results'));
    final bounds = tester.getRect(panel);
    expect(find.byTooltip('Stockfish: en espera'), findsOneWidget);

    StockfishHost.setFullGameActive(true);
    await tester.pump();
    expect(tester.getRect(panel), bounds);
    expect(find.byTooltip('Stockfish: partida en segundo plano'), findsOneWidget);
    expect(find.text('Análisis en pausa'), findsNothing);
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getRect(panel), bounds);
  });
}
