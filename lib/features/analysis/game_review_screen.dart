import 'dart:async';

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine_state.dart';

import '../../models/pgn_database.dart';

class GameReviewScreen extends StatefulWidget {
  const GameReviewScreen({required this.game, super.key});
  final PgnGame game;

  @override
  State<GameReviewScreen> createState() => _GameReviewScreenState();
}

class _GameReviewScreenState extends State<GameReviewScreen> {
  late final List<chess.Position> _positions;
  late final List<String> _sans;
  int _ply = 0;
  bool _flipped = false;
  final _noteController = TextEditingController();

  String get _noteKey => 'game_note_${widget.game.event}_${widget.game.white}_${widget.game.black}';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      if (mounted) _noteController.text = prefs.getString(_noteKey) ?? '';
    });
    final parsed = chess.PgnGame.parsePgn(widget.game.raw);
    var position = chess.PgnGame.startingPosition(parsed.headers);
    _positions = [position];
    _sans = [];
    for (final node in parsed.moves.mainline()) {
      final move = position.parseSan(node.san);
      if (move == null) break;
      position = position.play(move);
      _sans.add(node.san);
      _positions.add(position);
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _saveNote() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_noteKey, _noteController.text);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Anotación guardada localmente.')));
  }

  @override
  Widget build(BuildContext context) {
    final currentMove = _ply == 0 ? 'Posición inicial' : _sans[_ply - 1];
    return Scaffold(
      appBar: AppBar(title: const Text('Revisar partida'), actions: [
        IconButton(tooltip: 'Girar tablero', onPressed: () => setState(() => _flipped = !_flipped),
            icon: const Icon(Icons.rotate_90_degrees_ccw)),
      ]),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Text('${widget.game.white} – ${widget.game.black}',
            style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
        Text('${widget.game.event} · ${widget.game.result}', textAlign: TextAlign.center),
        const SizedBox(height: 10),
        ChessBoard(position: _positions[_ply], flipped: _flipped),
        const SizedBox(height: 8),
        Text(currentMove, textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(onPressed: _ply == 0 ? null : () => setState(() => _ply = 0),
              icon: const Icon(Icons.keyboard_double_arrow_left)),
          IconButton(onPressed: _ply == 0 ? null : () => setState(() => _ply--),
              icon: const Icon(Icons.chevron_left)),
          Text('$_ply / ${_sans.length}'),
          IconButton(onPressed: _ply == _sans.length ? null : () => setState(() => _ply++),
              icon: const Icon(Icons.chevron_right)),
          IconButton(onPressed: _ply == _sans.length ? null : () => setState(() => _ply = _sans.length),
              icon: const Icon(Icons.keyboard_double_arrow_right)),
        ]),
        Wrap(spacing: 4, children: [
          for (var i = 0; i < _sans.length; i++)
            ActionChip(label: Text('${i ~/ 2 + 1}${i.isEven ? '.' : '...'} ${_sans[i]}'),
                onPressed: () => setState(() => _ply = i + 1)),
        ]),
        const SizedBox(height: 12),
        TextField(
          controller: _noteController,
          minLines: 2, maxLines: 4,
          decoration: const InputDecoration(labelText: 'Anotación de esta revisión',
              border: OutlineInputBorder()),
        ),
        Align(alignment: Alignment.centerRight,
          child: TextButton.icon(onPressed: _saveNote,
            icon: const Icon(Icons.save_outlined), label: const Text('Guardar anotación'))),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => StockfishAnalysisScreen(fen: _positions[_ply].fen))),
          icon: const Icon(Icons.psychology_alt_outlined),
          label: const Text('Analizar esta posición con Stockfish'),
        ),
      ]),
    );
  }
}

class ChessBoard extends StatelessWidget {
  const ChessBoard({required this.position, this.flipped = false, super.key});
  final chess.Position position;
  final bool flipped;

  static const _symbols = {
    'K': '♔', 'Q': '♕', 'R': '♖', 'B': '♗', 'N': '♘', 'P': '♙',
    'k': '♚', 'q': '♛', 'r': '♜', 'b': '♝', 'n': '♞', 'p': '♟',
  };

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 1,
        child: GridView.builder(
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 64,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8),
          itemBuilder: (context, visual) {
            final row = visual ~/ 8;
            final col = visual % 8;
            final file = flipped ? 7 - col : col;
            final rank = flipped ? row : 7 - row;
            final piece = position.board.pieceAt(chess.Square(file + rank * 8));
            final symbol = piece == null ? '' : _symbols[piece.fenChar[0]] ?? '';
            return Container(
              color: (row + col).isEven ? const Color(0xFFEEEED2) : const Color(0xFF769656),
              alignment: Alignment.center,
              child: FittedBox(child: Text(symbol, style: TextStyle(fontSize: 40,
                  color: piece?.color == chess.Side.white ? Colors.white : const Color(0xFF202020),
                  shadows: const [Shadow(blurRadius: 2, color: Colors.black54)]))),
            );
          },
        ),
      );
}

class StockfishAnalysisScreen extends StatefulWidget {
  const StockfishAnalysisScreen({required this.fen, super.key});
  final String fen;

  @override
  State<StockfishAnalysisScreen> createState() => _StockfishAnalysisScreenState();
}

class _StockfishAnalysisScreenState extends State<StockfishAnalysisScreen> {
  Stockfish? _engine;
  StreamSubscription<String>? _output;
  String _status = 'Iniciando motor…';
  final _lines = <String>[];
  bool _startedSearch = false;
  bool _settingsReady = false;
  int _searchSeconds = 3;

  @override
  void initState() {
    super.initState();
    _loadSettings();
    try {
      final engine = Stockfish();
      _engine = engine;
      _output = engine.stdout.listen((line) {
        if (!mounted) return;
        if (line.startsWith('info ')) {
          setState(() {
            _lines.removeWhere((item) => item.startsWith('info '));
            _lines.add(line);
          });
        } else if (line.startsWith('bestmove')) {
          setState(() { _lines.add(line); _status = 'Análisis terminado'; });
        }
      });
      engine.state.addListener(_onEngineState);
    } catch (error) {
      _status = 'No se pudo iniciar Stockfish: $error';
    }
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    _searchSeconds = prefs.getInt('analysis_seconds') ?? 3;
    _settingsReady = true;
    _onEngineState();
  }

  void _onEngineState() {
    final engine = _engine;
    if (engine == null) return;
    if (engine.state.value == StockfishState.ready && !_startedSearch && _settingsReady) {
      _startedSearch = true;
      engine.stdin = 'uci';
      engine.stdin = 'isready';
      engine.stdin = 'position fen ${widget.fen}';
      engine.stdin = 'go movetime ${_searchSeconds * 1000}';
      if (mounted) setState(() => _status = 'Analizando…');
    } else if (engine.state.value == StockfishState.error && mounted) {
      setState(() => _status = 'Stockfish no pudo iniciarse en este dispositivo.');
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
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Análisis Stockfish')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text(_status, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          SelectableText(widget.fen, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),
          for (final line in _lines)
            Card(child: Padding(padding: const EdgeInsets.all(12), child: SelectableText(line))),
          if (_lines.isEmpty) const Padding(
            padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        ]),
      );
}
