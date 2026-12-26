import 'dart:io';

import 'package:chad/models/eco_openings.dart';
import 'package:chad/models/game_statistics.dart';
import 'package:chad/models/pgn_database.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('el catálogo contiene los 500 códigos y reconoce posiciones', () {
    final data = File('assets/openings/eco.tsv').readAsStringSync();
    final codes = data.trim().split('\n').map((line) => line.split('\t')[1]).toSet();
    for (final letter in 'ABCDE'.split('')) {
      for (var i = 0; i < 100; i++) {
        expect(codes, contains('$letter${i.toString().padLeft(2, '0')}'));
      }
    }
    final catalog = EcoOpenings.fromTsv(data);
    chess.Position position = chess.Chess.initial;
    expect(catalog.forPosition(position), isNull);
    for (final san in ['e4', 'c5']) {
      position = position.play(position.parseSan(san)!);
    }
    expect(catalog.forPosition(position)?.code, 'B20');
    expect(catalog.forPosition(position)?.name, 'Sicilian Defense');
  });

  test('cuenta resultados y distingue etiquetas ECO ausentes o inválidas', () {
    PgnGame game(String result, [String? eco]) => PgnGame(
      tags: {'Result': result, if (eco != null) 'ECO': eco}, moves: '', raw: '');
    final stats = GameStatistics([
      game('1-0', 'b20'), game('0-1', 'B20'), game('1/2-1/2', 'C60'),
      game('*'), game('?', 'X99'),
    ]);
    expect(stats.total, 5);
    expect(stats.whiteWins, 1);
    expect(stats.blackWins, 1);
    expect(stats.draws, 1);
    expect(stats.unfinished, 2);
    expect(stats.openings, {'B20': 2, 'C60': 1});
    expect(stats.withoutEco, 2);
  });
}
