part of 'game_editor.dart';

// Keep Android's touch target size even when the host theme uses dense controls.
const _editorTarget = 48.0;
const _transportWidth = 4 * _editorTarget + 12;

class _EditorLayout extends StatelessWidget {
  const _EditorLayout({required this.toolbar, required this.invalid, required this.navigation,
    required this.tools, required this.topPlayer, required this.bottomPlayer, required this.status,
    required this.board, required this.details, required this.viewportHeight});
  final Widget toolbar, navigation, tools, status, details;
  final _EditorBoard board;
  final bool invalid;
  final double? viewportHeight;
  final String? topPlayer, bottomPlayer;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    final window = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final warningBudget = invalid ? MediaQuery.textScalerOf(context).scale(44) : 0.0;
    final fallbackHeight = window.height - padding.vertical - MediaQuery.viewInsetsOf(context).bottom
        - kToolbarHeight - 32;
    final visibleHeight = (viewportHeight ?? fallbackHeight) - warningBudget;
    final height = constraints.hasBoundedHeight ? math.min(visibleHeight, constraints.maxHeight) : visibleHeight;
    // Split only if a useful board and an entire transport strip fit side by side.
    final split = constraints.maxWidth >= 480 && constraints.maxWidth > window.height && height >= 156;
    final captions = [if (_hasName(topPlayer)) topPlayer!, if (_hasName(bottomPlayer)) bottomPlayer!];
    final statusSpace = 2 * MediaQuery.textScalerOf(context).scale(14) + 8;
    final boardSide = math.max(0.0, math.min(height - statusSpace,
      math.min(640.0, constraints.maxWidth - _transportWidth - 12)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (invalid) const Padding(padding: EdgeInsetsDirectional.only(bottom: 8), child: Text(
        'No se pudo interpretar toda la partida. El tablero es de solo lectura para proteger el PGN original.')),
      if (split)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: boardSide, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [_BoardSize(side: boardSide, child: board), status])),
          const SizedBox(width: 12),
          Expanded(child: SizedBox(height: height, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: SingleChildScrollView(key: const ValueKey('board-sidebar-scroll'), primary: false,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  toolbar, details,
                  for (final name in captions) _PlayerCaption(name),
                ]))),
              const Divider(height: 1),
              Align(alignment: AlignmentDirectional.centerEnd, child: tools),
              Align(alignment: AlignmentDirectional.centerEnd, child: navigation),
            ]))),
        ])
      else Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          toolbar,
          if (_hasName(topPlayer)) _PlayerCaption(topPlayer!),
          board,
          if (_hasName(bottomPlayer)) _PlayerCaption(bottomPlayer!),
          Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8, children: [navigation, tools]),
          status,
          details,
        ]))),
    ]);
  });

  static bool _hasName(String? name) {
    final text = name?.trim();
    return text != null && text.isNotEmpty && text != '?' && text != '-';
  }
}

class _BoardSize extends InheritedWidget {
  const _BoardSize({required this.side, required super.child});
  final double side;

  @override
  bool updateShouldNotify(_BoardSize oldWidget) => side != oldWidget.side;
}

class _EditorBoard extends StatelessWidget {
  const _EditorBoard({required this.position, required this.flipped, required this.selected,
    required this.legalTargets, required this.shapes, required this.suggestedMove, required this.onSquare});
  final chess.Position position;
  final bool flipped;
  final int? selected;
  final Set<int> legalTargets;
  final List<chess.PgnCommentShape> shapes;
  final chess.NormalMove? suggestedMove;
  final ValueChanged<int>? onSquare;

  @override
  Widget build(BuildContext context) {
    final suggested = suggestedMove;
    return Semantics(label: suggested == null ? null : 'Stockfish sugiere ${suggested.from.name} a ${suggested.to.name}',
      child: ChessBoard(position: position, flipped: flipped, selected: selected,
        maxSide: context.dependOnInheritedWidgetOfExactType<_BoardSize>()?.side,
        shapes: [
          ...shapes,
          if (suggested != null) chess.PgnCommentShape(color: chess.CommentShapeColor.blue,
            from: suggested.from, to: suggested.to),
        ], legalTargets: legalTargets, onSquare: onSquare));
  }
}

