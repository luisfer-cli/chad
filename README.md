# CHAD

**Chess Advanced Databases** — gestor local de bases de partidas de ajedrez para Android.

CHAD organiza partidas en bases SQLite `.chad`. PGN es el formato de intercambio: se abre o se importa a SQLite y se exporta cuando se necesita un archivo PGN.

> Estado: prototipo en desarrollo. Las operaciones de biblioteca deben verificarse con copias de los archivos antes de usarlas con bases importantes.

## Objetivos

- Administrar bases SQLite locales y trabajar con varias abiertas a la vez.
- Importar, agregar, editar, eliminar y fusionar partidas.
- Buscar por metadatos y explorar partidas en un tablero.
- Guardar anotaciones y exportar PGN.
- Analizar posiciones y líneas principales con Stockfish integrado en Android.
- Crear bases y agregar partidas con cabeceras y notación SAN.
- Revisar partidas en un árbol integrado con variantes, selección de jugadas y desplazamiento independiente.

## Tablero

En horizontal, el tablero y el panel de análisis se muestran en paralelo. **Anterior** y **Siguiente** están juntos en la barra inferior del panel y no se mueven al desplazar las jugadas o Stockfish. La lista sigue la jugada activa. Encima del tablero se muestra el código y el nombre de la apertura, por ejemplo, «B20 · Sicilian Defense». Desde una base se abre la partida directamente en edición: las jugadas, variantes, anotaciones y cabeceras forman un borrador hasta pulsar **Guardar cambios**. Las notas personales se guardan por separado.

En **Ajustes → Stockfish → Análisis infinito**, el motor sigue buscando en la posición actual con un hilo y una tabla de transposición de 32 MiB. El análisis de posición se detiene si el tablero se oculta o la app pasa a segundo plano. El análisis de una partida completa sigue usando un tiempo fijo por posición y puede continuar mientras navegas por CHAD. Abre el análisis activo o el último desde la barra superior de la biblioteca. Mientras haya un análisis completo, el análisis de posición espera para no abrir dos motores. El trabajo y sus resultados parciales se mantienen en memoria; no sobreviven al cierre del proceso por Android.

## Biblioteca y limitaciones actuales

- La biblioteca abre varias bases en pestañas y conserva la selección, el jugador y los filtros al cambiar de pestaña. Las pestañas se cierran desde **Administrar pestañas** y la paginación muestra el rango dentro del listado actual. En ventanas amplias, el catálogo queda al lado de las partidas. «Importar PGN» crea directamente una base indexada: muestra las partidas detectadas mientras lee el archivo y cuántas de ellas se han procesado al escribir la base. Los PGN de la biblioteca anterior se convierten al abrirlos, sin tocar el original.
- Selecciona partidas y usa **Copiar** o **Mover**, o mantenlas pulsadas y arrástralas a otra pestaña o base del catálogo para **copiar**. «Gestionar base» permite renombrar, duplicar, combinar evitando duplicados exactos, exportar y enviar a la papelera. Las partidas retiradas se pueden recuperar. Un traslado exige que SQLite pueda confirmar de forma atómica en las dos bases.
- **Tablero lateral** en una base: mueve piezas legalmente o toca una continuación para filtrar el listado por la nueva posición. Las flechas recorren el historial de posiciones. La barra de resultados resume todas las coincidencias de los filtros, no solo la página. Cada continuación muestra su frecuencia y resultados; una partida puede contribuir a varias jugadas si incluye variantes. En el visor, las flechas de partida anterior y siguiente recorren las coincidencias de la base aunque estén en otra página.
- **Jugadores** muestra un directorio alfabético con búsqueda por prefijo y conteo de partidas de ambos colores. Al elegir un jugador se filtra la pestaña; desde ahí puede unificarse su nombre. La vista también admite filtro por resultado, estadísticas de resultados, etiquetas y detección de duplicados exactos.
- **Referencia de aperturas**, disponible desde el tablero libre y al revisar una partida de la biblioteca, se abre en un modal con un resumen de la posición y el número de partidas y resultados por continuación. Toca la jugada para ver las partidas que la contienen; el botón de jugar avanza el tablero del modal. Referencia y la búsqueda desde el tablero usan el índice persistente de posiciones. La primera consulta construye el índice completo e incluye variantes; puede tardar y usar más disco que el PGN. Las ediciones actualizan las posiciones de la partida afectada, y al añadir partidas solo se indexa el tramo nuevo.
- Todavía no se han trasladado las búsquedas guardadas, el filtro avanzado por Elo/SAN/material/anotaciones, la detección de duplicados por similitud, las estadísticas ECO ni la gestión de instantáneas del editor anterior.
- El separador de partidas del lector actual se basa en cabeceras `Event`; algunos PGN sin esa cabecera o con estructuras inusuales requieren revisión antes de editarlos.
- [Plan de rendimiento y benchmark de la biblioteca](docs/database-performance.md): SQLite como almacén interno, con PGN para importar y exportar.
- [Comparativa con gestores de ajedrez para Android](docs/competencia-android.md): funcionalidades pendientes y orden recomendado.
- Las funciones de repertorio y Woodpecker están ocultas temporalmente; sus datos locales no se eliminan.
- El tablero y el explorador identifican aperturas mediante un catálogo local de Lichess con los 500 códigos ECO (A00–E99) y 3.865 posiciones; los nombres están en inglés. Es una colección abierta, no una edición oficial ni un listado de todas las variantes posibles. Se reconocen transposiciones por posición, turno y derechos de enroque y captura al paso; al avanzar fuera del catálogo se muestra el último ECO identificado en la línea disponible. Un FEN importado sin historial solo puede identificarse por su posición actual. La instantánea y su licencia se documentan en `assets/openings/README.md`.

- En «Ajustes → Perfil y cuentas» se guardan los nombres públicos de Lichess y Chess.com y se descargan las partidas disponibles mediante sus API públicas, sin pedir contraseñas. «Descargar» crea una base SQLite nueva; «Sincronizar base existente» compara identificadores del servicio y añade solo partidas nuevas, sin sobrescribir las existentes. Se debe elegir la base correcta y todas sus partidas y las descargadas deben tener identificadores reconocibles; de lo contrario se rechaza la sincronización. La descarga todavía obtiene el historial completo en memoria, por lo que los historiales muy grandes pueden superar la capacidad del dispositivo. Las API pueden limitar solicitudes o excluir información privada.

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

El SVG original del icono de CHAD está en [`assets/branding/chad-launcher.svg`](assets/branding/chad-launcher.svg); Android usa los recursos vectoriales `chad_launcher`.

Las piezas de ajedrez son el conjunto Cburnett, de Colin M. L. Burnett, distribuido bajo CC BY-SA 3.0. La atribución y el texto de la licencia se incluyen en `assets/pieces/cburnett/NOTICE.txt` y `LICENSE.txt`.

La integración usa `stockfish_chess_engine`, que empaqueta Stockfish nativo para Android. Stockfish se distribuye bajo GPL; antes de publicar APKs, CHAD deberá incluir los avisos, textos de licencia y ofertas de código fuente correspondientes a las versiones exactas distribuidas. Verifica también las licencias de todas las dependencias empaquetadas.
