import 'dart:async';

import 'package:stockfish_chess_engine/stockfish_chess_engine.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine_state.dart';

/// The plugin wraps one native process. Do not open another wrapper until the
/// previous process has actually acknowledged quit (not merely lost its UI).
abstract final class StockfishHost {
  static Future<void>? _closing;

  static Future<Stockfish?> open(bool Function() wanted) async {
    while (true) {
      final shutdown = _closing;
      if (shutdown == null) break;
      await shutdown;
    }
    return wanted() ? Stockfish() : null;
  }

  static void close(Stockfish engine) {
    if (engine.state.value == StockfishState.disposed) return;
    final done = Completer<void>();
    final pending = done.future;
    _closing = pending;
    var quitSent = false;
    var finishing = false;
    late final Timer watchdog;
    late final void Function() listener;

    void finish({bool dispose = false}) {
      if (finishing) return;
      finishing = true;
      watchdog.cancel();
      engine.state.removeListener(listener);
      // The wrapper clears its static native instance after notifying listeners.
      scheduleMicrotask(() {
        try { if (dispose) engine.dispose(); }
        catch (_) { /* The native process may have already exited. */ }
        finally {
          if (identical(_closing, pending)) _closing = null;
          done.complete();
        }
      });
    }

    listener = () {
      switch (engine.state.value) {
        case StockfishState.ready:
          if (quitSent) return;
          quitSent = true;
          try { engine.stdin = 'quit'; } catch (_) { finish(dispose: true); }
        case StockfishState.error:
          finish(dispose: true);
        case StockfishState.disposed:
          finish();
        case StockfishState.starting:
          break;
      }
    };
    watchdog = Timer(const Duration(seconds: 5), () => finish(dispose: true));
    engine.state.addListener(listener);
    listener();
  }
}
