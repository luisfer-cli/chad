import 'package:chad/features/analysis/full_game_report_screen.dart';
import 'package:chad/features/board/chess_board.dart';
import 'package:chad/models/chess_evaluation.dart';
import 'package:chad/models/pgn_database.dart';
import 'package:chad/services/full_game_analysis.dart';
import 'package:chad/services/full_game_report.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('revisa una jugada, sigue su alternativa y vuelve a la línea principal', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 950);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final plan = FullGameAnalysisPlan.fromGame(PgnGame.parseAll('1. e4 e5 *').single);
    final report = FullGameReport.fromAnalysis(plan, [
      (score: const ChessEvaluation.centipawns(0), depth: 12, pv: ['d2d4', 'd7d5']),
      (score: const ChessEvaluation.centipawns(-200), depth: 12, pv: ['c7c5']),
      (score: const ChessEvaluation.centipawns(0), depth: 12, pv: ['g1f3']),
    ]);
    await tester.pumpWidget(MaterialApp(home: FullGameReportScreen(report: report, initialPly: 1)));
    await tester.pump();
    expect(find.byKey(const ValueKey('board-grade-e4')), findsOneWidget);
    expect(find.text('Mejor alternativa'), findsOneWidget);
    final follow = find.text('Seguir línea');
    await tester.ensureVisible(follow);
    await tester.tap(follow);
    await tester.pump();
    expect(tester.widget<ChessBoard>(find.byType(ChessBoard)).position.fen, isNot(plan.steps[1].fen));
    expect(find.bySemanticsLabel('d4, peón blanco'), findsOneWidget);
    final back = find.text('Volver a la partida');
    await tester.ensureVisible(back);
    await tester.tap(back);
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.widget<ChessBoard>(find.byType(ChessBoard)).position.fen, plan.steps[1].fen);
  });
}
