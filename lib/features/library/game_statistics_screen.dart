import 'package:flutter/material.dart';

import '../../models/game_statistics.dart';
import '../../models/pgn_database.dart';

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
      appBar: AppBar(title: const Text('Estadísticas de partidas')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(database.name, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text('${statistics.total} partidas en toda la base'),
        if (statistics.total == 0)
          const Text('Esta base aún no contiene partidas.')
        else ...[
          const SizedBox(height: 16),
          Text('Resultados', style: Theme.of(context).textTheme.titleMedium),
          Text('Victorias blancas: ${statistics.whiteWins}'),
          Text('Victorias negras: ${statistics.blackWins}'),
          Text('Tablas: ${statistics.draws}'),
          Text('Sin resultado o desconocido: ${statistics.unfinished}'),
          const SizedBox(height: 16),
          Text('Aperturas por código ECO', style: Theme.of(context).textTheme.titleMedium),
          const Text('Según las etiquetas ECO del PGN; no se calculan desde las jugadas.'),
          if (openings.isEmpty) const Text('No hay códigos ECO registrados.'),
          for (final entry in openings) Text('${entry.key}: ${entry.value}'),
          Text('Sin código ECO válido: ${statistics.withoutEco}'),
        ],
      ]),
    );
  }
}
