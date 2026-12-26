import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../../models/eco_openings.dart';

/// Positions are ordered from the current position backwards along its line.
class EcoLabel extends StatelessWidget {
  const EcoLabel({required this.positions, super.key});
  final List<chess.Position> positions;

  @override
  Widget build(BuildContext context) => FutureBuilder<EcoOpenings>(
    future: EcoOpenings.load(),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Text('Catálogo ECO no disponible');
      }
      final catalog = snapshot.data;
      if (catalog == null) return const SizedBox.shrink();
      for (var index = 0; index < positions.length; index++) {
        final opening = catalog.forPosition(positions[index]);
        if (opening != null) {
          final prefix = index == 0 ? 'ECO' : 'Último ECO identificado';
          return Padding(
            padding: const EdgeInsetsDirectional.only(top: 4),
            child: Text('$prefix ${opening.code} · ${opening.name}',
              style: Theme.of(context).textTheme.labelMedium),
          );
        }
      }
      return const SizedBox.shrink();
    },
  );
}
