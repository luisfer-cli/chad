import 'package:chad/features/library/library_overview.dart';
import 'package:chad/services/app_settings.dart';
import 'package:chad/services/database_store.dart';
import 'package:chad/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final size in [const Size(320, 680), const Size(390, 844), const Size(720, 360)]) {
    for (final scale in [1.0, 2.0]) {
      for (final brightness in Brightness.values) {
        testWidgets('biblioteca compacta $size x$scale $brightness', (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.reset);
          const name = 'Partidas de entrenamiento de aperturas';
          await tester.pumpWidget(Builder(builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale), boldText: true,
              disableAnimations: true,
            ),
            child: MaterialApp(
              theme: brightness == Brightness.light
                ? AppTheme.light(AppAccent.green) : AppTheme.dark(AppAccent.green),
              home: Scaffold(
                appBar: AppBar(title: const Text('CHAD')),
                body: LibraryOverview(
                  databases: const [RecentDatabase(name: name, path: '/training.pgn', gameCount: 24)],
                  openPaths: const {'/training.pgn'},
                  onRefresh: () async {}, onOpen: (_) {},
                  onIndexed: () {}, onTrash: () {}, onImport: () {}, onCreate: () {},
                  loadStatus: LibraryLoadStatus.ready,
                ),
              ),
            ),
          )));
          await tester.pump();
          expect(find.text('Tu biblioteca'), findsNothing);
          expect(find.text('Chess Advanced Databases'), findsNothing);
          for (final tooltip in ['Nueva base', 'Herramientas de biblioteca']) {
            final target = tester.getSize(find.byTooltip(tooltip));
            expect(target.width, greaterThanOrEqualTo(48));
            expect(target.height, greaterThanOrEqualTo(48));
          }
          final title = tester.getRect(find.text(name));
          final row = tester.getRect(find.ancestor(of: find.text(name), matching: find.byType(ListTile)));
          expect(title.left, greaterThanOrEqualTo(row.left));
          expect(title.right, lessThanOrEqualTo(row.right));
          expect(title.bottom, lessThanOrEqualTo(row.bottom));
          if (scale == 1) expect(row.top, lessThan(240));
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('las herramientas siguen disponibles en el menú', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.reset);
    var trashOpened = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: LibraryOverview(
      databases: const [], openPaths: const {},
      onRefresh: () async {}, onOpen: (_) {},
      onIndexed: () {}, onTrash: () => trashOpened = true,
      loadStatus: LibraryLoadStatus.ready,
    ))));
    await tester.tap(find.byTooltip('Herramientas de biblioteca'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final indexed = tester.widget<PopupMenuItem<String>>(
      find.ancestor(of: find.text('Explorar base indexada'), matching: find.byType(PopupMenuItem<String>)),
    );
    expect(indexed.enabled, isFalse);
    await tester.tap(find.text('Papelera de bases'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(trashOpened, isTrue);
  });
}
