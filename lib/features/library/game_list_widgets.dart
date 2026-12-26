import 'package:flutter/material.dart';

import '../../models/pgn_database.dart';
import 'library_overview.dart';

class DatabaseListHeader extends StatelessWidget {
  const DatabaseListHeader({
    required this.name,
    required this.total,
    required this.onStatistics,
    this.onAdd,
    this.onSelect,
    this.onAction,
    this.hasManagement = false,
    super.key,
  });

  final String name;
  final int total;
  final VoidCallback onStatistics;
  final VoidCallback? onAdd, onSelect;
  final ValueChanged<String>? onAction;
  final bool hasManagement;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      LibraryHeading(name, prominent: true),
      Text('$total ${total == 1 ? 'partida' : 'partidas'} en la base'),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilledButton.icon(
            onPressed: onAdd,
            icon: const ExcludeSemantics(child: Icon(Icons.add)),
            label: const Text('Agregar partida'),
          ),
          TextButton.icon(
            onPressed: onStatistics,
            icon: const ExcludeSemantics(child: Icon(Icons.bar_chart)),
            label: const Text('Estadísticas'),
          ),
          if (onSelect != null)
            TextButton(
              onPressed: onSelect,
              child: const Text('Seleccionar partidas'),
            ),
          _LibraryMenu(
            label: 'Gestionar base',
            onSelected: onAction,
            items: [
              const PopupMenuItem(
                value: 'merge',
                child: Text('Combinar otra base'),
              ),
              const PopupMenuItem(value: 'export', child: Text('Exportar PGN')),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'duplicates',
                child: Text('Detectar duplicados'),
              ),
              const PopupMenuItem(
                value: 'normalize',
                child: Text('Unificar jugadores o torneos'),
              ),
              const PopupMenuItem(
                value: 'restore',
                child: Text('Restaurar copia de seguridad'),
              ),
              if (hasManagement) ...const [
                PopupMenuDivider(),
                PopupMenuItem(
                  value: 'info',
                  child: Text('Información de la base'),
                ),
                PopupMenuItem(value: 'rename', child: Text('Renombrar base')),
                PopupMenuItem(value: 'duplicate', child: Text('Duplicar base')),
                PopupMenuItem(value: 'close', child: Text('Cerrar base')),
                PopupMenuItem(
                  value: 'delete',
                  child: Text('Mover base a la papelera'),
                ),
              ],
            ],
          ),
        ],
      ),
    ],
  );
}

class GameSearchControls extends StatelessWidget {
  const GameSearchControls({
    required this.controller,
    required this.onQueryChanged,
    required this.onFilter,
    required this.onSavedFilterAction,
    required this.onSort,
    required this.onReverseSort,
    required this.sort,
    required this.descending,
    this.onClear,
    this.filtersActive = false,
    super.key,
  });

  static const _orders = <String, String>{
    'original': 'Original',
    'white': 'Blancas',
    'black': 'Negras',
    'event': 'Evento',
    'site': 'Lugar',
    'round': 'Ronda',
    'eco': 'ECO',
    'whiteElo': 'Elo blancas',
    'blackElo': 'Elo negras',
    'date': 'Fecha',
    'result': 'Resultado',
  };

  final TextEditingController controller;
  final ValueChanged<String> onQueryChanged, onSavedFilterAction, onSort;
  final VoidCallback onFilter, onReverseSort;
  final VoidCallback? onClear;
  final String sort;
  final bool descending, filtersActive;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextField(
        controller: controller,
        onChanged: onQueryChanged,
        textInputAction: TextInputAction.search,
        decoration: const InputDecoration(
          prefixIcon: ExcludeSemantics(child: Icon(Icons.search)),
          labelText: 'Buscar partidas',
          hintText: 'Jugador, evento o resultado',
        ),
      ),
      const SizedBox(height: 4),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          OutlinedButton.icon(
            onPressed: onFilter,
            icon: ExcludeSemantics(
              child: Icon(
                filtersActive ? Icons.filter_alt : Icons.filter_alt_outlined,
              ),
            ),
            label: Text(filtersActive ? 'Filtros activos' : 'Filtros'),
          ),
          _LibraryMenu(
            label: 'Orden: ${_orders[sort] ?? sort}',
            onSelected: (value) {
              if (value == 'reverse') {
                onReverseSort();
              } else {
                onSort(value);
              }
            },
            items: [
              for (final entry in _orders.entries)
                CheckedPopupMenuItem(
                  value: entry.key,
                  checked: sort == entry.key,
                  child: Text(entry.value),
                ),
              const PopupMenuDivider(),
              PopupMenuItem(
                value: 'reverse',
                child: Text(
                  descending
                      ? 'Descendente · cambiar a ascendente'
                      : 'Ascendente · cambiar a descendente',
                ),
              ),
            ],
          ),
          _LibraryMenu(
            label: 'Filtros guardados',
            onSelected: onSavedFilterAction,
            items: const [
              PopupMenuItem(
                value: 'load',
                child: Text('Abrir filtros guardados'),
              ),
              PopupMenuItem(
                value: 'save',
                child: Text('Guardar filtro actual'),
              ),
            ],
          ),
          if (onClear != null)
            TextButton(
              onPressed: onClear,
              child: const Text('Limpiar búsqueda y filtros'),
            ),
        ],
      ),
    ],
  );
}

