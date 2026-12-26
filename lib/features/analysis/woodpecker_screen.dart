import 'dart:convert';

import 'package:dartchess/dartchess.dart' as chess;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/pgn_database.dart';
import '../../models/repertoire_training.dart';
import '../../models/woodpecker_plan.dart';
import '../../services/woodpecker_store.dart';
import '../board/chess_board.dart';

/// Each imported PGN is an independent, fixed set of problems and rounds.
class WoodpeckerScreen extends StatefulWidget {
  const WoodpeckerScreen({this.store, super.key});
  final WoodpeckerStore? store;
  @override
  State<WoodpeckerScreen> createState() => _WoodpeckerScreenState();
}

class _WoodpeckerScreenState extends State<WoodpeckerScreen> with WidgetsBindingObserver {
  late final _store = widget.store ?? WoodpeckerStore();
  late Future<List<WoodpeckerSet>> _sets;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reload();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) setState(_reload);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _reload() { _sets = _store.all(); }

  Future<void> _import() async {
    if (_busy) return;
    final days = await showDialog<int>(context: context, builder: (_) => const _DaysDialog());
    if (!mounted || days == null) return;
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.platform.pickFiles(type: FileType.custom,
        allowedExtensions: const ['pgn'], withData: true);
      if (picked == null) return;
      final file = picked.files.single;
      if (file.bytes == null) throw const FormatException();
      final source = utf8.decode(file.bytes!).trim();
      if (!RegExp(r'^\[Event\s+"').hasMatch(source)) throw const FormatException();
      final games = PgnGame.parseAll(source);
      await _store.create(file.name, games, days);
      if (!mounted) return;
      setState(_reload);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${games.length} problemas importados.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(
        'No se pudo importar. Usa un PGN UTF-8 con Event y soluciones legales en cada problema.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _practice(WoodpeckerSet item) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final raw = await _store.nextProblem(item.id);
      if (!mounted || raw == null) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _PuzzleScreen(
        raw: raw, item: item, store: _store)));
      if (mounted) setState(_reload);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo abrir el problema.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _nextRound(WoodpeckerSet item) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _store.nextRound(item.id);
      if (mounted) setState(_reload);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo iniciar la ronda.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(WoodpeckerSet item) async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Eliminar conjunto'),
      content: Text('Se borrarán los problemas y el progreso de ${item.name}.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Eliminar'))],
    ));
    if (!mounted || confirmed != true) return;
    try {
      await _store.delete(item.id);
      if (mounted) setState(_reload);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo eliminar el conjunto.')));
    }
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
    Text('Pájaro carpintero', style: Theme.of(context).textTheme.headlineSmall),
    const Text('Repite el mismo conjunto en rondas cada vez más cortas.'),
    const SizedBox(height: 8),
    Align(alignment: AlignmentDirectional.centerStart, child: FilledButton.icon(
      onPressed: _busy ? null : _import, icon: const Icon(Icons.file_open_outlined),
      label: const Text('Importar problemas PGN'))),
    const Text('Cada partida debe comenzar en la posición del problema (FEN) y contener su solución.'),
    FutureBuilder<List<WoodpeckerSet>>(future: _sets, builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const Padding(
        padding: EdgeInsets.all(16), child: Text('Cargando conjuntos…'));
      if (snapshot.hasError) return Column(children: [
        const Text('No se pudieron cargar los conjuntos.'),
        TextButton(onPressed: () => setState(_reload), child: const Text('Reintentar')),
      ]);
      final items = snapshot.data ?? [];
      if (items.isEmpty) return const Padding(padding: EdgeInsets.all(16),
        child: Text('Todavía no hay conjuntos. Importa una base de problemas para empezar.'));
      final now = DateTime.now();
      return Column(children: [for (final item in items) _SetCard(item: item, now: now,
        enabled: !_busy, onPractice: () => _practice(item), onNext: () => _nextRound(item),
        onDelete: () => _delete(item))]);
    }),
  ]);
}

class _SetCard extends StatelessWidget {
  const _SetCard({required this.item, required this.now, required this.enabled,
    required this.onPractice, required this.onNext, required this.onDelete});
  final WoodpeckerSet item;
  final DateTime now;
  final bool enabled;
  final VoidCallback onPractice, onNext, onDelete;

