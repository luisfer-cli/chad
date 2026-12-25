import 'dart:async';

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine_state.dart';

import '../../models/pgn_database.dart';
import '../../services/repertoire_store.dart';
import '../board/game_editor.dart';
import 'practice_screen.dart';
import 'full_game_analysis_screen.dart';

class GameReviewScreen extends StatefulWidget {
  const GameReviewScreen({required this.game, this.initialFen, super.key});
  final PgnGame game;
  final String? initialFen;

  @override
  State<GameReviewScreen> createState() => _GameReviewScreenState();
}

class _GameReviewScreenState extends State<GameReviewScreen> {
  final _noteController = TextEditingController();
  chess.Position? _position;
  String get _noteKey => 'game_note_${widget.game.event}_${widget.game.white}_${widget.game.black}';

  @override
  void initState() {
    super.initState();
    try {
      final parsed = chess.PgnGame.parsePgn(widget.game.raw);
      _position = chess.PgnGame.startingPosition(parsed.headers);
    } catch (_) {
      _position = null;
    }
    SharedPreferences.getInstance().then((prefs) {
      if (mounted) _noteController.text = prefs.getString(_noteKey) ?? '';
    });
  }

  @override
  void dispose() { _noteController.dispose(); super.dispose(); }

  Future<void> _addRepertoire(String side) async {
    try {
      final added = await RepertoireStore().add(widget.game.raw, side);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(added
        ? 'Partida añadida al repertorio.' : 'La partida ya está en ese repertorio.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo guardar el repertorio.')));
    }
  }

  Future<void> _saveNote() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_noteKey, _noteController.text);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Anotación guardada localmente.')));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Revisar partida')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Text('${widget.game.white} – ${widget.game.black}', style: Theme.of(context).textTheme.titleLarge),
      Text('${widget.game.event} · ${widget.game.result}'),
      const SizedBox(height: 16),
      Card(child: Padding(padding: const EdgeInsets.all(16), child: GameEditor(
        initialPgn: widget.game.raw, initialFen: widget.initialFen, readOnly: true, onChanged: (_) {},
        onPositionChanged: (position) => setState(() => _position = position),
      ))),
      const SizedBox(height: 16),
      Wrap(spacing: 8, children: [
        OutlinedButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => PracticeScreen(game: widget.game))),
          icon: const Icon(Icons.school_outlined), label: const Text('Practicar línea principal')),
        OutlinedButton.icon(onPressed: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => FullGameAnalysisScreen(game: widget.game))),
          icon: const Icon(Icons.analytics_outlined), label: const Text('Analizar partida completa')),
        PopupMenuButton<String>(tooltip: 'Añadir al repertorio', onSelected: _addRepertoire,
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'white', child: Text('Repertorio de blancas')),
            PopupMenuItem(value: 'black', child: Text('Repertorio de negras')),
          ], child: const Padding(padding: EdgeInsets.all(12), child: Text('Añadir al repertorio'))),
      ]),
      const SizedBox(height: 16),
      if (_position != null) StockfishPanel(key: ValueKey(_position!.fen), position: _position!),
      const SizedBox(height: 16),
      TextField(controller: _noteController, minLines: 2, maxLines: 4,
        decoration: const InputDecoration(labelText: 'Anotación de esta revisión', border: OutlineInputBorder())),
      Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: _saveNote,
        icon: const Icon(Icons.save_outlined), label: const Text('Guardar anotación'))),
    ]),
  );
}

/// On-demand engine analysis for a single position. A new key disposes the old search.
class StockfishPanel extends StatefulWidget {
  const StockfishPanel({required this.position, this.onUseLine, super.key});
  final chess.Position position;
  final void Function(String fen, List<String> moves)? onUseLine;
  @override
  State<StockfishPanel> createState() => _StockfishPanelState();
}

