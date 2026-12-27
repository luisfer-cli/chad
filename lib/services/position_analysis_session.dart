/// The UCI protocol is asynchronous: a `bestmove` belongs to the previous
/// search until its stop has been acknowledged. Keep only the latest request.
typedef PositionAnalysisRequest = ({String fen, int seconds, bool infinite, int skill, int variations});

enum PositionAnalysisPhase { starting, preparing, searching, stopping, finished, failed }

class PositionAnalysisSession {
  PositionAnalysisSession({required this.send, required this.onPhase, required this.onInfo});
  final void Function(String) send;
  final void Function(PositionAnalysisPhase) onPhase;
  final void Function(String) onInfo;
  PositionAnalysisRequest? _desired, _running, _completed;
  (int, int)? _options;
  var _stage = _Stage.newEngine;

  void ready() {
    if (_stage != _Stage.newEngine) return;
    _stage = _Stage.handshake;
    onPhase(PositionAnalysisPhase.preparing);
    send('uci');
  }

  void request(PositionAnalysisRequest desired) {
    if (_desired == desired) return;
    _desired = desired;
    if (_stage == _Stage.running) {
      _stage = _Stage.stopping;
      onPhase(PositionAnalysisPhase.stopping);
      send('stop');
    } else if (_stage == _Stage.idle) {
      _launch();
    }
  }

  void line(String raw) {
    final line = raw.trim();
    if (_stage == _Stage.handshake && line == 'uciok') {
      send('setoption name Threads value 1');
      send('setoption name Hash value 32');
      _stage = _Stage.idle;
      _launch();
    } else if (_stage == _Stage.barrier && line == 'readyok') {
      _stage = _Stage.idle;
      _launch();
    } else if (line.startsWith('bestmove ') && (_stage == _Stage.running || _stage == _Stage.stopping)) {
      final completed = _stage == _Stage.running ? _running : null;
      _running = null;
      _stage = _Stage.idle;
      if (completed == _desired) {
        _completed = completed;
        onPhase(PositionAnalysisPhase.finished);
      } else {
        _launch();
      }
    } else if (_stage == _Stage.running && _running == _desired && line.startsWith('info ') && line.contains(' pv ')) {
      onInfo(line);
    }
  }

  void _launch() {
    final target = _desired;
    if (target == null || target == _completed) return;
    final options = (target.skill, target.variations);
    if (options != _options) {
      _options = options;
      _stage = _Stage.barrier;
      onPhase(PositionAnalysisPhase.preparing);
      send('setoption name Skill Level value ${target.skill}');
      send('setoption name MultiPV value ${target.variations}');
      send('isready');
      return;
    }
    _running = target;
    _completed = null;
    _stage = _Stage.running;
    onPhase(PositionAnalysisPhase.searching);
    send('position fen ${target.fen}');
    send(target.infinite ? 'go infinite' : 'go movetime ${target.seconds * 1000}');
  }
}

enum _Stage { newEngine, handshake, barrier, idle, running, stopping }
