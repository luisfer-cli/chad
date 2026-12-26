import 'dart:async';
import 'dart:isolate';

import '../models/game_filter.dart';
import '../models/pgn_database.dart';

class GameSearchCancelled implements Exception {}

/// Runs metadata, sequence and material searches away from the UI isolate.
class GameSearchTask {
  GameSearchTask({required List<String> games, required GameFilter filter, required String query,
    required String sort, this.descending = false, this.onProgress}) {
    _start(games, filter.toJson(), query, sort);
  }

  /// Reuses metadata already parsed when a database was opened.
  GameSearchTask.fromParsed({required List<PgnGame> games, required GameFilter filter,
    required String query, required String sort, this.descending = false, this.onProgress}) {
    _start(games, filter.toJson(), query, sort);
  }
  final void Function(double)? onProgress;
  final bool descending;
  final _completer = Completer<List<int>>();
  final _port = ReceivePort();
  Isolate? _isolate;
  bool _cancelled = false;
  Future<List<int>> get result => _completer.future;

  Future<void> _start(List<Object> games, Map<String, Object?> filter, String query, String sort) async {
    _port.listen((message) {
      if (_cancelled || _completer.isCompleted) return;
      final event = message as Map;
      if (event['progress'] != null) onProgress?.call(event['progress'] as double);
      if (event['result'] != null) {
        _completer.complete((event['result'] as List).cast<int>());
        _close();
      } else if (event['error'] != null) {
        _completer.completeError(StateError('No se pudo buscar.'));
        _close();
      }
    });
    try {
      final isolate = await Isolate.spawn(_gameSearchWorker, [_port.sendPort, games, filter, query, sort, descending]);
      if (_cancelled || _completer.isCompleted) { isolate.kill(priority: Isolate.immediate); return; }
      _isolate = isolate;
    } catch (_) {
      if (!_completer.isCompleted) _completer.completeError(StateError('No se pudo iniciar la búsqueda.'));
      _close();
    }
  }

  void cancel() {
    if (_completer.isCompleted) return;
    _cancelled = true;
    _completer.completeError(GameSearchCancelled());
    _close();
  }

  void _close() { _isolate?.kill(priority: Isolate.immediate); _isolate = null; _port.close(); }
}

void _gameSearchWorker(List<Object> input) {
  final port = input[0] as SendPort;
  try {
    final games = (input[1] as List).cast<Object>();
    final filter = GameFilter.fromJson(Map<String, dynamic>.from(input[2] as Map));
    final query = (input[3] as String).trim().toLowerCase();
    final sort = input[4] as String;
    final descending = input[5] as bool;
    final matches = <(int, PgnGame)>[];
    for (var i = 0; i < games.length; i++) {
      final source = games[i];
      final parsed = source is PgnGame ? <PgnGame>[source] : PgnGame.parseAll(source as String);
      if (parsed.isNotEmpty) {
        final game = parsed.first;
        if (filter.matches(game) && (query.isEmpty || game.tags.values.any((value) => value.toLowerCase().contains(query)))) {
          matches.add((i, game));
        }
      }
      if ((i + 1) % 256 == 0 || i + 1 == games.length) {
        port.send({'progress': (i + 1) / games.length});
      }
    }
    if (sort != 'original' || descending) {
      String value(PgnGame game) => switch (sort) {
        'white' => game.white, 'black' => game.black, 'event' => game.event,
        'site' => game.tags['Site'] ?? '', 'round' => game.tags['Round'] ?? '',
        'eco' => game.tags['ECO'] ?? '', 'whiteElo' => game.tags['WhiteElo'] ?? '',
        'blackElo' => game.tags['BlackElo'] ?? '',
        'date' => game.tags['Date'] ?? '', 'result' => game.result, _ => '',
      };
      matches.sort((a, b) {
        final int compare;
        if (sort == 'original') {
          compare = a.$1.compareTo(b.$1);
        } else if (sort == 'whiteElo' || sort == 'blackElo') {
          compare = (int.tryParse(value(a.$2)) ?? -1).compareTo(int.tryParse(value(b.$2)) ?? -1);
        } else {
          compare = value(a.$2).toLowerCase().compareTo(value(b.$2).toLowerCase());
        }
        return compare == 0 ? a.$1.compareTo(b.$1) : (descending ? -compare : compare);
      });
    }
    port.send({'result': matches.map((item) => item.$1).toList()});
  } catch (_) { port.send({'error': true}); }
}
