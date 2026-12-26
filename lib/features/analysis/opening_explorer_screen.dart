import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import '../board/eco_label.dart';

import '../../models/pgn_database.dart';
import '../../services/database_store.dart';
import '../../services/position_search_task.dart';
import '../board/chess_board.dart';

/// Explores legal continuations in an explicitly selected PGN database.
class OpeningExplorerScreen extends StatefulWidget {
  const OpeningExplorerScreen({required this.initialPosition, super.key});
  final chess.Position initialPosition;

  @override
  State<OpeningExplorerScreen> createState() => _OpeningExplorerScreenState();
}

class _OpeningExplorerScreenState extends State<OpeningExplorerScreen> {
  final _store = DatabaseStore();
  late chess.Position _position = widget.initialPosition;
  final _history = <chess.Position>[];
  PgnDatabase? _database;
  PositionSearchTask? _task;
  Map<String, Object>? _result;
  String? _error;
  bool _loading = false;
  double _progress = 0;

  @override
  void dispose() {
    _task?.cancel();
    super.dispose();
  }

  Future<void> _chooseDatabase() async {
    if (_loading) return;
    try {
      final choices = await _store.recentSummaries();
      if (!mounted) return;
      if (choices.isEmpty) {
        setState(() => _error = 'Importa o crea una base antes de explorar aperturas.');
        return;
      }
      final choice = await showDialog<RecentDatabase>(context: context, builder: (context) => SimpleDialog(
        title: const Text('Elegir base de referencia'),
        children: [for (final item in choices) SimpleDialogOption(
          onPressed: () => Navigator.pop(context, item), child: Text(item.name))],
      ));
      if (!mounted || choice == null) return;
      setState(() { _loading = true; _error = null; });
      final database = await _store.openRecent(choice);
      if (!mounted) return;
      setState(() { _database = database; _loading = false; });
      _search();
    } catch (_) {
      if (mounted) setState(() { _loading = false; _error = 'No se pudo abrir la base. Inténtalo de nuevo.'; });
    }
  }

  void _search() {
    final database = _database;
    if (database == null) return;
    _task?.cancel();
    setState(() { _loading = true; _error = null; _result = null; _progress = 0; });
    late final PositionSearchTask task;
    task = PositionSearchTask(fen: _position.fen, games: database.games.map((game) => game.raw).toList(),
      onProgress: (value) {
        if (mounted && identical(_task, task)) setState(() => _progress = value);
      });
    _task = task;
    task.result.then((result) {
      if (mounted && identical(_task, task)) setState(() { _result = result; _loading = false; _task = null; });
    }, onError: (Object error, StackTrace stack) {
      if (mounted && identical(_task, task)) {
        setState(() { _loading = false; _task = null; _error = 'No se pudo buscar la posición.'; });
      }
    });
  }

  void _play(String san) {
    final move = _position.parseSan(san);
    if (move == null || !_position.isLegal(move)) return;
    setState(() { _history.add(_position); _position = _position.play(move); });
    _search();
  }

  void _back() {
    if (_history.isEmpty) return;
    setState(() => _position = _history.removeLast());
    _search();
  }

  @override
  Widget build(BuildContext context) {
    final results = (_result?['results'] as Map<String, int>?) ?? const {};
    final matches = (_result?['matches'] as List<int>?) ?? const [];
    final continuations = ((_result?['continuations'] as Map<String, int>?) ?? const {}).entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final skipped = (_result?['skipped'] as int?) ?? 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Explorador de aperturas')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        OutlinedButton.icon(onPressed: _loading ? null : _chooseDatabase,
          icon: const Icon(Icons.library_books_outlined),
          label: Text(_database == null ? 'Elegir base de referencia' : 'Base: ${_database!.name}')),
        Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480),
          child: ChessBoard(position: _position))),
        EcoLabel(positions: [_position, ..._history.reversed]),
        Align(alignment: Alignment.centerLeft, child: TextButton.icon(
          onPressed: _history.isEmpty ? null : _back,
          icon: const Icon(Icons.arrow_back), label: const Text('Posición anterior'))),
        if (_loading) ...[
          const Text('Buscando en la base…'),
          LinearProgressIndicator(value: _progress == 0 ? null : _progress),
        ] else if (_error != null) ...[
          Text(_error!),
          if (_database != null) TextButton(onPressed: _search, child: const Text('Reintentar')),
        ] else if (_result != null) ...[
          Text('${matches.length} partidas · Blancas ${results['1-0'] ?? 0} · Tablas ${results['1/2-1/2'] ?? 0} · Negras ${results['0-1'] ?? 0} · Sin resultado ${results['*'] ?? 0}'),
          if (skipped > 0) Text('$skipped partidas o ramas no se pudieron interpretar por completo.'),
          if (continuations.isEmpty) const Text('No hay continuaciones para esta posición.'),
          for (final entry in continuations)
            ListTile(title: Text(entry.key), subtitle: Text('${entry.value} partidas'),
              trailing: const Icon(Icons.chevron_right), onTap: () => _play(entry.key)),
        ],
      ]),
    );
  }
}
