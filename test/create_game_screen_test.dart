import 'package:chad/features/library/create_game_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('solicita datos antes del tablero y conserva jugadas al editarlos', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Map<String, String>? saved;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () async {
        saved = await Navigator.of(context).push<Map<String, String>>(
          MaterialPageRoute(builder: (_) => const CreateGameScreen()));
      }, child: const Text('Abrir'))))));
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Datos de la partida'), findsOneWidget);
    expect(find.byTooltip('Girar tablero'), findsNothing);
    await tester.enterText(find.widgetWithText(TextFormField, 'Blancas'), 'Ana');
    await tester.enterText(find.widgetWithText(TextFormField, 'Negras'), 'Luis');
    await tester.tap(find.text('Continuar al tablero'));
    await tester.pumpAndSettle();
    expect(find.text('Blancas'), findsNothing);
    await tester.tap(find.bySemanticsLabel('e2, peón blanco'));
    await tester.tap(find.bySemanticsLabel('e4, vacía'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Editar datos de la partida'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Evento'), 'Torneo');
    await tester.tap(find.text('Aplicar'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('e4, peón blanco'), findsOneWidget);
    await tester.tap(find.byTooltip('Guardar partida'));
    await tester.pumpAndSettle();
    expect(saved?['white'], 'Ana');
    expect(saved?['black'], 'Luis');
    expect(saved?['event'], 'Torneo');
    expect(saved?['moves'], contains('e4'));
  });

  testWidgets('cancelar edición de datos conserva los valores originales', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: CreateGameScreen()));
    await tester.enterText(find.widgetWithText(TextFormField, 'Blancas'), 'Ana');
    await tester.enterText(find.widgetWithText(TextFormField, 'Negras'), 'Luis');
    await tester.tap(find.text('Continuar al tablero'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Editar datos de la partida'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Blancas'), 'Otra');
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Editar datos de la partida'));
    await tester.pumpAndSettle();
    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('Otra'), findsNothing);
  });
}
