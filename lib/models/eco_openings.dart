import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/services.dart' show rootBundle;

import '../services/position_search.dart';

class EcoOpening {
  const EcoOpening(this.code, this.name);
  final String code;
  final String name;
}

/// Offline position index derived from the CC0 Lichess chess-openings dataset.
class EcoOpenings {
  EcoOpenings._(this._positions);
  final Map<String, EcoOpening> _positions;

  static Future<EcoOpenings>? _loading;

  static Future<EcoOpenings> load() => _loading ??= _load();

  static Future<EcoOpenings> _load() async {
    try {
      return EcoOpenings.fromTsv(await rootBundle.loadString('assets/openings/eco.tsv'));
    } catch (_) {
      _loading = null;
      rethrow;
    }
  }

  factory EcoOpenings.fromTsv(String data) {
    final positions = <String, EcoOpening>{};
    for (final line in data.split('\n')) {
      if (line.isEmpty) continue;
      final fields = line.split('\t');
      if (fields.length != 3 || !RegExp(r'^[A-E][0-9]{2}$').hasMatch(fields[1])) {
        throw const FormatException('Catálogo ECO no válido');
      }
      positions[fields[0]] = EcoOpening(fields[1], fields[2]);
    }
    return EcoOpenings._(positions);
  }

  EcoOpening? forPosition(chess.Position position) => _positions[positionKey(position.fen)];
}