class _PlayerCaption extends StatelessWidget {
  const _PlayerCaption(this.name);
  final String name;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsetsDirectional.fromSTEB(4, 2, 4, 2),
    child: Text(name, style: Theme.of(context).textTheme.labelMedium));
}

class _PositionStatus extends StatelessWidget {
  const _PositionStatus({required this.turn, required this.move});
  final chess.Side turn;
  final String? move;

  @override
  Widget build(BuildContext context) {
    final label = turn == chess.Side.white ? 'Juegan blancas' : 'Juegan negras';
    return Semantics(liveRegion: true, child: Padding(padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(move == null ? label : '$label · $move', textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.labelMedium)));
  }
}

class _MoveNavigation extends StatelessWidget {
  const _MoveNavigation({required this.onFirst, required this.onPrevious, required this.onNext, required this.onLast});
  final VoidCallback? onFirst, onPrevious, onNext, onLast;

  @override
  Widget build(BuildContext context) => Semantics(container: true, explicitChildNodes: true,
    label: 'Navegación de la partida', child: Material(
      key: const ValueKey('board-navigation-dock'), shape: const StadiumBorder(),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4),
        child: FocusTraversalGroup(policy: OrderedTraversalPolicy(), child: Wrap(
          alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
            _EditorIcon(label: 'Ir al inicio', icon: Icons.first_page, onPressed: onFirst, order: 1),
            Row(mainAxisSize: MainAxisSize.min, children: [
              _EditorIcon(label: 'Anterior', icon: Icons.chevron_left, onPressed: onPrevious, order: 2, emphasized: true),
              _EditorIcon(label: 'Siguiente', icon: Icons.chevron_right, onPressed: onNext, order: 3, emphasized: true),
            ]),
            _EditorIcon(label: 'Ir al final de la línea', icon: Icons.last_page, onPressed: onLast, order: 4),
          ],
        ))),
    ));
}

class _BoardTools extends StatelessWidget {
  const _BoardTools({required this.editable, required this.selected, required this.paletteLink,
    required this.onTool, required this.onFlip});
  final bool editable;
  final _BoardTool selected;
  final LayerLink paletteLink;
  final ValueChanged<_BoardTool> onTool;
  final VoidCallback onFlip;

  @override
  Widget build(BuildContext context) => Semantics(container: true, explicitChildNodes: true,
    label: 'Herramientas del tablero', child: CompositedTransformTarget(link: paletteLink,
      child: FocusTraversalGroup(policy: OrderedTraversalPolicy(), child: Wrap(
        alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (editable)
            for (final (tool, label, icon, order) in const [
              (_BoardTool.move, 'Mover piezas', Icons.touch_app_outlined, 1.0),
              (_BoardTool.arrow, 'Dibujar flecha', Icons.north_east, 2.0),
              (_BoardTool.square, 'Marcar casilla', Icons.crop_square, 3.0),
            ]) _EditorIcon(label: label, icon: icon, onPressed: () => onTool(tool),
              selected: selected == tool, order: order),
          _EditorIcon(label: 'Girar tablero', icon: Icons.swap_vert, onPressed: onFlip, order: 4),
        ],
      ))));
}

class _EditorIcon extends StatelessWidget {
  const _EditorIcon({required this.label, required this.icon, required this.onPressed,
    required this.order, this.selected, this.emphasized = false});
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final double order;
  final bool? selected;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final glyph = ExcludeSemantics(child: Icon(icon, size: emphasized ? 28 : 22));
    const size = BoxConstraints.tightFor(width: _editorTarget, height: _editorTarget);
    final button = selected == true || emphasized
      ? IconButton.filledTonal(tooltip: label, onPressed: onPressed, icon: glyph, isSelected: selected)
      : IconButton(tooltip: label, onPressed: onPressed, icon: glyph, isSelected: selected);
    return FocusTraversalOrder(order: NumericFocusOrder(order), child: Semantics(button: true,
      selected: selected, sortKey: OrdinalSortKey(order), child: ConstrainedBox(constraints: size, child: button)));
  }
}

