import 'dart:async';

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/pgn_database.dart';
import '../../services/database_store.dart';
import '../board/game_editor.dart';
import '../library/create_game_screen.dart';
import '../library/workspace_controls.dart';
import 'full_game_analysis_screen.dart';
import 'practice_screen.dart';
import 'stockfish_panel.dart';

export 'stockfish_panel.dart' show StockfishPanel;

class GameReviewScreen extends StatefulWidget {
  const GameReviewScreen({required this.game, this.initialFen, this.onPositionChanged,
    this.onPreviousGame, this.onNextGame, this.gameNumber, this.gameCount,
    this.noteIdentity, this.onSavePgn, this.onReference, super.key});
  final PgnGame game;
  final String? initialFen, noteIdentity;
  final Future<void> Function(String raw)? onSavePgn;
  final ValueChanged<String>? onPositionChanged;
  final ValueChanged<chess.Position>? onReference;
  final VoidCallback? onPreviousGame, onNextGame;
  final int? gameNumber, gameCount;

  @override
  State<GameReviewScreen> createState() => _GameReviewScreenState();
}

class _GameReviewScreenState extends State<GameReviewScreen> {
  final _editor = GameEditorController();
  chess.Position? _position;
  late String _editorSource = widget.game.raw;
  late String _savedPgn = widget.game.raw;
  late String _draftPgn = widget.game.raw;
  late String? _resumeFen = widget.initialFen;
  late PgnGame _display = widget.game;
  int _editorRevision = 0;
  String _note = '', _savedNote = '';
  bool _noteReady = false, _saving = false, _discardPrompt = false;
  String? _feedback;

  bool get _editable => widget.onSavePgn != null;
  bool get _dirty => _draftPgn != _savedPgn || _note != _savedNote;
  String get _legacyNoteKey => 'game_note_${widget.game.event}_${widget.game.white}_${widget.game.black}';
  String get _noteKey => widget.noteIdentity == null ? _legacyNoteKey : 'game_note_v2_${widget.noteIdentity}';
  PgnGame get _currentGame => PgnGame.parseAll(_draftPgn).firstOrNull ?? widget.game;

  @override
  void initState() {
    super.initState();
    try {
      _position = chess.PgnGame.startingPosition(chess.PgnGame.parsePgn(widget.game.raw).headers);
    } catch (_) { /* Invalid games still open with the editor's read-only guard. */ }
    unawaited(_loadNote());
  }

