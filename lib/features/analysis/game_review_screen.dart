import 'dart:async';

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine_state.dart';

import '../../models/pgn_database.dart';
import '../../services/repertoire_store.dart';
import '../../services/app_settings.dart';
import 'engine_line.dart';
import 'engine_variation_view.dart';
import '../board/game_editor.dart';
import 'practice_screen.dart';
import 'full_game_analysis_screen.dart';

class GameReviewScreen extends StatefulWidget {
  const GameReviewScreen({required this.game, this.initialFen, this.onPositionChanged,
    this.onPreviousGame, this.onNextGame, this.gameNumber, this.gameCount, super.key});
  final PgnGame game;
  final String? initialFen;
  final ValueChanged<String>? onPositionChanged;
  final VoidCallback? onPreviousGame;
  final VoidCallback? onNextGame;
  final int? gameNumber;
  final int? gameCount;

  @override
  State<GameReviewScreen> createState() => _GameReviewScreenState();
}

class _GameReviewScreenState extends State<GameReviewScreen> {
  final _noteController = TextEditingController();
  chess.Position? _position;
  String _savedNote = '';
  bool _noteLoaded = false;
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
      if (mounted) {
        final note = prefs.getString(_noteKey) ?? '';
        setState(() {
          _savedNote = note;
          if (_noteController.text.isEmpty) _noteController.text = note;
          _noteLoaded = true;
        });
      }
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
    final note = _noteController.text;
    await prefs.setString(_noteKey, note);
    if (mounted) setState(() => _savedNote = note);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Anotación guardada localmente.')));
  }

  Future<void> _navigateGame(VoidCallback action) async {
    if (_noteController.text != _savedNote) {
      final discard = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Anotación sin guardar'),
        content: const Text('¿Descartar los cambios de la anotación y cambiar de partida?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Descartar')),
        ],
      ));
      if (discard != true || !mounted) return;
    }
    action();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Revisar partida'), actions: [
      if (widget.gameCount != null) ...[
        IconButton(tooltip: 'Partida anterior',
          onPressed: !_noteLoaded || widget.onPreviousGame == null ? null : () => _navigateGame(widget.onPreviousGame!),
          icon: const Icon(Icons.skip_previous)),
        Center(child: Text('${widget.gameNumber}/${widget.gameCount}')),
        IconButton(tooltip: 'Partida siguiente',
          onPressed: !_noteLoaded || widget.onNextGame == null ? null : () => _navigateGame(widget.onNextGame!),
          icon: const Icon(Icons.skip_next)),
      ],
    ]),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Text('${widget.game.white} – ${widget.game.black}', style: Theme.of(context).textTheme.titleLarge),
      Text('${widget.game.event} · ${widget.game.result}'),
      const SizedBox(height: 16),
      StockfishPanel(position: _position ?? chess.Chess.initial, available: _position != null, builder: (context, toggle, analysis, engineMove) =>
        Card(child: Padding(padding: const EdgeInsets.all(16), child: GameEditor(
          initialPgn: widget.game.raw, initialFen: widget.initialFen, readOnly: true, onChanged: (_) {},
          onPositionChanged: (position) {
            setState(() => _position = position);
            widget.onPositionChanged?.call(position.fen);
          },
          analysis: _position == null ? null : analysis,
          engineMove: engineMove,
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
  final Widget Function(BuildContext context, Widget toggle, Widget analysis, String? engineMove) builder;
  final void Function(String fen, List<String> moves)? onUseLine;
  @override
  State<StockfishPanel> createState() => _StockfishPanelState();
}

class _StockfishPanelState extends State<StockfishPanel> {
  Stockfish? _engine;
  StreamSubscription<String>? _output;
  String _status = 'Analiza la posición actual con Stockfish.';
  final Map<int, EngineLine> _lines = {};
  AppSettings? _settings;
  (int, int, int)? _configuration;
  bool _enabled = false;
  bool _preferenceLoaded = false;
  int _generation = 0;
  bool _searchSent = false;
  bool _settingsReady = false;
  int _seconds = 3;
  int _skill = 20;
  int _variations = 1;

  @override
  void initState() {
    super.initState();
    _loadPreference();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _settings = SettingsScope.maybeOf(context);
    final settings = _settings;
    if (settings == null) return;
    final configuration = (settings.analysisSeconds, settings.skillLevel, settings.variations);
    if (_configuration != null && _configuration != configuration && _enabled) {
      _stop();
      _lines.clear();
      if (widget.available) _start();
    }
    _configuration = configuration;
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
      _lines.clear();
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
      _lines.clear();
      if (widget.available) _start();
    }
  }

  Future<void> _start() async {
    final generation = ++_generation;
    _status = 'Iniciando motor…';
    try {
      final engine = Stockfish();
      _engine = engine;
      _output = engine.stdout.listen((line) {
        if (generation == _generation) _handleLine(line);
      }, onError: (_) {
        if (mounted && generation == _generation) setState(() => _status = 'No se pudo leer la respuesta del motor.');
      });
      engine.state.addListener(_onEngineState);
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || generation != _generation) return;
      _seconds = _settings?.analysisSeconds ?? (prefs.getInt('analysis_seconds') ?? 3);
      _skill = _settings?.skillLevel ?? (prefs.getInt('stockfish_skill') ?? 20).clamp(0, 20);
      _variations = _settings?.variations ?? (prefs.getInt('stockfish_variations') ?? 1).clamp(1, 5);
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
      engine.stdin = 'setoption name Skill Level value $_skill';
      engine.stdin = 'setoption name MultiPV value $_variations';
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
      final parsed = EngineLine.parse(line, widget.position);
      if (parsed != null && parsed.index <= _variations) {
        setState(() => _lines[parsed.index] = parsed);
      }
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
    final lines = _lines.values.toList()..sort((a, b) => a.index.compareTo(b.index));
    final theme = Theme.of(context);
    final analysis = !_enabled ? const SizedBox.shrink() : Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (lines.isEmpty) Semantics(liveRegion: true, child: Text(_status)),
          for (final line in lines) ...[
            if (line.index != lines.first.index) const Divider(height: 12),
            EngineVariationView(
              key: ValueKey('${widget.position.fen}:${line.index}'),
              line: line,
              onUseLine: widget.onUseLine == null ? null :
                () => widget.onUseLine!(widget.position.fen, List.of(line.uci)),
            ),
          ],
          if (lines.isNotEmpty && (_status.startsWith('No se') || _status.startsWith('Stockfish no')))
            Semantics(liveRegion: true, child: Text(_status)),
        ])),
    );
    final best = _lines[1];
    return widget.builder(context, toggle, analysis,
      _enabled && (_settings?.showBestMove ?? true) && best != null ? best.uci.first : null);
  }
}
