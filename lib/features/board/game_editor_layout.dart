part of 'game_editor.dart';

// Keep Android's touch target size even when the host theme uses dense controls.
const _editorTarget = 48.0;
const _transportWidth = 4 * _editorTarget + 12;

class _EditorLayout extends StatelessWidget {
  const _EditorLayout({required this.toolbar, required this.invalid, required this.navigation,
    required this.tools, required this.topPlayer, required this.bottomPlayer, required this.status,
    required this.board, required this.details, required this.viewportHeight, required this.eco});
  final Widget toolbar, navigation, tools, status, details, eco;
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
    final statusSpace = 3 * MediaQuery.textScalerOf(context).scale(14) + 12;
    final boardSide = math.max(0.0, math.min(height - statusSpace,
      math.min(640.0, constraints.maxWidth - _transportWidth - 12)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (invalid) const Padding(padding: EdgeInsetsDirectional.only(bottom: 8), child: Text(
        'No se pudo interpretar toda la partida. El tablero es de solo lectura para proteger el PGN original.')),
      if (split)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: boardSide, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [eco, _BoardSize(side: boardSide, child: board), status])),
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
          eco,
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
    required this.legalTargets, required this.shapes, required this.suggestedMove, required this.onSquare, this.moveMark});
  final chess.Position position;
  final bool flipped;
  final int? selected;
  final Set<int> legalTargets;
  final List<chess.PgnCommentShape> shapes;
  final chess.NormalMove? suggestedMove;
  final ValueChanged<int>? onSquare;
  final BoardMoveMark? moveMark;

  @override
  Widget build(BuildContext context) {
    final suggested = suggestedMove;
    return Semantics(label: suggested == null ? null : 'Stockfish sugiere ${suggested.from.name} a ${suggested.to.name}',
      child: ChessBoard(position: position, flipped: flipped, selected: selected,
        maxSide: context.dependOnInheritedWidgetOfExactType<_BoardSize>()?.side, moveMark: moveMark,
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
  const _PositionStatus({required this.turn, required this.move, this.grade});
  final chess.Side turn;
  final String? move;
  final MoveGrade? grade;

  @override
  Widget build(BuildContext context) {
    final label = turn == chess.Side.white ? 'Juegan blancas' : 'Juegan negras';
    final style = Theme.of(context).textTheme.labelMedium;
    final move = this.move;
    return Semantics(liveRegion: true, child: Padding(padding: const EdgeInsets.symmetric(vertical: 4),
      child: Center(child: MarkedMoveText(move == null ? label : '$label · $move',
        grade: move == null ? null : grade, style: style))));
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
    required this.onTool, required this.onFlip, this.editing});
  final Widget? editing;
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
          if (editing case final menu?) menu,
          _EditorIcon(label: 'Girar tablero', icon: Icons.swap_vert, onPressed: onFlip, order: 5),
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
  const _EditorActions({required this.hostActions, required this.hideMoves,
    required this.onToggleMoves, required this.variations, required this.onVariation});
  final List<Widget> hostActions;
  final bool hideMoves;
  final VoidCallback onToggleMoves;
  final List<_Node> variations;
  final ValueChanged<_Node> onVariation;

  @override
  Widget build(BuildContext context) => Semantics(container: true, explicitChildNodes: true,
    label: 'Acciones de la partida', child: FocusTraversalGroup(policy: OrderedTraversalPolicy(), child: Wrap(
      alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (var index = 0; index < hostActions.length; index++)
          FocusTraversalOrder(order: NumericFocusOrder(index.toDouble()), child: Semantics(
            sortKey: OrdinalSortKey(index.toDouble()), child: hostActions[index])),
        _EditorIcon(label: hideMoves ? 'Mostrar jugadas' : 'Ocultar jugadas',
          icon: hideMoves ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          selected: hideMoves, onPressed: onToggleMoves, order: 25),
        FocusTraversalOrder(order: const NumericFocusOrder(26), child: Semantics(button: true,
            sortKey: const OrdinalSortKey(26), child: SizedBox(width: _editorTarget, height: _editorTarget,
              child: PopupMenuButton<_Node>(tooltip: 'Elegir variante', enabled: variations.length > 1,
                onSelected: onVariation,
                icon: const ExcludeSemantics(child: Icon(Icons.alt_route)),
                itemBuilder: (_) => [for (final move in variations) PopupMenuItem(value: move,
                  child: MarkedMoveText('${move.san}${move.grade?.glyph ?? ''}', grade: move.grade))])))),
      ],
    )));
}