class _StockfishPanelState extends State<StockfishPanel> {
  Stockfish? _engine;
  StreamSubscription<String>? _output;
  String _status = 'Analiza la posición actual con Stockfish.';
  String? _evaluation;
  String? _principal;
  List<String> _principalUci = [];
  bool _started = false;
  bool _searchSent = false;
  bool _settingsReady = false;
  int _seconds = 3;

  Future<void> _start() async {
    setState(() { _started = true; _status = 'Iniciando motor…'; });
    try {
      final engine = Stockfish();
      _engine = engine;
      _output = engine.stdout.listen(_handleLine, onError: (_) {
        if (mounted) setState(() => _status = 'No se pudo leer la respuesta del motor.');
      });
      engine.state.addListener(_onEngineState);
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      _seconds = prefs.getInt('analysis_seconds') ?? 3;
      _settingsReady = true;
      _onEngineState();
    } catch (_) {
      if (mounted) setState(() => _status = 'No se pudo iniciar Stockfish en este dispositivo.');
    }
  }

  void _onEngineState() {
    final engine = _engine;
    if (engine == null || !mounted) return;
    if (engine.state.value == StockfishState.ready && !_searchSent && _settingsReady) {
      _searchSent = true;
      engine.stdin = 'uci';
      engine.stdin = 'isready';
      engine.stdin = 'position fen ${widget.position.fen}';
      engine.stdin = 'go movetime ${_seconds * 1000}';
      setState(() => _status = 'Analizando…');
    } else if (engine.state.value == StockfishState.error) {
      setState(() => _status = 'Stockfish no pudo iniciarse en este dispositivo.');
    }
  }

  void _handleLine(String line) {
    if (!mounted) return;
    if (line.startsWith('info ') && line.contains(' pv ')) {
      final score = RegExp(r'\bscore (cp|mate) (-?\d+)').firstMatch(line);
      final moves = line.split(' pv ').last.trim().split(RegExp(r'\s+'));
      var position = widget.position;
      final sans = <String>[];
      final validMoves = <String>[];
      for (final uci in moves) {
        try {
          final move = chess.NormalMove.fromUci(uci);
          if (!position.isLegal(move)) break;
          final (next, san) = position.makeSan(move);
          sans.add(san);
          validMoves.add(uci);
          position = next;
        } catch (_) { break; }
      }
      setState(() {
        if (score != null) {
          final value = int.parse(score.group(2)!);
          _evaluation = score.group(1) == 'mate' ? 'Mate en $value' :
              'Evaluación: ${(value / 100).toStringAsFixed(2)}';
        }
        if (sans.isNotEmpty) {
          _principal = sans.join(' ');
          _principalUci = validMoves;
        }
      });
    } else if (line.startsWith('bestmove')) {
      setState(() => _status = 'Análisis terminado');
    }
  }

  @override
  void dispose() {
    _engine?.state.removeListener(_onEngineState);
    _output?.cancel();
    _engine?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Card(child: Padding(
    padding: const EdgeInsets.all(16),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [const Icon(Icons.psychology_alt_outlined), const SizedBox(width: 8),
        Text('Motor Stockfish', style: Theme.of(context).textTheme.titleMedium)]),
      const SizedBox(height: 8),
      Text(_status),
      if (_evaluation != null) Text('$_evaluation · desde el turno actual'),
      if (_principal != null) ...[const SizedBox(height: 8), Text('Línea principal: $_principal')],
      if (widget.onUseLine != null && _principalUci.isNotEmpty)
        Align(alignment: AlignmentDirectional.centerStart, child: OutlinedButton.icon(
          onPressed: () => widget.onUseLine!(widget.position.fen, List.of(_principalUci)),
          icon: const Icon(Icons.playlist_add), label: const Text('Añadir línea al repertorio'))),
      if (!_started) ...[const SizedBox(height: 8), Align(alignment: Alignment.centerLeft,
        child: FilledButton.icon(onPressed: _start, icon: const Icon(Icons.play_arrow),
          label: const Text('Analizar posición')))],
    ]),
  ));
}
