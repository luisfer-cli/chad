import 'package:chad/features/board/board_transition.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter_test/flutter_test.dart';

void main() {
  chess.Position position(String fen) => chess.Chess.fromSetup(chess.Setup.parseFen(fen));
  chess.Position move(chess.Position from, String uci) {
    final candidate = chess.NormalMove.fromUci(uci);
    expect(from.isLegal(candidate), isTrue, reason: uci);
    return from.play(candidate);
  }

  test('identifica jugadas hacia delante y hacia atrás; no anima saltos', () {
    final initial = chess.Chess.initial;
    final e4 = move(initial, 'e2e4');
    final e5 = move(e4, 'e7e5');
    final forward = boardTransition(initial, e4).single;
    expect((forward.from.name, forward.to.name), ('e2', 'e4'));
    final reverse = boardTransition(e4, initial).single;
    expect((reverse.from.name, reverse.to.name), ('e4', 'e2'));
    expect(boardTransition(initial, e5), isEmpty);
  });

  test('anima las dos piezas del enroque', () {
    final start = position('r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1');
    final end = move(start, 'e1g1');
    final motions = boardTransition(start, end);
    expect(motions.map((item) => '${item.from.name}-${item.to.name}'), containsAll(['e1-g1', 'h1-f1']));
    expect(motions, hasLength(2));
  });

  test('identifica captura al paso y promoción en ambas direcciones', () {
    final ep = position('4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1');
    final afterEp = move(ep, 'e5d6');
    expect(boardTransition(ep, afterEp).single.to.name, 'd6');
    final promotion = position('4k3/P7/8/8/8/8/8/4K3 w - - 0 1');
    final queen = move(promotion, 'a7a8q');
    expect(boardTransition(promotion, queen).single.piece.role, chess.Role.pawn);
    expect(boardTransition(queen, promotion).single.piece.role, chess.Role.queen);
  });
}
