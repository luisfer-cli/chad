import 'dart:convert';

import 'package:dartchess/dartchess.dart' as chess;

/// Returns duplicate occurrences after the first, comparing the full PGN verbatim.
List<int> findExactDuplicateIndexes(List<String> games) {
  final seen = <String>{};
  final duplicates = <int>[];
  for (var i = 0; i < games.length; i++) {
    if (!seen.add(games[i])) duplicates.add(i);
  }
  return duplicates;
}

/// Finds candidates with identical players, date, starting position and legal
/// main line. Comments, variations and other headers may differ. A candidate is
/// not necessarily interchangeable with its original: both must be reviewed.
List<int> findGameDuplicateCandidates(List<String> games) {
  final seen = <String>{};
  final duplicates = <int>[];
  for (var index = 0; index < games.length; index++) {
    try {
      final game = chess.PgnGame.parsePgn(games[index]);
      final white = (game.headers['White'] ?? '').trim().toLowerCase();
      final black = (game.headers['Black'] ?? '').trim().toLowerCase();
      final date = (game.headers['Date'] ?? '').trim();
      if (white.isEmpty || black.isEmpty || white == '?' || black == '?' ||
          !RegExp(r'^\d{4}\.\d{2}\.\d{2}$').hasMatch(date)) continue;
      var position = chess.PgnGame.startingPosition(game.headers);
      final start = position.fen.split(' ').take(4).join(' ');
      var node = game.moves;
      final moves = <String>[];
      while (node.children.isNotEmpty) {
        final child = node.children.first;
        final move = position.parseSan(child.data.san);
        if (move == null || !position.isLegal(move)) throw const FormatException();
        position = position.play(move);
        moves.add(position.fen.split(' ').take(4).join(' '));
        node = child;
      }
      if (moves.isEmpty) continue;
      final key = jsonEncode([white, black, date, start, moves]);
      if (!seen.add(key)) duplicates.add(index);
    } catch (_) {
      // Invalid or unsupported games are never proposed for deletion.
    }
  }
  return duplicates;
}
