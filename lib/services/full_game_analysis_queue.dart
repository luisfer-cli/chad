import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../models/pgn_database.dart';
import 'full_game_analysis.dart';

/// A session queue over the same single Stockfish engine used by manual jobs.
/// Completed reports are persisted by FullGameAnalysis before advancing.
class FullGameAnalysisQueue extends ChangeNotifier {
  FullGameAnalysisQueue(this._analysis) { _analysis.addListener(_changed); }
  static final instance = FullGameAnalysisQueue(FullGameAnalysis.instance);
  final FullGameAnalysis _analysis;
  final _pending = Queue<({PgnGame game, FullGameSpeed speed})>();
  FullGameAnalysisPlan? _current;
  bool _scheduled = false, _disposed = false;
  int _saved = 0, _failed = 0;

  int get pending => _pending.length;
  int get saved => _saved;
  int get failed => _failed;
  bool get active => _current != null;
  int get available => 100 - pending - (active ? 1 : 0);
  bool get waitingForSave => _pending.isNotEmpty && _analysis.saveStatus == AnalysisSaveStatus.failed;

  void add(List<PgnGame> games, FullGameSpeed speed) {
    if (games.isEmpty) return;
    if (games.length > available) throw StateError('Cola llena');
    if (!active && _pending.isEmpty) { _saved = 0; _failed = 0; }
    _pending.addAll(games.map((game) => (game: game, speed: speed)));
    notifyListeners();
    _changed();
  }

  void stop() {
    _pending.clear();
    if (_current != null && identical(_analysis.plan, _current) && _analysis.running) {
      _analysis.stop();
    } else if (_analysis.saveStatus == AnalysisSaveStatus.failed) {
      _current = null;
    }
    notifyListeners();
  }

  void _changed() {
    var changed = false;
    if (_current != null && !_analysis.busy && _analysis.saveStatus != AnalysisSaveStatus.failed) {
      if (identical(_analysis.plan, _current) && _analysis.saveStatus == AnalysisSaveStatus.saved) {
        _saved++;
      } else {
        _failed++;
      }
      _current = null;
      changed = true;
    }
    if (changed || _pending.isNotEmpty) notifyListeners();
    if (_scheduled || _pending.isEmpty || _analysis.busy || _analysis.saveStatus == AnalysisSaveStatus.failed) return;
    _scheduled = true;
    scheduleMicrotask(_next);
  }

  @override
  void dispose() {
    _disposed = true;
    _pending.clear();
    _analysis.removeListener(_changed);
    super.dispose();
  }

  void _next() {
    _scheduled = false;
    if (_disposed) return;
    if (_analysis.busy || _analysis.saveStatus == AnalysisSaveStatus.failed || _current != null) return;
    while (_pending.isNotEmpty) {
      final job = _pending.removeFirst();
      final plan = FullGameAnalysisPlan.fromGame(job.game);
      if (!plan.canRun) { _failed++; continue; }
      _current = plan;
      notifyListeners();
      unawaited(_analysis.start(plan, speed: job.speed));
      return;
    }
    notifyListeners();
  }
}
