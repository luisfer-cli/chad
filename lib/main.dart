import 'package:flutter/material.dart';

void main() => runApp(const ChadApp());

class ChadApp extends StatelessWidget {
  const ChadApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CHAD',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2D7652),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const DatabaseHomePage(),
    );
  }
}

class DatabaseHomePage extends StatelessWidget {
  const DatabaseHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('CHAD')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.grid_view, size: 64,
                  color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 20),
              Text('Chess Advanced Databases',
                  style: Theme.of(context).textTheme.headlineSmall,
                  textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text('Tu biblioteca de partidas, en un solo lugar.',
                  style: Theme.of(context).textTheme.bodyLarge,
                  textAlign: TextAlign.center),
              const SizedBox(height: 24),
              const Text('La gestión PGN y el análisis Stockfish llegarán en próximas versiones.',
                  textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}
