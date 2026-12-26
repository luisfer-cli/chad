import 'package:chad/main.dart';
import 'package:chad/services/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('ajustes cambian el tema y las variantes', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final settings = AppSettings();
    await settings.load();
    addTearDown(settings.dispose);
    await tester.pumpWidget(ChadApp(settings: settings, repertoireLoader: () async => []));
    await tester.pump();
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oscuro'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Claro').last);
    await tester.pumpAndSettle();
    expect(settings.themeMode, ThemeMode.light);
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode, ThemeMode.light);
    final variations = find.ancestor(of: find.text('Variantes'),
      matching: find.byType(DropdownButtonFormField<int>));
    final scrollable = find.ancestor(of: variations, matching: find.byType(Scrollable)).first;
    await tester.drag(scrollable, const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.ensureVisible(variations);
    await tester.pump();
    await tester.tap(variations);
    await tester.pumpAndSettle();
    await tester.tap(find.text('3').last);
    await tester.pumpAndSettle();
    expect(settings.variations, 3);
    await settings.pendingWrites;
    expect((await SharedPreferences.getInstance()).getInt('stockfish_variations'), 3);
  });
}