class GameSelectionBar extends StatelessWidget {
  const GameSelectionBar({
    required this.count,
    this.onSelectVisible,
    this.onCancel,
    this.onAction,
    super.key,
  });
  final int count;
  final VoidCallback? onSelectVisible, onCancel;
  final ValueChanged<String>? onAction;

  @override
  Widget build(BuildContext context) => Card.outlined(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              '$count ${count == 1 ? 'partida seleccionada' : 'partidas seleccionadas'}',
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton(
                onPressed: onSelectVisible,
                child: const Text('Seleccionar visibles'),
              ),
              _LibraryMenu(
                label: 'Acciones de selección',
                onSelected: onAction,
                items: const [
                  PopupMenuItem(
                    value: 'labels',
                    child: Text('Etiquetar selección'),
                  ),
                  PopupMenuItem(value: 'copy', child: Text('Copiar selección')),
                  PopupMenuItem(value: 'move', child: Text('Mover selección')),
                  PopupMenuItem(
                    value: 'export',
                    child: Text('Exportar selección'),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text('Eliminar selección'),
                  ),
                ],
              ),
              TextButton(
                onPressed: onCancel,
                child: const Text('Cancelar selección'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class GameListRow extends StatelessWidget {
  const GameListRow({
    required this.game,
    this.selected,
    this.onToggle,
    this.onOpen,
    this.onAction,
    super.key,
  });

  final PgnGame game;
  final bool? selected;
  final ValueChanged<bool?>? onToggle;
  final VoidCallback? onOpen;
  final ValueChanged<String>? onAction;

  @override
  Widget build(BuildContext context) {
    final title = Text('${game.white} – ${game.black}');
    final outcome = game.result.trim();
    final result = switch (outcome) {
      '1-0' => '1–0',
      '0-1' => '0–1',
      '1/2-1/2' => '½–½',
      _ => 'Sin resultado',
    };
    final spokenResult = switch (outcome) {
      '1-0' => 'Victoria de blancas',
      '0-1' => 'Victoria de negras',
      '1/2-1/2' => 'Tablas',
      _ => 'Sin resultado',
    };
    final details = [
      game.event,
      if (game.tags['Date'] case final date?
          when date.isNotEmpty && !date.startsWith('?'))
        date,
      if (game.tags['ECO'] case final eco? when eco.isNotEmpty && eco != '?')
        'ECO $eco',
    ];
    final subtitle = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          result,
          semanticsLabel: spokenResult,
          style: Theme.of(context).textTheme.labelLarge,
        ),
        Text(details.join(' · ')),
        if (game.tags['CHADTags'] case final tags? when tags.isNotEmpty)
          Text(tags),
      ],
    );
    final isSelected = selected;
    return Card.outlined(
      child: isSelected != null
          ? CheckboxListTile(
              value: isSelected,
              onChanged: onToggle,
              controlAffinity: ListTileControlAffinity.leading,
              title: title,
              subtitle: subtitle,
            )
          : Semantics(
              button: true,
              child: ListTile(
                minTileHeight: 56,
                title: title,
                subtitle: subtitle,
                onTap: onOpen,
                trailing: PopupMenuButton<String>(
                  tooltip: 'Opciones de esta partida',
                  enabled: onAction != null,
                  onSelected: onAction,
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Editar partida')),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text('Eliminar partida'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class PositionResultsCard extends StatelessWidget {
  const PositionResultsCard({required this.data, super.key});
  final Map<String, Object> data;

  @override
  Widget build(BuildContext context) {
    final matches = data['matches'] as List<int>;
    final results = (data['results'] as Map<String, int>?) ?? const {};
    final skipped = (data['skipped'] as int?) ?? 0;
    final lines =
        ((data['continuations'] as Map<String, int>?) ?? const {}).entries
            .toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LibraryHeading(
              '${matches.length} partidas en la base con esta posición',
            ),
            Text(
              '${results['1-0'] ?? 0} blancas · ${results['0-1'] ?? 0} negras · '
              '${results['1/2-1/2'] ?? 0} tablas · ${results['*'] ?? 0} sin resultado',
            ),
            if (lines.isNotEmpty)
              Text(
                'Continuaciones: ${lines.map((e) => '${e.key} (${e.value})').join(' · ')}',
              ),
            if (skipped > 0)
              Text(
                '$skipped partidas o ramas no se pudieron interpretar por completo.',
              ),
          ],
        ),
      ),
    );
  }
}

class _LibraryMenu extends StatelessWidget {
  const _LibraryMenu({
    required this.label,
    required this.items,
    this.onSelected,
  });
  final String label;
  final List<PopupMenuEntry<String>> items;
  final ValueChanged<String>? onSelected;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onSelected != null,
    child: PopupMenuButton<String>(
      tooltip: label,
      enabled: onSelected != null,
      onSelected: onSelected,
      itemBuilder: (_) => items,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: 1,
            heightFactor: 1,
            child: Wrap(
              spacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: onSelected == null
                        ? Theme.of(context).disabledColor
                        : null,
                  ),
                ),
                ExcludeSemantics(
                  child: Icon(
                    Icons.expand_more,
                    color: onSelected == null
                        ? Theme.of(context).disabledColor
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
