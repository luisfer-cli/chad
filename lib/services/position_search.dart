import 'package:dartchess/dartchess.dart' as chess;

/// Ignore move counters but retain turn, castling rights and en-passant state.
String positionKey(String fen) => fen.trim().split(RegExp(r'\s+')).take(4).join(' ');

/// Checks FEN syntax used by the search (not whether the position is legal).
bool isSearchFen(String fen) {
  final fields = fen.trim().split(RegExp(r'\s+'));
  if (fields.length != 4 && fields.length != 6) return false;
  final ranks = fields[0].split('/');
  if (ranks.length != 8) return false;
  for (final rank in ranks) {
    if (!RegExp(r'^[prnbqkPRNBQK1-8]+$').hasMatch(rank)) return false;
    var squares = 0;
    for (final char in rank.split('')) { squares += int.tryParse(char) ?? 1; }
    if (squares != 8) return false;
  }
  if (fields[1] != 'w' && fields[1] != 'b') return false;
  if (!RegExp(r'^(-|K?Q?k?q?)$').hasMatch(fields[2]) || fields[2].isEmpty) return false;
  if (!RegExp(r'^(-|[a-h][36])$').hasMatch(fields[3])) return false;
  if (fields.length == 6 && (int.tryParse(fields[4]) == null || int.tryParse(fields[5]) == null ||
      int.parse(fields[4]) < 0 || int.parse(fields[5]) < 1)) return false;
  return true;
}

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
