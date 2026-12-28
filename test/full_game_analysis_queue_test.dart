import 'package:chad/models/pgn_database.dart';
import 'package:chad/services/full_game_analysis.dart';
import 'package:chad/services/full_game_analysis_queue.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class _Engine extends ChangeNotifier implements FullGameAnalysis {
  @override
  FullGameAnalysisPlan? plan;
  @override
  bool running = false;
  @override
  AnalysisSaveStatus? saveStatus;
  @override
  bool get busy => running || saveStatus == AnalysisSaveStatus.saving;
  final started = <String>[];

  @override
  Future<void> start(FullGameAnalysisPlan plan, {required FullGameSpeed speed}) async {
    assert(!busy);
    this.plan = plan;
    started.add(plan.game.raw);
    running = true;
    saveStatus = null;
    notifyListeners();
  }

  void save(AnalysisSaveStatus status) {
    running = false;
    saveStatus = status;
    notifyListeners();
  }

  @override
  void stop() {
    running = false;
    saveStatus = null;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('la cola espera el guardado y no pierde el informe si el guardado falla', () async {
    final engine = _Engine();
    final queue = FullGameAnalysisQueue(engine);
    addTearDown(() { queue.dispose(); engine.dispose(); });
    final games = [for (final pgn in ['1. e4 *', '1. d4 *']) PgnGame.parseAll(pgn).single];
    queue.add(games, FullGameSpeed.quick);
    await Future<void>.delayed(Duration.zero);
    expect(engine.started, [games.first.raw]);
    engine.save(AnalysisSaveStatus.saving);
    await Future<void>.delayed(Duration.zero);
    expect(queue.pending, 1);
    engine.save(AnalysisSaveStatus.failed);
    expect(queue.waitingForSave, isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(engine.started, [games.first.raw]);
    engine.save(AnalysisSaveStatus.saved);
    await Future<void>.delayed(Duration.zero);
    expect(engine.started, games.map((game) => game.raw));
    expect(queue.saved, 1);
    queue.stop();
    expect(engine.running, isFalse);
    expect(queue.pending, 0);
  });
}
