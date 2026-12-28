import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/pgn_database.dart';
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
      return WorkspaceIcon(analysis.running ? 'Análisis · $progress' : 'Último análisis',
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
  FullGameSpeed? _speed;

  void _start(FullGameSpeed speed) => unawaited(_analysis.start(_plan, speed: speed));

  @override
  Widget build(BuildContext context) {
    return Scaffold(appBar: AppBar(title: const Text('Análisis de partida')),
      body: SafeArea(top: false, child: ListenableBuilder(listenable: _analysis, builder: (context, _) {
        final job = _analysis.plan;
        final matches = job?.game.raw == widget.game.raw;
        final runningHere = matches && _analysis.running;
        final total = _analysis.total;
        final completed = matches ? _analysis.completed : 0;
        final speed = runningHere ? _analysis.speed : _speed ?? (matches ? _analysis.speed : FullGameSpeed.quick);
        return CustomScrollView(slivers: [
          SliverPadding(padding: const EdgeInsets.all(16), sliver: SliverList.list(children: [
            Text('${widget.game.white} – ${widget.game.black}', style: Theme.of(context).textTheme.titleLarge),
            if (!_plan.valid) const WorkspaceNotice('Partida no compatible.')
            else if (!_plan.canRun) const WorkspaceNotice('Sin jugadas.'),
            if (_plan.canRun) Align(alignment: AlignmentDirectional.centerStart, child: DropdownButton<FullGameSpeed>(
              value: speed, isExpanded: true,
              items: [for (final mode in FullGameSpeed.values) DropdownMenuItem(value: mode, child: Text(mode.label))],
              onChanged: _analysis.running ? null : (value) { if (value != null) setState(() => _speed = value); })),
            if (matches) _AnalysisProgress(phase: _analysis.phase!, completed: completed, total: total),
            if (_analysis.running && !matches && job != null) WorkspaceNotice('Otra partida en curso.',
              action: TextButton(onPressed: () => Navigator.of(context).pushReplacement<void, void>(MaterialPageRoute(
                builder: (_) => FullGameAnalysisScreen(game: job.game))), child: const Text('Ver análisis activo'))),
            Wrap(spacing: 8, children: [
              if (!runningHere) FilledButton.icon(onPressed: _analysis.running || !_plan.canRun ? null :
                () => _start(speed),
                icon: const ExcludeSemantics(child: Icon(Icons.play_arrow)),
                label: Text(matches ? 'Reanalizar' : 'Analizar')),
              if (runningHere) ...[
                FilledButton.icon(onPressed: () => Navigator.of(context).pop(),
                  icon: const ExcludeSemantics(child: Icon(Icons.open_in_new)), label: const Text('Segundo plano')),
                WorkspaceIcon('Detener', Icons.stop_circle_outlined, _analysis.stop),
              ],
            ]),
          ])),
          SliverList.builder(itemCount: completed, itemBuilder: (context, index) {
            final item = _analysis.evaluationAt(index);
            return ListTile(title: Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(item.label),
              Text(item.evaluation, semanticsLabel: 'Evaluación desde blancas: ${item.evaluation}',
                style: Theme.of(context).textTheme.labelLarge),
            ]), subtitle: item.bestMove == null ? null : Text('↳ ${item.bestMove}',
              semanticsLabel: 'Mejor continuación: ${item.bestMove}'));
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
    final (icon, label) = switch (phase) {
      FullGameAnalysisPhase.starting => (Icons.hourglass_top, 'Preparando Stockfish'),
      FullGameAnalysisPhase.running => (Icons.bolt, 'Calculando'),
      FullGameAnalysisPhase.finished => (Icons.check_circle_outline, 'Listo'),
      FullGameAnalysisPhase.stopped => (Icons.stop_circle_outlined, 'Detenido'),
      FullGameAnalysisPhase.failed => (Icons.error_outline, 'Stockfish no pudo continuar'),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Tooltip(message: label, child: Icon(icon, semanticLabel: label)),
        Text('$completed/$total', semanticsLabel: '$completed de $total posiciones'),
      ]),
      const SizedBox(height: 8),
      LinearProgressIndicator(value: completed / total, semanticsLabel: 'Progreso del análisis'),
      const SizedBox(height: 8),
    ]);
  }
}
