import 'dart:async';

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine_state.dart';

import '../../models/pgn_database.dart';
import '../../services/app_settings.dart';
import '../../services/stockfish_host.dart';

/// Analyses positions in the recorded main line, not the PGN variations.
class FullGameAnalysisScreen extends StatefulWidget {
  const FullGameAnalysisScreen({required this.game, super.key});
  final PgnGame game;
  @override
  State<FullGameAnalysisScreen> createState() => _FullGameAnalysisScreenState();
}

class _FullGameAnalysisScreenState extends State<FullGameAnalysisScreen> {
  final _positions = <chess.Position>[];
  final _labels = <String>[];
  final _scores = <String>[];
  Stockfish? _engine;
  StreamSubscription<String>? _output;
  bool _running = false;
  bool _uciSent = false;
  bool _startedSearch = false;
  int _generation = 0;
  bool _invalid = false;
  int _index = 0;
  int _seconds = 3;
  AppSettings? _settings;
  bool _initializedSettings = false;
  String? _latestScore;
  String? _latestDepth;
  String _status = 'Analiza cada posición de la línea principal.';

  @override
  void initState() {
    super.initState();
    try {
      final parsed = chess.PgnGame.parsePgn(widget.game.raw);
      var position = chess.PgnGame.startingPosition(parsed.headers);
      _positions.add(position); _labels.add('Inicio');
      for (final node in parsed.moves.mainline()) {
        final move = position.parseSan(node.san);
        if (move == null || !position.isLegal(move)) { _invalid = true; break; }
        final fenParts = position.fen.split(' ');
        final label = '${fenParts[5]}${position.turn == chess.Side.white ? '.' : '...'} ${node.san}';
        position = position.play(move);
        _positions.add(position); _labels.add(label);
      }
    } catch (_) { _invalid = true; }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _settings = SettingsScope.maybeOf(context);
    if (!_initializedSettings && _settings != null) {
      _seconds = _settings!.analysisSeconds;
      _initializedSettings = true;
    }
  }

  Future<void> _start() async {
    if (_running || _invalid || _positions.length < 2) return;
    final generation = ++_generation;
    setState(() {
      _scores.clear(); _index = 0; _running = true; _uciSent = false; _startedSearch = false;
      _latestScore = null; _latestDepth = null; _status = 'Iniciando motor…';
    });
    try {
      final engine = await StockfishHost.open(() => mounted && generation == _generation && _running);
      if (engine == null) return;
      if (!mounted || generation != _generation) { StockfishHost.close(engine); return; }
      _engine = engine;
      _output = engine.stdout.listen((raw) {
        if (generation != _generation) return;
        try { _line(raw.trim()); } catch (_) { _finish('Se interrumpió el análisis.'); }
      }, onError: (_) { if (generation == _generation) _finish('No se pudo leer el motor.'); });
      engine.state.addListener(_stateChanged);
      _stateChanged();
    } catch (_) { if (generation == _generation) _finish('No se pudo iniciar Stockfish en este dispositivo.'); }
  }

  void _stateChanged() {
    final engine = _engine;
    if (!mounted || !_running || engine == null) return;
    if (engine.state.value == StockfishState.error) {
      _finish('Stockfish no pudo iniciarse en este dispositivo.');
    } else if (engine.state.value == StockfishState.ready && !_uciSent) {
      _uciSent = true;
      try { engine.stdin = 'uci'; } catch (_) { _finish('No se pudo iniciar el análisis.'); }
    }
  }

  void _search() {
    _latestScore = null; _latestDepth = null;
    _engine?.stdin = 'position fen ${_positions[_index].fen}';
    _engine?.stdin = 'go movetime ${_seconds * 1000}';
    if (mounted) setState(() => _status = 'Analizando posición ${_index + 1} de ${_positions.length}…');
  }

  void _line(String line) {
    if (!mounted || !_running) return;
    if (line == 'uciok') {
      final engine = _engine;
      if (engine == null) return;
      engine.stdin = 'setoption name Threads value 1';
      engine.stdin = 'setoption name Hash value 32';
      engine.stdin = 'setoption name Skill Level value ${_settings?.skillLevel ?? 20}';
      engine.stdin = 'setoption name MultiPV value 1';
      engine.stdin = 'isready';
      return;
    }
    if (line == 'readyok' && !_startedSearch) { _startedSearch = true; _search(); return; }
    if (!_startedSearch) return;
    if (line.startsWith('info ')  && line.contains(' pv ')) {
      final score = RegExp(r'\bscore (cp|mate) (-?\d+)').firstMatch(line);
      final depth = RegExp(r'\bdepth (\d+)').firstMatch(line);
      if (score != null) {
        final value = int.parse(score.group(2)!);
        _latestScore = score.group(1) == 'mate' ? 'Mate $value' : (value / 100).toStringAsFixed(2);
        _latestDepth = depth?.group(1);
      }
    } else if (line.startsWith('bestmove')) {
      final side = _positions[_index].turn == chess.Side.white ? 'blancas' : 'negras';
      final score = _latestScore ?? 'sin evaluación';
      final depth = _latestDepth == null ? '' : ' · profundidad $_latestDepth';
      setState(() { _scores.add('$score · turno de $side$depth'); _index++; });
      if (_index < _positions.length) { _search(); }
      else { _finish('Análisis de la línea principal terminado.'); }
    }
  }

  void _stop() {
    _generation++;
    _running = false;
    final engine = _engine;
    _engine = null;
    unawaited(_output?.cancel());
    _output = null;
    if (engine != null) {
      engine.state.removeListener(_stateChanged);
      StockfishHost.close(engine);
    }
  }

  void _finish(String status) {
    _stop();
    if (mounted) setState(() => _status = status);
  }

  @override
  void dispose() { _stop(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Análisis de partida')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Text('${widget.game.white} – ${widget.game.black}', style: Theme.of(context).textTheme.titleLarge),
      const Text('Evalúa cada posición de la línea principal. La puntuación es desde el turno indicado; no clasifica errores automáticamente.'),
      if (_invalid) const Text('La partida contiene una jugada o posición no interpretada; el análisis está desactivado.'),
      if (!_invalid && _positions.length < 2) const Text('La partida no contiene jugadas para analizar.'),
      DropdownButton<int>(value: _seconds,
        items: AppSettings.durations.map((value) => DropdownMenuItem(value: value, child: Text('$value segundos por posición'))).toList(),
        onChanged: _running ? null : (value) { if (value != null) setState(() => _seconds = value); }),
      Semantics(liveRegion: true, child: Text(_status)),
      if (_running) LinearProgressIndicator(value: _positions.isEmpty ? null : _index / _positions.length),
      Wrap(spacing: 8, children: [
        FilledButton.icon(onPressed: _running || _invalid || _positions.length < 2 ? null : _start,
          icon: const Icon(Icons.play_arrow), label: const Text('Analizar partida')),
        OutlinedButton.icon(onPressed: _running ? () => _finish('Análisis detenido. Se conservan los resultados parciales.') : null,
          icon: const Icon(Icons.stop), label: const Text('Detener')),
      ]),
      for (var i = 0; i < _scores.length; i++)
        ListTile(title: Text(_labels[i]), subtitle: Text(_scores[i])),
    ]),
  );
}
