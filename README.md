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

- La vista de biblioteca separa las bases de sus listados de partidas: «Importar PGN» y «Nueva base» están en la portada, y la vista indexada y la papelera están en «Herramientas de biblioteca». La flecha de regreso vuelve a las bases sin cerrar la base actual ni perder sus filtros.
- En una base, «Gestionar base» reúne la exportación y el mantenimiento; la búsqueda, el orden, los filtros y la selección múltiple tienen controles propios. Las bases eliminadas se pueden restaurar desde la papelera; los cambios sobre partidas crean copias de seguridad.
- Desde el tablero libre, el explorador de aperturas permite elegir una base de referencia, consultar resultados y continuaciones para la posición actual, y avanzar o retroceder por las jugadas encontradas. Cuenta como máximo una vez cada partida por continuación e incluye variantes. La búsqueda vuelve a recorrer el PGN en cada posición; todavía no usa un índice de posiciones.
- Los filtros pueden combinar cabeceras, fechas, Elo, secuencia SAN, material y anotaciones. Las búsquedas guardadas incluyen el orden y el filtro de posición. La búsqueda de secuencias y material recorre variantes legales.
- Las etiquetas se guardan en la cabecera `CHADTags` del PGN; por tanto, también se incluyen al compartir o exportar la partida. La detección de duplicados permite comparar el PGN exacto o buscar candidatas con los mismos jugadores, fecha completa, posición inicial y línea principal legal. Las candidatas pueden contener anotaciones o variantes diferentes y deben revisarse antes de eliminar.
- En las opciones de la base se pueden unificar dos nombres existentes de jugador o torneo. La operación exige elegir ambos nombres y confirmar el número de partidas afectadas; crea una copia de seguridad y permite deshacer. No identifica automáticamente si dos nombres corresponden a la misma persona o evento.
- La lista de bases recientes solo consulta sus archivos y carga el PGN al abrir la base elegida; el número de partidas se conserva como caché de presentación y se invalida si cambia el tamaño o la fecha del archivo. Las pestañas abiertas conservan filtros y estado al cambiar entre ellas. Las búsquedas se ejecutan en segundo plano y se pueden cancelar; las búsquedas recientes por posición se conservan en memoria mientras la base está abierta. La opción «Explorar base indexada» crea un índice SQLite persistente de desplazamientos y abre partidas individuales por páginas sin cargar todo el PGN en memoria; es una vista de solo lectura y se invalida si cambian el tamaño o la fecha del archivo. La vista normal y el explorador de aperturas aún cargan el PGN completo en memoria y no usan índices de posiciones, por lo que el rendimiento con bases muy grandes o muchas pestañas no está garantizado; la importación aún no ofrece progreso determinado ni cancelación.
- El separador de partidas del lector actual se basa en cabeceras `Event`; algunos PGN sin esa cabecera o con estructuras inusuales requieren revisión antes de editarlos.
- Las funciones de repertorio y Woodpecker están ocultas temporalmente; sus datos locales no se eliminan.
- Al abrir una base, «Estadísticas de partidas» resume los resultados y los códigos ECO presentes en las cabeceras PGN de toda la base, sin aplicar los filtros de la lista.
- El tablero y el explorador identifican aperturas mediante un catálogo local de Lichess con los 500 códigos ECO (A00–E99) y 3.865 posiciones; los nombres están en inglés. Es una colección abierta, no una edición oficial ni un listado de todas las variantes posibles. Se reconocen transposiciones por posición, turno y derechos de enroque y captura al paso; al avanzar fuera del catálogo se muestra el último ECO identificado en la línea disponible. Un FEN importado sin historial solo puede identificarse por su posición actual. La instantánea y su licencia se documentan en `assets/openings/README.md`.

- En «Ajustes → Perfil y cuentas» se guardan los nombres públicos de Lichess y Chess.com y se descargan las partidas disponibles mediante sus API públicas, sin pedir contraseñas. «Descargar» crea una base PGN nueva; «Sincronizar base existente» compara identificadores del servicio y añade solo partidas nuevas, sin sobrescribir las existentes. Se debe elegir la base correcta y todas sus partidas y las descargadas deben tener identificadores reconocibles; de lo contrario se rechaza la sincronización. La descarga todavía obtiene el historial completo en memoria, por lo que los historiales muy grandes pueden superar la capacidad del dispositivo. Las API pueden limitar solicitudes o excluir información privada.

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
