import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../services/database_store.dart';

/// Shared readable measure for the library and its game list.
const libraryContentWidth = 800.0;

enum LibraryLoadStatus { loading, ready, failed }

class LibraryOverview extends StatelessWidget {
  const LibraryOverview({
    required this.databases,
    required this.openPaths,
    required this.onRefresh,
    required this.onOpen,
    required this.onIndexed,
    required this.onTrash,
    this.onImport,
    this.onCreate,
    this.importActivity,
    this.openingPath,
    required this.loadStatus,
    this.searchingPosition = false,
    this.actionError,
    super.key,
  });

  final List<RecentDatabase> databases;
  final Set<String> openPaths;
  final Future<void> Function() onRefresh;
  final ValueChanged<RecentDatabase>? onOpen;
  final VoidCallback onIndexed, onTrash;
  final VoidCallback? onImport, onCreate;
  final PgnImportActivity? importActivity;
  final String? openingPath, actionError;
  final LibraryLoadStatus loadStatus;
  final bool searchingPosition;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: libraryContentWidth),
      child: RefreshIndicator(
        onRefresh: onRefresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 8),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _LibraryIntro(
                      onImport: onImport,
                      onCreate: onCreate,
                      importActivity: importActivity,
                      searchingPosition: searchingPosition,
                      error: actionError,
                      count: databases.length,
                      onIndexed: databases.isEmpty ? null : onIndexed,
                      onTrash: onTrash,
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 24),
              sliver: SliverMainAxisGroup(
                slivers: [
                  switch ((loadStatus, databases.isEmpty)) {
                    (LibraryLoadStatus.loading, true) =>
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Semantics(
                            liveRegion: true,
                            label: 'Cargando bases',
                            child: const LinearProgressIndicator(),
                          ),
                        ),
                      ),
                    (LibraryLoadStatus.failed, true) => SliverToBoxAdapter(
                      child: LibraryNotice(
                        text: 'No se pudo cargar la lista de bases.',
                        action: TextButton(
                          onPressed: onRefresh,
                          child: const Text('Reintentar'),
                        ),
                      ),
                    ),
                    (LibraryLoadStatus.ready, true) => const SliverToBoxAdapter(
                      child: LibraryNotice(
                        text:
                            'Sin bases. Importa un PGN o crea una nueva.',
                      ),
                    ),
                    _ => SliverList.builder(
                      itemCount: databases.length,
                      itemBuilder: (context, index) {
                        final database = databases[index];
                        return _DatabaseTile(
                          key: ValueKey(database.path),
                          database: database,
                          isOpen: openPaths.contains(database.path),
                          isOpening: openingPath == database.path,
                          onOpen: onOpen == null
                              ? null
                              : () => onOpen!(database),
                        );
                      },
                    ),
                  },
                  if (loadStatus == LibraryLoadStatus.failed &&
                      databases.isNotEmpty)
                    SliverToBoxAdapter(
                      child: LibraryNotice(
                        text:
                            'No se pudo actualizar la lista. Se muestran las bases anteriores.',
                        action: TextButton(
                          onPressed: onRefresh,
                          child: const Text('Reintentar'),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _LibraryIntro extends StatelessWidget {
  const _LibraryIntro({
    this.onImport,
    this.onCreate,
    this.importActivity,
    required this.searchingPosition,
    this.error,
    required this.count,
    required this.onTrash,
    this.onIndexed,
  });

  final int count;
  final VoidCallback onTrash;
  final VoidCallback? onIndexed;
  final VoidCallback? onImport, onCreate;
  final PgnImportActivity? importActivity;
  final bool searchingPosition;
  final String? error;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(children: [
        Expanded(child: LibraryHeading('Bases · $count')),
        IconButton(
          tooltip: 'Nueva base',
          onPressed: onCreate,
          icon: const ExcludeSemantics(child: Icon(Icons.create_new_folder_outlined)),
        ),
        _LibraryUtilities(onIndexed: onIndexed, onTrash: onTrash),
      ]),
      const SizedBox(height: 4),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            onPressed: onImport,
            icon: const ExcludeSemantics(child: Icon(Icons.file_open_outlined)),
            label: const Text('Importar PGN'),
          ),
        ],
      ),
      if (importActivity case final activity?) activity,
      if (searchingPosition)
        const LibraryNotice(
          text: 'Elige una base para buscar la posición.',
        ),
      if (error != null) LibraryNotice(text: error!),
    ],
  );
}

