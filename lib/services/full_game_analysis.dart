import 'dart:async';

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/foundation.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine_state.dart';

import '../models/pgn_database.dart';
import 'stockfish_host.dart';

typedef FullGameStep = ({String fen, String label, bool whiteToMove});
typedef FullGameEvaluation = ({String label, String evaluation});

enum FullGameAnalysisPhase { starting, running, finished, stopped, failed }

class FullGameAnalysisPlan {
  FullGameAnalysisPlan._(this.game, this.steps, this.valid);

  factory FullGameAnalysisPlan.fromGame(PgnGame game) {
    final steps = <FullGameStep>[];
    try {
      final parsed = chess.PgnGame.parsePgn(game.raw);
      var position = chess.PgnGame.startingPosition(parsed.headers);
      steps.add((fen: position.fen, label: 'Inicio', whiteToMove: position.turn == chess.Side.white));
      for (final node in parsed.moves.mainline()) {
        final move = position.parseSan(node.san);
        if (move == null || !position.isLegal(move)) return FullGameAnalysisPlan._(game, const [], false);
        final label = '${position.fen.split(' ')[5]}${position.turn == chess.Side.white ? '.' : '...'} ${node.san}';
        position = position.play(move);
        steps.add((fen: position.fen, label: label, whiteToMove: position.turn == chess.Side.white));
      }
      return FullGameAnalysisPlan._(game, List.unmodifiable(steps), true);
    } catch (_) {
      return FullGameAnalysisPlan._(game, const [], false);
    }
  }

  final PgnGame game;
  final List<FullGameStep> steps;
  final bool valid;
  bool get canRun => valid && steps.length >= 2;
}

/// Owns the last job independently of routes. The native plugin has one engine;
/// only one full-game job runs at a time and live analysis yields to that job.
class FullGameAnalysis extends ChangeNotifier {
  FullGameAnalysis._();
  static final instance = FullGameAnalysis._();
  static final _scorePattern = RegExp(r'\bscore (cp|mate) (-?\d+)');
  static final _depthPattern = RegExp(r'\bdepth (\d+)');

  final _evaluations = <FullGameEvaluation>[];
  FullGameAnalysisPlan? _plan;
  FullGameAnalysisPhase? _phase;
  Stockfish? _engine;
  StreamSubscription<String>? _output;
  Timer? _watchdog;
  int _generation = 0, _seconds = 3, _skill = 20;
  bool _uciSent = false, _searching = false;
  String? _latestScore, _latestDepth;

  FullGameAnalysisPlan? get plan => _plan;
  FullGameAnalysisPhase? get phase => _phase;
  int get seconds => _seconds;
  int get completed => _evaluations.length;
  int get total => _plan?.steps.length ?? 0;
  FullGameEvaluation evaluationAt(int index) => _evaluations[index];
  bool get running => _phase == FullGameAnalysisPhase.starting || _phase == FullGameAnalysisPhase.running;

  Future<void> start(FullGameAnalysisPlan plan, {required int seconds, required int skill}) async {
    if (running || !plan.canRun) return;
    final generation = ++_generation;
    _plan = plan;
    _evaluations.clear();
    _seconds = seconds;
    _skill = skill;
    _phase = FullGameAnalysisPhase.starting;
    _uciSent = _searching = false;
    StockfishHost.setFullGameActive(true);
    _armWatchdog();
    notifyListeners();
    try {
      final engine = await StockfishHost.open(() => generation == _generation && running);
      if (engine == null) return;
      if (generation != _generation) { StockfishHost.close(engine); return; }
      _engine = engine;
      _output = engine.stdout.listen((line) {
        if (generation != _generation) return;
        try { _line(line.trim()); } catch (_) { _finish(FullGameAnalysisPhase.failed); }
      }, onError: (_) {
        if (generation == _generation) _finish(FullGameAnalysisPhase.failed);
      });
      engine.state.addListener(_engineState);
      _engineState();
    } catch (_) {
      if (generation == _generation) _finish(FullGameAnalysisPhase.failed);
    }
  }

  void _engineState() {
    final engine = _engine;
    if (engine == null || !running) return;
    final state = engine.state.value;
    if (state == StockfishState.error || state == StockfishState.disposed) {
      _finish(FullGameAnalysisPhase.failed);
    } else if (state == StockfishState.ready && !_uciSent) {
      _uciSent = true;
      try { engine.stdin = 'uci'; } catch (_) { _finish(FullGameAnalysisPhase.failed); }
    }
  }

  void _armWatchdog() {
    _watchdog?.cancel();
    _watchdog = Timer(Duration(seconds: 12 + _seconds), () => _finish(FullGameAnalysisPhase.failed));
  }

  void _search(Stockfish engine) {
    _latestScore = _latestDepth = null;
    _searching = true;
    _phase = FullGameAnalysisPhase.running;
    _armWatchdog();
    engine.stdin = 'position fen ${_plan!.steps[completed].fen}';
    engine.stdin = 'go movetime ${_seconds * 1000}';
    notifyListeners();
  }

  void _line(String line) {
    final engine = _engine;
    if (engine == null || !running) return;
    if (line == 'uciok' && !_searching) {
      engine.stdin = 'setoption name Threads value 1';
      engine.stdin = 'setoption name Hash value 32';
      engine.stdin = 'setoption name Skill Level value $_skill';
      engine.stdin = 'setoption name MultiPV value 1';
      engine.stdin = 'isready';
    } else if (line == 'readyok' && !_searching) {
      _search(engine);
    } else if (_searching && line.startsWith('info ')) {
      final score = _scorePattern.firstMatch(line);
      if (score != null && !line.contains('lowerbound') && !line.contains('upperbound')) {
        final value = int.parse(score.group(2)!);
        _latestScore = score.group(1) == 'mate' ? 'Mate $value' : (value / 100).toStringAsFixed(2);
        _latestDepth = _depthPattern.firstMatch(line)?.group(1);
      }
    } else if (_searching && line.startsWith('bestmove')) {
      final step = _plan!.steps[completed];
      final side = step.whiteToMove ? 'blancas' : 'negras';
      final score = _latestScore ?? 'Sin evaluación';
      final depth = _latestDepth == null ? '' : ' · profundidad $_latestDepth';
      _evaluations.add((label: step.label, evaluation: '$score · turno de $side$depth'));
      if (completed < total) { _search(engine); }
      else { _finish(FullGameAnalysisPhase.finished); }
    }
  }

  void stop() => _finish(FullGameAnalysisPhase.stopped);

  void _finish(FullGameAnalysisPhase phase) {
    if (!running) return;
    _generation++;
    _phase = phase;
    _watchdog?.cancel();
    unawaited(_output?.cancel());
    _output = null;
    final engine = _engine;
    _engine = null;
    if (engine != null) {
      engine.state.removeListener(_engineState);
      StockfishHost.close(engine);
    }
    StockfishHost.setFullGameActive(false);
    notifyListeners();
  }
}
