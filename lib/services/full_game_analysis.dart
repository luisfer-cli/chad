import 'dart:async';

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/foundation.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine_state.dart';

import '../models/chess_evaluation.dart';
import '../models/pgn_database.dart';
import '../models/saved_analysis.dart';
import 'analysis_archive.dart';
import 'stockfish_host.dart';

export '../models/saved_analysis.dart' show FullGameEvaluation, FullGameSpeed;

typedef FullGameStep = ({String fen, String label, bool whiteToMove, chess.Position position});

String formatFullGameScore({required int score, required bool mate, required bool whiteToMove}) {
  if (mate && score == 0) return whiteToMove ? 'Mate negras' : 'Mate blancas';
  return ChessEvaluation.fromEngine(score: score, mate: mate, whiteToMove: whiteToMove).label;
}

enum FullGameAnalysisPhase { starting, running, finished, stopped, failed }
enum AnalysisSaveStatus { saving, saved, failed }

class FullGameAnalysisPlan {
  FullGameAnalysisPlan._(this.game, this.steps, this._moves, this.valid);

  factory FullGameAnalysisPlan.fromGame(PgnGame game) {
    final steps = <FullGameStep>[];
    final moves = <String>[];
    FullGameAnalysisPlan invalid() => FullGameAnalysisPlan._(game, const [], const [], false);
    try {
      final parsed = chess.PgnGame.parsePgn(game.raw);
      var position = chess.PgnGame.startingPosition(parsed.headers);
      if (position is! chess.Chess) return invalid();
      void addStep(String label, chess.Position board) => steps.add((fen: board.fen, label: label,
        whiteToMove: board.turn == chess.Side.white, position: board));
      addStep('Inicio', position);
      for (final node in parsed.moves.mainline()) {
        final move = position.parseSan(node.san);
        if (move == null || !position.isLegal(move)) return invalid();
        final label = '${position.fen.split(' ')[5]}${position.turn == chess.Side.white ? '.' : '...'} ${node.san}';
        moves.add(position.normalizeMove(move).uci);
        position = position.play(move);
        addStep(label, position);
      }
      return FullGameAnalysisPlan._(game, List.unmodifiable(steps), List.unmodifiable(moves), true);
    } catch (_) {
      return invalid();
    }
  }

  final PgnGame game;
  final List<FullGameStep> steps;
  final List<String> _moves;
  final bool valid;
  bool get canRun => valid && steps.length >= 2;

  // Keep the history so Stockfish can account for repetition; normalized
  // king-to-rook castling moves are sent with UCI_Chess960 enabled.
  String? playedMoveAt(int ply) => ply >= 0 && ply < _moves.length ? _moves[ply] : null;

  bool sameLineAs(FullGameAnalysisPlan other) => canRun && other.canRun &&
    steps.first.fen == other.steps.first.fen && listEquals(_moves, other._moves);

  String positionCommand(int ply) => 'position fen ${steps.first.fen}'
    '${ply == 0 ? '' : ' moves ${_moves.take(ply).join(' ')}'}';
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
  AnalysisSaveStatus? _saveStatus;
  Stockfish? _engine;
  StreamSubscription<String>? _output;
  Timer? _watchdog, _progressPulse;
  int _generation = 0;
  FullGameSpeed _speed = FullGameSpeed.quick;
  bool _uciSent = false, _searching = false;
  ChessEvaluation? _latestScore;
  String? _latestPv;
  int _latestDepth = -1;

  FullGameAnalysisPlan? get plan => _plan;
  FullGameAnalysisPhase? get phase => _phase;
  AnalysisSaveStatus? get saveStatus => _saveStatus;
  FullGameSpeed get speed => _speed;
  int get completed => _evaluations.length;
  int get total => _plan?.steps.length ?? 0;
  List<FullGameEvaluation> get evaluations => List.unmodifiable(_evaluations);
  List<double?> get chartValues => List.unmodifiable(_evaluations.map((item) => item.score?.plotValue));
  bool get running => _phase == FullGameAnalysisPhase.starting || _phase == FullGameAnalysisPhase.running;
  bool get busy => running || _saveStatus == AnalysisSaveStatus.saving;

  Future<void> start(FullGameAnalysisPlan plan, {required FullGameSpeed speed}) async {
    if (busy || !plan.canRun) return;
    final generation = ++_generation;
    _plan = plan;
    _evaluations.clear();
    _speed = speed;
    _phase = FullGameAnalysisPhase.starting;
    _saveStatus = null;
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
    _watchdog = Timer(const Duration(seconds: 15), () => _finish(FullGameAnalysisPhase.failed));
  }

