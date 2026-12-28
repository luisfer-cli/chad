import 'dart:async';

import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine.dart';
import 'package:stockfish_chess_engine/stockfish_chess_engine_state.dart';

import '../../services/app_settings.dart';
import '../../services/position_analysis_session.dart';
import '../../services/stockfish_host.dart';
import '../../theme/board_motion.dart';
import 'engine_line.dart';
import 'engine_variation_view.dart';

class StockfishPanel extends StatefulWidget {
  const StockfishPanel({required this.position, required this.builder, this.onUseLine, this.useLineLabel,
    this.available = true, super.key});
  final chess.Position position;
  final bool available;
  final Widget Function(BuildContext context, Widget toggle, Widget analysis, String? engineMove) builder;
  final void Function(String fen, List<String> moves)? onUseLine;
  final String Function(int index)? useLineLabel;

  @override
  State<StockfishPanel> createState() => _StockfishPanelState();
}

class _StockfishPanelState extends State<StockfishPanel> with WidgetsBindingObserver {
  static final _multiPv = RegExp(r'\bmultipv (\d+)\b');
  static const _publishInterval = Duration(milliseconds: 250);
  final _lines = <int, EngineLine>{};
  final _pending = <int, String>{};
  final _resultsScroll = ScrollController();
  Stockfish? _engine;
  PositionAnalysisSession? _session;
  PositionAnalysisRequest? _request;
  StreamSubscription<String>? _output;
  AppSettings? _settings;
  PositionAnalysisPhase? _phase;
  Timer? _pulse, _watchdog;
  var _fallback = (seconds: 3, infinite: false, skill: 20, variations: 1);
  bool _enabled = false, _preferenceLoaded = false, _visible = false, _foreground = true, _opening = false;
  int _generation = 0;

  bool get _wanted => mounted && _enabled && widget.available && _visible && _foreground &&
    !(_settings?.hideMoves ?? false) && !StockfishHost.fullGameActive.value;

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    StockfishHost.fullGameActive.addListener(_fullGameChanged);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        final seconds = prefs.getInt('analysis_seconds') ?? 3;
        _fallback = (seconds: AppSettings.durations.contains(seconds) ? seconds : 3,
          infinite: prefs.getBool('stockfish_infinite') ?? false,
          skill: (prefs.getInt('stockfish_skill') ?? 20).clamp(0, 20),
          variations: (prefs.getInt('stockfish_variations') ?? 1).clamp(1, 5));
        _enabled = prefs.getBool('stockfish_enabled') ?? false;
        _preferenceLoaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _preferenceLoaded = true);
    }
    if (mounted) _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _settings = SettingsScope.maybeOf(context);
    _visible = TickerMode.of(context) && (ModalRoute.isCurrentOf(context) ?? true);
    _sync();
  }

  @override
  void didUpdateWidget(covariant StockfishPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    setState(() => _foreground = state == AppLifecycleState.resumed);
    _sync();
  }

  void _fullGameChanged() {
    if (!mounted) return;
    setState(() => _phase = null);
    _sync();
  }

  void _sync() {
    if (!_wanted) {
      if (_opening || _engine != null) {
        _release();
        _phase = null;
      }
      return;
    }
    final settings = _settings;
    final request = (fen: widget.position.fen, seconds: settings?.analysisSeconds ?? _fallback.seconds,
      infinite: settings?.infiniteAnalysis ?? _fallback.infinite,
      skill: settings?.skillLevel ?? _fallback.skill, variations: settings?.variations ?? _fallback.variations);
    if (_request != request) {
      _request = request;
      _lines.clear();
      _clearPending();
    }
    if (_engine != null) {
      try { _session?.request(request); } catch (_) { _fail(); }
    } else if (!_opening && _phase != PositionAnalysisPhase.failed) {
      unawaited(_start());
    }
  }

  Future<void> _start() async {
    final generation = ++_generation;
    _opening = true;
    _onPhase(PositionAnalysisPhase.starting);
    try {
      final engine = await StockfishHost.open(() => _wanted && generation == _generation);
      if (engine == null) return;
      if (!_wanted || generation != _generation) { StockfishHost.close(engine); return; }
      _opening = false;
      _engine = engine;
      final session = _session = PositionAnalysisSession(send: (line) => engine.stdin = line,
        onPhase: _onPhase, onInfo: _onInfo);
      session.request(_request!);
      _output = engine.stdout.listen((line) {
        if (generation != _generation) return;
        try { session.line(line); } catch (_) { _fail(); }
      }, onError: (_) { if (generation == _generation) _fail(); });
      engine.state.addListener(_engineState);
      _engineState();
    } catch (_) {
      if (generation == _generation) _fail();
    }
  }

  void _engineState() {
    final state = _engine?.state.value;
    try {
      if (state == StockfishState.ready) _session?.ready();
      if (state == StockfishState.error || state == StockfishState.disposed) _fail();
    } catch (_) { _fail(); }
  }

  void _onPhase(PositionAnalysisPhase phase) {
    if (!mounted) return;
    _watchdog?.cancel();
    switch (phase) {
      case PositionAnalysisPhase.starting || PositionAnalysisPhase.preparing || PositionAnalysisPhase.stopping:
        _watchdog = Timer(const Duration(seconds: 10), _fail);
      case PositionAnalysisPhase.searching:
        final target = _request;
        if (target != null && !target.infinite) {
          _watchdog = Timer(Duration(seconds: target.seconds + 10), _fail);
        }
      case PositionAnalysisPhase.finished: _publish();
      case PositionAnalysisPhase.failed: break;
    }
    setState(() => _phase = phase);
  }

  void _onInfo(String line) {
    final index = int.tryParse(_multiPv.firstMatch(line)?.group(1) ?? '1') ?? 1;
    if (index < 1 || index > (_request?.variations ?? 1)) return;
    _pending[index] = line;
    _pulse ??= Timer(_publishInterval, _publish);
  }

  void _publish() {
    _pulse?.cancel();
    _pulse = null;
    if (!mounted || _pending.isEmpty) return;
    for (final raw in _pending.values) {
      final line = EngineLine.parse(raw, widget.position);
      if (line != null) _lines[line.index] = line;
    }
    _pending.clear();
    setState(() {});
  }

  void _clearPending() {
    _pulse?.cancel();
    _pulse = null;
    _pending.clear();
  }

  void _release() {
    _generation++;
    _opening = false;
    _request = null;
    _session = null;
    _watchdog?.cancel();
    _clearPending();
    _lines.clear();
    unawaited(_output?.cancel());
    _output = null;
    final engine = _engine;
    _engine = null;
    if (engine != null) {
      engine.state.removeListener(_engineState);
      StockfishHost.close(engine);
    }
  }

  void _fail() {
    _release();
    if (mounted) setState(() => _phase = PositionAnalysisPhase.failed);
  }

  void _retry() {
    setState(() => _phase = null);
    _sync();
  }

  Future<void> _toggle() async {
    final enabled = !_enabled;
    setState(() { _enabled = enabled; _phase = null; });
    _sync();
    try { await (await SharedPreferences.getInstance()).setBool('stockfish_enabled', enabled); }
    catch (_) { /* The current session still follows the in-memory choice. */ }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    StockfishHost.fullGameActive.removeListener(_fullGameChanged);
    _resultsScroll.dispose();
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final toggle = IconButton(tooltip: _enabled ? 'Desactivar Stockfish' : 'Activar Stockfish', isSelected: _enabled,
      onPressed: _preferenceLoaded && widget.available ? _toggle : null,
      icon: const ExcludeSemantics(child: Icon(Icons.psychology_outlined)),
      selectedIcon: const ExcludeSemantics(child: Icon(Icons.psychology)));
    final lines = _lines.values.toList()..sort((a, b) => a.index.compareTo(b.index));
    final fen = widget.position.fen;
    final analysis = !_enabled ? const SizedBox.shrink() : _StockfishResults(
      phase: _phase, fullGameActive: StockfishHost.fullGameActive.value, lines: lines, retry: _retry,
      scroll: _resultsScroll,
      useLineLabel: widget.useLineLabel,
      onMove: widget.onUseLine == null ? null : (moves) => widget.onUseLine!(fen, moves));
    final best = _lines[1];
    return widget.builder(context, toggle, analysis,
      _enabled && (_settings?.showBestMove ?? true) ? best?.uci.firstOrNull : null);
  }
}

