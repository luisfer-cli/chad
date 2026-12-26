import 'package:flutter/material.dart';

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
              padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 8),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _LibraryIntro(
                      onImport: onImport,
                      onCreate: onCreate,
                      searchingPosition: searchingPosition,
                      error: actionError,
                    ),
                    _LibraryUtilities(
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
                  const SliverToBoxAdapter(
                    child: LibraryHeading('Bases de partidas'),
                  ),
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
                            'Aún no hay bases. Importa un PGN o crea una base vacía para empezar.',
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
    required this.searchingPosition,
    this.error,
  });

  final VoidCallback? onImport, onCreate;
  final bool searchingPosition;
  final String? error;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const LibraryHeading('Tu biblioteca', prominent: true),
      const Text('Chess Advanced Databases'),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            onPressed: onImport,
            icon: const ExcludeSemantics(child: Icon(Icons.file_open_outlined)),
            label: const Text('Importar PGN'),
          ),
          OutlinedButton.icon(
            onPressed: onCreate,
            icon: const ExcludeSemantics(
              child: Icon(Icons.create_new_folder_outlined),
            ),
            label: const Text('Nueva base'),
          ),
        ],
      ),
      if (searchingPosition)
        const LibraryNotice(
          text: 'Elige una base para buscar la posición del tablero.',
        ),
      if (error != null) LibraryNotice(text: error!),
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
      if (isOpening) 'Abriendo…' else if (isOpen) 'Abierta',
      if (database.gameCount case final count?)
        '$count ${count == 1 ? 'partida' : 'partidas'}',
    ];
    return Card.outlined(
      child: Semantics(
        button: true,
        child: ListTile(
          minTileHeight: 56,
          leading: const ExcludeSemantics(child: Icon(Icons.storage_outlined)),
          title: Text(database.name),
          subtitle: detail.isEmpty ? null : Text(detail.join(' · ')),
          trailing: const ExcludeSemantics(child: Icon(Icons.chevron_right)),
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
  Widget build(BuildContext context) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    title: const Text('Herramientas de biblioteca'),
    children: [
      if (onIndexed != null)
        Semantics(
          button: true,
          child: ListTile(
            leading: const ExcludeSemantics(
              child: Icon(Icons.view_list_outlined),
            ),
            title: const Text('Explorar base indexada'),
            subtitle: const Text(
              'Consulta archivos grandes sin cargar todas las partidas.',
            ),
            onTap: onIndexed,
          ),
        ),
      Semantics(
        button: true,
        child: ListTile(
          leading: const ExcludeSemantics(
            child: Icon(Icons.restore_from_trash_outlined),
          ),
          title: const Text('Papelera de bases'),
          subtitle: const Text('Recupera bases eliminadas.'),
          onTap: onTrash,
        ),
      ),
    ],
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
