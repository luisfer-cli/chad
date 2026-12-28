import 'package:flutter/material.dart';

import '../../services/analysis_patch.dart';

class AnalysisAnnotationScreen extends StatefulWidget {
  const AnalysisAnnotationScreen({required this.annotations, super.key});
  final List<AnalysisAnnotation> annotations;

  @override
  State<AnalysisAnnotationScreen> createState() => _AnalysisAnnotationScreenState();
}

class _AnalysisAnnotationScreenState extends State<AnalysisAnnotationScreen> {
  final _selected = <int>{};

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Anotaciones del análisis')),
    body: SafeArea(child: ListView.builder(itemCount: widget.annotations.length, itemBuilder: (context, index) {
      final item = widget.annotations[index];
      final grade = item.grade;
      return CheckboxListTile(
        value: _selected.contains(index), title: Text(item.label),
        subtitle: Text(grade == null ? item.description : '${grade.glyph} ${grade.label}'),
        onChanged: (checked) => setState(() {
          if (checked == true) { _selected.add(index); } else { _selected.remove(index); }
        }),
      );
    })),
    bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.all(8), child: FilledButton(
      onPressed: _selected.isEmpty ? null : () => Navigator.pop(context, [
        for (final (index, item) in widget.annotations.indexed) if (_selected.contains(index)) item,
      ]), child: const Text('Aplicar al borrador'),
    ))),
  );
}
