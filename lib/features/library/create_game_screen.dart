import 'package:flutter/material.dart';

import '../../models/pgn_database.dart';
import '../board/game_editor.dart';

class CreateGameScreen extends StatefulWidget {
  const CreateGameScreen({this.game, this.onSave, this.metadataOnly = false, super.key});
  final PgnGame? game;
  final bool metadataOnly;
  final Future<void> Function(Map<String, String>)? onSave;

  @override
  State<CreateGameScreen> createState() => _CreateGameScreenState();
}

class _CreateGameScreenState extends State<CreateGameScreen> {
  final _formKey = GlobalKey<FormState>();
  final _white = TextEditingController();
  final _black = TextEditingController();
  final _event = TextEditingController(text: 'Partida casual');
  final _date = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10).replaceAll('-', '.'));
  final _moves = TextEditingController();
  String _result = '*';
  late bool _editingMetadata;
  late bool _hasBoard;
  Map<String, String>? _metadataBeforeEdit;
  bool _saving = false;
  bool _saveFailed = false;

  @override
  void initState() {
    super.initState();
    final game = widget.game;
    _editingMetadata = game == null || widget.metadataOnly;
    _hasBoard = game != null && !widget.metadataOnly;
    if (game != null) {
      _white.text = game.white;
      _black.text = game.black;
      _event.text = game.event;
      _date.text = game.tags['Date'] ?? '';
      _moves.text = game.rawMoveText.trim().replaceFirst(RegExp(r'(?:^|\s+)(1-0|0-1|1/2-1/2|\*)\s*$'), '');
      _result = ['*', '1-0', '0-1', '1/2-1/2'].contains(game.result) ? game.result : '*';
    }
  }

  @override
  void dispose() {
    _white.dispose(); _black.dispose(); _event.dispose(); _date.dispose(); _moves.dispose();
    super.dispose();
  }

  void _openMetadata() {
    _metadataBeforeEdit = {
      'white': _white.text, 'black': _black.text, 'event': _event.text,
      'date': _date.text, 'result': _result,
    };
    setState(() => _editingMetadata = true);
  }

  void _cancelMetadata() {
    final previous = _metadataBeforeEdit;
    if (previous != null) {
      _white.text = previous['white']!;
      _black.text = previous['black']!;
      _event.text = previous['event']!;
      _date.text = previous['date']!;
      _result = previous['result']!;
    }
    setState(() { _metadataBeforeEdit = null; _editingMetadata = false; });
  }

  void _continueToBoard() {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() { _metadataBeforeEdit = null; _editingMetadata = false; _hasBoard = true; });
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) {
      setState(() => _editingMetadata = true);
      return;
    }
    final data = {
      'white': _white.text.trim(), 'black': _black.text.trim(),
      'event': _event.text.trim(), 'date': _date.text.trim(),
      'result': _result, 'moves': _moves.text.trim(),
    };
    final save = widget.onSave;
    final navigator = Navigator.of(context);
    if (save != null) {
      setState(() { _saving = true; _saveFailed = false; });
      try {
        await save(data);
      } catch (_) {
        if (mounted) setState(() { _saving = false; _saveFailed = true; });
        return;
      }
      if (!mounted) return;
    }
    navigator.pop(data);
  }

  @override
  Widget build(BuildContext context) => WillPopScope(
    onWillPop: () async {
      if (_saving) return false;
      if (_editingMetadata && _hasBoard) { _cancelMetadata(); return false; }
      return true;
    },
    child: Scaffold(
      appBar: AppBar(title: Text(_editingMetadata ? 'Datos de la partida' :
        (widget.game == null ? 'Crear partida' : 'Editar partida'))),
      body: IndexedStack(index: _editingMetadata ? 0 : 1, children: [
        Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            TextFormField(controller: _white, decoration: const InputDecoration(labelText: 'Blancas'),
              textCapitalization: TextCapitalization.words, textInputAction: TextInputAction.next,
              validator: _required),
            TextFormField(controller: _black, decoration: const InputDecoration(labelText: 'Negras'),
              textCapitalization: TextCapitalization.words, textInputAction: TextInputAction.next,
              validator: _required),
            TextFormField(controller: _event, decoration: const InputDecoration(labelText: 'Evento'),
              textCapitalization: TextCapitalization.sentences, textInputAction: TextInputAction.next),
            TextFormField(controller: _date, decoration: const InputDecoration(labelText: 'Fecha (AAAA.MM.DD)'),
              keyboardType: TextInputType.datetime, textInputAction: TextInputAction.done),
            DropdownButtonFormField<String>(
              key: ValueKey(_result), initialValue: _result,
              decoration: const InputDecoration(labelText: 'Resultado'),
              items: const [
                DropdownMenuItem(value: '*', child: Text('En curso (*)')),
                DropdownMenuItem(value: '1-0', child: Text('Ganan blancas (1-0)')),
                DropdownMenuItem(value: '0-1', child: Text('Ganan negras (0-1)')),
                DropdownMenuItem(value: '1/2-1/2', child: Text('Tablas (½-½)')),
              ],
              onChanged: (value) { if (value != null) setState(() => _result = value); },
            ),
            const SizedBox(height: 24),
            FilledButton(onPressed: widget.metadataOnly ? _save : _continueToBoard,
              child: Text(widget.metadataOnly || _hasBoard ? 'Aplicar' : 'Continuar al tablero')),
            if (_hasBoard) TextButton(onPressed: _cancelMetadata, child: const Text('Cancelar')),
          ]),
        ),
        if (!widget.metadataOnly) ListView(padding: const EdgeInsets.all(8), children: [
          if (_saveFailed) Semantics(liveRegion: true,
            child: const Text('No se pudo guardar. Tu borrador sigue abierto; vuelve a intentarlo.')),
          if (_saving) const LinearProgressIndicator(semanticsLabel: 'Guardando partida'),
          Card(child: Padding(padding: const EdgeInsets.all(8), child: GameEditor(
            initialPgn: widget.game?.raw,
            readOnly: _saving,
            onChanged: (moves) => _moves.text = moves,
            toolbarActions: [
              IconButton(tooltip: 'Editar datos de la partida', onPressed: _saving ? null : _openMetadata,
                icon: const Icon(Icons.edit_note)),
              IconButton(tooltip: 'Guardar partida', onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_outlined)),
            ],
          ))),
        ]),
      ]),
    ),
  );

  String? _required(String? value) => value == null || value.trim().isEmpty ? 'Campo obligatorio' : null;
}
