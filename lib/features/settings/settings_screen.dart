import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int _analysisSeconds = 3;
  bool _confirmDelete = true;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _analysisSeconds = prefs.getInt('analysis_seconds') ?? 3;
      _confirmDelete = prefs.getBool('confirm_delete') ?? true;
      _loaded = true;
    });
  }

  Future<void> _save(String key, Object value) async {
    final prefs = await SharedPreferences.getInstance();
    if (value is int) await prefs.setInt(key, value);
    if (value is bool) await prefs.setBool(key, value);
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
        Text('Configuración', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 16),
        Card(child: Column(children: [
          ListTile(title: const Text('Análisis Stockfish'),
              subtitle: const Text('Tiempo de búsqueda por posición')),
          if (!_loaded) const LinearProgressIndicator(),
          if (_loaded) Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: DropdownButtonFormField<int>(
              initialValue: _analysisSeconds,
              decoration: const InputDecoration(labelText: 'Segundos por posición'),
              items: const [2, 3, 5, 10].map((value) => DropdownMenuItem(
                value: value, child: Text('$value segundos'))).toList(),
              onChanged: (value) {
                if (value == null) return;
                setState(() => _analysisSeconds = value);
                _save('analysis_seconds', value);
              },
            ),
          ),
          SwitchListTile(
            title: const Text('Confirmar antes de eliminar'),
            value: _confirmDelete,
            onChanged: (value) {
              setState(() => _confirmDelete = value);
              _save('confirm_delete', value);
            },
          ),
        ])),
        const Card(child: ListTile(
          leading: Icon(Icons.info_outline),
          title: Text('CHAD · Chess Advanced Databases'),
          subtitle: Text('Datos PGN guardados localmente en este dispositivo.'),
        )),
      ]);
}