class PgnImportActivity extends StatelessWidget {
  const PgnImportActivity({required this.progress, required this.cancelling,
    required this.onCancel, super.key});

  final double? progress;
  final bool cancelling;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(liveRegion: true, child: Text(cancelling ? 'Cancelando…' : 'Importando PGN…')),
      LinearProgressIndicator(value: progress, semanticsLabel: 'Progreso de importación'),
      Semantics(button: true, sortKey: const OrdinalSortKey(0),
        child: TextButton(
          onPressed: cancelling || progress == 1 ? null : onCancel,
          child: const Text('Cancelar importación'),
        )),
    ],
  );
}

class _DatabaseTile extends StatelessWidget {
  const _DatabaseTile({
    required this.database,
    required this.isOpen,
    required this.isOpening,
    this.onOpen,
    super.key,
  });

  final RecentDatabase database;
  final bool isOpen, isOpening;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final detail = [
      if (database.isNative) 'SQLite editable',
      if (isOpening) 'Abriendo…' else if (isOpen) 'Abierta',
      if (database.gameCount case final count?)
        '$count ${count == 1 ? 'partida' : 'partidas'}',
    ];
    return LibraryRowSurface(
      child: Semantics(
        button: true,
        sortKey: const OrdinalSortKey(1),
        child: ListTile(
          minTileHeight: 56,
          leading: const ExcludeSemantics(child: Icon(Icons.storage_outlined)),
          title: Text(database.name),
          subtitle: detail.isEmpty ? null : Text(detail.join(' · ')),
          trailing: ExcludeSemantics(child: Icon(
            isOpening ? Icons.hourglass_top : isOpen ? Icons.folder_open_outlined : Icons.chevron_right,
          )),
          onTap: onOpen,
        ),
      ),
    );
  }
}

class _LibraryUtilities extends StatelessWidget {
  const _LibraryUtilities({this.onIndexed, required this.onTrash});
  final VoidCallback? onIndexed;
  final VoidCallback onTrash;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: 'Herramientas de biblioteca',
    icon: const ExcludeSemantics(child: Icon(Icons.more_horiz)),
    onSelected: (value) {
      if (value == 'indexed') onIndexed?.call();
      if (value == 'trash') onTrash();
    },
    itemBuilder: (_) => [
      PopupMenuItem(value: 'indexed', enabled: onIndexed != null,
        child: const Text('Explorar base indexada')),
      const PopupMenuItem(value: 'trash', child: Text('Papelera de bases')),
    ],
  );
}

/// Flat rows keep the content, rather than a stack of cards, in focus.
class LibraryRowSurface extends StatelessWidget {
  const LibraryRowSurface({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(border: Border(
      bottom: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
    )),
    child: child,
  );
}

class LibraryHeading extends StatelessWidget {
  const LibraryHeading(this.text, {this.prominent = false, super.key});
  final String text;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final typography = Theme.of(context).textTheme;
    return Semantics(
      header: true,
      child: Text(
        text,
        style: prominent ? typography.headlineSmall : typography.titleMedium,
      ),
    );
  }
}

class LibraryNotice extends StatelessWidget {
  const LibraryNotice({required this.text, this.action, super.key});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Card.outlined(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(liveRegion: true, child: Text(text)),
          if (action != null) action!,
        ],
      ),
    ),
  );
}
