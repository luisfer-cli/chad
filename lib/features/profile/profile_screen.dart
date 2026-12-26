import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/pgn_database.dart';
import '../../services/database_store.dart';
import '../../services/profile_games_client.dart';
import '../library/library_overview.dart';

/// Stores only public usernames; downloads each service to a new local database.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({this.client, this.store, super.key});
  final ProfileGamesClient? client;
  final DatabaseStore? store;
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _form = GlobalKey<FormState>();
  final _lichess = TextEditingController();
  final _chessCom = TextEditingController();
  late final _client = widget.client ?? ProfileGamesClient();
  late final _store = widget.store ?? DatabaseStore();
  final _messages = <String, String>{};
  final _downloaded = <PgnDatabase>[];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _lichess.text = prefs.getString('profile_lichess_username') ?? '';
        _chessCom.text = prefs.getString('profile_chesscom_username') ?? '';
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() { _loading = false; _error = 'No se pudo cargar el perfil.'; });
    }
  }

  @override
  void dispose() {
    _client.close();
    _lichess.dispose();
    _chessCom.dispose();
    super.dispose();
  }

  String? _validate(String? value) {
    final name = value?.trim() ?? '';
    if (name.isEmpty || ProfileGamesClient.validUsername(name)) return null;
    return 'Usa entre 2 y 30 letras, números, guiones o guiones bajos.';
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    final ok1 = await prefs.setString('profile_lichess_username', _lichess.text.trim());
    final ok2 = await prefs.setString('profile_chesscom_username', _chessCom.text.trim());
    if (!ok1 || !ok2) throw StateError('No se pudo guardar el perfil');
  }

  Future<void> _save() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    setState(() { _busy = true; _error = null; });
    try {
      await _persist();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Perfil guardado.')));
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo guardar el perfil. Inténtalo de nuevo.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    final accounts = <(String, String)>[
      if (_lichess.text.trim().isNotEmpty) ('Lichess', _lichess.text.trim()),
      if (_chessCom.text.trim().isNotEmpty) ('Chess.com', _chessCom.text.trim()),
    ];
    if (accounts.isEmpty) {
      setState(() => _error = 'Configura al menos un usuario para descargar sus partidas.');
      return;
    }
    setState(() { _busy = true; _error = null; _messages.clear(); });
    try {
      await _persist();
    } catch (_) {
      if (mounted) setState(() { _busy = false; _error = 'No se pudo guardar el perfil. Inténtalo de nuevo.'; });
      return;
    }
    for (final (provider, username) in accounts) {
      if (!mounted) return;
      setState(() => _messages[provider] = 'Descargando partidas…');
      try {
        final source = provider == 'Lichess' ? await _client.lichess(username) :
          await _client.chessCom(username, onProgress: (done, total) {
            if (mounted) setState(() => _messages[provider] = 'Descargando archivos mensuales: $done / $total');
          });
        if (!mounted) return;
        if (source.trim().isEmpty) {
          setState(() => _messages[provider] = 'No se encontraron partidas públicas.');
          continue;
        }
        final database = await _store.importPgnText('${provider == 'Lichess' ? 'lichess' : 'chesscom'}_$username', source);
        if (!mounted) return;
        setState(() {
          _downloaded.add(database);
          _messages[provider] = '${database.games.length} partidas guardadas en ${database.name}.';
        });
      } on ProfileDownloadException catch (error) {
        if (!mounted) return;
        setState(() => _messages[provider] = switch (error.failure) {
          ProfileDownloadFailure.notFound => 'No se encontró el usuario.',
          ProfileDownloadFailure.rateLimited => 'Demasiadas solicitudes. Inténtalo más tarde.',
          ProfileDownloadFailure.invalidUser => 'El nombre de usuario no es válido.',
          ProfileDownloadFailure.invalidResponse => 'La respuesta del servicio no es válida.',
          ProfileDownloadFailure.server => 'El servicio no pudo completar la descarga. Inténtalo de nuevo.',
        });
      } on FormatException {
        if (mounted) setState(() => _messages[provider] = 'La respuesta no contiene un PGN válido.');
      } catch (_) {
        if (mounted) setState(() => _messages[provider] = 'No se pudo descargar o guardar. Comprueba la conexión y vuelve a intentar.');
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _sync() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    final accounts = <(String, String)>[
      if (_lichess.text.trim().isNotEmpty) ('Lichess', _lichess.text.trim()),
      if (_chessCom.text.trim().isNotEmpty) ('Chess.com', _chessCom.text.trim()),
    ];
    if (accounts.isEmpty) {
      setState(() => _error = 'Configura al menos un usuario para sincronizar.');
      return;
    }
    final account = await showDialog<(String, String)>(context: context, builder: (context) => SimpleDialog(
      title: const Text('Sincronizar cuenta'),
      children: [for (final item in accounts) SimpleDialogOption(
        onPressed: () => Navigator.pop(context, item), child: Text('${item.$1}: ${item.$2}'))],
    ));
    if (!mounted || account == null) return;
    setState(() { _busy = true; _error = null; });
    try {
      final choices = await _store.recentSummaries();
      if (!mounted) return;
      if (choices.isEmpty) {
        setState(() => _error = 'Primero descarga o abre una base del servicio.');
        return;
      }
      final choice = await showDialog<RecentDatabase>(context: context, builder: (context) => SimpleDialog(
        title: const Text('Selecciona la base de esta cuenta'),
        children: [for (final item in choices) SimpleDialogOption(
          onPressed: () => Navigator.pop(context, item), child: Text(item.name))],
      ));
      if (!mounted || choice == null) return;
      setState(() => _messages[account.$1] = 'Descargando partidas para comparar…');
      final database = await _store.openRecent(choice);
      final source = account.$1 == 'Lichess' ? await _client.lichess(account.$2) :
        await _client.chessCom(account.$2, onProgress: (done, total) {
          if (mounted) setState(() => _messages[account.$1] = 'Descargando archivos mensuales: $done / $total');
        });
      if (source.trim().isEmpty) {
        if (mounted) setState(() => _messages[account.$1] = 'No se encontraron partidas públicas.');
        return;
      }
      final (updated, count) = await _store.syncProfileGames(database, source,
        provider: account.$1 == 'Lichess' ? 'lichess' : 'chesscom');
      if (!mounted) return;
      setState(() {
        _downloaded.removeWhere((item) => item.path == updated.path);
        _downloaded.add(updated);
        _messages[account.$1] = '$count partidas nuevas añadidas a ${updated.name}.';
      });
    } on FormatException {
      if (mounted) setState(() => _error = 'No se sincronizó: la base o la descarga contiene partidas sin identificador reconocible del servicio.');
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo sincronizar. Comprueba la conexión y que la base no haya cambiado.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Perfil')),
    body: SafeArea(child: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: libraryContentWidth),
      child: ListView(padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 24), children: [
      const SizedBox(height: 8),
      if (_loading) const Text('Cargando perfil…') else Form(
        key: _form, autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextFormField(controller: _lichess, enabled: !_busy, validator: _validate,
            textInputAction: TextInputAction.next, autocorrect: false,
            decoration: const InputDecoration(labelText: 'Usuario de Lichess')),
          const SizedBox(height: 12),
          TextFormField(controller: _chessCom, enabled: !_busy, validator: _validate,
            textInputAction: TextInputAction.done, autocorrect: false,
            decoration: const InputDecoration(labelText: 'Usuario de Chess.com')),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(onPressed: _busy ? null : _download,
              icon: const ExcludeSemantics(child: Icon(Icons.download_outlined)),
              label: const Text('Descargar')),
            IconButton(onPressed: _busy ? null : _sync,
              tooltip: 'Sincronizar base existente',
              icon: const ExcludeSemantics(child: Icon(Icons.sync))),
            IconButton(onPressed: _busy ? null : _save,
              tooltip: 'Guardar perfil',
              icon: const ExcludeSemantics(child: Icon(Icons.save_outlined))),
            const _ProfileHelp(),
          ]),
        ])),
      const SizedBox(height: 12),
      if (_busy) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: LinearProgressIndicator()),
      if (_error != null) Semantics(liveRegion: true, child: Text(_error!)),
      for (final entry in _messages.entries) Semantics(liveRegion: true,
        child: Padding(padding: const EdgeInsets.only(top: 8), child: Text('${entry.key}: ${entry.value}'))),
      for (final database in _downloaded) ListTile(
        title: Text(database.name), subtitle: Text('${database.games.length} partidas'),
        trailing: TextButton(onPressed: _busy ? null : () => Navigator.pop(context, database), child: const Text('Abrir')),
      ),
    ])))),
  );
}

class _ProfileHelp extends StatelessWidget {
  const _ProfileHelp();

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Ayuda de cuentas',
    icon: const ExcludeSemantics(child: Icon(Icons.help_outline)),
    onPressed: () => showDialog<void>(context: context, builder: (context) => AlertDialog(
      title: const Text('Cuentas públicas'),
      content: const Text('No necesitas contraseña. Descargar crea una base nueva. '
        'Sincronizar descarga el historial completo y añade solo las partidas nuevas '
        'a la base que elijas, sin cambiar las existentes.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar'))],
    )),
  );
}
