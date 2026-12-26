import 'package:dartchess/dartchess.dart' as chess;

import 'pgn_database.dart';

/// Validates a single PGN (including all branches) or a FEN before replacement.
class BoardImport {
  const BoardImport({required this.pgn, required this.position});
  final String pgn;
  final chess.Position position;

  static BoardImport parse(String source) {
    final text = source.trim();
    if (text.isEmpty) throw const FormatException('No hay contenido para importar.');
    final looksLikeFen = !text.contains('\n') && RegExp(r'^[pnbrqkPNBRQK1-8/]+\s+[wb]\s+').hasMatch(text);
    final input = looksLikeFen
      ? '[Event "Posición importada"]\n[SetUp "1"]\n[FEN "$text"]\n[Result "*"]\n\n*'
      : text;
    if (!looksLikeFen && PgnGame.parseAll(input).length != 1) {
      throw const FormatException('Importa una sola partida.');
    }
    final parsed = chess.PgnGame.parsePgn(input);
    final position = chess.PgnGame.startingPosition(parsed.headers);
    if (parsed.moves.children.isEmpty && !parsed.headers.containsKey('FEN')) {
      throw const FormatException('No se encontraron jugadas ni posición FEN.');
    }
    void validate(chess.Position parent, chess.PgnNode<chess.PgnNodeData> node) {
      for (final child in node.children) {
        final move = parent.parseSan(child.data.san);
        if (move == null || !parent.isLegal(move)) throw const FormatException('Jugada inválida.');
        validate(parent.play(move), child);
      }
    }
    validate(position, parsed.moves);
    final game = chess.PgnGame(headers: {'Event': 'Tablero importado', ...parsed.headers},
      moves: parsed.moves, comments: List.of(parsed.comments));
    return BoardImport(pgn: game.makePgn(), position: position);
  }
}