  Future<void> _loadNote() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _savedNote = _note = prefs.getString(_noteKey) ?? prefs.getString(_legacyNoteKey) ?? '';
        _noteReady = true;
      });
    } catch (_) {
      if (mounted) setState(() => _feedback = 'No se pudo cargar la nota local.');
    }
  }

  void _changed(String raw) {
    final wasDirty = _dirty;
    _draftPgn = raw;
    if (wasDirty != _dirty || _feedback != null) setState(() => _feedback = null);
  }

  Future<void> _save() async {
    if (_saving || !_dirty) return;
    final raw = _draftPgn, note = _note;
    setState(() { _saving = true; _feedback = null; });
    try {
      if (raw != _savedPgn && widget.onSavePgn != null) {
        await widget.onSavePgn!(raw);
        if (!mounted) return;
        _savedPgn = raw;
      }
      if (note != _savedNote) {
        final prefs = await SharedPreferences.getInstance();
        if (!await prefs.setString(_noteKey, note)) throw StateError('No se pudo guardar la nota.');
        if (!mounted) return;
        _savedNote = note;
      }
      setState(() => _feedback = 'Cambios guardados.');
    } catch (_) {
      if (mounted) setState(() => _feedback = 'No se pudieron guardar todos los cambios. El borrador sigue abierto.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editMetadata() async {
    final game = _currentGame;
    final fields = await Navigator.of(context).push<Map<String, String>>(MaterialPageRoute(
      builder: (_) => CreateGameScreen(game: game, metadataOnly: true)));
    if (!mounted || fields == null) return;
    final raw = DatabaseStore.editedGamePgn(game, white: fields['white']!, black: fields['black']!,
      event: fields['event']!, date: fields['date']!, result: fields['result']!, moves: fields['moves']!);
    final parsed = PgnGame.parseAll(raw);
    if (parsed.length != 1) {
      setState(() => _feedback = 'No se pudieron aplicar esos datos.');
      return;
    }
    setState(() {
      _resumeFen = _position?.fen;
      _draftPgn = _editorSource = parsed.single.raw;
      _display = parsed.single;
      _editorRevision++;
      _feedback = null;
    });
  }

  Future<void> _editNote() async {
    final note = await showDialog<String>(context: context, builder: (_) => _ReviewNoteDialog(initial: _note));
    if (mounted && note != null) setState(() { _note = note; _feedback = null; });
  }

  Future<void> _leave(VoidCallback action) async {
    if (_saving || _discardPrompt) return;
    if (!_dirty) { action(); return; }
    _discardPrompt = true;
    try {
      final discard = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Cambios sin guardar'),
        content: const Text('¿Descartar el borrador de esta partida y salir?'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Seguir editando')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Descartar'))],
      ));
      if (mounted && discard == true) action();
    } finally { _discardPrompt = false; }
  }

  void _practice() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PracticeScreen(game: _currentGame)));
  void _analyze() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FullGameAnalysisScreen(game: _currentGame)));

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_dirty && !_saving,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) unawaited(_leave(() => Navigator.of(context).pop()));
    },
    child: Scaffold(
      appBar: AppBar(title: Text(_editable ? 'Partida' : 'Revisar partida'), actions: [
        if (widget.gameCount != null || widget.onPreviousGame != null || widget.onNextGame != null) ...[
          WorkspaceIcon('Partida anterior', Icons.skip_previous, widget.onPreviousGame == null || _saving
            ? null : () => _leave(widget.onPreviousGame!)),
          if (widget.gameCount != null) Center(child: Text('${widget.gameNumber}/${widget.gameCount}')),
          WorkspaceIcon('Partida siguiente', Icons.skip_next, widget.onNextGame == null || _saving
            ? null : () => _leave(widget.onNextGame!)),
        ],
        WorkspaceIcon('Guardar cambios', _dirty ? Icons.save_outlined : Icons.check,
          _dirty && !_saving ? _save : null),
      ]),
      body: SafeArea(top: false, child: LayoutBuilder(builder: (context, viewport) => ListView(
        padding: const EdgeInsets.all(8), children: [
          StockfishPanel(position: _position ?? chess.Chess.initial, available: _position != null,
            useLineLabel: (index) => 'Añadir línea $index al borrador',
            onUseLine: _editable && !_saving ? (fen, moves) {
              if (!_editor.addEngineLine(fen, moves)) {
                setState(() => _feedback = 'La línea ya no corresponde a esta posición.');
              }
            } : null,
            builder: (context, toggle, analysis, engineMove) => Padding(padding: const EdgeInsets.all(8),
              child: GameEditor(key: ValueKey(_editorRevision), initialPgn: _editorSource,
                initialFen: _resumeFen, controller: _editor, readOnly: !_editable || _saving,
                onChanged: (_) {}, onPgnChanged: _changed,
                viewportHeight: viewport.hasBoundedHeight ? viewport.maxHeight - 32 : null,
                onPositionChanged: (position) {
                  setState(() => _position = position);
                  widget.onPositionChanged?.call(position.fen);
                },
                analysis: _position == null ? null : analysis, engineMove: engineMove,
                toolbarActions: [
                  if (_position != null) toggle,
                  if (widget.onReference case final open?)
                    if (_position case final position?)
                      WorkspaceIcon('Referencia de aperturas', Icons.account_tree_outlined, () => open(position)),
                  if (_editable) WorkspaceIcon('Datos de la partida', Icons.badge_outlined, _saving ? null : _editMetadata),
                  WorkspaceIcon('Nota personal', Icons.sticky_note_2_outlined, !_noteReady || _saving ? null : _editNote),
                  WorkspaceIcon('Practicar línea principal', Icons.school_outlined, _practice),
                  WorkspaceIcon('Analizar partida completa', Icons.analytics_outlined, _analyze),
                ],
              ))),
          if (_saving) const LinearProgressIndicator(semanticsLabel: 'Guardando cambios'),
          if (_feedback case final label?) WorkspaceNotice(label),
          _ReviewSummary(game: _display, note: _note, canEditNote: _noteReady && !_saving, onNote: _editNote),
        ],
      ))),
    ),
  );
}

class _ReviewSummary extends StatelessWidget {
  const _ReviewSummary({required this.game, required this.note, required this.canEditNote, required this.onNote});
  final PgnGame game;
  final String note;
  final bool canEditNote;
  final VoidCallback onNote;

  @override
  Widget build(BuildContext context) => Card.filled(child: Padding(padding: const EdgeInsets.all(16),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${game.white} – ${game.black}', style: Theme.of(context).textTheme.titleMedium),
      Text('${game.event} · ${game.result}'),
      if (note.isNotEmpty) ...[const Divider(), SelectableText(note)],
      TextButton.icon(onPressed: canEditNote ? onNote : null,
        icon: const ExcludeSemantics(child: Icon(Icons.sticky_note_2_outlined)),
        label: Text(note.isEmpty ? 'Añadir nota personal' : 'Editar nota personal')),
    ]),
  ));
}

class _ReviewNoteDialog extends StatefulWidget {
  const _ReviewNoteDialog({required this.initial});
  final String initial;
  @override
  State<_ReviewNoteDialog> createState() => _ReviewNoteDialogState();
}

class _ReviewNoteDialogState extends State<_ReviewNoteDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  @override
  void dispose() { _controller.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => AlertDialog(scrollable: true, title: const Text('Nota personal'),
    content: TextField(controller: _controller, minLines: 3, maxLines: 8,
      textCapitalization: TextCapitalization.sentences, keyboardType: TextInputType.multiline,
      decoration: const InputDecoration(labelText: 'Nota', helperText: 'Solo en este dispositivo')),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
      FilledButton(onPressed: () => Navigator.pop(context, _controller.text.trim()), child: const Text('Aplicar'))]);
}
