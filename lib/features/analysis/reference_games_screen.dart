import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../models/pgn_database.dart';
import '../../services/database_store.dart';
import '../../services/pgn_offset_index.dart';
import '../../services/sqlite_game_archive.dart';
import '../library/workspace_controls.dart';
import 'game_review_screen.dart';

class ReferenceGamesScreen extends StatefulWidget {
  const ReferenceGamesScreen({required this.store, required this.database,
    required this.fen, required this.san, super.key});

  final DatabaseStore store;
  final RecentDatabase database;
  final String fen, san;

  @override
  State<ReferenceGamesScreen> createState() => _ReferenceGamesScreenState();
}

enum _PageState { loading, ready, failed }

class _ReferenceGamesScreenState extends State<ReferenceGamesScreen> {
  static const _pageSize = 50;
  final _cursors = [-1];
  List<IndexedGameSummary> _games = const [];
  _PageState _state = _PageState.loading;
  bool _hasNext = false, _opening = false, _openFailed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<T> _read<T>(Future<T> Function(SqliteGameArchive) query) async {
    final archive = widget.store.openArchive(widget.database);
    try { return await query(archive); }
    finally { await archive.close(); }
  }

  Future<void> _load() async {
    setState(() { _state = _PageState.loading; _openFailed = false; });
    try {
      final games = await _read((archive) => archive.continuationGames(widget.fen, widget.san,
        after: _cursors.last, limit: _pageSize + 1));
      if (mounted) setState(() {
        _games = games.take(_pageSize).toList();
        _hasNext = games.length > _pageSize;
        _state = _PageState.ready;
      });
    } catch (_) {
      if (mounted) setState(() => _state = _PageState.failed);
    }
  }

  void _turnPage({required bool forward}) {
    if (_state != _PageState.ready || _opening) return;
    if (forward) { _cursors.add(_games.last.index); }
    else { _cursors.removeLast(); }
    unawaited(_load());
  }

  Future<void> _open(int id) async {
    if (_opening || _state != _PageState.ready) return;
    final navigator = Navigator.of(context);
    setState(() { _opening = true; _openFailed = false; });
    try {
      final game = await _read((archive) => archive.readGame(id));
      if (!mounted) return;
      await navigator.push<void>(MaterialPageRoute(builder: (_) => GameReviewScreen(
        game: game, initialFen: widget.fen, noteIdentity: '${widget.database.path}:$id')));
    } catch (_) {
      if (mounted) setState(() => _openFailed = true);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Partidas con ${widget.san}')),
    body: SafeArea(top: false, child: switch (_state) {
      _PageState.loading => const Align(alignment: AlignmentDirectional.topCenter,
        child: LinearProgressIndicator(semanticsLabel: 'Cargando partidas de referencia')),
      _PageState.failed => ListView(children: [WorkspaceNotice('No se pudieron consultar las partidas.',
        action: TextButton(onPressed: _load, child: const Text('Reintentar')))]),
      _PageState.ready => _ReferenceGamesPage(key: ValueKey(_cursors.last), database: widget.database.name,
        games: _games, opening: _opening, openFailed: _openFailed, onOpen: _open,
        onPrevious: _cursors.length < 2 || _opening ? null : () => _turnPage(forward: false),
        onNext: !_hasNext || _opening ? null : () => _turnPage(forward: true)),
    }),
  );
}

class _ReferenceGamesPage extends StatelessWidget {
  const _ReferenceGamesPage({required this.database, required this.games,
    required this.opening, required this.openFailed, required this.onOpen,
    this.onPrevious, this.onNext, super.key});

  final String database;
  final List<IndexedGameSummary> games;
  final bool opening, openFailed;
  final ValueChanged<int> onOpen;
  final VoidCallback? onPrevious, onNext;

  @override
  Widget build(BuildContext context) => CustomScrollView(slivers: [
    SliverToBoxAdapter(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 4),
        child: Text(database, style: Theme.of(context).textTheme.labelMedium)),
      if (opening) const LinearProgressIndicator(semanticsLabel: 'Abriendo partida'),
      if (openFailed) const WorkspaceNotice('No se pudo abrir. Vuelve a intentarlo.'),
      if (games.isEmpty) const WorkspaceNotice('Sin partidas.'),
    ])),
    SliverList.builder(itemCount: games.length, itemBuilder: (context, index) =>
      _ReferenceGameTile(key: ValueKey(games[index].index), game: games[index],
        onOpen: opening ? null : onOpen)),
    if (onPrevious != null || onNext != null)
      SliverToBoxAdapter(child: Wrap(alignment: WrapAlignment.center, children: [
        TextButton(onPressed: onPrevious, child: const Text('Página anterior')),
        TextButton(onPressed: onNext, child: const Text('Página siguiente')),
      ])),
  ]);
}

class _ReferenceGameTile extends StatelessWidget {
  const _ReferenceGameTile({required this.game, this.onOpen, super.key});
  final IndexedGameSummary game;
  final ValueChanged<int>? onOpen;

  @override
  Widget build(BuildContext context) => Semantics(button: true, sortKey: OrdinalSortKey(game.index.toDouble()),
    child: ListTile(minTileHeight: 48, enabled: onOpen != null,
      title: Text('${game.white} — ${game.black}'), subtitle: Text('${game.event} · ${displayGameResult(game.result)}'),
      onTap: onOpen == null ? null : () => onOpen!(game.index)));
}
