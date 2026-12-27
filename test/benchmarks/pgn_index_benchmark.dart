import 'dart:io';

import 'package:chad/services/pgn_offset_index.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Run explicitly; this file is not part of the default *_test.dart suite.
void main() {
  sqfliteFfiInit();

  test('PGN index build, reuse and deep page', () async {
    const games = int.fromEnvironment('CHAD_BENCH_GAMES', defaultValue: 100000);
    expect(games, greaterThanOrEqualTo(50));
    final dir = await Directory.systemTemp.createTemp('chad_index_bench_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/games.pgn');
    final sink = file.openWrite();
    try {
      for (var i = 0; i < games; i++) {
        sink.write('[Event "Open"]\n[White "José ${i % 3000}"]\n'
            '[Black "Ana ${i % 5000}"]\n[Result "1-0"]\n\n'
            '1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 4. Ba4 Nf6 1-0\n\n');
        if ((i + 1) % 4096 == 0) await sink.flush();
      }
    } finally {
      await sink.close();
    }

    final dbPath = '${dir.path}/index.db';
    final index = PgnOffsetIndex(factory: databaseFactoryFfi, databasePath: dbPath);
    addTearDown(index.close);
    final timer = Stopwatch()..start();
    final total = await index.ensureIndexed(file.path);
    timer.stop();
    expect(total, games);
    stdout.writeln('PGN: ${await file.length()} bytes, $total games');
    stdout.writeln('First build: ${timer.elapsedMilliseconds} ms');
    await index.close();
    timer..reset()..start();
    final cached = await index.ensureIndexed(file.path);
    timer.stop();
    expect(cached, games);
    stdout.writeln('Reopen existing index: ${timer.elapsedMicroseconds} µs');

    for (final offset in [0, games ~/ 2, games - 50]) {
      final samples = <int>[];
      for (var i = 0; i < 21; i++) {
        timer..reset()..start();
        final page = await index.page(file.path, offset: offset, limit: 50);
        timer.stop();
        expect(page.length, 50);
        expect(page.first.index, offset);
        if (i > 0) samples.add(timer.elapsedMicroseconds);
      }
      samples.sort();
      stdout.writeln('Page at $offset (median): ${samples[samples.length ~/ 2]} µs');
    }
  }, timeout: const Timeout(Duration(minutes: 15)));
}
