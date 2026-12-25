import 'package:flutter/material.dart';

import '../../services/saved_game_filters.dart';

class SavedFiltersScreen extends StatefulWidget {
  const SavedFiltersScreen({super.key});
  @override
  State<SavedFiltersScreen> createState() => _SavedFiltersScreenState();
}

class _SavedFiltersScreenState extends State<SavedFiltersScreen> {
  final _store = SavedGameFilters();
  late Future<List<SavedGameFilter>> _filters = _store.load();
  bool _busy = false;

  Future<void> _remove(List<SavedGameFilter> filters, int index) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final updated = List<SavedGameFilter>.of(filters)..removeAt(index);
      await _store.save(updated);
      if (mounted) setState(() => _filters = Future.value(updated));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo borrar el filtro.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Filtros guardados')),
    body: FutureBuilder<List<SavedGameFilter>>(
      future: _filters,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: TextButton(
          onPressed: () => setState(() => _filters = _store.load()), child: const Text('No se pudo cargar. Reintentar')));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final filters = snapshot.data!;
        if (filters.isEmpty) return const Center(child: Text('Todavía no hay filtros guardados.'));
        return ListView.builder(itemCount: filters.length, itemBuilder: (context, index) => ListTile(
          title: Text(filters[index].name),
          trailing: IconButton(tooltip: 'Eliminar filtro ${filters[index].name}',
            onPressed: _busy ? null : () => _remove(filters, index), icon: const Icon(Icons.delete_outline)),
          onTap: _busy ? null : () => Navigator.pop(context, filters[index]),
        ));
      },
    ),
  );
}
