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
      StockfishPanel(position: _position ?? chess.Chess.initial, available: _position != null, builder: (context, toggle, analysis) =>
        Card(child: Padding(padding: const EdgeInsets.all(16), child: GameEditor(
          initialPgn: widget.game.raw, initialFen: widget.initialFen, readOnly: true, onChanged: (_) {},
          onPositionChanged: (position) => setState(() => _position = position),
          analysis: _position == null ? null : analysis,
          toolbarActions: [
            if (_position != null) toggle,
            IconButton(tooltip: 'Practicar línea principal', onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => PracticeScreen(game: widget.game))), icon: const Icon(Icons.school_outlined)),
            IconButton(tooltip: 'Analizar partida completa', onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => FullGameAnalysisScreen(game: widget.game))), icon: const Icon(Icons.analytics_outlined)),
            PopupMenuButton<String>(tooltip: 'Añadir al repertorio', onSelected: _addRepertoire,
              icon: const Icon(Icons.playlist_add), itemBuilder: (_) => const [
                PopupMenuItem(value: 'white', child: Text('Repertorio de blancas')),
                PopupMenuItem(value: 'black', child: Text('Repertorio de negras')),
              ]),
          ],
        )))),
      const SizedBox(height: 16),
      TextField(controller: _noteController, minLines: 2, maxLines: 4,
        decoration: const InputDecoration(labelText: 'Anotación de esta revisión', border: OutlineInputBorder())),
      Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: _saveNote,
        icon: const Icon(Icons.save_outlined), label: const Text('Guardar anotación'))),
    ]),
  );
}

/// Analyses the current position whenever the engine is enabled.
class StockfishPanel extends StatefulWidget {
  const StockfishPanel({required this.position, required this.builder, this.onUseLine, this.available = true, super.key});
  final chess.Position position;
  final bool available;
  final Widget Function(BuildContext context, Widget toggle, Widget analysis) builder;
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
  bool _enabled = false;
  bool _preferenceLoaded = false;
  int _generation = 0;
  bool _searchSent = false;
  bool _settingsReady = false;
  int _seconds = 3;

  @override
  void initState() {
    super.initState();
    _loadPreference();
  }

  Future<void> _loadPreference() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _enabled = prefs.getBool('stockfish_enabled') ?? false;
      _preferenceLoaded = true;
    });
    if (_enabled && widget.available) _start();
  }

  void _stop() {
    _generation++;
    _engine?.state.removeListener(_onEngineState);
    _output?.cancel();
    _output = null;
    _engine?.dispose();
    _engine = null;
    _searchSent = false;
    _settingsReady = false;
  }

  Future<void> _setEnabled(bool value) async {
    setState(() {
      _enabled = value;
      _evaluation = null;
      _principal = null;
      _principalUci = [];
      _status = value ? 'Iniciando motor…' : 'Motor desactivado';
    });
    if (value) {
      _start();
    } else {
      _stop();
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('stockfish_enabled', value);
  }

  @override
  void didUpdateWidget(covariant StockfishPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_enabled && (oldWidget.position.fen != widget.position.fen || oldWidget.available != widget.available)) {
      _stop();
      _evaluation = null;
      _principal = null;
      _principalUci = [];
      if (widget.available) _start();
    }
  }

  Future<void> _start() async {
    final generation = ++_generation;
    _status = 'Iniciando motor…';
    try {
      final engine = Stockfish();
      _engine = engine;
      _output = engine.stdout.listen(_handleLine, onError: (_) {
        if (mounted) setState(() => _status = 'No se pudo leer la respuesta del motor.');
      });
      engine.state.addListener(_onEngineState);
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || generation != _generation) return;
      _seconds = prefs.getInt('analysis_seconds') ?? 3;
      _settingsReady = true;
      _onEngineState();
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _status = 'No se pudo iniciar Stockfish en este dispositivo.');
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
              (value / 100).toStringAsFixed(2);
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
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final toggle = IconButton(
      tooltip: _enabled ? 'Desactivar Stockfish' : 'Activar Stockfish',
      isSelected: _enabled,
      onPressed: _preferenceLoaded ? () => _setEnabled(!_enabled) : null,
      icon: const Icon(Icons.psychology_outlined),
      selectedIcon: Icon(Icons.psychology, color: Theme.of(context).colorScheme.primary),
    );
    final moves = _principal?.split(' ') ?? <String>[];
    final analysis = !_enabled ? const SizedBox.shrink() : Card(
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (moves.isNotEmpty || _evaluation != null)
            Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (moves.isNotEmpty) Text(moves.first, style: Theme.of(context).textTheme.titleMedium),
              if (_evaluation != null) Semantics(label: 'Evaluación desde el turno actual: $_evaluation',
                child: ExcludeSemantics(child: Text(_evaluation!))),
            ])
          else Text(_status),
          if (moves.length > 1) Text(moves.join(' ')),
          if (moves.isNotEmpty && (_status.startsWith('No se') || _status.startsWith('Stockfish no')))
            Text(_status),
          if (widget.onUseLine != null && _principalUci.isNotEmpty)
            IconButton(tooltip: 'Añadir línea al repertorio',
              onPressed: () => widget.onUseLine!(widget.position.fen, List.of(_principalUci)),
              icon: const Icon(Icons.playlist_add)),
        ])),
    );
    return widget.builder(context, toggle, analysis);
  }
}
