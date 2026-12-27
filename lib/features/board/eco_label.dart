import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../../models/eco_openings.dart';

/// Positions are ordered from the current position backwards along its line.
/// The slot has content even before the first known opening, so it never jumps.
class EcoLabel extends StatelessWidget {
  const EcoLabel({required this.positions, super.key});
  final List<chess.Position> positions;

  @override
  Widget build(BuildContext context) => FutureBuilder<EcoOpenings>(
    future: EcoOpenings.load(),
    builder: (context, snapshot) {
      String? code;
      final catalog = snapshot.data;
      if (catalog != null) {
        for (final position in positions) {
          code = catalog.forPosition(position)?.code;
          if (code != null) break;
        }
      }
      return Align(alignment: AlignmentDirectional.centerStart, child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(4, 2, 4, 2),
        child: Text('ECO ${code ?? '—'}', key: const ValueKey('eco-value'),
          style: Theme.of(context).textTheme.labelMedium),
      ));
    },
  );
}
