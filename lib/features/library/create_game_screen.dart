import 'package:flutter/material.dart';

import '../../models/pgn_database.dart';

class CreateGameScreen extends StatefulWidget {
  const CreateGameScreen({this.game, super.key});
  final PgnGame? game;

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

  @override
  void initState() {
    super.initState();
    final game = widget.game;
    if (game != null) {
      _white.text = game.white;
      _black.text = game.black;
      _event.text = game.event;
      _date.text = game.tags['Date'] ?? '';
      _moves.text = game.moves.replaceFirst(RegExp(r'\\s+(1-0|0-1|1/2-1/2|\\*)$'), '');
      _result = ['*', '1-0', '0-1', '1/2-1/2'].contains(game.result) ? game.result : '*';
    }
  }

  @override
  void dispose() {
    _white.dispose(); _black.dispose(); _event.dispose(); _date.dispose(); _moves.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.game == null ? 'Crear partida' : 'Editar partida')),
        body: Form(
          key: _formKey,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            TextFormField(controller: _white, decoration: const InputDecoration(labelText: 'Blancas'),
                validator: _required),
            TextFormField(controller: _black, decoration: const InputDecoration(labelText: 'Negras'),
                validator: _required),
            TextFormField(controller: _event, decoration: const InputDecoration(labelText: 'Evento')),
            TextFormField(controller: _date, decoration: const InputDecoration(labelText: 'Fecha (AAAA.MM.DD)')),
            DropdownButtonFormField<String>(
              initialValue: _result,
              decoration: const InputDecoration(labelText: 'Resultado'),
              items: const [
                DropdownMenuItem(value: '*', child: Text('En curso (*)')),
                DropdownMenuItem(value: '1-0', child: Text('Ganan blancas (1-0)')),
                DropdownMenuItem(value: '0-1', child: Text('Ganan negras (0-1)')),
                DropdownMenuItem(value: '1/2-1/2', child: Text('Tablas (½-½)')),
              ],
              onChanged: (value) { if (value != null) setState(() => _result = value); },
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _moves, minLines: 5, maxLines: 12,
                decoration: const InputDecoration(
                  labelText: 'Jugadas en notación SAN (opcional)',
                  hintText: '1. e4 e5 2. Cf3', border: OutlineInputBorder()),),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () {
                if (!_formKey.currentState!.validate()) return;
                Navigator.of(context).pop({
                  'white': _white.text.trim(), 'black': _black.text.trim(),
                  'event': _event.text.trim(), 'date': _date.text.trim(),
                  'result': _result, 'moves': _moves.text.trim(),
                });
              },
              icon: const Icon(Icons.save), label: Text(widget.game == null ? 'Guardar en la base' : 'Guardar cambios'),
            ),
          ]),
        ),
      );

  String? _required(String? value) => value == null || value.trim().isEmpty ? 'Campo obligatorio' : null;
}
