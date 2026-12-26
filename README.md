# CHAD

**Chess Advanced Databases** — gestor local de bases de partidas de ajedrez para Android.

CHAD está pensado para importar, explorar, buscar, combinar y editar partidas PGN, guardar anotaciones y analizar partidas con Stockfish.

> Estado: prototipo en desarrollo. Las operaciones de biblioteca deben verificarse con copias de los archivos antes de usarlas con bases importantes.

## Objetivos

- Administrar bases PGN localmente.
- Importar, agregar, editar, eliminar y fusionar partidas.
- Buscar por metadatos y explorar partidas en un tablero.
- Guardar anotaciones y exportar PGN.
- Analizar posiciones y líneas principales con Stockfish integrado en Android.
- Crear bases PGN y agregar partidas con cabeceras y notación SAN.
- Revisar partidas en un árbol integrado con variantes, selección de jugadas y desplazamiento independiente.

## Biblioteca y limitaciones actuales

- La biblioteca permite gestionar bases, seleccionar partidas y copiarlas, moverlas, exportarlas o eliminarlas en lote. Las bases eliminadas se pueden restaurar desde la papelera; los cambios sobre partidas crean copias de seguridad.
- Los filtros pueden combinar cabeceras, fechas, Elo, secuencia SAN, material y anotaciones. Las búsquedas guardadas incluyen el orden y el filtro de posición. La búsqueda de secuencias y material recorre variantes legales.
- Las etiquetas se guardan en la cabecera `CHADTags` del PGN; por tanto, también se incluyen al compartir o exportar la partida. Los duplicados se detectan únicamente si el PGN de las partidas es idéntico.
- La lista de bases recientes solo consulta sus archivos y carga el PGN al abrir la base elegida; el número de partidas se conserva como caché de presentación y se invalida si cambia el tamaño o la fecha del archivo. Las pestañas abiertas conservan filtros y estado al cambiar entre ellas. Las búsquedas se ejecutan en segundo plano y se pueden cancelar; las búsquedas recientes por posición se conservan en memoria mientras la base está abierta. **Todavía no existe un índice persistente de partidas o posiciones.** Cada PGN abierto se carga completo en memoria, por lo que el rendimiento con bases muy grandes o muchas pestañas no está garantizado; la importación aún no ofrece progreso ni cancelación.
- El separador de partidas del lector actual se basa en cabeceras `Event`; algunos PGN sin esa cabecera o con estructuras inusuales requieren revisión antes de editarlos.
- En «Problemas» se pueden importar conjuntos PGN independientes para repetirlos con el método del pájaro carpintero. Cada partida debe tener cabecera `Event`, comenzar en la posición del problema (mediante `SetUp`/`FEN` cuando corresponda) y contener una solución legal. El turno de esa posición es el bando que resuelve; se aceptan las variantes legales registradas. Cada conjunto guarda una copia de sus problemas y su progreso, sin modificar el PGN importado. Al completar una ronda se puede iniciar la siguiente, reduciendo el plazo a la mitad hasta llegar a un día. La proyección y los pendientes se muestran dentro de la aplicación; **las notificaciones del sistema todavía no están implementadas**.

- En «Perfil» se guardan los nombres públicos de Lichess y Chess.com y se descargan las partidas disponibles mediante sus API públicas, sin pedir contraseñas. Cada servicio se guarda en una base PGN nueva; repetir la descarga crea otra copia y no elimina duplicados. Se descargan archivos completos en memoria, por lo que los historiales muy grandes pueden superar la capacidad del dispositivo. Las API pueden limitar solicitudes o excluir información privada.

- El tablero libre permite importar una partida PGN o posición FEN del portapapeles, o la última partida pública de los usuarios configurados en Perfil. Si hay cambios sin guardar, pide confirmación antes de reemplazarlos. Las partidas importadas se guardan con sus cabeceras, posición inicial, comentarios y variantes.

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

Las piezas de ajedrez son el conjunto Cburnett, de Colin M. L. Burnett, distribuido bajo CC BY-SA 3.0. La atribución y el texto de la licencia se incluyen en `assets/pieces/cburnett/NOTICE.txt` y `LICENSE.txt`.

La integración usa `stockfish_chess_engine`, que empaqueta Stockfish nativo para Android. Stockfish se distribuye bajo GPL; antes de publicar APKs, CHAD deberá incluir los avisos, textos de licencia y ofertas de código fuente correspondientes a las versiones exactas distribuidas. Verifica también las licencias de todas las dependencias empaquetadas.
