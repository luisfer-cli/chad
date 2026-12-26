import 'package:dartchess/dartchess.dart' as chess;

/// A visual movement only; the destination position remains authoritative.
class BoardPieceMotion {
  const BoardPieceMotion({required this.from, required this.to, required this.piece});
  final chess.Square from;
  final chess.Square to;
  final chess.Piece piece;
}

/// Animates only a verified adjacent legal move, including backward navigation.
/// Jumps between unrelated positions return an empty list and render immediately.
List<BoardPieceMotion> boardTransition(chess.Position before, chess.Position after) {
  if (before.fen == after.fen) return const [];
  final forward = _forwardTransition(before, after);
  if (forward != null) return forward;
  final reverse = _forwardTransition(after, before);
  if (reverse == null) return const [];
  return [for (final motion in reverse)
    BoardPieceMotion(from: motion.to, to: motion.from,
      piece: before.board.pieceAt(motion.to) ?? motion.piece)];
}

List<BoardPieceMotion>? _forwardTransition(chess.Position before, chess.Position after) {
  if (before.turn == after.turn) return null;
  for (final entry in before.legalMoves.entries) {
    final piece = before.board.pieceAt(entry.key);
    if (piece == null || after.board.pieceAt(entry.key) == piece) continue;
    for (final destination in entry.value.squares) {
      final afterPiece = after.board.pieceAt(destination);
      final castling = piece.role == chess.Role.king &&
          before.board.pieceAt(destination)?.color == piece.color;
      if (!castling && afterPiece?.color != piece.color) continue;
      final promotion = piece.role == chess.Role.pawn &&
          (destination ~/ 8 == 0 || destination ~/ 8 == 7);
      final roles = promotion
          ? <chess.Role?>[chess.Role.queen, chess.Role.rook, chess.Role.bishop, chess.Role.knight]
          : <chess.Role?>[null];
      for (final role in roles) {
        if (!castling && afterPiece?.role != (role ?? piece.role)) continue;
        final move = chess.NormalMove(from: entry.key, to: destination, promotion: role);
        if (!before.isLegal(move)) continue;
        if (before.play(move).fen == after.fen) return _changedPieces(before, after, move);
      }
    }
  }
  return null;
}

List<BoardPieceMotion>? _changedPieces(chess.Position before, chess.Position after, chess.NormalMove move) {
  final removed = <(chess.Square, chess.Piece)>[];
  final added = <(chess.Square, chess.Piece)>[];
  for (var i = 0; i < 64; i++) {
    final square = chess.Square(i);
    final oldPiece = before.board.pieceAt(square);
    final newPiece = after.board.pieceAt(square);
    if (oldPiece == newPiece) continue;
    if (oldPiece?.color == before.turn) removed.add((square, oldPiece!));
    if (newPiece?.color == before.turn) added.add((square, newPiece!));
  }
  final motions = <BoardPieceMotion>[];
  for (final (square, piece) in removed) {
    final expectedRole = square == move.from && move.promotion != null ? move.promotion : piece.role;
    final candidates = added.where((entry) => entry.$2.role == expectedRole).toList();
    if (candidates.length != 1) return null;
    final destination = candidates.single;
    added.remove(destination);
    motions.add(BoardPieceMotion(from: square, to: destination.$1, piece: piece));
  }
  return motions.isEmpty || added.isNotEmpty ? null : motions;
}
