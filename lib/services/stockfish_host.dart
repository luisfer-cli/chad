import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine_state.dart';

/// The plugin wraps one native process. Do not open another wrapper until the
/// previous process has actually acknowledged quit (not merely lost its UI).
abstract final class StockfishHost {
  static Stockfish? _active;
  static Completer<void>? _released;
  static bool _closing = false;
  static final _fullGameActive = ValueNotifier(false);
  static ValueListenable<bool> get fullGameActive => _fullGameActive;
  static void setFullGameActive(bool value) => _fullGameActive.value = value;

  static Future<Stockfish?> open(bool Function() wanted) async {
    while (wanted()) {
      final released = _released;
      if (released != null) {
        await released.future;
        continue;
      }
      final engine = Stockfish();
      _released = Completer<void>();
      _active = engine;
      return engine;
    }
    return null;
  }

  static void close(Stockfish engine) {
    if (!identical(engine, _active) || _closing) return;
    final done = _released!;
    _closing = true;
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
          _active = null;
          _released = null;
          _closing = false;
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
