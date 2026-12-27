import 'package:chad/services/position_analysis_session.dart';
import 'package:flutter_test/flutter_test.dart';

PositionAnalysisRequest _request(String fen, {bool infinite = false, int variations = 1}) =>
    (fen: fen, infinite: infinite, seconds: 3, skill: 20, variations: variations);

void main() {
  test('espera los acuses UCI y limita los recursos del análisis infinito', () {
    final commands = <String>[];
    final phases = <PositionAnalysisPhase>[];
    final session = PositionAnalysisSession(send: commands.add, onPhase: phases.add, onInfo: (_) {});
    session.request(_request('fen-a', infinite: true));
    session.ready();
    expect(commands, ['uci']);
    session.line('uciok');
    expect(commands, containsAllInOrder(['setoption name Threads value 1',
      'setoption name Hash value 32', 'isready']));
    expect(commands, isNot(contains('go infinite')));
    session.line('readyok');
    expect(commands.sublist(commands.length - 2), ['position fen fen-a', 'go infinite']);
    expect(phases.last, PositionAnalysisPhase.searching);
  });

  test('una ráfaga de navegación detiene una vez y descarta la salida de la posición vieja', () {
    final commands = <String>[], info = <String>[];
    final phases = <PositionAnalysisPhase>[];
    final session = PositionAnalysisSession(send: commands.add, onPhase: phases.add, onInfo: info.add);
    session.request(_request('fen-a'));
    session.ready();
    session.line('uciok');
    session.line('readyok');
    session.line('info depth 4 pv e2e4');
    session.request(_request('fen-b'));
    session.request(_request('fen-c'));
    session.line('info depth 6 pv e2e4');
    expect(commands.where((command) => command == 'stop'), hasLength(1));
    expect(commands, isNot(contains('position fen fen-c')));
    session.line('bestmove e2e4');
    expect(commands, isNot(contains('position fen fen-b')));
    expect(commands.sublist(commands.length - 2), ['position fen fen-c', 'go movetime 3000']);
    session.line('info depth 8 pv d2d4');
    session.line('bestmove d2d4');
    expect(info, ['info depth 4 pv e2e4', 'info depth 8 pv d2d4']);
    expect(phases.last, PositionAnalysisPhase.finished);
  });
}
