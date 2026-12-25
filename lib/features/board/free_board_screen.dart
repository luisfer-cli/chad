import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../analysis/game_review_screen.dart';

class FreeBoardScreen extends StatefulWidget {
  const FreeBoardScreen({super.key});

  @override
  State<FreeBoardScreen> createState() => _FreeBoardScreenState();
}

class _FreeBoardScreenState extends State<FreeBoardScreen> {
  chess.Position _position = chess.Chess.initial;
  int? _selected;
  bool _flipped = false;
  final _history = <String>[];

  void _tap(int index) {
    setState(() {
      if (_selected == null) {
        final piece = _position.board.pieceAt(chess.Square(index));
        if (piece?.color == _position.turn) _selected = index;
        return;
      }
      final move = chess.NormalMove(from: chess.Square(_selected!), to: chess.Square(index));
      if (_position.isLegal(move)) {
        final (next, san) = _position.makeSan(move);
        _history.add(san);
        _position = next;
        _selected = null;
      } else {
        final piece = _position.board.pieceAt(chess.Square(index));
        _selected = piece?.color == _position.turn ? index : null;
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(12), children: [
        ListTile(
          title: const Text('Tablero de análisis'),
          subtitle: Text('${_position.turn == chess.Side.white ? 'Juegan blancas' : 'Juegan negras'} · ${_history.length} medias jugadas'),
          trailing: IconButton(tooltip: 'Girar', onPressed: () => setState(() => _flipped = !_flipped),
              icon: const Icon(Icons.rotate_90_degrees_ccw)),
        ),
        AspectRatio(aspectRatio: 1, child: GridView.builder(
          physics: const NeverScrollableScrollPhysics(),
          itemCount: 64,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8),
          itemBuilder: (context, visual) {
            final row = visual ~/ 8;
            final col = visual % 8;
            final file = _flipped ? 7 - col : col;
            final rank = _flipped ? row : 7 - row;
            final index = rank * 8 + file;
            final piece = _position.board.pieceAt(chess.Square(index));
            const symbols = {'K':'♔','Q':'♕','R':'♖','B':'♗','N':'♘','P':'♙',
              'k':'♚','q':'♛','r':'♜','b':'♝','n':'♞','p':'♟'};
            final glyph = piece == null ? '' : symbols[piece.fenChar[0]] ?? '';
            return GestureDetector(
              onTap: () => _tap(index),
              child: Container(
                color: _selected == index ? Colors.amber : (row + col).isEven
                    ? const Color(0xFFEEEED2) : const Color(0xFF769656),
                alignment: Alignment.center,
                child: FittedBox(child: Text(glyph, style: TextStyle(fontSize: 40,
                  color: piece?.color == chess.Side.white ? Colors.white : const Color(0xFF202020)))),
              ),
            );
          },
        )),
        const SizedBox(height: 8),
        Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
          OutlinedButton.icon(onPressed: () => setState(() {
            _position = chess.Chess.initial; _selected = null; _history.clear();
          }), icon: const Icon(Icons.restart_alt), label: const Text('Nueva posición')),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => StockfishAnalysisScreen(fen: _position.fen))),
            icon: const Icon(Icons.psychology_alt), label: const Text('Analizar'),
          ),
        ]),
        if (_history.isNotEmpty) Padding(
          padding: const EdgeInsets.all(12),
          child: SelectableText(_history.asMap().entries.map((entry) =>
            '${entry.key ~/ 2 + 1}${entry.key.isEven ? '.' : '...'} ${entry.value}').join(' ')),
        ),
      ]);
}
