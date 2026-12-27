import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/pgn_database.dart';
import '../../services/app_settings.dart';
import '../../services/full_game_analysis.dart';
import '../library/workspace_controls.dart';

/// Reopen the active or most recent analysis from the library or board.
class FullGameAnalysisShortcut extends StatelessWidget {
  const FullGameAnalysisShortcut({super.key});

  @override
  Widget build(BuildContext context) {
    final analysis = FullGameAnalysis.instance;
    return ListenableBuilder(listenable: analysis, builder: (context, _) {
      final game = analysis.plan?.game;
      if (game == null) return const SizedBox.shrink();
      final progress = '${analysis.completed}/${analysis.total}';
      return WorkspaceIcon(analysis.running ? 'Análisis en segundo plano · $progress' : 'Último análisis de partida',
        analysis.running ? Icons.pending_actions_outlined : Icons.analytics_outlined,
        () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => FullGameAnalysisScreen(game: game))));
    });
  }
}

class FullGameAnalysisScreen extends StatefulWidget {
  const FullGameAnalysisScreen({required this.game, super.key});
  final PgnGame game;

  @override
  State<FullGameAnalysisScreen> createState() => _FullGameAnalysisScreenState();
}

class _FullGameAnalysisScreenState extends State<FullGameAnalysisScreen> {
  final _analysis = FullGameAnalysis.instance;
  late final _plan = FullGameAnalysisPlan.fromGame(widget.game);
  int? _seconds;

  void _start(int seconds, int skill) => unawaited(_analysis.start(_plan, seconds: seconds, skill: skill));

  @override
  Widget build(BuildContext context) {
    final settings = SettingsScope.maybeOf(context);
    return Scaffold(appBar: AppBar(title: const Text('Análisis de partida')),
      body: SafeArea(top: false, child: ListenableBuilder(listenable: _analysis, builder: (context, _) {
        final job = _analysis.plan;
        final matches = job?.game.raw == widget.game.raw;
        final runningHere = matches && _analysis.running;
        final total = _analysis.total;
        final completed = matches ? _analysis.completed : 0;
        final seconds = _seconds ?? (matches ? _analysis.seconds : settings?.analysisSeconds ?? 3);
        return CustomScrollView(slivers: [
          SliverPadding(padding: const EdgeInsets.all(16), sliver: SliverList.list(children: [
            Text('${widget.game.white} – ${widget.game.black}', style: Theme.of(context).textTheme.titleLarge),
            const Text('Analiza cada posición de la línea principal, incluso si vuelves al tablero o a la biblioteca.'),
            if (!_plan.valid) const WorkspaceNotice('La partida contiene una jugada o posición no interpretada.')
            else if (!_plan.canRun) const WorkspaceNotice('La partida no contiene jugadas para analizar.'),
            Align(alignment: AlignmentDirectional.centerStart, child: DropdownButton<int>(value: seconds,
              isExpanded: true,
              items: AppSettings.durations.map((value) => DropdownMenuItem(value: value,
                child: Text('$value segundos por posición'))).toList(),
              onChanged: _analysis.running ? null : (value) { if (value != null) setState(() => _seconds = value); })),
            if (matches) _AnalysisProgress(phase: _analysis.phase!, completed: completed, total: total),
            if (_analysis.running && !matches && job != null) WorkspaceNotice('Ya se está analizando otra partida.',
              action: TextButton(onPressed: () => Navigator.of(context).pushReplacement<void, void>(MaterialPageRoute(
                builder: (_) => FullGameAnalysisScreen(game: job.game))), child: const Text('Ver análisis activo'))),
            Wrap(spacing: 8, children: [
              if (!runningHere) FilledButton.icon(onPressed: _analysis.running || !_plan.canRun ? null :
                () => _start(seconds, settings?.skillLevel ?? 20),
                icon: const ExcludeSemantics(child: Icon(Icons.play_arrow)),
                label: Text(matches ? 'Volver a analizar' : 'Analizar partida')),
              if (runningHere) ...[
                FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Seguir en segundo plano')),
                OutlinedButton(onPressed: _analysis.stop, child: const Text('Detener')),
              ],
            ]),
          ])),
          SliverList.builder(itemCount: completed, itemBuilder: (context, index) {
            final item = _analysis.evaluationAt(index);
            return ListTile(title: Text(item.label), subtitle: Text(item.evaluation));
          }),
        ]);
      })),
    );
  }
}

class _AnalysisProgress extends StatelessWidget {
  const _AnalysisProgress({required this.phase, required this.completed, required this.total});
  final FullGameAnalysisPhase phase;
  final int completed, total;

  @override
  Widget build(BuildContext context) {
    final status = switch (phase) {
      FullGameAnalysisPhase.starting => 'Preparando Stockfish…',
      FullGameAnalysisPhase.running => '$completed de $total posiciones analizadas',
      FullGameAnalysisPhase.finished => 'Análisis terminado · $completed posiciones',
      FullGameAnalysisPhase.stopped => 'Análisis detenido · se conservan $completed posiciones',
      FullGameAnalysisPhase.failed => 'Stockfish no pudo continuar · se conservan $completed posiciones',
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      WorkspaceNotice(status),
      if (phase == FullGameAnalysisPhase.starting || phase == FullGameAnalysisPhase.running)
        LinearProgressIndicator(value: completed / total, semanticsLabel: 'Progreso del análisis'),
    ]);
  }
}
