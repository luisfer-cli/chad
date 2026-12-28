import 'dart:io';

import 'package:chad/models/chess_evaluation.dart';
import 'package:chad/models/pgn_database.dart';
import 'package:chad/models/saved_analysis.dart';
import 'package:chad/services/analysis_archive.dart';
import 'package:chad/services/full_game_analysis.dart' show FullGameAnalysisPlan;
import 'package:chad/services/full_game_report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  test('persiste informes independientes y restaura sus evaluaciones y variantes', () async {
    final directory = await Directory.systemTemp.createTemp('chad-analyses-');
    final file = path.join(directory.path, 'reports.db');
    final archive = AnalysisArchive(factory: databaseFactoryFfi, databasePath: () async => file);
    final reopened = AnalysisArchive(factory: databaseFactoryFfi, databasePath: () async => file);
    addTearDown(() async {
      await archive.close();
      await reopened.close();
      await directory.delete(recursive: true);
    });
    final game = PgnGame.parseAll('[Event "Prueba"]\n[White "Ana"]\n[Black "Luis"]\n\n1. e4 *').single;
    final evaluations = <FullGameEvaluation>[
      (score: const ChessEvaluation.centipawns(35), depth: 12, pv: ['d2d4', 'd7d5']),
      (score: null, depth: -1, pv: []),
    ];
    expect(await archive.summaries(), isEmpty);
    final first = await archive.save(game, FullGameSpeed.quick, evaluations);
    final second = await archive.save(game, FullGameSpeed.deep, evaluations);
    expect(archive.revision.value, 2);
    await archive.close();

    final summaries = await reopened.summaries();
    expect(summaries.map((item) => item.id), [second, first]);
    expect(summaries.first.title, 'Ana – Luis');
    expect(summaries.first.speed, FullGameSpeed.deep);
    expect((await reopened.latestFor(game))?.summary.id, second);
    final saved = await reopened.read(first);
    expect(saved.game.raw, game.raw);
    expect(saved.evaluations.first.depth, 12);
    expect(saved.evaluations.first.score?.label, '+0.35');
    expect(saved.evaluations.last.score, isNull);
    final report = FullGameReport.fromAnalysis(FullGameAnalysisPlan.fromGame(saved.game), saved.evaluations);
    expect(report.positions.first.pv, ['d4', 'd5']);
    expect(report.positions.first.hasAlternative, isFalse);
    expect(report.pgn, isNot(contains('1. d4')));
  });
}
