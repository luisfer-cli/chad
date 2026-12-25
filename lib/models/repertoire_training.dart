import 'dart:math';

import 'package:dartchess/dartchess.dart' as chess;

/// A validated PGN tree. Nodes retain their own positions, including FEN starts.
class TrainingNode {
  TrainingNode(this.position, {this.move, this.san = ''});
  final chess.Position position;
  final chess.Move? move;
  final String san;
  final List<TrainingNode> children = [];
}

class RepertoireTraining {
  RepertoireTraining._(this.root, this.side, this._random) : current = root {
    _advanceOpponent();
  }

  factory RepertoireTraining.fromPgn(String pgn, chess.Side side, {Random? random}) {
    final game = chess.PgnGame.parsePgn(pgn);
    final root = TrainingNode(chess.PgnGame.startingPosition(game.headers));
    void load(TrainingNode parent, chess.PgnNode<chess.PgnNodeData> pgnNode) {
      for (final child in pgnNode.children) {
        final move = parent.position.parseSan(child.data.san);
        if (move == null || !parent.position.isLegal(move)) {
          throw const FormatException('Jugada de repertorio no válida');
        }
        final node = TrainingNode(parent.position.play(move), move: move, san: child.data.san);
        parent.children.add(node);
        load(node, child);
      }
    }
    load(root, game.moves);
    return RepertoireTraining._(root, side, random ?? Random());
  }

  final TrainingNode root;
  final chess.Side side;
  final Random _random;
  TrainingNode current;
  int mistakes = 0;
  int hints = 0;
  int userMoves = 0;
  int plies = 0;

  bool get complete => current.children.isEmpty;
  bool get canGrade => complete && userMoves > 0;
  bool get remembered => mistakes == 0 && hints == 0;

  void _advanceOpponent() {
    while (!complete && current.position.turn != side) {
      current = current.children[_random.nextInt(current.children.length)];
      plies++;
    }
  }

  List<String> hint() {
    if (complete) return const [];
    hints++;
    return current.children.map((node) => node.san).toList();
  }

  /// Accepts any recorded legal continuation, not just the main line.
  bool play(chess.Move move) {
    if (complete || current.position.turn != side) return false;
    final position = current.position;
    if (position.isLegal(move)) {
      for (final child in current.children) {
        if (position.normalizeMove(move) == position.normalizeMove(child.move!)) {
          current = child;
          userMoves++;
          plies++;
          _advanceOpponent();
          return true;
        }
      }
    }
    mistakes++;
    return false;
  }
}