  void _search(Stockfish engine) {
    _latestScore = null;
    _latestPv = null;
    _latestDepth = -1;
    _searching = true;
    final starting = _phase == FullGameAnalysisPhase.starting;
    _phase = FullGameAnalysisPhase.running;
    _armWatchdog();
    engine.stdin = _plan!.positionCommand(completed);
    engine.stdin = 'go nodes ${_speed.nodes}';
    if (starting) {
      notifyListeners();
    } else {
      _progressPulse ??= Timer(const Duration(milliseconds: 160), () {
        _progressPulse = null;
        notifyListeners();
      });
    }
  }

  void _line(String line) {
    final engine = _engine;
    if (engine == null || !running) return;
    if (line == 'uciok' && !_searching) {
      engine.stdin = 'setoption name Threads value 1';
      engine.stdin = 'setoption name Hash value 32';
      engine.stdin = 'setoption name UCI_Chess960 value true';
      engine.stdin = 'setoption name Skill Level value 20';
      engine.stdin = 'setoption name MultiPV value 1';
      engine.stdin = 'isready';
    } else if (line == 'readyok' && !_searching) {
      _search(engine);
    } else if (_searching && line.startsWith('info ')) {
      final score = _scorePattern.firstMatch(line);
      final depth = int.tryParse(_depthPattern.firstMatch(line)?.group(1) ?? '') ?? 0;
      if (score != null && depth >= _latestDepth && !line.contains('lowerbound') && !line.contains('upperbound')) {
        _latestDepth = depth;
        _latestScore = ChessEvaluation.fromEngine(score: int.parse(score.group(2)!),
          mate: score.group(1) == 'mate', whiteToMove: _plan!.steps[completed].whiteToMove);
        final pvIndex = line.indexOf(' pv ');
        _latestPv = pvIndex < 0 ? null : line.substring(pvIndex + 4).trim();
      }
    } else if (_searching && line.startsWith('bestmove ')) {
      final step = _plan!.steps[completed];
      final uci = line.split(RegExp(r'\s+'))[1];
      final noMove = uci == '(none)' || uci == '0000';
      final exactPv = _latestPv?.split(RegExp(r'\s+')) ?? const <String>[];
      final confirmsScore = !noMove && exactPv.firstOrNull == uci;
      final pv = noMove ? const <String>[] : List<String>.unmodifiable(confirmsScore ? exactPv.take(16) : [uci]);
      final score = _latestScore ?? (step.position.isCheckmate
        ? ChessEvaluation.fromEngine(score: 0, mate: true, whiteToMove: step.whiteToMove)
        : !step.position.hasSomeLegalMoves ? const ChessEvaluation.centipawns(0) : null);
      // A last-minute bestmove can differ from the latest exact PV. Keep its
      // score for the graph, but not as evidence for a move annotation.
      _evaluations.add((score: score, depth: confirmsScore ? _latestDepth : -1, pv: pv));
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
    _progressPulse?.cancel();
    _progressPulse = null;
    unawaited(_output?.cancel());
    _output = null;
    final engine = _engine;
    _engine = null;
    if (engine != null) {
      engine.state.removeListener(_engineState);
      StockfishHost.close(engine);
    }
    StockfishHost.setFullGameActive(false);
    if (phase == FullGameAnalysisPhase.finished) {
      unawaited(_saveCompleted());
    } else {
      notifyListeners();
    }
  }

  Future<void> retrySave() async {
    if (_phase == FullGameAnalysisPhase.finished && _saveStatus == AnalysisSaveStatus.failed) {
      await _saveCompleted();
    }
  }

  Future<void> _saveCompleted() async {
    final generation = _generation;
    final game = _plan!.game;
    final speed = _speed;
    final snapshot = evaluations;
    _saveStatus = AnalysisSaveStatus.saving;
    notifyListeners();
    AnalysisSaveStatus result;
    try {
      await AnalysisArchive.instance.save(game, speed, snapshot);
      result = AnalysisSaveStatus.saved;
    } catch (_) {
      result = AnalysisSaveStatus.failed;
    }
    // A new run may have started while the previous report was being saved.
    if (generation != _generation) return;
    _saveStatus = result;
    notifyListeners();
  }
}
