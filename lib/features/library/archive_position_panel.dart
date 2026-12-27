import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../analysis/opening_reference_results.dart';
import '../board/chess_board.dart';
import '../board/eco_label.dart';
import 'workspace_controls.dart';

class ArchivePositionPanel extends StatelessWidget {
  const ArchivePositionPanel({required this.position, required this.line,
    required this.filtered, required this.loading, required this.failed, this.progress,
    required this.reference, required this.onClose, required this.onPlay, required this.onMove,
    required this.onToggleFilter, required this.onRetry, this.onPrevious, this.onNext,
    this.onReset, super.key});

  final chess.Position position;
  final List<chess.Position> line;
  final bool filtered, loading, failed;
  final double? progress;
  final OpeningReferenceResults? reference;
  final VoidCallback onClose, onToggleFilter, onRetry;
  final VoidCallback? onPrevious, onNext, onReset;
  final ValueChanged<String> onPlay;
  final ValueChanged<chess.Move> onMove;

  @override
  Widget build(BuildContext context) => SafeArea(top: false, bottom: false, child: Column(children: [
    Padding(padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 8, 0), child: Row(children: [
      Expanded(child: Semantics(header: true, child: Text('Tablero de posiciones',
        style: Theme.of(context).textTheme.titleMedium))),
      WorkspaceIcon('Cerrar tablero lateral', Icons.close, onClose),
    ])),
    const Divider(height: 1),
    Expanded(child: CustomScrollView(primary: false, slivers: [
      SliverPadding(padding: const EdgeInsets.all(12), sliver: SliverList.list(children: [
        EcoLabel(positions: line),
        _PositionBoard(position: position, onMove: onMove),
        Wrap(alignment: WrapAlignment.center, children: [
          WorkspaceIcon('Posición anterior', Icons.chevron_left, onPrevious),
          WorkspaceIcon('Posición siguiente', Icons.chevron_right, onNext, order: 1),
          WorkspaceIcon('Volver a la posición inicial', Icons.restart_alt, onReset, order: 2),
        ]),
        Align(alignment: AlignmentDirectional.centerStart, child: TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)), onPressed: onToggleFilter,
          child: Text(filtered ? 'Quitar filtro de posición' : 'Filtrar por esta posición'))),
        if (loading && filtered) ...[
          const WorkspaceNotice('Buscando partidas para esta posición…'),
          LinearProgressIndicator(value: progress, semanticsLabel: 'Progreso de la búsqueda por posición'),
        ] else if (failed && filtered)
          WorkspaceNotice('No se pudo consultar la posición.', action: TextButton(
            onPressed: onRetry, child: const Text('Reintentar')))
        else if (filtered && reference != null)
          OpeningReferenceSummary(results: reference!, filtered: true),
      ])),
      if (filtered && !loading && !failed && reference != null)
        SliverPadding(padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 12),
          sliver: SliverList.builder(itemCount: reference!.moves.length, itemBuilder: (context, index) {
            final move = reference!.moves[index];
            return OpeningReferenceMoveCard(key: ValueKey(move.san), move: move, onPlay: onPlay);
          })),
    ])),
  ]));
}

class _PositionBoard extends StatefulWidget {
  const _PositionBoard({required this.position, required this.onMove});
  final chess.Position position;
  final ValueChanged<chess.Move> onMove;

  @override
  State<_PositionBoard> createState() => _PositionBoardState();
}

class _PositionBoardState extends State<_PositionBoard> {
  int? _selected;
  Set<int> _targets = const {};

  @override
  void didUpdateWidget(covariant _PositionBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.position.fen != widget.position.fen) {
      _selected = null;
      _targets = const {};
    }
  }

  chess.NormalMove _move(int from, int to) => chess.NormalMove(from: chess.Square(from), to: chess.Square(to));

  Future<void> _square(int index) async {
    final position = widget.position;
    final from = _selected;
    if (from != null && _targets.contains(index)) {
      var move = _move(from, index);
      if (!position.isLegal(move)) {
        final role = await showDialog<chess.Role>(context: context, builder: (context) => SimpleDialog(
          title: const Text('Elegir promoción'), children: [
            for (final (role, label) in const [(chess.Role.queen, 'Dama'), (chess.Role.rook, 'Torre'),
              (chess.Role.bishop, 'Alfil'), (chess.Role.knight, 'Caballo')])
              ListTile(minTileHeight: 48, title: Text(label), onTap: () => Navigator.of(context).pop(role)),
          ]));
        if (!mounted || role == null || position.fen != widget.position.fen) return;
        move = move.withPromotion(role);
      }
      if (position.isLegal(move)) widget.onMove(move);
      return;
    }
    final piece = position.board.pieceAt(chess.Square(index));
    final selected = from != index && piece?.color == position.turn;
    setState(() {
      _selected = selected ? index : null;
      _targets = !selected ? const {} : {for (var to = 0; to < 64; to++)
        if (_isTarget(position, piece!, index, to)) to};
    });
  }

  bool _isTarget(chess.Position position, chess.Piece piece, int from, int to) {
    if (to == from) return false;
    final move = _move(from, to);
    return position.isLegal(move) || (piece.role == chess.Role.pawn && (to ~/ 8 == 0 || to ~/ 8 == 7) &&
      position.isLegal(move.withPromotion(chess.Role.queen)));
  }

  @override
  Widget build(BuildContext context) => ChessBoard(position: widget.position, maxSide: 360,
    selected: _selected, legalTargets: _targets, onSquare: _square);
}
