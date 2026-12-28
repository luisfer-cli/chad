import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/analysis_patch.dart';
import '../../services/full_game_report.dart';
import '../board/game_editor.dart';
import '../board/marked_move_text.dart';
import '../library/workspace_controls.dart';
import 'evaluation_chart.dart';
import 'analysis_annotation_screen.dart';

class FullGameReportScreen extends StatefulWidget {
  const FullGameReportScreen({required this.report, this.initialPly = 0, this.onApply, super.key});
  final FullGameReport report;
  final bool Function(AnalysisPatch)? onApply;
  final int initialPly;

  @override
  State<FullGameReportScreen> createState() => _FullGameReportScreenState();
}

class _FullGameReportScreenState extends State<FullGameReportScreen> {
  final _controller = GameEditorController();
  int? _mainlinePly = 0;
  int _anchor = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initialPly != 0) WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.seekMainline(widget.initialPly);
    });
  }

  void _moved(int? ply) {
    if (ply == _mainlinePly) return;
    setState(() {
      _mainlinePly = ply;
      if (ply != null) _anchor = ply;
    });
  }

  void _follow(int from, String uci) {
    final returnTo = _anchor;
    if (from != _mainlinePly && !_controller.seekMainline(from)) return;
    if (_controller.followContinuation(uci) && _mainlinePly == null) {
      setState(() => _anchor = returnTo);
    }
  }

  Future<void> _chooseAnnotations() async {
    final messenger = ScaffoldMessenger.of(context);
    final chosen = await Navigator.of(context).push<List<AnalysisAnnotation>>(MaterialPageRoute(
      builder: (_) => AnalysisAnnotationScreen(annotations: widget.report.annotations)));
    if (!mounted || chosen == null || chosen.isEmpty) return;
    final applied = widget.onApply?.call(AnalysisPatch(widget.report.plan, chosen)) ?? false;
    messenger.showSnackBar(SnackBar(content: Text(applied ? 'Añadido al borrador' : 'No hay anotaciones nuevas compatibles')));
  }

  Future<void> _copyPgn() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Clipboard.setData(ClipboardData(text: widget.report.pgn));
      if (mounted) messenger.showSnackBar(const SnackBar(content: Text('PGN anotado copiado')));
    } catch (_) {
      if (mounted) messenger.showSnackBar(const SnackBar(content: Text('No se pudo copiar el PGN')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Revisión de partida'), actions: [
      if (widget.onApply != null && widget.report.annotations.isNotEmpty)
        WorkspaceIcon('Elegir anotaciones para la partida', Icons.playlist_add_check, _chooseAnnotations),
      WorkspaceIcon('Copiar PGN anotado', Icons.copy_outlined, _copyPgn, order: 1),
    ]),
    body: SafeArea(top: false, child: LayoutBuilder(builder: (context, viewport) => ListView(
      padding: const EdgeInsets.all(8), children: [
        GameEditor(initialPgn: widget.report.pgn, readOnly: true, controller: _controller,
          viewportHeight: viewport.maxHeight - 16, onChanged: (_) {}, onMainlineChanged: _moved,
          analysis: _ReportPosition(report: widget.report, ply: _mainlinePly, anchor: _anchor,
            onSeek: _controller.seekMainline, onFollow: _follow)),
      ],
    ))),
  );
}

class _ReportPosition extends StatelessWidget {
  const _ReportPosition({required this.report, required this.ply, required this.anchor,
    required this.onSeek, required this.onFollow});
  final FullGameReport report;
  final int? ply;
  final int anchor;
  final ValueChanged<int> onSeek;
  final void Function(int fromPly, String uci) onFollow;

  @override
  Widget build(BuildContext context) {
    final active = ply;
    final selected = active == null || active >= report.positions.length ? null : report.positions[active];
    final score = selected?.score;
    final grade = selected?.grade;
    final previousPly = active != null && active > 0 ? active - 1 : null;
    final previous = previousPly != null && previousPly < report.positions.length ? report.positions[previousPly] : null;
    final alternative = previous?.hasAlternative == true ? previous : null;
    final line = alternative ?? selected;
    final pv = line?.pv ?? const <String>[];
    final best = line?.bestUci;
    final text = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      EvaluationChart(values: report.chartValues, total: report.plan.steps.length, selectedPly: anchor, onSeek: onSeek),
      if (active == null) Align(alignment: AlignmentDirectional.centerStart,
        child: TextButton(onPressed: () => onSeek(anchor), child: const Text('Volver a la partida'))),
      if (selected != null) Padding(padding: const EdgeInsets.all(8), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (score != null) Text(score.label, style: text.titleMedium,
              semanticsLabel: 'Evaluación desde blancas: ${score.label}'),
            if (grade != null) MarkedMoveText('${grade.glyph} ${grade.label}', grade: grade),
          ]),
          if (pv.isNotEmpty) ...[
            const SizedBox(height: 6),
            if (alternative != null) ...[
              Text('Mejor alternativa', style: text.labelLarge),
              Text(pv.join(' ')),
              if (previousPly != null && best != null)
                TextButton.icon(onPressed: () => onFollow(previousPly, best),
                  icon: const ExcludeSemantics(child: Icon(Icons.call_split)), label: const Text('Seguir línea')),
            ] else Text('Mejor jugada: ${pv.first}', style: text.labelMedium),
          ],
        ],
      )),
    ]);
  }
}
