import 'dart:convert';
import 'dart:io';

import 'package:dartchess/dartchess.dart' as chess;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../models/pgn_database.dart';
import '../../models/repertoire_training.dart';
import '../../services/repertoire_store.dart';
import '../../services/position_search.dart';
import 'repertoire_practice_screen.dart';
import 'repertoire_editor_screen.dart';

class RepertoireScreen extends StatefulWidget {
  const RepertoireScreen({this.refreshToken = 0, this.loadItems, super.key});
  final int refreshToken;
  final Future<List<RepertoireItem>> Function()? loadItems;
  @override
  State<RepertoireScreen> createState() => _RepertoireScreenState();
}

class _RepertoireScreenState extends State<RepertoireScreen> {
  late final _store = RepertoireStore();
  late Future<List<RepertoireItem>> _items;
  bool _backupBusy = false;
  final _searchController = TextEditingController();
  String _search = '';
  String? _sideFilter;
  bool _dueOnly = false;
  String? _fenFilter;
  Set<String>? _fenMatches;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  void initState() { super.initState(); _reload(); }

  @override
  void didUpdateWidget(covariant RepertoireScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshToken != widget.refreshToken) _reload();
  }

  void _reload() { _fenFilter = null; _fenMatches = null; _items = widget.loadItems?.call() ?? _store.all(); }

  Future<void> _searchPosition() async {
    if (_backupBusy) return;
    final fen = await showDialog<String>(context: context,
      builder: (_) => const _PositionSearchDialog());
    if (!mounted || fen == null) return;
    setState(() => _backupBusy = true);
    try {
      final items = await _store.all();
      final result = await compute(searchPosition, {
        'fen': fen, 'games': items.map((item) => item.raw).toList(),
      });
      if (!mounted) return;
      final indexes = (result['matches'] as List).cast<int>();
      setState(() {
        _fenFilter = fen;
        _fenMatches = indexes.map((index) => items[index].id).toSet();
      });
      final skipped = result['skipped'] as int;
      if (skipped > 0) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
        '$skipped repertorios contienen jugadas no interpretadas; los resultados pueden estar incompletos.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No se pudo buscar la posición. Inténtalo de nuevo.')));
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _exportBackup() async {
    if (_backupBusy) return;
    setState(() => _backupBusy = true);
    try {
      final bytes = utf8.encode(await _store.exportBackup());
      final path = await FilePicker.platform.saveFile(dialogTitle: 'Guardar copia de repertorios',
        fileName: 'chad-repertorios.json', type: FileType.custom,
        allowedExtensions: const ['json'], bytes: bytes);
      if (path == null) return;
      if (!Platform.isAndroid && !Platform.isIOS) await File(path).writeAsBytes(bytes, flush: true);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copia exportada.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo exportar la copia.')));
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _exportPgn(RepertoireItem item) async {
    if (_backupBusy) return;
    setState(() => _backupBusy = true);
    try {
      final bytes = utf8.encode('${item.raw.trim()}\n');
      final path = await FilePicker.platform.saveFile(dialogTitle: 'Exportar repertorio PGN',
        fileName: 'repertorio.pgn', type: FileType.custom,
        allowedExtensions: const ['pgn'], bytes: bytes);
      if (path == null) return;
      if (!Platform.isAndroid && !Platform.isIOS) await File(path).writeAsBytes(bytes, flush: true);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('PGN exportado. Las fechas de repaso se conservan en las copias JSON.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo exportar el PGN.')));
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _importPgn() async {
    if (_backupBusy) return;
    final side = await showDialog<String>(context: context, builder: (context) => SimpleDialog(
      title: const Text('Importar para qué bando'), children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(context, 'white'), child: const Text('Blancas')),
        SimpleDialogOption(onPressed: () => Navigator.pop(context, 'black'), child: const Text('Negras')),
      ]));
    if (!mounted || side == null) return;
    setState(() => _backupBusy = true);
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.custom,
        allowedExtensions: const ['pgn'], withData: true);
      if (result == null) return;
      final bytes = result.files.single.bytes;
      if (bytes == null) throw const FormatException();
      final source = utf8.decode(bytes).trim();
      // The library parser separates games by Event. Require it to avoid silently
      // dropping a headerless prefix when importing several games.
      if (!RegExp(r'^\[Event\s+"').hasMatch(source)) throw const FormatException();
      final games = PgnGame.parseAll(source);
      if (games.isEmpty) throw const FormatException();
      for (final game in games) {
        RepertoireTraining.fromPgn(game.raw, side == 'white' ? chess.Side.white : chess.Side.black);
      }
      final added = await _store.addMany(games.map((game) => game.raw).toList(), side);
      if (!mounted) return;
      setState(_reload);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
        '$added repertorios importados; se omitieron duplicados exactos.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(
        'No se pudo importar. Comprueba que cada partida tenga cabecera Event y jugadas válidas.')));
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _restoreBackup() async {
    if (_backupBusy) return;
    setState(() => _backupBusy = true);
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.custom,
        allowedExtensions: const ['json'], withData: true);
      if (result == null || !mounted) return;
      final bytes = result.files.single.bytes;
      if (bytes == null) throw const FormatException();
      final source = utf8.decode(bytes);
      final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Restaurar repertorios'),
        content: const Text('Se sustituirán todos los repertorios y sus fechas de repaso actuales. Exporta una copia antes de continuar.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Restaurar')),
        ],
      ));
      if (confirmed != true || !mounted) return;
      await _store.restoreBackup(source);
      if (!mounted) return;
      setState(_reload);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copia restaurada.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No se pudo restaurar la copia. Los repertorios actuales no se modificaron.')));
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _create() async {
    final choice = await showDialog<(String, String)>(context: context,
      builder: (_) => const _CreateRepertoireDialog());
    if (!mounted || choice == null) return;
    final name = choice.$1.trim().replaceAll(RegExp(r'["\\\r\n]'), '');
    if (name.isEmpty) return;
    try {
      final added = await _store.add('[Event "$name"]\n[Result "*"]\n\n*', choice.$2);
      if (!mounted) return;
      setState(_reload);
      if (!added) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Ya existe un repertorio vacío con ese nombre y bando.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No se pudo crear el repertorio. Inténtalo de nuevo.')));
    }
  }

  Future<void> _edit(RepertoireItem item) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => RepertoireEditorScreen(item: item)));
    if (mounted) setState(_reload);
  }

  Future<void> _practice(RepertoireItem item) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => RepertoirePracticeScreen(item: item)));
    if (mounted) setState(_reload);
  }

  Future<void> _grade(RepertoireItem item, bool remembered) async {
    try {
      await _store.grade(item.id, remembered: remembered);
      if (mounted) setState(_reload);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo guardar el repaso.')));
    }
  }

  Future<void> _remove(RepertoireItem item) async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Quitar del repertorio'),
      content: const Text('La partida original de la biblioteca no se eliminará.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Quitar'))],
    ));
    if (confirmed != true) return;
    try {
      await _store.remove(item.id);
      if (mounted) setState(_reload);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo quitar el estudio.')));
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<RepertoireItem>>(
    future: _items,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('No se pudo cargar el repertorio.'),
        TextButton(onPressed: () => setState(_reload), child: const Text('Reintentar')),
      ]));
      if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
      final allItems = snapshot.data!;
      final query = _search.trim().toLowerCase();
      final now = DateTime.now().toUtc();
      final items = allItems.where((item) {
        final side = item.side == 'white' ? 'blancas' : 'negras';
        return (_fenMatches == null || _fenMatches!.contains(item.id)) &&
          (_sideFilter == null || item.side == _sideFilter) &&
          (!_dueOnly || !item.due.isAfter(now)) &&
          (query.isEmpty || item.raw.toLowerCase().contains(query) || side.contains(query));
      }).toList()..sort((a, b) => a.due.compareTo(b.due));
      return ListView.builder(
        padding: const EdgeInsets.all(16), itemCount: items.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Mi repertorio', style: Theme.of(context).textTheme.headlineSmall),
            Wrap(children: [
              IconButton(tooltip: 'Crear repertorio', onPressed: _backupBusy ? null : _create,
                icon: const Icon(Icons.add_circle_outline)),
              IconButton(tooltip: 'Buscar posición (FEN)', onPressed: _backupBusy ? null : _searchPosition,
                icon: const Icon(Icons.search)),
              IconButton(tooltip: 'Importar PGN', onPressed: _backupBusy ? null : _importPgn,
                icon: const Icon(Icons.file_open_outlined)),
              PopupMenuButton<String>(tooltip: 'Copias de repertorio', enabled: !_backupBusy,
                onSelected: (action) { if (action == 'export') _exportBackup(); if (action == 'restore') _restoreBackup(); },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'export', child: Text('Exportar copia')),
                  PopupMenuItem(value: 'restore', child: Text('Restaurar copia')),
                ]),
            ]),
            if (_backupBusy) const Text('Procesando…'),
            if (_fenFilter != null) Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              const Text('Posición filtrada'),
              IconButton(tooltip: 'Quitar filtro de posición',
                onPressed: () => setState(() { _fenFilter = null; _fenMatches = null; }),
                icon: const Icon(Icons.close)),
            ]),
            TextField(controller: _searchController, onChanged: (value) => setState(() => _search = value),
              decoration: InputDecoration(labelText: 'Buscar', prefixIcon: const Icon(Icons.search),
                suffixIcon: _search.isEmpty ? null : IconButton(tooltip: 'Limpiar búsqueda',
                  onPressed: () => setState(() { _searchController.clear(); _search = ''; }),
                  icon: const Icon(Icons.clear)))),
            Wrap(spacing: 8, children: [
              ChoiceChip(label: const Text('Todos'), selected: _sideFilter == null,
                onSelected: (_) => setState(() => _sideFilter = null)),
              ChoiceChip(label: const Text('Blancas'), selected: _sideFilter == 'white',
                onSelected: (_) => setState(() => _sideFilter = 'white')),
              ChoiceChip(label: const Text('Negras'), selected: _sideFilter == 'black',
                onSelected: (_) => setState(() => _sideFilter = 'black')),
              FilterChip(label: const Text('Pendientes'), selected: _dueOnly,
                onSelected: (value) => setState(() => _dueOnly = value)),
            ]),
            if (allItems.isEmpty) const Text('También puedes añadir una partida desde la biblioteca.')
            else if (items.isEmpty) TextButton(onPressed: () => setState(() {
              _searchController.clear(); _search = ''; _fenFilter = null; _fenMatches = null;
              _sideFilter = null; _dueOnly = false;
            }), child: const Text('Sin resultados. Limpiar filtros')),
            const SizedBox(height: 12),
          ]);
          final item = items[index - 1];
          final games = PgnGame.parseAll(item.raw);
          if (games.isEmpty) return const Card(child: ListTile(title: Text('Partida no interpretable')));
          final game = games.first;
          final due = !item.due.isAfter(now);
          final date = item.due.toLocal().toIso8601String().substring(0, 10);
          return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(game.event, style: Theme.of(context).textTheme.titleMedium),
              Text('${game.white} – ${game.black}'),
              Text('${item.side == 'white' ? 'Blancas' : 'Negras'} · ${due ? 'Pendiente' : 'Repaso: $date'}'),
              Wrap(children: [
                IconButton(tooltip: 'Editar árbol', onPressed: _backupBusy ? null : () => _edit(item),
                  icon: const Icon(Icons.edit_outlined)),
                IconButton(tooltip: 'Practicar', onPressed: _backupBusy ? null : () => _practice(item),
                  icon: const Icon(Icons.school_outlined)),
                PopupMenuButton<String>(tooltip: 'Opciones del repertorio', enabled: !_backupBusy,
                  onSelected: (action) {
                    if (action == 'tomorrow') _grade(item, false);
                    if (action == 'remembered') _grade(item, true);
                    if (action == 'export') _exportPgn(item);
                    if (action == 'remove') _remove(item);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'tomorrow', child: Text('Repasar mañana')),
                    PopupMenuItem(value: 'remembered', child: Text('Lo recordé')),
                    PopupMenuItem(value: 'export', child: Text('Exportar PGN')),
                    PopupMenuItem(value: 'remove', child: Text('Quitar del repertorio')),
                  ]),
              ]),
            ],
          )));
        },
      );
    },
  );
}

