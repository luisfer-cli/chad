import 'package:chad/features/analysis/engine_line.dart';
import 'package:chad/features/analysis/engine_variation_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('resume una variante larga y permite ampliarla y reducirla', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final sans = List.generate(30, (index) => 'Nf${index % 8 + 1}');
    final line = EngineLine(index: 1, san: sans, uci: const ['g1f3'], evaluation: '0.25');
    var added = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: EngineVariationView(line: line, onUseLine: () => added = true),
    ))));
    final full = sans.skip(1).join(' ');
    expect(find.text(full), findsNothing);
    final preview = tester.widget<Text>(find.textContaining('…')).data!;
    expect(preview.length, lessThanOrEqualTo(64));
    expect(full, startsWith(preview.substring(0, preview.length - 1)));
    await tester.tap(find.byTooltip('Ampliar variante 1'));
    await tester.pump();
    expect(find.text(full), findsOneWidget);
    await tester.tap(find.byTooltip('Añadir variante 1 al repertorio'));
    expect(added, isTrue);
    await tester.tap(find.byTooltip('Reducir variante 1'));
    await tester.pump();
    expect(find.text(full), findsNothing);
    expect(find.text(preview), findsOneWidget);
  });

  testWidgets('cada variante se amplía de forma independiente', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final first = EngineLine(index: 1, san: List.filled(25, 'Nf3'), uci: const ['g1f3']);
    final second = EngineLine(index: 2, san: List.filled(25, 'd4'), uci: const ['d2d4']);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: Column(children: [EngineVariationView(line: first), EngineVariationView(line: second)]),
    ))));
    await tester.tap(find.byTooltip('Ampliar variante 1'));
    await tester.pump();
    expect(find.text(first.san.skip(1).join(' ')), findsOneWidget);
    expect(find.text(second.san.skip(1).join(' ')), findsNothing);
    expect(find.byTooltip('Ampliar variante 2'), findsOneWidget);
  });

  testWidgets('el botón de expansión no desplaza los controles al aparecer', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final line = ValueNotifier(const EngineLine(index: 1, san: ['e4', 'e5'], uci: ['e2e4']));
    addTearDown(line.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ValueListenableBuilder(
      valueListenable: line, builder: (context, value, child) => EngineVariationView(line: value, onUseLine: () {}),
    ))));
    final use = find.byTooltip('Añadir variante 1 al repertorio');
    final original = tester.getRect(use);
    line.value = EngineLine(index: 1, san: List.filled(30, 'e4'), uci: const ['e2e4']);
    await tester.pump();
    expect(find.byTooltip('Ampliar variante 1'), findsOneWidget);
    expect(tester.getRect(use), original);
  });

  testWidgets('una variante corta no necesita botón de expansión', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const line = EngineLine(index: 2, san: ['e4', 'e5', 'Nf3'], uci: ['e2e4']);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: EngineVariationView(line: line))));
    expect(find.text('e4'), findsOneWidget);
    expect(find.text('e5 Nf3'), findsOneWidget);
    expect(find.text('e4 e5 Nf3'), findsNothing);
    expect(find.byTooltip('Ampliar variante 2'), findsNothing);
  });
}
