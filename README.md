# CHAD

**Chess Advanced Databases** — gestor local de bases de partidas de ajedrez para Android.

CHAD está pensado para importar, explorar, buscar, combinar y editar partidas PGN, guardar anotaciones y analizar partidas con Stockfish.

> Estado: prototipo en desarrollo. Ya hay importación/creación PGN, navegación por jugadas y análisis Stockfish inicial; faltan funciones avanzadas de edición y persistencia de anotaciones.

## Objetivos

- Administrar bases PGN localmente.
- Importar, agregar, editar, eliminar y fusionar partidas.
- Buscar por metadatos y explorar partidas en un tablero.
- Guardar anotaciones y exportar PGN.
- Analizar posiciones con Stockfish integrado en Android (análisis completo por partida pendiente).
- Crear bases PGN y agregar partidas con cabeceras y notación SAN.
- Revisar partidas jugada a jugada y configurar el tiempo de análisis.

## Compilación

El proyecto usa Flutter. GitHub Actions prepara Flutter y Android SDK y publica un APK como artefacto en cada ejecución manual o cambio a `main`. Cada push a `main` también crea una GitHub Release de prueba (`main-<número de ejecución>`) con el APK adjunto. Para crear una Release de versión, crea y publica un tag, por ejemplo `v0.1.0`:

```sh
git tag v0.1.0
git push origin v0.1.0
```

```sh
flutter pub get
flutter run
flutter build apk --release
```

La integración usa `stockfish_chess_engine`, que empaqueta Stockfish nativo para Android. Stockfish se distribuye bajo GPL; antes de publicar APKs, CHAD deberá incluir los avisos, textos de licencia y ofertas de código fuente correspondientes a las versiones exactas distribuidas. Verifica también las licencias de todas las dependencias empaquetadas.
