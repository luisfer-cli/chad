import 'package:dartchess/dartchess.dart' as chess;

/// Ignore move counters but retain turn, castling rights and en-passant state.
String positionKey(String fen) => fen.trim().split(RegExp(r'\s+')).take(4).join(' ');

/// Sendable input/output for Flutter's compute(). Searches all legal PGN branches.
/// Each game contributes at most once to each continuation and result total.
Map<String, Object> searchPosition(Map<String, Object> input) {
  final target = positionKey(input['fen'] as String);
  final games = (input['games'] as List).cast<String>();
  final matches = <int>[];
  final continuations = <String, int>{};
  final results = <String, int>{'1-0': 0, '0-1': 0, '1/2-1/2': 0, '*': 0};
  var skipped = 0;
  for (var index = 0; index < games.length; index++) {
    try {
      final game = chess.PgnGame.parsePgn(games[index]);
      final initial = chess.PgnGame.startingPosition(game.headers);
      final stack = <(chess.Position, chess.PgnNode<chess.PgnNodeData>)>[(initial, game.moves)];
      final nextMoves = <String>{};
      var found = false;
      var invalid = false;
      while (stack.isNotEmpty) {
        final (position, node) = stack.removeLast();
        final atTarget = positionKey(position.fen) == target;
        if (atTarget) found = true;
        for (final child in node.children) {
          final move = position.parseSan(child.data.san);
          if (move == null || !position.isLegal(move)) { invalid = true; continue; }
          if (atTarget) nextMoves.add(child.data.san);
          stack.add((position.play(move), child));
        }
      }
      if (invalid) skipped++;
      if (found) {
        matches.add(index);
        for (final san in nextMoves) { continuations[san] = (continuations[san] ?? 0) + 1; }
        final result = game.headers['Result'] ?? '*';
        final key = results.containsKey(result) ? result : '*';
        results[key] = results[key]! + 1;
      }
    } catch (_) { skipped++; }
  }
  return {'matches': matches, 'continuations': continuations, 'results': results, 'skipped': skipped};
}
