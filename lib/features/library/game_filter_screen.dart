import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/game_filter.dart';

class GameFilterScreen extends StatefulWidget {
  const GameFilterScreen({required this.initial, super.key});
  final GameFilter initial;
  @override
  State<GameFilterScreen> createState() => _GameFilterScreenState();
}

class _GameFilterScreenState extends State<GameFilterScreen> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _fields;
  late String _result;
  late bool _annotated;

  @override
  void initState() {
    super.initState();
    final f = widget.initial;
    _fields = {
      'white': TextEditingController(text: f.white), 'black': TextEditingController(text: f.black),
      'event': TextEditingController(text: f.event), 'site': TextEditingController(text: f.site),
      'round': TextEditingController(text: f.round), 'eco': TextEditingController(text: f.eco),
      'dateFrom': TextEditingController(text: f.dateFrom), 'dateTo': TextEditingController(text: f.dateTo),
      'yearFrom': TextEditingController(text: f.yearFrom?.toString() ?? ''),
      'yearTo': TextEditingController(text: f.yearTo?.toString() ?? ''),
      'eloFrom': TextEditingController(text: f.eloFrom?.toString() ?? ''),
      'eloTo': TextEditingController(text: f.eloTo?.toString() ?? ''),
      'movesFrom': TextEditingController(text: f.movesFrom?.toString() ?? ''),
      'movesTo': TextEditingController(text: f.movesTo?.toString() ?? ''),
      'sequence': TextEditingController(text: f.sequence),
      'material': TextEditingController(text: f.material),
      'label': TextEditingController(text: f.label),
    };
    _result = f.result;
    _annotated = f.annotatedOnly;
  }

  @override
  void dispose() {
    for (final controller in _fields.values) { controller.dispose(); }
    super.dispose();
  }

  void _apply() {
    if (!_form.currentState!.validate()) return;
    String text(String key) => _fields[key]!.text.trim();
    int? number(String key) => int.tryParse(text(key));
    if (text('dateFrom').isNotEmpty && text('dateTo').isNotEmpty &&
        text('dateFrom').compareTo(text('dateTo')) > 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('La fecha inicial debe preceder a la final.')));
      return;
    }
    for (final pair in [('yearFrom', 'yearTo'), ('eloFrom', 'eloTo'), ('movesFrom', 'movesTo')]) {
      final lower = number(pair.$1), upper = number(pair.$2);
      if (lower != null && upper != null && lower > upper) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('El mínimo no puede superar al máximo.')));
        return;
      }
    }
    Navigator.pop(context, GameFilter(
      white: text('white'), black: text('black'), event: text('event'), site: text('site'),
      round: text('round'), eco: text('eco'), result: _result, sequence: text('sequence'),
      material: text('material'), label: text('label'), dateFrom: text('dateFrom'), dateTo: text('dateTo'),
      yearFrom: number('yearFrom'), yearTo: number('yearTo'), eloFrom: number('eloFrom'),
      eloTo: number('eloTo'), movesFrom: number('movesFrom'), movesTo: number('movesTo'),
      annotatedOnly: _annotated,
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Filtros de partidas'), actions: [
      TextButton(onPressed: () => Navigator.pop(context, const GameFilter()), child: const Text('Limpiar')),
    ]),
    body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: Form(
      key: _form, autovalidateMode: AutovalidateMode.onUserInteraction,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        for (final entry in [('white', 'Blancas'), ('black', 'Negras'), ('event', 'Evento'),
          ('site', 'Lugar'), ('round', 'Ronda'), ('eco', 'ECO'), ('label', 'Etiqueta')])
          TextFormField(controller: _fields[entry.$1], textInputAction: TextInputAction.next,
            decoration: InputDecoration(labelText: entry.$2)),
        DropdownButtonFormField<String>(initialValue: _result,
          decoration: const InputDecoration(labelText: 'Resultado'),
          items: const [
            DropdownMenuItem(value: '', child: Text('Cualquiera')),
            DropdownMenuItem(value: '1-0', child: Text('1-0')),
            DropdownMenuItem(value: '0-1', child: Text('0-1')),
            DropdownMenuItem(value: '1/2-1/2', child: Text('½-½')),
            DropdownMenuItem(value: '*', child: Text('Sin resultado')),
          ], onChanged: (value) { if (value != null) setState(() => _result = value); }),
        for (final entry in [('dateFrom', 'Fecha desde (AAAA.MM.DD)'), ('dateTo', 'Fecha hasta (AAAA.MM.DD)')])
          TextFormField(controller: _fields[entry.$1], keyboardType: TextInputType.datetime,
            textInputAction: TextInputAction.next, decoration: InputDecoration(labelText: entry.$2),
            validator: (value) => value != null && value.isNotEmpty && !isCompletePgnDate(value.trim())
                ? 'Introduce una fecha válida AAAA.MM.DD.' : null),
        for (final entry in [('yearFrom', 'Año desde'), ('yearTo', 'Año hasta'),
          ('eloFrom', 'Elo mínimo (cualquier jugador)'), ('eloTo', 'Elo máximo (cualquier jugador)'),
          ('movesFrom', 'Jugadas mínimas'), ('movesTo', 'Jugadas máximas')])
          TextFormField(controller: _fields[entry.$1], keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next, inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: entry.$2),
            validator: (value) => value != null && value.isNotEmpty && int.tryParse(value) == null
                ? 'Número no válido' : null),
        TextFormField(controller: _fields['sequence'], textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'Secuencia (incluye variantes)',
            helperText: 'SAN sin números. Ejemplo: e4 e5 Nf3')),
        TextFormField(controller: _fields['material'], textInputAction: TextInputAction.done,
          decoration: const InputDecoration(labelText: 'Material presente',
            helperText: 'Al menos estas piezas: KQRBNP blancas, kqrbnp negras.'),
          validator: (value) => value != null && value.isNotEmpty && !RegExp(r'^[KQRBNPkqrbnp]+$').hasMatch(value)
              ? 'Usa solo KQRBNPkqrbnp, sin espacios.' : null),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Solo anotadas'),
          value: _annotated, onChanged: (value) => setState(() => _annotated = value)),
        const SizedBox(height: 16),
        FilledButton(onPressed: _apply, child: const Text('Aplicar filtros')),
      ]),
    ))),
  );
}