class _PgnEditMenu extends StatelessWidget {
  const _PgnEditMenu({this.onUndo, this.onRedo, this.onRead, this.onComment, this.onRate});
  final VoidCallback? onUndo, onRedo, onRead, onComment, onRate;

  @override
  Widget build(BuildContext context) => FocusTraversalOrder(order: const NumericFocusOrder(4),
    child: Semantics(button: true, sortKey: const OrdinalSortKey(4),
      child: SizedBox.square(dimension: _editorTarget, child: PopupMenuButton<VoidCallback>(
        tooltip: onComment == null ? 'Comentarios' : 'Edición del PGN',
        icon: ExcludeSemantics(child: Icon(onComment == null ? Icons.notes : Icons.edit_note)),
        onSelected: (action) => action(),
        itemBuilder: (_) => [
          if (onComment != null) ...[
            PopupMenuItem(value: onUndo, enabled: onUndo != null, child: const Text('Deshacer')),
            PopupMenuItem(value: onRedo, enabled: onRedo != null, child: const Text('Rehacer')),
            const PopupMenuDivider(),
            PopupMenuItem(value: onComment, child: const Text('Añadir comentario')),
          ],
          PopupMenuItem(value: onRead, enabled: onRead != null, child: const Text('Ver comentarios')),
          if (onComment != null)
            PopupMenuItem(value: onRate, enabled: onRate != null, child: const Text('Calificar jugada')),
        ],
      )),
    ));
}

class _MoveRatingDialog extends StatelessWidget {
  const _MoveRatingDialog();

  @override
  Widget build(BuildContext context) => SimpleDialog(title: const Text('Calificar jugada'), children: [
    for (final grade in const [MoveGrade.brilliant, MoveGrade.good, MoveGrade.interesting,
      MoveGrade.inaccuracy, MoveGrade.mistake, MoveGrade.blunder, null])
      SimpleDialogOption(onPressed: () => Navigator.pop(context, grade?.nag ?? 0),
        child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 44),
          child: Align(alignment: AlignmentDirectional.centerStart,
            child: MarkedMoveText(grade == null ? 'Quitar calificación' : '${grade.glyph}  ${grade.label}', grade: grade)))),
  ]);
}

class _MoveTreeResult extends StatelessWidget {
  const _MoveTreeResult(this.result);
  final String result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(shape: const StadiumBorder(), color: theme.colorScheme.primaryContainer,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), child: Text(
        displayGameResult(result), semanticsLabel: switch (result) {
          '1-0' => 'Victoria de blancas', '0-1' => 'Victoria de negras', _ => 'Tablas',
        }, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onPrimaryContainer),
      )));
  }
}

class _InlinePositionNotes extends StatelessWidget {
  const _InlinePositionNotes({required this.notes, required this.onRead});
  final List<(int, String)> notes;
  final VoidCallback onRead;

  @override
  Widget build(BuildContext context) {
    final excerpt = notes.first.$2.replaceAll(RegExp(r'\s+'), ' ');
    final firstWords = excerpt.split(' ').take(18).join(' ');
    return Card.filled(child: ListTile(minTileHeight: 48,
      leading: const ExcludeSemantics(child: Icon(Icons.format_quote)),
      title: Text(firstWords == excerpt ? excerpt : '$firstWords…'),
      trailing: const ExcludeSemantics(child: Icon(Icons.chevron_right)),
      onTap: onRead,
    ));
  }
}

class _EditorDetails extends StatelessWidget {
  const _EditorDetails({this.moveTree, this.comments, this.analysis});
  final Widget? moveTree, comments, analysis;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    if (moveTree case final tree?) Card(key: const ValueKey('move-tree-panel'), clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(constraints: BoxConstraints(maxHeight: math.min(MediaQuery.sizeOf(context).height * .21, 160)),
        child: tree)),
    if (analysis case final panel?) panel,
    if (comments case final notes?) notes,
  ]);
}