  @override
  Widget build(BuildContext context) {
    final plan = item.plan;
    final rounds = WoodpeckerPlan.roundDurations(plan.firstRoundDays);
    return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(item.name, style: Theme.of(context).textTheme.titleMedium),
        Text('Ronda ${plan.round + 1} de ${rounds.length} · ${plan.duration} días'),
        LinearProgressIndicator(value: plan.completed / plan.problemCount),
        Text('${plan.completed} / ${plan.problemCount} problemas · Hoy: ${item.doneToday}'),
        if (!plan.roundComplete) Text(plan.isOverdue(now)
          ? 'Plazo vencido · faltan ${plan.remaining} problemas.'
          : 'Quedan ${plan.daysRemaining(now)} días · objetivo restante: ${plan.dailyTarget(now)} por día.'),
        if (!plan.roundComplete) Semantics(liveRegion: true, child: Text(plan.dueToday(now) == 0
          ? 'Objetivo de hoy completado.'
          : 'Pendientes para hoy: ${plan.dueToday(now)}.')),
        if (plan.planComplete) const Text('¡Todas las rondas completadas!'),
        if (plan.roundComplete && !plan.planComplete) const Text('Ronda completada. Inicia la siguiente cuando estés listo.'),
        Wrap(spacing: 8, children: [
          if (!plan.roundComplete) FilledButton(onPressed: enabled ? onPractice : null, child: const Text('Continuar')),
          if (plan.roundComplete && !plan.planComplete) FilledButton(onPressed: enabled ? onNext : null,
            child: const Text('Iniciar siguiente ronda')),
          TextButton(onPressed: enabled ? onDelete : null, child: const Text('Eliminar')),
        ]),
      ],
    )));
  }
}

class _DaysDialog extends StatefulWidget {
  const _DaysDialog();
  @override
  State<_DaysDialog> createState() => _DaysDialogState();
}

class _DaysDialogState extends State<_DaysDialog> {
  final _controller = TextEditingController(text: '30');
  @override
  void dispose() { _controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final days = int.tryParse(_controller.text);
    return AlertDialog(title: const Text('Duración de la primera ronda'),
      content: TextField(controller: _controller, keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(labelText: 'Días (1 a 365)',
          helperText: 'Las siguientes rondas reducen el plazo a la mitad.')),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: days != null && days >= 1 && days <= 365
          ? () => Navigator.pop(context, days) : null, child: const Text('Elegir PGN'))]);
  }
}

class _PuzzleScreen extends StatefulWidget {
  const _PuzzleScreen({required this.raw, required this.item, required this.store});
  final String raw;
  final WoodpeckerSet item;
  final WoodpeckerStore store;
  @override
  State<_PuzzleScreen> createState() => _PuzzleScreenState();
}

class _PuzzleScreenState extends State<_PuzzleScreen> {
  late final RepertoireTraining _training;
  int? _selected;
  bool _saving = false;
  bool _saved = false;
  String _message = 'Encuentra la continuación registrada.';

  @override
  void initState() {
    super.initState();
    final parsed = chess.PgnGame.parsePgn(widget.raw);
    final side = chess.PgnGame.startingPosition(parsed.headers).turn;
    _training = RepertoireTraining.fromPgn(widget.raw, side);
  }

  Future<void> _save() async {
    if (_saving || _saved) return;
    setState(() { _saving = true; _message = 'Guardando progreso…'; });
    try {
      final saved = await widget.store.complete(widget.item.id, widget.item.plan.round, widget.item.plan.completed);
      if (!mounted) return;
      setState(() { _saved = saved; _message = saved ? 'Problema completado.' : 'El progreso cambió. Vuelve al conjunto.'; });
    } catch (_) {
      if (mounted) setState(() => _message = 'No se pudo guardar. Inténtalo de nuevo.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _tap(int square) async {
    if (_training.complete || _saving) return;
    final position = _training.current.position;
    if (_selected == null) {
      if (position.board.pieceAt(chess.Square(square))?.color == _training.side) setState(() => _selected = square);
      return;
    }
    var move = chess.NormalMove(from: chess.Square(_selected!), to: chess.Square(square));
    if (position.board.pieceAt(move.from)?.role == chess.Role.pawn && (square ~/ 8 == 0 || square ~/ 8 == 7) &&
        position.isLegal(move.withPromotion(chess.Role.queen))) {
      final role = await showDialog<chess.Role>(context: context, builder: (context) => SimpleDialog(
        title: const Text('Elegir promoción'), children: [
          for (final option in [(chess.Role.queen, 'Dama'), (chess.Role.rook, 'Torre'),
            (chess.Role.bishop, 'Alfil'), (chess.Role.knight, 'Caballo')])
            SimpleDialogOption(onPressed: () => Navigator.pop(context, option.$1), child: Text(option.$2)),
        ]));
      if (!mounted || role == null) return;
      move = move.withPromotion(role);
    }
    final correct = _training.play(move);
    setState(() { _selected = null; _message = correct ? 'Correcto.' : 'Jugada no registrada. Inténtalo de nuevo.'; });
    if (_training.canGrade) await _save();
  }

  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Resolver problema')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Text('Problema ${widget.item.plan.completed + 1} de ${widget.item.plan.problemCount}'),
      Text(_training.side == chess.Side.white ? 'Juegan blancas' : 'Juegan negras'),
      ChessBoard(position: _training.current.position, flipped: _training.side == chess.Side.black,
        selected: _selected, onSquare: _training.complete ? null : _tap),
      Semantics(liveRegion: true, child: Text(_message)),
      Text('Errores: ${_training.mistakes}'),
      if (_training.canGrade && !_saved && !_saving)
        TextButton(onPressed: _save, child: const Text('Reintentar guardar')),
      if (_saved) FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Volver al conjunto')),
    ]));
}
