import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../library/workspace_controls.dart';

class OpeningReferenceResults {
  OpeningReferenceResults.fromArchive(Map<String, Object> data)
    : total = data['matchCount'] as int,
      skipped = data['skipped'] as int,
      outcomes = ReferenceOutcomes(data['results'] as Map<String, int>),
      moves = _moves(data);

  final int total, skipped;
  final ReferenceOutcomes outcomes;
  final List<ReferenceMove> moves;

  static List<ReferenceMove> _moves(Map<String, Object> data) {
    final counts = data['continuations'] as Map<String, int>;
    final results = data['continuationResults'] as Map<String, Map<String, int>>;
    final moves = [for (final entry in counts.entries)
      ReferenceMove(entry.key, entry.value, ReferenceOutcomes(results[entry.key]!),
        shareLabel: _percent(entry.value, data['matchCount'] as int))];
    moves.sort((a, b) => a.count == b.count ? a.san.compareTo(b.san) : b.count.compareTo(a.count));
    return List.unmodifiable(moves);
  }
}

class ReferenceMove {
  const ReferenceMove(this.san, this.count, this.outcomes, {required this.shareLabel});
  final String san, shareLabel;
  final int count;
  final ReferenceOutcomes outcomes;
}

class ReferenceOutcomes {
  ReferenceOutcomes(Map<String, int> data)
    : white = data['1-0'] ?? 0, draws = data['1/2-1/2'] ?? 0,
      black = data['0-1'] ?? 0, unknown = data['*'] ?? 0;

  final int white, draws, black, unknown;
  int get total => white + draws + black + unknown;
}

String _percent(int count, int total) {
  if (count == 0 || total == 0) return '0 %';
  if (count == total) return '100 %';
  final percent = count * 100 / total;
  if (percent < 1) return '<1 %';
  if (percent > 99) return '>99 %';
  return '${percent.round()} %';
}

String _gameCount(int count) => '$count ${count == 1 ? 'partida' : 'partidas'}';

class OpeningReferenceSummary extends StatelessWidget {
  const OpeningReferenceSummary({required this.results, this.filtered = false, super.key});
  final OpeningReferenceResults results;
  final bool filtered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Card.filled(margin: EdgeInsets.zero, color: theme.colorScheme.surfaceContainerHigh,
        child: Padding(padding: const EdgeInsets.all(16), child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(liveRegion: true, header: true, child: Text(
              filtered ? '${_gameCount(results.total)} con estos filtros' : '${_gameCount(results.total)} en esta posición',
              style: theme.textTheme.titleMedium)),
            const SizedBox(height: 8),
            ReferenceOutcomeBar(outcomes: results.outcomes),
          ]))),
      if (results.skipped > 0) WorkspaceNotice(
        '${results.skipped} partidas no se pudieron interpretar por completo.'),
      const SizedBox(height: 16),
      Semantics(header: true, child: Text('Continuaciones', style: theme.textTheme.titleLarge)),
      const SizedBox(height: 4),
      Text(results.moves.isEmpty ? 'No hay continuaciones en esta base para la posición.' :
        filtered ? 'Toca una jugada para avanzar. Su frecuencia cuenta las partidas que la incluyen; una partida puede aportar varias variantes.' :
        'Toca una jugada para ver sus partidas. Usa el botón de jugar para avanzar el tablero.'),
      const SizedBox(height: 12),
    ]);
  }
}

class OpeningReferenceMoveCard extends StatelessWidget {
  const OpeningReferenceMoveCard({required this.move, this.onViewGames,
    required this.onPlay, super.key});
  final ReferenceMove move;
  final ValueChanged<String>? onViewGames;
  final ValueChanged<String> onPlay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card.outlined(margin: const EdgeInsets.only(bottom: 8), child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 12, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Semantics(button: true, sortKey: const OrdinalSortKey(0),
            label: onViewGames == null ? 'Jugar ${move.san}' : 'Ver partidas con ${move.san}', child: TextButton(
              style: TextButton.styleFrom(alignment: AlignmentDirectional.centerStart,
                minimumSize: const Size(48, 48)),
              onPressed: () => (onViewGames ?? onPlay)(move.san), child: Wrap(
                spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(move.san, style: theme.textTheme.titleLarge?.copyWith(color: theme.colorScheme.primary)),
                  Text(onViewGames == null ? '${_gameCount(move.count)} · ${move.shareLabel}' : _gameCount(move.count)),
                ])))),
          if (onViewGames != null) WorkspaceIcon('Jugar ${move.san} en el explorador', Icons.play_arrow_outlined,
            () => onPlay(move.san), order: 1),
        ]),
        ReferenceOutcomeBar(outcomes: move.outcomes),
      ]),
    ));
  }
}

class ReferenceOutcomeBar extends StatelessWidget {
  const ReferenceOutcomeBar({required this.outcomes, super.key});
  final ReferenceOutcomes outcomes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final values = [
      ('Blancas', outcomes.white, colors.primary),
      ('Tablas', outcomes.draws, colors.outline),
      ('Negras', outcomes.black, colors.tertiary),
      if (outcomes.unknown > 0) ('Sin resultado', outcomes.unknown, colors.outlineVariant),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (values.any((value) => value.$2 > 0)) ...[
        ExcludeSemantics(child: Material(shape: const StadiumBorder(), clipBehavior: Clip.antiAlias,
          child: SizedBox(height: 6, child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (_, count, color) in values)
              if (count > 0) Expanded(flex: count, child: ColoredBox(color: color)),
          ])))),
        const SizedBox(height: 8),
      ],
      Wrap(spacing: 12, runSpacing: 4, children: [for (final (label, count, color) in values)
        Row(mainAxisSize: MainAxisSize.min, children: [
          ExcludeSemantics(child: SizedBox.square(dimension: 8,
            child: Material(shape: const CircleBorder(), color: color))),
          const SizedBox(width: 4),
          Flexible(child: Text('$label $count (${_percent(count, outcomes.total)})', style: theme.textTheme.bodySmall)),
        ]),
      ]),
    ]);
  }
}
