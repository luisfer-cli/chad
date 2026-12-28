import 'package:chad/features/analysis/evaluation_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('la línea crece en un espacio fijo y el gráfico salta a la media jugada elegida', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    int? selected;
    Widget chart(List<double?> values, {bool interactive = false}) => MaterialApp(home: Scaffold(
      body: Align(alignment: Alignment.topCenter, child: EvaluationChart(total: 5, values: values,
        onSeek: interactive ? (ply) => selected = ply : null)),
    ));
    final plot = find.byKey(const ValueKey('evaluation-plot'));
    await tester.pumpWidget(chart(const [0]));
    final geometry = tester.getRect(plot);
    await tester.pumpWidget(chart(const [0, .4, .2]));
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.getRect(plot), geometry);
    await tester.pumpWidget(chart(const [0, .4, .2, null, -.5], interactive: true));
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.getRect(plot), geometry);
    await tester.tapAt(geometry.center);
    expect(selected, 2);
  });
}