class _PositionSearchDialog extends StatefulWidget {
  const _PositionSearchDialog();
  @override
  State<_PositionSearchDialog> createState() => _PositionSearchDialogState();
}

class _PositionSearchDialogState extends State<_PositionSearchDialog> {
  final _controller = TextEditingController();
  bool _invalid = false;
  @override
  void dispose() { _controller.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Buscar posición'),
    content: TextField(controller: _controller, autofocus: true, maxLines: 3, minLines: 1,
      decoration: InputDecoration(labelText: 'Posición FEN',
        helperText: 'Se comparan piezas, turno, enroques y captura al paso.',
        errorText: _invalid ? 'Comprueba el formato FEN.' : null)),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
      FilledButton(onPressed: () {
        if (!isSearchFen(_controller.text)) { setState(() => _invalid = true); return; }
        Navigator.pop(context, _controller.text.trim());
      }, child: const Text('Buscar')),
    ],
  );
}

class _CreateRepertoireDialog extends StatefulWidget {
  const _CreateRepertoireDialog();

  @override
  State<_CreateRepertoireDialog> createState() => _CreateRepertoireDialogState();
}

class _CreateRepertoireDialogState extends State<_CreateRepertoireDialog> {
  final _name = TextEditingController();
  String _side = 'white';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Crear repertorio'),
    content: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: _name, autofocus: true, textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(labelText: 'Nombre'), onChanged: (_) => setState(() {})),
      DropdownButtonFormField<String>(value: _side, decoration: const InputDecoration(labelText: 'Bando'),
        items: const [DropdownMenuItem(value: 'white', child: Text('Blancas')),
          DropdownMenuItem(value: 'black', child: Text('Negras'))],
        onChanged: (value) { if (value != null) setState(() => _side = value); }),
    ]),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
      FilledButton(onPressed: _name.text.trim().isEmpty ? null :
        () => Navigator.pop(context, (_name.text, _side)), child: const Text('Crear')),
    ],
  );
}