class _EditorActions extends StatelessWidget {
  const _EditorActions({required this.hostActions, required this.editable, required this.onUndo,
    required this.onRedo, required this.onComment, required this.onRate, required this.onReadComments,
    required this.hideFuture, required this.onToggleFuture, required this.variations, required this.onVariation});
  final List<Widget> hostActions;
  final bool editable, hideFuture;
  final VoidCallback? onUndo, onRedo, onReadComments;
  final VoidCallback onComment, onToggleFuture;
  final ValueChanged<int>? onRate;
  final List<_Node> variations;
  final ValueChanged<_Node> onVariation;

  @override
  Widget build(BuildContext context) => Semantics(container: true, explicitChildNodes: true,
    label: 'Acciones de la partida', child: FocusTraversalGroup(policy: OrderedTraversalPolicy(), child: Wrap(
      alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (var index = 0; index < hostActions.length; index++)
          FocusTraversalOrder(order: NumericFocusOrder(index.toDouble()), child: Semantics(
            sortKey: OrdinalSortKey(index.toDouble()), child: hostActions[index])),
        if (editable) ...[
          _EditorIcon(label: 'Deshacer', icon: Icons.undo, onPressed: onUndo, order: 20),
          _EditorIcon(label: 'Rehacer', icon: Icons.redo, onPressed: onRedo, order: 21),
          _EditorIcon(label: 'Añadir comentario', icon: Icons.add_comment_outlined, onPressed: onComment, order: 22),
          FocusTraversalOrder(order: const NumericFocusOrder(23), child: Semantics(button: true,
            sortKey: const OrdinalSortKey(23), child: SizedBox(width: _editorTarget, height: _editorTarget,
              child: PopupMenuButton<int>(tooltip: 'Calificar jugada', enabled: onRate != null,
                icon: const ExcludeSemantics(child: Icon(Icons.grade_outlined)), onSelected: onRate,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 3, child: Text('!!  Brillante')),
                  PopupMenuItem(value: 1, child: Text('!  Buena')),
                  PopupMenuItem(value: 5, child: Text('!?  Interesante')),
                  PopupMenuItem(value: 6, child: Text('?!  Dudosa')),
                  PopupMenuItem(value: 2, child: Text('?  Error')),
                  PopupMenuItem(value: 4, child: Text('??  Error grave')),
                  PopupMenuItem(value: 0, child: Text('Quitar calificación')),
                ])))),
        ],
        _EditorIcon(label: 'Ver comentarios', icon: Icons.mode_comment_outlined, onPressed: onReadComments, order: 24),
        _EditorIcon(label: hideFuture ? 'Mostrar jugadas siguientes' : 'Ocultar jugadas siguientes',
          icon: hideFuture ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          selected: hideFuture, onPressed: onToggleFuture, order: 25),
        if (variations.length > 1)
          FocusTraversalOrder(order: const NumericFocusOrder(26), child: Semantics(button: true,
            sortKey: const OrdinalSortKey(26), child: SizedBox(width: _editorTarget, height: _editorTarget,
              child: PopupMenuButton<_Node>(tooltip: 'Elegir variante', onSelected: onVariation,
                icon: const ExcludeSemantics(child: Icon(Icons.alt_route)),
                itemBuilder: (_) => [for (final move in variations) PopupMenuItem(value: move, child: Text(move.san))])))),
      ],
    )));
}

class _EditorDetails extends StatelessWidget {
  const _EditorDetails({required this.positions, required this.moveTree, required this.analysis});
  final List<chess.Position> positions;
  final Widget moveTree;
  final Widget? analysis;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Card(key: const ValueKey('move-tree-panel'), clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(constraints: BoxConstraints(maxHeight: math.min(MediaQuery.sizeOf(context).height * .21, 160)),
        child: moveTree)),
    EcoLabel(positions: positions),
    if (analysis case final panel?) panel,
  ]);
}
