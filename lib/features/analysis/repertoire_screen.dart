import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';

import '../../models/pgn_database.dart';
import '../../services/repertoire_store.dart';
import 'practice_screen.dart';

class RepertoireScreen extends StatefulWidget {
  const RepertoireScreen({this.refreshToken = 0, super.key});
  final int refreshToken;
  @override
  State<RepertoireScreen> createState() => _RepertoireScreenState();
}

class _RepertoireScreenState extends State<RepertoireScreen> {
  final _store = RepertoireStore();
  late Future<List<RepertoireItem>> _items;

  @override
  void initState() { super.initState(); _reload(); }

  @override
  void didUpdateWidget(covariant RepertoireScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshToken != widget.refreshToken) _reload();
  }

  void _reload() { _items = _store.all(); }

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
      final items = [...snapshot.data!]..sort((a, b) => a.due.compareTo(b.due));
      if (items.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(24),
        child: Text('Tu repertorio está vacío. Abre una partida y agrégala desde la revisión.')));
      return ListView.builder(
        padding: const EdgeInsets.all(16), itemCount: items.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Mi repertorio', style: Theme.of(context).textTheme.headlineSmall),
            const Text('Practica la línea principal y valora tu recuerdo. Las fechas se calculan localmente.'),
            const SizedBox(height: 12),
          ]);
          final item = items[index - 1];
          final games = PgnGame.parseAll(item.raw);
          if (games.isEmpty) return const Card(child: ListTile(title: Text('Partida no interpretable')));
          final game = games.first;
          final due = !item.due.isAfter(DateTime.now().toUtc());
          final date = item.due.toLocal().toIso8601String().substring(0, 10);
          return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${game.white} – ${game.black}', style: Theme.of(context).textTheme.titleMedium),
              Text('${item.side == 'white' ? 'Blancas' : 'Negras'} · ${due ? 'Pendiente de repaso' : 'Próximo repaso: $date'}'),
              Wrap(spacing: 8, children: [
                FilledButton.tonalIcon(onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => PracticeScreen(game: game, initialSide:
                    item.side == 'white' ? chess.Side.white : chess.Side.black))),
                  icon: const Icon(Icons.school_outlined), label: const Text('Practicar')),
                OutlinedButton(onPressed: () => _grade(item, false), child: const Text('Repasar mañana')),
                OutlinedButton(onPressed: () => _grade(item, true), child: const Text('Lo recordé')),
                IconButton(tooltip: 'Quitar del repertorio', onPressed: () => _remove(item),
                  icon: const Icon(Icons.delete_outline)),
              ]),
            ],
          )));
        },
      );
    },
  );
}
