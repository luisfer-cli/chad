import 'package:dartchess/dartchess.dart' as chess;

import '../../models/chess_evaluation.dart';

/// A legal principal variation from a Stockfish UCI info line.
class EngineLine {
  const EngineLine({required this.index, required this.san, required this.uci, this.evaluation});
  final int index;
  final List<String> san;
  final List<String> uci;
  final String? evaluation;

  static EngineLine? parse(String line, chess.Position start) {
    if (!line.startsWith('info ') || !line.contains(' pv ')) return null;
    final index = int.tryParse(RegExp(r'\bmultipv (\d+)').firstMatch(line)?.group(1) ?? '') ?? 1;
    if (index < 1) return null;
    final score = RegExp(r'\bscore (cp|mate) (-?\d+)').firstMatch(line);
    String? evaluation;
    if (score != null) {
      evaluation = ChessEvaluation.fromEngine(
        score: int.parse(score.group(2)!),
        mate: score.group(1) == 'mate',
        whiteToMove: start.turn == chess.Side.white,
      ).label;
    }
    var position = start;
    final sans = <String>[];
    final legal = <String>[];
    for (final uci in line.split(' pv ').last.trim().split(RegExp(r'\s+'))) {
      try {
        final move = chess.NormalMove.fromUci(uci);
        if (!position.isLegal(move)) break;
        final (next, san) = position.makeSan(move);
        sans.add(san);
        legal.add(uci);
        position = next;
      } catch (_) { break; }
    }
    if (sans.isEmpty) return null;
    return EngineLine(index: index, san: sans, uci: legal, evaluation: evaluation);
  }
}
