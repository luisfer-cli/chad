import 'package:flutter/material.dart';

import '../../services/app_settings.dart';
import '../library/library_overview.dart';
import '../profile/profile_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({this.onOpenProfile, super.key});
  final VoidCallback? onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final settings = SettingsScope.maybeOf(context);
    if (settings == null) return const Center(child: Text('Ajustes no disponibles.'));
    return SafeArea(top: false, child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: libraryContentWidth),
        child: ListView(padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 24), children: [
          if (settings.saveFailed) LibraryNotice(
            text: 'No se guardaron los cambios.',
            action: TextButton(onPressed: settings.retryFailed, child: const Text('Reintentar')),
          ),
          LibraryRowSurface(child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const ExcludeSemantics(child: Icon(Icons.account_circle_outlined)),
            title: const Text('Perfil y cuentas'),
            subtitle: const Text('Lichess · Chess.com'),
            trailing: const ExcludeSemantics(child: Icon(Icons.chevron_right)),
            onTap: onOpenProfile ?? () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ProfileScreen())),
          )),
          const _SettingsSection('Apariencia'),
          DropdownButtonFormField<ThemeMode>(
            initialValue: settings.themeMode,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Tema',
              prefixIcon: ExcludeSemantics(child: Icon(Icons.palette_outlined))),
            items: const [
              DropdownMenuItem(value: ThemeMode.system, child: Text('Sistema')),
              DropdownMenuItem(value: ThemeMode.light, child: Text('Claro')),
              DropdownMenuItem(value: ThemeMode.dark, child: Text('Oscuro')),
            ],
            onChanged: (value) { if (value != null) settings.setTheme(value); },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<AppAccent>(
            initialValue: settings.accent,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Color',
              prefixIcon: ExcludeSemantics(child: Icon(Icons.color_lens_outlined))),
            items: const [
              DropdownMenuItem(value: AppAccent.green, child: Text('Verde')),
              DropdownMenuItem(value: AppAccent.blue, child: Text('Azul')),
              DropdownMenuItem(value: AppAccent.violet, child: Text('Violeta')),
              DropdownMenuItem(value: AppAccent.amber, child: Text('Ámbar')),
            ],
            onChanged: (value) { if (value != null) settings.setAccent(value); },
          ),
          const _SettingsSection('Stockfish'),
          SwitchListTile(contentPadding: EdgeInsets.zero,
            title: const Text('Análisis infinito'),
            subtitle: const Text('Un hilo, solo con el tablero visible'),
            secondary: const ExcludeSemantics(child: Icon(Icons.all_inclusive)),
            value: settings.infiniteAnalysis, onChanged: settings.setInfiniteAnalysis),
          DropdownButtonFormField<int>(
            initialValue: settings.analysisSeconds,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Tiempo por posición',
              prefixIcon: ExcludeSemantics(child: Icon(Icons.timer_outlined))),
            items: [for (final seconds in AppSettings.durations)
              DropdownMenuItem(value: seconds, child: Text('$seconds s'))],
            onChanged: settings.infiniteAnalysis ? null : (value) { if (value != null) settings.setSeconds(value); },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: settings.skillLevel,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Potencia',
              prefixIcon: ExcludeSemantics(child: Icon(Icons.speed))),
            items: [for (var level = 0; level <= 20; level++)
              DropdownMenuItem(value: level, child: Text(level == 20 ? '20 · Máxima' : '$level'))],
            onChanged: (value) { if (value != null) settings.setSkill(value); },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: settings.variations,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Variantes',
              prefixIcon: ExcludeSemantics(child: Icon(Icons.alt_route))),
            items: [for (var count = 1; count <= 5; count++)
              DropdownMenuItem(value: count, child: Text('$count'))],
            onChanged: (value) { if (value != null) settings.setVariations(value); },
          ),
          SwitchListTile(contentPadding: EdgeInsets.zero,
            title: const Text('Mejor jugada'),
            secondary: const ExcludeSemantics(child: Icon(Icons.north_east)),
            value: settings.showBestMove, onChanged: settings.setShowBestMove),
          const Divider(),
          Padding(padding: const EdgeInsetsDirectional.only(top: 16),
            child: Text('PGN y repertorios guardados en este dispositivo.',
              style: Theme.of(context).textTheme.bodySmall)),
        ]),
      ),
    ));
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(top: 20, bottom: 12),
    child: LibraryHeading(label),
  );
}
