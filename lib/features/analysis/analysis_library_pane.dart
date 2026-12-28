import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/pgn_database.dart';
import '../../models/saved_analysis.dart';
import '../../services/analysis_archive.dart';
import '../../services/database_store.dart';
import '../../services/full_game_analysis.dart' show AnalysisSaveStatus, FullGameAnalysis, FullGameAnalysisPlan;
import '../../services/full_game_report.dart';
import '../../services/full_game_analysis_queue.dart';
import '../../services/sqlite_game_archive.dart';
import '../library/workspace_controls.dart';
import 'full_game_analysis_screen.dart';
import 'full_game_report_screen.dart';

class AnalysisLibraryPane extends StatefulWidget {
  const AnalysisLibraryPane({required this.store, required this.onCopied, required this.onBrowseLibrary,
    this.archive, super.key});
  final DatabaseStore store;
  final ValueChanged<RecentDatabase> onCopied;
  final VoidCallback onBrowseLibrary;
  final AnalysisArchive? archive;

  @override
  State<AnalysisLibraryPane> createState() => _AnalysisLibraryPaneState();
}

sealed class _ReportsView {
  const _ReportsView();
}
class _LoadingReports extends _ReportsView { const _LoadingReports(); }
class _ReportsFailed extends _ReportsView { const _ReportsFailed(); }
class _ReportsReady extends _ReportsView {
  const _ReportsReady(this.items);
  final List<SavedAnalysisSummary> items;
}

class _AnalysisLibraryPaneState extends State<AnalysisLibraryPane> {
  late final _archive = widget.archive ?? AnalysisArchive.instance;
  _ReportsView _view = const _LoadingReports();
  int _request = 0;
  int? _busyId;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _archive.revision.addListener(_reload);
    unawaited(_load());
  }

  @override
  void dispose() {
    _archive.revision.removeListener(_reload);
    super.dispose();
  }

  void _reload() => unawaited(_load());

  Future<void> _load() async {
    final generation = ++_request;
    try {
      final items = await _archive.summaries();
      if (mounted && generation == _request) setState(() => _view = _ReportsReady(items));
    } catch (_) {
      if (mounted && generation == _request) setState(() => _view = const _ReportsFailed());
    }
  }

  Future<FullGameReport> _report(int id) async {
    final saved = await _archive.read(id);
    final plan = FullGameAnalysisPlan.fromGame(saved.game);
    if (!plan.canRun || plan.steps.length != saved.evaluations.length) throw const FormatException();
    return FullGameReport.fromAnalysis(plan, saved.evaluations);
  }

  Future<void> _run(int id, Future<void> Function() action, String failure) async {
    if (_busyId != null) return;
    setState(() { _busyId = id; _notice = null; });
    try {
      await action();
    } catch (_) {
      if (mounted) setState(() => _notice = failure);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _open(int id) {
    final navigator = Navigator.of(context);
    return _run(id, () async {
      final report = await _report(id);
      if (!mounted) return;
      unawaited(navigator.push<void>(MaterialPageRoute(builder: (_) => FullGameReportScreen(report: report))));
    }, 'No se pudo abrir el análisis.');
  }

  Future<void> _copy(int id) => _run(id, () async {
    final destinations = await widget.store.workspaceCatalog();
    if (!mounted) return;
    final destination = await showDialog<RecentDatabase>(context: context, builder: (_) => WorkspaceDestinationDialog(
      title: 'Copiar a una base', databases: destinations,
      emptyMessage: 'Crea o importa una base en la biblioteca.'));
    if (!mounted || destination == null) return;
    final report = await _report(id);
    final game = PgnGame.parseAll(report.pgn).single;
    final archive = widget.store.openArchive(destination);
    try {
      await archive.addGames([game]);
    } finally {
      await archive.close();
    }
    if (!mounted) return;
    widget.onCopied(destination);
    setState(() => _notice = 'Copia anotada en ${destination.name}.');
  }, 'No se pudo copiar a la base.');

  @override
  Widget build(BuildContext context) => Center(child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 720), child: CustomScrollView(primary: false, slivers: [
      const SliverToBoxAdapter(child: _AnalysisQueueTile()),
      const SliverToBoxAdapter(child: _ActiveAnalysisTile()),
      if (_notice case final message?) SliverToBoxAdapter(child: WorkspaceNotice(message)),
      switch (_view) {
        _LoadingReports() => const SliverToBoxAdapter(child: SizedBox.shrink()),
        _ReportsFailed() => SliverToBoxAdapter(child: WorkspaceNotice('No se pudieron cargar los análisis.',
          action: TextButton(onPressed: _reload, child: const Text('Reintentar')))),
        _ReportsReady(:final items) when items.isEmpty => SliverToBoxAdapter(child: WorkspaceNotice(
          'Los análisis terminados se guardan aquí.',
          action: TextButton(onPressed: widget.onBrowseLibrary, child: const Text('Ir a la biblioteca')))),
        _ReportsReady(:final items) => SliverList.builder(itemCount: items.length, itemBuilder: (context, index) {
          final item = items[index];
          return _SavedAnalysisTile(key: ValueKey(item.id), item: item,
            busy: item.id == _busyId, onOpen: _busyId == null ? () => _open(item.id) : null,
            onCopy: _busyId == null ? () => _copy(item.id) : null);
        }),
      },
    ]),
  ));
}

