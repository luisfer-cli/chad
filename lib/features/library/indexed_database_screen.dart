import 'package:flutter/material.dart';

import '../../services/database_store.dart';
import '../../services/pgn_offset_index.dart';
import '../analysis/game_review_screen.dart';

/// Read-only paged access without loading the whole PGN into memory.
class IndexedDatabaseScreen extends StatefulWidget {
  const IndexedDatabaseScreen({required this.database, super.key});
  final RecentDatabase database;

  @override
  State<IndexedDatabaseScreen> createState() => _IndexedDatabaseScreenState();
}

class _IndexedDatabaseScreenState extends State<IndexedDatabaseScreen> {
  final _index = PgnOffsetIndex();
  static const _pageSize = 50;
  List<IndexedGameSummary> _games = const [];
  int _total = 0;
  int _offset = 0;
  double _progress = 0;
  bool _busy = true;
  String? _error;
  bool _disposed = false;

  @override
  void initState() { super.initState(); _load(); }

  @override
  void dispose() {
    _disposed = true;
    if (!_busy) _index.close();
    super.dispose();
  }

  Future<void> _load({int offset = 0}) async {
    setState(() { _busy = true; _error = null; _progress = 0; });
    try {
      final total = await _index.ensureIndexed(widget.database.path, onProgress: (value) {
        if (mounted) setState(() => _progress = value);
      });
      final safeOffset = total == 0 ? 0 : offset.clamp(0, ((total - 1) ~/ _pageSize) * _pageSize).toInt();
      final games = await _index.page(widget.database.path, offset: safeOffset, limit: _pageSize);
      if (mounted) setState(() { _games = games; _total = total; _offset = safeOffset; });
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo indexar o leer la base. Comprueba el archivo y reintenta.');
    } finally {
      if (mounted) setState(() => _busy = false);
      if (_disposed) await _index.close();
    }
  }

  Future<void> _openGame(int ordinal) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final game = await _index.readGame(widget.database.path, ordinal);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => GameReviewScreen(game: game)));
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo leer la partida. La base puede haber cambiado; reintenta.');
    } finally {
      if (mounted) setState(() => _busy = false);
      if (_disposed) await _index.close();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.database.name)),
    body: Column(children: [
      const Padding(padding: EdgeInsets.all(8), child: Text('Vista indexada de solo lectura. La primera apertura recorre el archivo para crear el índice.')),
      if (_busy) LinearProgressIndicator(value: _progress == 0 ? null : _progress),
      if (_error != null) ListTile(title: Text(_error!),
        trailing: TextButton(onPressed: _busy ? null : () => _load(offset: _offset), child: const Text('Reintentar'))),
      if (!_busy && _error == null) Text('$_total partidas'),
      Expanded(child: _games.isEmpty && !_busy && _error == null
        ? const Center(child: Text('No hay partidas en esta base.'))
        : ListView.builder(itemCount: _games.length, itemBuilder: (context, index) {
          final game = _games[index];
          return ListTile(title: Text('${game.white} – ${game.black}'),
            subtitle: Text('${game.event} · ${game.result == '1/2-1/2' ? '½–½' : game.result}'),
            onTap: _busy ? null : () => _openGame(game.index));
        })),
      Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
        TextButton.icon(onPressed: _busy || _offset == 0 ? null : () => _load(offset: _offset - _pageSize),
          icon: const Icon(Icons.chevron_left), label: const Text('Anterior')),
        Text(_total == 0 ? '0 / 0' : '${_offset + 1}–${(_offset + _games.length)} / $_total'),
        TextButton.icon(onPressed: _busy || _offset + _games.length >= _total ? null : () => _load(offset: _offset + _pageSize),
          icon: const Icon(Icons.chevron_right), label: const Text('Siguiente')),
      ]),
    ]),
  );
}
