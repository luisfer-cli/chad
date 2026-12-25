import 'dart:async';
import 'dart:isolate';

import 'position_search.dart';

class PositionSearchCancelled implements Exception {}

/// A cancellable background search. Results retain the original game indexes.
class PositionSearchTask {
  PositionSearchTask({required String fen, required List<String> games, this.onProgress}) {
    _start(fen, games);
  }

  final void Function(double)? onProgress;
  final _completer = Completer<Map<String, Object>>();
  final _port = ReceivePort();
  Isolate? _isolate;
  bool _cancelled = false;

  Future<Map<String, Object>> get result => _completer.future;

  Future<void> _start(String fen, List<String> games) async {
    _port.listen((message) {
      if (_cancelled || _completer.isCompleted) return;
      final event = message as Map;
      if (event['progress'] != null) onProgress?.call(event['progress'] as double);
      if (event['result'] != null) {
        _completer.complete(Map<String, Object>.from(event['result'] as Map));
        _close();
      } else if (event['error'] != null) {
        _completer.completeError(StateError('No se pudo buscar la posición.'));
        _close();
      }
    });
    try {
      final isolate = await Isolate.spawn(_searchWorker, [ _port.sendPort, fen, games ]);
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
    _completer.completeError(PositionSearchCancelled());
    _close();
  }

  void _close() {
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _port.close();
  }
}

void _searchWorker(List<Object> input) {
  final port = input[0] as SendPort;
  try {
    final fen = input[1] as String;
    final games = (input[2] as List).cast<String>();
    final matches = <int>[];
    final continuations = <String, int>{};
    final results = <String, int>{'1-0': 0, '0-1': 0, '1/2-1/2': 0, '*': 0};
    var skipped = 0;
    const batchSize = 32;
    for (var start = 0; start < games.length; start += batchSize) {
      final end = (start + batchSize).clamp(0, games.length);
      final part = searchPosition({'fen': fen, 'games': games.sublist(start, end)});
      matches.addAll((part['matches'] as List<int>).map((index) => index + start));
      (part['continuations'] as Map<String, int>).forEach((key, count) {
        continuations[key] = (continuations[key] ?? 0) + count;
      });
      (part['results'] as Map<String, int>).forEach((key, count) {
        results[key] = (results[key] ?? 0) + count;
      });
      skipped += part['skipped'] as int;
      if (end == games.length || end % 256 == 0) port.send({'progress': end / games.length});
    }
    port.send({'result': <String, Object>{
      'matches': matches, 'continuations': continuations, 'results': results, 'skipped': skipped,
    }});
  } catch (_) {
    port.send({'error': true});
  }
}
