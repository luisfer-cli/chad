# CHAD

**Chess Advanced Databases** — gestor local de bases de partidas de ajedrez para Android.

CHAD está pensado para importar, explorar, buscar, combinar y editar partidas PGN, guardar anotaciones y analizar partidas con Stockfish.

> Estado: inicio del proyecto. El MVP y la integración de Stockfish todavía están por implementar.

## Objetivos

- Administrar bases PGN localmente.
- Importar, agregar, editar, eliminar y fusionar partidas.
- Buscar por metadatos y explorar partidas en un tablero.
- Guardar anotaciones y exportar PGN.
- Analizar partidas completas con Stockfish en Android.

## Compilación

El proyecto usa Flutter. GitHub Actions prepara Flutter y Android SDK y publica un APK de release como artefacto en cada ejecución manual o cambio a `main`.

```sh
flutter pub get
flutter run
flutter build apk --release
```

Stockfish se integrará posteriormente como motor UCI Android, incluyendo los binarios y archivos de red necesarios conforme a su licencia GPL.
