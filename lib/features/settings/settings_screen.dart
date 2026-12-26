import 'package:flutter/material.dart';

import '../../services/app_settings.dart';
import '../profile/profile_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({this.onOpenProfile, super.key});

  final VoidCallback? onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final settings = SettingsScope.maybeOf(context);
    if (settings == null) return const Center(child: Text('No se pudieron cargar los ajustes.'));
    final theme = Theme.of(context);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Ajustes', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 16),
          if (settings.saveFailed) Card(child: ListTile(
            leading: const Icon(Icons.error_outline),
            title: const Text('No se pudieron guardar algunos ajustes.'),
            trailing: TextButton(onPressed: settings.retryFailed, child: const Text('Reintentar')),
          )),
          Text('Cuenta', style: theme.textTheme.titleMedium),
          Card(child: ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: const Text('Perfil y cuentas'),
            subtitle: const Text('Usuarios de Lichess y Chess.com, descargas y sincronización.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenProfile ?? () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ProfileScreen())),
          )),
          const SizedBox(height: 16),
          Text('Apariencia', style: theme.textTheme.titleMedium),
          Card(child: Padding(padding: const EdgeInsets.all(16), child:
            DropdownButtonFormField<ThemeMode>(
              initialValue: settings.themeMode,
              decoration: const InputDecoration(labelText: 'Tema', prefixIcon: Icon(Icons.palette_outlined)),
              items: const [
                DropdownMenuItem(value: ThemeMode.system, child: Text('Sistema')),
                DropdownMenuItem(value: ThemeMode.light, child: Text('Claro')),
                DropdownMenuItem(value: ThemeMode.dark, child: Text('Oscuro')),
              ],
              onChanged: (value) { if (value != null) settings.setTheme(value); },
            ))),
          Card(child: Padding(padding: const EdgeInsets.all(16), child:
            DropdownButtonFormField<AppAccent>(
              initialValue: settings.accent,
              decoration: const InputDecoration(labelText: 'Color de acento',
                helperText: 'También cambia los colores del tablero.', prefixIcon: Icon(Icons.color_lens_outlined)),
              items: const [
                DropdownMenuItem(value: AppAccent.green, child: Text('Verde')),
                DropdownMenuItem(value: AppAccent.blue, child: Text('Azul')),
                DropdownMenuItem(value: AppAccent.violet, child: Text('Violeta')),
                DropdownMenuItem(value: AppAccent.amber, child: Text('Ámbar')),
              ],
              onChanged: (value) { if (value != null) settings.setAccent(value); },
            ))),
          const SizedBox(height: 16),
          Text('Stockfish', style: theme.textTheme.titleMedium),
          Text('Los cambios se aplican al análisis de posición.', style: theme.textTheme.bodySmall),
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DropdownButtonFormField<int>(
                initialValue: settings.analysisSeconds,
                decoration: const InputDecoration(labelText: 'Tiempo por posición',
                  prefixIcon: Icon(Icons.timer_outlined)),
                items: [for (final seconds in AppSettings.durations)
                  DropdownMenuItem(value: seconds, child: Text('$seconds s'))],
                onChanged: (value) { if (value != null) settings.setSeconds(value); },
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                initialValue: settings.skillLevel,
                decoration: const InputDecoration(labelText: 'Potencia',
                  helperText: '20: máxima; niveles inferiores limitan el motor.',
                  prefixIcon: Icon(Icons.speed)),
                items: [for (var level = 0; level <= 20; level++)
                  DropdownMenuItem(value: level, child: Text(level == 20 ? '20 · Máxima' : '$level'))],
                onChanged: (value) { if (value != null) settings.setSkill(value); },
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                initialValue: settings.variations,
                decoration: const InputDecoration(labelText: 'Variantes',
                  helperText: 'Más variantes requieren más tiempo de análisis.',
                  prefixIcon: Icon(Icons.alt_route)),
                items: [for (var count = 1; count <= 5; count++)
                  DropdownMenuItem(value: count, child: Text('$count'))],
                onChanged: (value) { if (value != null) settings.setVariations(value); },
              ),
              SwitchListTile(contentPadding: EdgeInsets.zero,
                title: const Text('Flecha de la mejor jugada'),
                value: settings.showBestMove, onChanged: settings.setShowBestMove),
            ],
          ))),
          const SizedBox(height: 16),
          Text('Información', style: theme.textTheme.titleMedium),
          const Card(child: ListTile(leading: Icon(Icons.storage_outlined),
            title: Text('Datos locales'), subtitle: Text('Tus PGN y repertorios permanecen en este dispositivo.'))),
        ]))),
    ]);
  }
}