class _StockfishResults extends StatelessWidget {
  const _StockfishResults({required this.phase, required this.fullGameActive, required this.lines,
    required this.retry, required this.onMove, required this.useLineLabel, required this.scroll});
  final PositionAnalysisPhase? phase;
  final bool fullGameActive;
  final List<EngineLine> lines;
  final ScrollController scroll;
  final VoidCallback retry;
  final ValueChanged<List<String>>? onMove;
  final String Function(int index)? useLineLabel;

  @override
  Widget build(BuildContext context) {
    final (glyph, label) = fullGameActive ? (Icons.analytics_outlined, 'Stockfish: partida en segundo plano') : switch (phase) {
      PositionAnalysisPhase.starting || PositionAnalysisPhase.preparing || PositionAnalysisPhase.stopping =>
        (Icons.hourglass_top, 'Stockfish: preparando posición'),
      PositionAnalysisPhase.searching => (Icons.bolt, 'Stockfish: calculando'),
      PositionAnalysisPhase.finished => (Icons.check_circle_outline, 'Stockfish: listo'),
      PositionAnalysisPhase.failed => (Icons.refresh, 'Reintentar Stockfish'),
      null => (Icons.pause_circle_outline, 'Stockfish: en espera'),
    };
    final canRetry = !fullGameActive && phase == PositionAnalysisPhase.failed;
    final status = SizedBox.square(dimension: 48, child: canRetry ? IconButton(
      tooltip: label, onPressed: retry, icon: ExcludeSemantics(child: Icon(glyph)),
    ) : Tooltip(message: label, excludeFromSemantics: true, child: Semantics(label: label, child: ExcludeSemantics(
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context) || !TickerMode.of(context)
          ? Duration.zero : BoardMotion.engineStatusDuration,
        child: Icon(glyph, key: ValueKey(glyph)),
      ),
    ))));
    return Card.filled(key: const ValueKey('stockfish-results'), clipBehavior: Clip.antiAlias,
      child: SizedBox(height: 144,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        status,
        Expanded(child: lines.isEmpty ? const SizedBox.shrink() : Scrollbar(
          controller: scroll,
          child: ListView.separated(controller: scroll, primary: false,
            padding: const EdgeInsetsDirectional.only(end: 8, bottom: 4),
            itemCount: lines.length, separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final line = lines[index];
              return EngineVariationView(key: ValueKey(line.index), line: line, useLineLabel: useLineLabel?.call(line.index),
                onUseLine: onMove == null ? null : () => onMove!(List.of(line.uci)));
            },
          ),
        )),
      ]),
    ));
  }
}
