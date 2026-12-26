import 'pgn_database.dart';

class GameStatistics {
  GameStatistics(Iterable<PgnGame> games) {
    for (final game in games) {
      total++;
      switch (game.result.trim()) {
        case '1-0': whiteWins++;
        case '0-1': blackWins++;
        case '1/2-1/2': draws++;
        default: unfinished++;
      }
      final eco = game.tags['ECO']?.trim().toUpperCase() ?? '';
      if (RegExp(r'^[A-E][0-9]{2}$').hasMatch(eco)) {
        openings[eco] = (openings[eco] ?? 0) + 1;
      } else {
        withoutEco++;
      }
    }
  }

  int total = 0;
  int whiteWins = 0;
  int blackWins = 0;
  int draws = 0;
  int unfinished = 0;
  int withoutEco = 0;
  final Map<String, int> openings = {};
}
