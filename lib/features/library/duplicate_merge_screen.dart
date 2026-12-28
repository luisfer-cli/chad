import 'package:flutter/material.dart';

import '../../services/duplicate_pgn_merge.dart';

class DuplicateMergeScreen extends StatelessWidget {
  const DuplicateMergeScreen({required this.title, required this.preview, super.key});
  final String title;
  final DuplicateMergePreview preview;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Revisar fusión')),
    body: SafeArea(child: CustomScrollView(slivers: [
      SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(16), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const Text('La primera copia conserva sus anotaciones. La segunda irá a la papelera.'),
          if (preview.keptHeaders.isNotEmpty) Text('Datos conservados de la primera: ${preview.keptHeaders.join(', ')}.'),
          if (preview.addedNags > 0) Text('${preview.addedNags} símbolos de anotación añadidos.'),
        ],
      ))),
      if (preview.comments.isNotEmpty) ...[
        const SliverToBoxAdapter(child: ListTile(title: Text('Comentarios que se añaden'))),
        SliverList.builder(itemCount: preview.comments.length, itemBuilder: (context, index) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), child: SelectableText(preview.comments[index]))),
      ],
      if (preview.variations.isNotEmpty) ...[
        const SliverToBoxAdapter(child: ListTile(title: Text('Variantes que se añaden'))),
        SliverList.builder(itemCount: preview.variations.length, itemBuilder: (context, index) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), child: SelectableText(preview.variations[index]))),
      ],
      SliverToBoxAdapter(child: ExpansionTile(title: const Text('Ver PGN resultante'), children: [
        Padding(padding: const EdgeInsets.all(16), child: SelectableText(preview.pgn)),
      ])),
    ])),
    bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.all(8), child: FilledButton(
      onPressed: () => Navigator.pop(context, true), child: const Text('Fusionar copias'),
    ))),
  );
}
