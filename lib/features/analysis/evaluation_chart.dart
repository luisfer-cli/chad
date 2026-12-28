import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/board_motion.dart';

/// A timeline indexed by half-move, with its complete width reserved from the
/// start. Null scores break the line rather than masquerading as equality.
class EvaluationChart extends StatefulWidget {
  const EvaluationChart({required this.values, required this.total, this.selectedPly,
    this.onSeek, super.key});

  final List<double?> values;
  final int total;
  final int? selectedPly;
  final ValueChanged<int>? onSeek;

  @override
  State<EvaluationChart> createState() => _EvaluationChartState();
}

class _EvaluationChartState extends State<EvaluationChart> with SingleTickerProviderStateMixin {
  static const _inset = 8.0;
  late final _reveal = AnimationController.unbounded(vsync: this, value: (widget.values.length - 1).toDouble());
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context) || !TickerMode.of(context);
    if (_reduceMotion) _reveal.value = (widget.values.length - 1).toDouble();
  }

  @override
  void didUpdateWidget(covariant EvaluationChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = (widget.values.length - 1).toDouble();
    if (_reduceMotion || oldWidget.total != widget.total || oldWidget.values.length > widget.values.length) {
      _reveal.value = target;
    } else if (widget.values.length > oldWidget.values.length) {
      _reveal.animateTo(target, duration: BoardMotion.chartRevealDuration, curve: BoardMotion.chartRevealCurve);
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final seek = widget.onSeek;
    final ply = widget.selectedPly;
    final last = widget.values.length - 1;
    return Card.filled(margin: EdgeInsets.zero, child: Padding(padding: const EdgeInsets.all(8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(alignment: WrapAlignment.spaceBetween, children: [
          Text('+ Blancas', style: theme.textTheme.labelMedium),
          Text('− Negras', style: theme.textTheme.labelMedium),
        ]),
        Semantics(label: 'Gráfico de evaluación', value: '${widget.values.length} de ${widget.total} posiciones',
          child: SizedBox(height: 144, child: LayoutBuilder(builder: (context, constraints) => GestureDetector(
            behavior: HitTestBehavior.opaque, excludeFromSemantics: true,
            onTapUp: seek == null || last < 1 ? null : (event) {
              final width = constraints.maxWidth - 2 * _inset;
              if (width <= 0) return;
              final nearest = ((event.localPosition.dx - _inset) / width * (widget.total - 1)).round();
              seek(nearest.clamp(0, last));
            },
            child: RepaintBoundary(child: CustomPaint(key: const ValueKey('evaluation-plot'), painter: _EvaluationPainter(
              values: widget.values, total: widget.total, reveal: _reveal, selected: widget.selectedPly,
              inset: _inset, line: colors.onSurface, grid: colors.outlineVariant,
              positive: colors.primaryContainer, negative: colors.tertiaryContainer,
              cursor: colors.primary, surface: colors.surfaceContainerHighest,
            ))),
          ))),
        ),
        if (seek != null && ply != null && last > 0) Directionality(
          textDirection: TextDirection.ltr, child: Slider(
          value: ply.clamp(0, last).toDouble(), max: last.toDouble(),
          label: '$ply/$last',
          semanticFormatterCallback: (value) => 'Posición ${value.round()} de $last',
          onChanged: (value) => seek(value.round()),
        )),
      ]),
    ));
  }
}

class _EvaluationPainter extends CustomPainter {
  _EvaluationPainter({required this.values, required this.total, required this.reveal, required this.selected,
    required this.inset, required this.line, required this.grid, required this.positive,
    required this.negative, required this.cursor, required this.surface}) : super(repaint: reveal);

  final List<double?> values;
  final int total;
  final Animation<double> reveal;
  final int? selected;
  final double inset;
  final Color line, grid, positive, negative, cursor, surface;
  Size? _size;
  final _trace = Path();
  final _area = Path();

  double _x(Rect plot, num ply) => plot.left + plot.width * ply / (total > 1 ? total - 1 : 1);
  double _y(Rect plot, double value) => plot.center.dy - value * plot.height / 2;

  void _prepare(Rect plot) {
    _trace.reset();
    _area.reset();
    Offset? previous;
    for (var i = 0; i < values.length; i++) {
      final value = values[i];
      if (value == null) {
        if (previous != null) {
          _area.lineTo(previous.dx, plot.center.dy);
          _area.close();
        }
        previous = null;
        continue;
      }
      final point = Offset(_x(plot, i), _y(plot, value));
      if (previous == null) {
        _trace.moveTo(point.dx, point.dy);
        _area.moveTo(point.dx, plot.center.dy);
      } else {
        _trace.lineTo(point.dx, point.dy);
      }
      _area.lineTo(point.dx, point.dy);
      previous = point;
    }
    if (previous != null) {
      _area.lineTo(previous.dx, plot.center.dy);
      _area.close();
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 2 * inset || size.height <= 2 * inset) return;
    final plot = (Offset.zero & size).deflate(inset);
    if (_size != size) {
      _size = size;
      _prepare(plot);
    }
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)), Paint()..color = surface);
    for (final fraction in const [.0, .25, .5, .75, 1.0]) {
      final x = plot.left + plot.width * fraction;
      canvas.drawLine(Offset(x, plot.top), Offset(x, plot.bottom), Paint()..color = grid);
    }
    final zero = plot.center.dy;
    canvas.drawLine(Offset(plot.left, zero), Offset(plot.right, zero), Paint()..color = grid);
    if (reveal.value >= 0 && values.isNotEmpty) {
      final end = reveal.value.clamp(0.0, (values.length - 1).toDouble());
      final right = _x(plot, end);
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(0, 0, right + (end == values.length - 1 ? 2 : 0), size.height));
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(0, 0, size.width, zero));
      canvas.drawPath(_area, Paint()..color = positive);
      canvas.restore();
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(0, zero, size.width, size.height));
      canvas.drawPath(_area, Paint()..color = negative);
      canvas.restore();
      canvas.drawPath(_trace, Paint()..color = line..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round..strokeWidth = 2);
      canvas.restore();
      for (var i = 0; i <= end.floor(); i++) {
        if (values[i] case final value?) {
          if ((i == 0 || values[i - 1] == null) && (i + 1 == values.length || values[i + 1] == null)) {
            canvas.drawCircle(Offset(_x(plot, i), _y(plot, value)), 2, Paint()..color = line);
          }
        }
      }
      final low = end.floor(), high = end.ceil();
      final a = values[low], b = values[high];
      if (selected == null && a != null && b != null) {
        canvas.drawCircle(Offset(right, _y(plot, a + (b - a) * (end - low))), 3, Paint()..color = cursor);
      }
    }
    final active = selected;
    if (active != null && active >= 0 && active < values.length) {
      final x = _x(plot, active);
      canvas.drawLine(Offset(x, plot.top), Offset(x, plot.bottom), Paint()..color = cursor..strokeWidth = 2);
      if (values[active] case final value?) {
        final point = Offset(x, _y(plot, value));
        canvas.drawCircle(point, 5, Paint()..color = surface);
        canvas.drawCircle(point, 3, Paint()..color = cursor);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _EvaluationPainter old) => total != old.total || selected != old.selected ||
    !listEquals(values, old.values) || line != old.line || grid != old.grid || positive != old.positive ||
    negative != old.negative || cursor != old.cursor || surface != old.surface;
}
