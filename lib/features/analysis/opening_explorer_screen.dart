import 'dart:async';

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../../services/database_store.dart';
import '../../services/sqlite_game_archive.dart';
import '../board/chess_board.dart';
import '../board/eco_label.dart';
import '../library/workspace_controls.dart';

class OpeningExplorerScreen extends StatefulWidget {
  const OpeningExplorerScreen({required this.initialPosition, super.key});
  final chess.Position initialPosition;

  @override
  State<OpeningExplorerScreen> createState() => _OpeningExplorerScreenState();
}

enum _ExplorerState { idle, loading, result, failed, cancelled }

class _OpeningExplorerScreenState extends State<OpeningExplorerScreen> {
  final _store = DatabaseStore();
  late chess.Position _position = widget.initialPosition;
  final _history = <chess.Position>[];
  RecentDatabase? _reference;
  SqliteGameArchive? _archive;
  _ExplorerState _state = _ExplorerState.idle;
  Map<String, Object>? _result;
  String? _choiceError;
  bool _cancelling = false;
  double? _progress;

  bool get _busy => _state == _ExplorerState.loading;

  @override
  void dispose() {
    if (!_busy && _archive != null) unawaited(_archive!.close());
    super.dispose();
  }

  Future<void> _chooseDatabase() async {
    if (_busy) return;
    try {
      final choices = await _store.workspaceCatalog();
      if (!mounted) return;
      final choice = await showDialog<RecentDatabase>(context: context,
        builder: (_) => WorkspaceDestinationDialog(title: 'Base de referencia', databases: choices));
      if (!mounted || choice == null) return;
      final previous = _archive;
      if (previous != null) await previous.close();
      if (!mounted) return;
      _reference = choice;
      _archive = _store.openArchive(choice);
      await _search();
    } catch (_) {
      if (mounted) setState(() => _choiceError = 'No se pudo consultar la biblioteca.');
    }
  }

  Future<void> _search() async {
    final archive = _archive;
    if (archive == null || _busy) return;
    final fen = _position.fen;
    setState(() { _state = _ExplorerState.loading; _progress = null; _cancelling = false; _choiceError = null; });
    try {
      await archive.ensurePositions(isCancelled: () => !mounted || _cancelling, onProgress: (value) {
        if (mounted && !_cancelling && (_progress == null || value >= _progress! + .01 || value == 1)) {
          setState(() => _progress = value);
        }
      });
      if (!mounted) return;
      if (_cancelling) throw const ArchiveOperationCancelled();
      final result = await archive.explore(fen);
      if (mounted) setState(() { _result = result; _state = _cancelling ? _ExplorerState.cancelled : _ExplorerState.result; });
    } on ArchiveOperationCancelled {
      if (mounted) setState(() => _state = _ExplorerState.cancelled);
    } catch (_) {
      if (mounted) setState(() => _state = _ExplorerState.failed);
    } finally {
      if (!mounted) await archive.close();
    }
  }

  void _play(String san) {
    if (_busy) return;
    final move = _position.parseSan(san);
    if (move == null || !_position.isLegal(move)) return;
    _history.add(_position);
    _position = _position.play(move);
    unawaited(_search());
  }

  void _back() {
    if (_history.isEmpty || _busy) return;
    _position = _history.removeLast();
    unawaited(_search());
  }

  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Explorador de aperturas')),
    body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
      OutlinedButton.icon(onPressed: _busy ? null : _chooseDatabase,
        icon: const ExcludeSemantics(child: Icon(Icons.storage_outlined)),
        label: Text(_reference?.name ?? 'Elegir base de referencia')),
      if (_choiceError case final error?) WorkspaceNotice(error),
      Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: ChessBoard(position: _position))),
      EcoLabel(positions: [_position, ..._history.reversed]),
      Align(alignment: AlignmentDirectional.centerStart, child: TextButton.icon(
        onPressed: _history.isEmpty || _busy ? null : _back,
        icon: const ExcludeSemantics(child: Icon(Icons.arrow_back)), label: const Text('Posición anterior'))),
      switch (_state) {
        _ExplorerState.idle => const SizedBox.shrink(),
        _ExplorerState.loading => Column(children: [
          WorkspaceNotice(_cancelling ? 'Cancelando…' : 'Consultando posiciones…',
            action: TextButton(onPressed: _cancelling ? null : () => setState(() => _cancelling = true),
              child: const Text('Cancelar búsqueda'))),
          LinearProgressIndicator(value: _progress, semanticsLabel: 'Progreso de búsqueda'),
        ]),
        _ExplorerState.failed || _ExplorerState.cancelled => WorkspaceNotice(
          _state == _ExplorerState.cancelled ? 'Búsqueda cancelada.' : 'No se pudo consultar el índice.',
          action: TextButton(onPressed: _search, child: const Text('Reintentar'))),
        _ExplorerState.result => _OpeningResults(result: _result!, onMove: _play),
      },
    ])));
}

class _OpeningResults extends StatelessWidget {
  const _OpeningResults({required this.result, required this.onMove});
  final Map<String, Object> result;
  final ValueChanged<String> onMove;

  @override
  Widget build(BuildContext context) {
    final scores = result['results'] as Map<String, int>;
    final continuations = (result['continuations'] as Map<String, int>).entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final skipped = result['skipped'] as int;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(liveRegion: true, child: Text('${result['matchCount']} partidas · Blancas ${scores['1-0']} · '
        'Tablas ${scores['1/2-1/2']} · Negras ${scores['0-1']} · Sin resultado ${scores['*']}')),
      if (skipped > 0) Text('$skipped partidas o ramas no se pudieron interpretar por completo.'),
      if (continuations.isEmpty) const Text('No hay continuaciones para esta posición.'),
      for (final entry in continuations) ListTile(minTileHeight: 48, title: Text(entry.key),
        subtitle: Text('${entry.value} partidas'), trailing: const ExcludeSemantics(child: Icon(Icons.chevron_right)),
        onTap: () => onMove(entry.key)),
    ]);
  }
}
