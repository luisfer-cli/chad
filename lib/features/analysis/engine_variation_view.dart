import 'package:flutter/material.dart';

import 'engine_line.dart';

/// Shows a compact preview without changing the engine's complete line.
class EngineVariationView extends StatefulWidget {
  const EngineVariationView({required this.line, this.onUseLine, this.useLineLabel, super.key});

  final EngineLine line;
  final VoidCallback? onUseLine;
  final String? useLineLabel;

  @override
  State<EngineVariationView> createState() => _EngineVariationViewState();
}

class _EngineVariationViewState extends State<EngineVariationView> {
  static const _previewLimit = 64;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final line = widget.line;
    final full = line.san.join(' ');
    final canExpand = full.length > _previewLimit;
    var displayed = full;
    if (canExpand && !_expanded) {
      final boundary = full.lastIndexOf(' ', _previewLimit - 1);
      displayed = '${full.substring(0, boundary > 0 ? boundary : _previewLimit - 1)}…';
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (line.evaluation != null) Semantics(label: 'Evaluación desde el turno actual: ${line.evaluation}',
            child: ExcludeSemantics(child: Material(color: theme.colorScheme.secondaryContainer,
              shape: const StadiumBorder(), child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(line.evaluation!, style: theme.textTheme.titleSmall),
              )))),
          Semantics(label: 'Variante ${line.index}: ${line.san.first}',
            child: ExcludeSemantics(child: Text(line.san.first, style: theme.textTheme.titleMedium))),
        ])),
        // The slot stays in place as Stockfish extends or shortens its line.
        SizedBox.square(dimension: 48, child: !canExpand ? null : Semantics(
          button: true, expanded: _expanded,
          child: IconButton(
            tooltip: _expanded ? 'Reducir variante ${line.index}' : 'Ampliar variante ${line.index}',
            onPressed: () => setState(() => _expanded = !_expanded),
            iconSize: 16,
            icon: ExcludeSemantics(child: Icon(_expanded ? Icons.expand_less : Icons.expand_more)),
          ),
        )),
        if (widget.onUseLine != null) SizedBox.square(dimension: 48, child: IconButton(
          tooltip: widget.useLineLabel ?? 'Añadir variante ${line.index} al repertorio',
          onPressed: widget.onUseLine,
          icon: const ExcludeSemantics(child: Icon(Icons.playlist_add)),
        )),
      ]),
      if (line.san.length > 1) ...[
        Text(displayed, style: theme.textTheme.bodySmall),
      ],
    ]);
  }
}
