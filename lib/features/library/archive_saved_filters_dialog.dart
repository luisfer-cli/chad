import 'package:flutter/material.dart';

import '../../models/pgn_database.dart';
import '../../services/saved_archive_filters.dart';
import 'workspace_controls.dart';

enum ArchiveFilterAction { save, apply, remove }
typedef ArchiveFilterChoice = ({ArchiveFilterAction action, SavedArchiveFilter? filter});

class ArchiveSavedFiltersDialog extends StatelessWidget {
  const ArchiveSavedFiltersDialog({required this.filters, required this.canSave, super.key});
  final List<SavedArchiveFilter> filters;
  final bool canSave;

  @override
  Widget build(BuildContext context) => SimpleDialog(title: const Text('Filtros guardados'), children: [
    if (canSave) ListTile(minTileHeight: 48, title: const Text('Guardar filtro actual'),
      leading: const ExcludeSemantics(child: Icon(Icons.bookmark_add_outlined)),
      onTap: () => Navigator.pop<ArchiveFilterChoice>(context, (action: ArchiveFilterAction.save, filter: null))),
    if (filters.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Sin filtros guardados.')),
    for (final filter in filters) ListTile(minTileHeight: 48, title: Text(filter.name),
      subtitle: Text([
        if (filter.player case final player?) player,
        if (filter.result case final result?) displayGameResult(result),
        if (filter.fen != null) 'Posición',
      ].join(' · ')),
      onTap: () => Navigator.pop<ArchiveFilterChoice>(context, (action: ArchiveFilterAction.apply, filter: filter)),
      trailing: WorkspaceIcon('Quitar filtro ${filter.name}', Icons.delete_outline,
        () => Navigator.pop<ArchiveFilterChoice>(context, (action: ArchiveFilterAction.remove, filter: filter)), order: 1)),
  ]);
}