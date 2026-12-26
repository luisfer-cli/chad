import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/pgn_database.dart';
import '../../services/database_store.dart';
import '../../services/profile_games_client.dart';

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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Perfil')),
    body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
      Text('Cuentas de ajedrez', style: Theme.of(context).textTheme.headlineSmall),
      const Text('Guarda tus usuarios públicos y descarga sus partidas. No se solicitan contraseñas.'),
      const SizedBox(height: 16),
      if (_loading) const Text('Cargando perfil…') else Form(
        key: _form, autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextFormField(controller: _lichess, enabled: !_busy, validator: _validate,
            textInputAction: TextInputAction.next, autocorrect: false,
            decoration: const InputDecoration(labelText: 'Usuario de Lichess', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextFormField(controller: _chessCom, enabled: !_busy, validator: _validate,
            textInputAction: TextInputAction.done, autocorrect: false,
            decoration: const InputDecoration(labelText: 'Usuario de Chess.com', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton(onPressed: _busy ? null : _save, child: const Text('Guardar perfil')),
            FilledButton.icon(onPressed: _busy ? null : _download,
              icon: const Icon(Icons.download_outlined), label: const Text('Descargar partidas')),
          ]),
        ])),
      const SizedBox(height: 12),
      const Text('Cada descarga crea una base independiente por servicio y no modifica las bases existentes.'),
      if (_busy) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: LinearProgressIndicator()),
      if (_error != null) Semantics(liveRegion: true, child: Text(_error!)),
      for (final entry in _messages.entries) Semantics(liveRegion: true,
        child: Padding(padding: const EdgeInsets.only(top: 8), child: Text('${entry.key}: ${entry.value}'))),
      for (final database in _downloaded) ListTile(
        title: Text(database.name), subtitle: Text('${database.games.length} partidas'),
        trailing: TextButton(onPressed: _busy ? null : () => Navigator.pop(context, database), child: const Text('Abrir')),
      ),
    ])),
  );
}
