import 'package:chad/features/analysis/repertoire_screen.dart';
import 'package:chad/services/repertoire_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('filtra por bando y repaso pendiente y permite limpiar filtros', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final items = [
      RepertoireItem(id: '1', side: 'white', due: DateTime.utc(2020), intervalDays: 1,
        raw: '[Event "Alfa"]\n\n1. e4 *'),
      RepertoireItem(id: '2', side: 'black', due: DateTime.utc(2099), intervalDays: 1,
        raw: '[Event "Beta"]\n\n1. d4 *'),
      RepertoireItem(id: '3', side: 'black', due: DateTime.utc(2020), intervalDays: 1,
        raw: '[Event "Gamma"]\n\n1. c4 *'),
    ];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: RepertoireScreen(loadItems: () async => items))));
    await tester.pump();
    await tester.tap(find.text('Negras'));
    await tester.pump();
    expect(find.text('Alfa'), findsNothing);
    expect(find.text('Beta'), findsOneWidget);
    await tester.tap(find.text('Pendientes'));
    await tester.pump();
    expect(find.text('Beta'), findsNothing);
    expect(find.text('Gamma'), findsOneWidget);
    await tester.tap(find.text('Blancas'));
    await tester.pump();
    expect(find.text('Alfa'), findsOneWidget);
  });

  testWidgets('mantiene accesibles las acciones del repertorio compacto', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final item = RepertoireItem(id: '1', side: 'white', due: DateTime.utc(2020),
      intervalDays: 1, raw: '[Event "Estudio"]\n[White "Ana"]\n[Black "Luis"]\n\n1. e4 *');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: RepertoireScreen(loadItems: () async => [item]))));
    await tester.pump();
    expect(find.byTooltip('Crear repertorio'), findsOneWidget);
    expect(find.byTooltip('Practicar'), findsOneWidget);
    await tester.tap(find.byTooltip('Opciones del repertorio'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Repasar mañana'), findsOneWidget);
    expect(find.text('Lo recordé'), findsOneWidget);
    expect(find.text('Exportar PGN'), findsOneWidget);
    expect(find.text('Quitar del repertorio'), findsOneWidget);
  });
}
