import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../../models/eco_openings.dart';

/// Positions are ordered from the current position backwards along its line.
/// Keep a placeholder until an opening can be identified; long names can wrap.
class EcoLabel extends StatelessWidget {
  const EcoLabel({required this.positions, this.catalogFuture, super.key});
  final List<chess.Position> positions;
  final Future<EcoOpenings>? catalogFuture;

  @override
  Widget build(BuildContext context) => FutureBuilder<EcoOpenings>(
    future: catalogFuture ?? EcoOpenings.load(),
    builder: (context, snapshot) {
      EcoOpening? opening;
      final catalog = snapshot.data;
      if (catalog != null) {
        for (final position in positions) {
          opening = catalog.forPosition(position);
          if (opening != null) break;
        }
      }
      final label = opening == null ? '—' : '${opening.code} · ${opening.name}';
      return Align(alignment: AlignmentDirectional.centerStart, child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(4, 2, 4, 2),
        child: Text(label, key: const ValueKey('eco-value'),
          semanticsLabel: opening == null ? 'Apertura sin identificar' : null,
          style: Theme.of(context).textTheme.labelMedium),
      ));
    },
  );
}