class _SavedAnalysisTile extends StatelessWidget {
  const _SavedAnalysisTile({required this.item, required this.busy, this.onOpen, this.onCopy, super.key});
  final SavedAnalysisSummary item;
  final bool busy;
  final VoidCallback? onOpen, onCopy;

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(context).formatCompactDate(item.createdAt);
    return ListTile(minTileHeight: 56, title: Text(item.title), subtitle: Text('${item.speed.label} · $date'),
      onTap: onOpen, leading: const ExcludeSemantics(child: Icon(Icons.analytics_outlined)),
      trailing: WorkspaceIcon(busy ? 'Procesando análisis' : 'Copiar a una base',
        busy ? Icons.pending_actions_outlined : Icons.copy_outlined, onCopy, order: 1));
  }
}

class _AnalysisQueueTile extends StatelessWidget {
  const _AnalysisQueueTile();

  @override
  Widget build(BuildContext context) {
    final queue = FullGameAnalysisQueue.instance;
    return ListenableBuilder(listenable: queue, builder: (context, _) {
      if (!queue.active && queue.pending == 0 && queue.saved == 0 && queue.failed == 0) {
        return const SizedBox.shrink();
      }
      return WorkspaceNotice(
        ['Cola: ${queue.pending} pendientes', '${queue.saved} guardados',
          if (queue.failed > 0) '${queue.failed} no completados',
          if (queue.waitingForSave) 'Esperando guardado'].join(' · '),
        action: queue.active || queue.pending > 0 ? TextButton(onPressed: queue.stop, child: const Text('Detener cola')) : null,
      );
    });
  }
}

class _ActiveAnalysisTile extends StatelessWidget {
  const _ActiveAnalysisTile();

  @override
  Widget build(BuildContext context) {
    final analysis = FullGameAnalysis.instance;
    return ListenableBuilder(listenable: analysis, builder: (context, _) {
      final game = analysis.plan?.game;
      if (game == null || (!analysis.running && analysis.saveStatus != AnalysisSaveStatus.saving &&
          analysis.saveStatus != AnalysisSaveStatus.failed)) return const SizedBox.shrink();
      final subtitle = analysis.running ? '${analysis.completed}/${analysis.total}' :
        analysis.saveStatus == AnalysisSaveStatus.failed ? 'No se guardó · Toca para reintentar' : 'Guardando…';
      return ListTile(minTileHeight: 56, title: Text('${game.white} – ${game.black}'), subtitle: Text(subtitle),
        leading: const ExcludeSemantics(child: Icon(Icons.pending_actions_outlined)),
        onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => FullGameAnalysisScreen(game: game))));
    });
  }
}