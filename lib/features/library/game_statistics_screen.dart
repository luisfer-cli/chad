import 'package:flutter/material.dart';

import '../../models/game_statistics.dart';
import '../../models/pgn_database.dart';
import 'library_overview.dart';

class GameStatisticsScreen extends StatelessWidget {
  GameStatisticsScreen({required this.database, super.key})
      : statistics = GameStatistics(database.games);

  final PgnDatabase database;
  final GameStatistics statistics;

  @override
  Widget build(BuildContext context) {
    final openings = statistics.openings.entries.toList()
      ..sort((a, b) {
        final count = b.value.compareTo(a.value);
        return count != 0 ? count : a.key.compareTo(b.key);
      });
    return Scaffold(
      appBar: AppBar(title: const Text('Estadísticas')),
      body: SafeArea(child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: libraryContentWidth),
        child: CustomScrollView(slivers: [
          SliverPadding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 16),
            sliver: SliverToBoxAdapter(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LibraryHeading(database.name, prominent: true),
                Text('${statistics.total} partidas', style: Theme.of(context).textTheme.bodySmall),
                if (statistics.total == 0)
                  const LibraryNotice(text: 'Sin partidas.')
                else ...[
                  const SizedBox(height: 16),
                  const LibraryHeading('Resultados'),
                  _StatisticRow(label: 'Blancas', count: statistics.whiteWins),
                  _StatisticRow(label: 'Negras', count: statistics.blackWins),
                  _StatisticRow(label: 'Tablas', count: statistics.draws),
                  _StatisticRow(label: 'Sin resultado', count: statistics.unfinished),
                  const SizedBox(height: 20),
                  const LibraryHeading('Aperturas · ECO'),
                  Text('Etiquetas del PGN', style: Theme.of(context).textTheme.bodySmall),
                  if (openings.isEmpty) const LibraryNotice(text: 'Sin códigos ECO.'),
                ],
              ],
            )),
          ),
          if (statistics.total > 0) SliverPadding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
            sliver: SliverList.builder(
              itemCount: openings.length,
              itemBuilder: (context, index) => _StatisticRow(
                key: ValueKey(openings[index].key),
                label: openings[index].key, count: openings[index].value,
              ),
            ),
          ),
          if (statistics.total > 0) SliverPadding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 24),
            sliver: SliverToBoxAdapter(child: _StatisticRow(
              label: 'Sin ECO', count: statistics.withoutEco,
            )),
          ),
        ]),
      ))),
    );
  }
}

class _StatisticRow extends StatelessWidget {
  const _StatisticRow({required this.label, required this.count, super.key});
  final String label;
  final int count;

  @override
  Widget build(BuildContext context) => LibraryRowSurface(child: Padding(
    padding: const EdgeInsetsDirectional.symmetric(vertical: 12),
    child: Row(children: [
      Expanded(child: Text(label)),
      const SizedBox(width: 16),
      Text('$count', style: Theme.of(context).textTheme.titleMedium),
    ]),
  ));
}
