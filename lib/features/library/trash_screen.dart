import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;

import '../../services/database_store.dart';

class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key});
  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  final _store = DatabaseStore();
  late Future<List<DeletedDatabase>> _entries = _store.deletedDatabases();
  bool _busy = false;

  Future<void> _restore(DeletedDatabase entry) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final database = await _store.restoreDeletedDatabase(entry);
      if (mounted) Navigator.pop(context, database);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No se pudo restaurar. Comprueba que no exista otra base con ese nombre.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Papelera de bases')),
    body: FutureBuilder<List<DeletedDatabase>>(
      future: _entries,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: TextButton(
          onPressed: () => setState(() => _entries = _store.deletedDatabases()),
          child: const Text('No se pudo cargar. Reintentar')));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final entries = snapshot.data!;
        if (entries.isEmpty) return const Center(child: Text('No hay bases en la papelera.'));
        return ListView.builder(itemCount: entries.length, itemBuilder: (context, index) => ListTile(
          title: Text(entries[index].name),
          subtitle: Text('Eliminada: ${DateTime.fromMicrosecondsSinceEpoch(
            int.parse(path.basename(entries[index].trashPath).split('--').first)).toLocal()}'),
          trailing: IconButton(tooltip: 'Restaurar ${entries[index].name}',
            onPressed: _busy ? null : () => _restore(entries[index]), icon: const Icon(Icons.restore)),
        ));
      },
    ),
  );
}
