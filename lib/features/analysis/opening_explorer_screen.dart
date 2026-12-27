import 'dart:async';

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../../services/database_store.dart';
import '../../services/sqlite_game_archive.dart';
import '../board/chess_board.dart';
import '../board/eco_label.dart';
import '../library/workspace_controls.dart';
import 'opening_reference_results.dart';
import 'reference_games_screen.dart';

class OpeningExplorerScreen extends StatefulWidget {
  const OpeningExplorerScreen({required this.initialPosition, this.store, this.initialReference, super.key});
  final chess.Position initialPosition;
  final DatabaseStore? store;
  final RecentDatabase? initialReference;

  static Future<void> show(BuildContext context, {required chess.Position initialPosition,
      DatabaseStore? store, RecentDatabase? initialReference}) async {
    await showModalBottomSheet<void>(context: context, isScrollControlled: true,
      useSafeArea: true, showDragHandle: true, clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(maxWidth: 760),
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context) ? AnimationStyle.noAnimation : null,
      builder: (_) => FractionallySizedBox(heightFactor: .92,
        child: OpeningExplorerScreen(initialPosition: initialPosition,
          store: store, initialReference: initialReference)));
  }

  @override
  State<OpeningExplorerScreen> createState() => _OpeningExplorerScreenState();
}

enum _ExplorerState { idle, loading, result, failed, cancelled }

class _OpeningExplorerScreenState extends State<OpeningExplorerScreen> {
  late final _store = widget.store ?? DatabaseStore();
  late chess.Position _position = widget.initialPosition;
  final _history = <chess.Position>[];
  RecentDatabase? _reference;
  SqliteGameArchive? _archive;
  _ExplorerState _state = _ExplorerState.idle;
  OpeningReferenceResults? _result;
  String? _choiceError;
  bool _cancelling = false, _choosing = false;
  double? _progress;

  bool get _busy => _state == _ExplorerState.loading;

  @override
  void initState() {
    super.initState();
    if (widget.initialReference case final reference?) {
      _reference = reference;
      _archive = _store.openArchive(reference);
      unawaited(_search());
    }
  }

  @override
  void dispose() {
    if (!_busy && _archive != null) unawaited(_archive!.close());
    super.dispose();
  }

  Future<void> _chooseDatabase() async {
    if (_busy || _choosing) return;
    setState(() { _choosing = true; _choiceError = null; });
    try {
      final choices = await _store.workspaceCatalog();
      if (!mounted) return;
      final choice = await showDialog<RecentDatabase>(context: context,
        builder: (_) => WorkspaceDestinationDialog(title: 'Base de referencia', databases: choices));
      if (!mounted || choice == null) return;
      final previous = _archive;
      _archive = null;
      if (previous != null) await previous.close();
      if (!mounted) return;
      _reference = choice;
      _archive = _store.openArchive(choice);
      await _search();
    } catch (_) {
      if (mounted) setState(() => _choiceError = 'No se pudo consultar la biblioteca.');
    } finally {
      if (mounted) setState(() => _choosing = false);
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
      final result = OpeningReferenceResults.fromArchive(await archive.explore(fen));
      if (mounted) setState(() {
        _result = result;
        _state = _cancelling ? _ExplorerState.cancelled : _ExplorerState.result;
      });
    } on ArchiveOperationCancelled {
      if (mounted) setState(() => _state = _ExplorerState.cancelled);
    } catch (_) {
      if (mounted) setState(() => _state = _ExplorerState.failed);
    } finally {
      if (!mounted) await archive.close();
    }
  }

  void _play(String san) {
    if (_busy || _choosing) return;
    final move = _position.parseSan(san);
    if (move == null || !_position.isLegal(move)) return;
    _history.add(_position);
    _position = _position.play(move);
    unawaited(_search());
  }

  void _back() {
    if (_history.isEmpty || _busy || _choosing) return;
    _position = _history.removeLast();
    unawaited(_search());
  }

  void _viewGames(String san) {
    final database = _reference;
    if (database == null || _busy || _choosing) return;
    final fen = _position.fen;
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => ReferenceGamesScreen(
      store: _store, database: database, fen: fen, san: san)));
  }

  @override
  Widget build(BuildContext context) {
    final results = _state == _ExplorerState.result ? _result : null;
    return SafeArea(top: false, child: Column(children: [
      const _ReferenceHeader(),
      const Divider(height: 1),
      Expanded(child: CustomScrollView(primary: false, slivers: [
        SliverPadding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 12), sliver: SliverList.list(children: [
          _ReferencePosition(position: _position, history: _history, database: _reference?.name,
            onChoose: _busy || _choosing ? null : _chooseDatabase,
            onBack: _history.isEmpty || _busy || _choosing ? null : _back),
          if (_choiceError case final error?) WorkspaceNotice(error),
          const SizedBox(height: 12),
          switch (_state) {
            _ExplorerState.idle => const WorkspaceNotice('Elige una base para consultar esta posición.'),
            _ExplorerState.loading => Column(children: [
              WorkspaceNotice(_cancelling ? 'Cancelando…' : 'Consultando posiciones…',
                action: TextButton(onPressed: _cancelling ? null : () => setState(() => _cancelling = true),
                  child: const Text('Cancelar búsqueda'))),
              LinearProgressIndicator(value: _progress, semanticsLabel: 'Progreso de búsqueda'),
            ]),
            _ExplorerState.failed || _ExplorerState.cancelled => WorkspaceNotice(
              _state == _ExplorerState.cancelled ? 'Búsqueda cancelada.' : 'No se pudo consultar el índice.',
              action: TextButton(onPressed: _search, child: const Text('Reintentar'))),
            _ExplorerState.result => OpeningReferenceSummary(results: results!),
          },
        ])),
        if (results != null) SliverPadding(padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 16),
          sliver: SliverList.builder(itemCount: results.moves.length, itemBuilder: (context, index) {
            final move = results.moves[index];
            return OpeningReferenceMoveCard(key: ValueKey(move.san), move: move,
              onViewGames: _viewGames, onPlay: _play);
          })),
      ])),
    ]));
  }
}

class _ReferenceHeader extends StatelessWidget {
  const _ReferenceHeader();

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 8, 8),
    child: Row(children: [
      Expanded(child: Semantics(header: true, child: Text('Referencia de aperturas',
        style: Theme.of(context).textTheme.titleLarge))),
      WorkspaceIcon('Cerrar referencia', Icons.close, () => Navigator.of(context).pop()),
    ]));
}

class _ReferencePosition extends StatelessWidget {
  const _ReferencePosition({required this.position, required this.history, this.database,
    this.onChoose, this.onBack});
  final chess.Position position;
  final List<chess.Position> history;
  final String? database;
  final VoidCallback? onChoose, onBack;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    final board = Center(child: ChessBoard(position: position, maxSide: 144, showCoordinates: false));
    final controls = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      EcoLabel(positions: [position, ...history.reversed]),
      const SizedBox(height: 4),
      OutlinedButton.icon(onPressed: onChoose, style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
        icon: const ExcludeSemantics(child: Icon(Icons.storage_outlined)),
        label: Text(database == null ? 'Elegir base de referencia' : 'Base: $database')),
      Align(alignment: AlignmentDirectional.centerStart, child: TextButton.icon(onPressed: onBack,
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        icon: const ExcludeSemantics(child: Icon(Icons.arrow_back)), label: const Text('Posición anterior'))),
    ]);
    return box.maxWidth >= 420
      ? Row(children: [board, const SizedBox(width: 16), Expanded(child: controls)])
      : Column(children: [board, const SizedBox(height: 8), controls]);
  });
}
