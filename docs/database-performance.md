# Rendimiento de la biblioteca

PGN se mantiene como formato de intercambio. La copia editable `.chad` es una base SQLite independiente inspirada en la separación de metadatos y partidas de Scid; no es compatible con archivos Scid. Por ahora cada fila conserva su partida como texto PGN, sin intentar codificar comentarios, variantes ni NAG en otro formato.

## Primera etapa: acelerar la ruta indexada existente

La vista «Explorar base indexada» ya lee partidas bajo demanda. Ahora construye su índice con lotes de hasta 1024 inserciones ordinarias, en vez de una llamada a SQLite por partida. La reconstrucción sigue siendo atómica. El escaneo usa los bloques de lectura directamente para las líneas completas, sin copiar sus bytes uno a uno ni esperar un `Future` por línea. La paginación busca el ordinal inicial en la clave primaria `(source, ordinal)` en vez de saltar todas las filas anteriores con `OFFSET`. No hace falta migrar el índice existente; el PGN y la vista editable no cambian.

La entrada «Importar PGN» ahora copia y valida UTF-8 de manera incremental, con progreso y cancelación antes de publicar el archivo. Los bytes del PGN no se modifican. A partir de 8 MiB, la biblioteca abre por defecto la vista indexada sin crear una lista de todas las partidas. Ese umbral es inicial y se debe ajustar con mediciones en Android. El botón del editor conserva el acceso al flujo anterior; la búsqueda por posición iniciada desde el tablero aún requiere la vista completa. La primera apertura indexada todavía necesita un recorrido del PGN después de la copia.

Para comparar antes y después, copia el archivo del benchmark al checkout anterior y ejecuta en ambos, con el mismo SDK y equipo:

```sh
flutter test test/benchmarks/pgn_index_benchmark.dart --dart-define=CHAD_BENCH_GAMES=100000
flutter test test/benchmarks/pgn_index_benchmark.dart --dart-define=CHAD_BENCH_GAMES=1000000
```

El benchmark mide construcción, reapertura del índice persistente y latencia mediana de páginas inicial, central y final. Usa SQLite FFI en el entorno de pruebas: no sustituye medir en un Android físico en modo profile. Ahí conviene medir también partidas por segundo al importar, tiempo hasta la primera página, memoria pico, tirones de interfaz y espacio ocupado. Repetir con PGN reales que contengan comentarios, variantes y posiciones iniciales FEN; el benchmark sintético no evalúa esas cargas.

## Copias editables y explorador

1. Importar un PGN y abrirlo con «Explorar base indexada». Elegir «Crear copia SQLite editable». La copia se publica tras terminar la conversión; el PGN queda intacto. Se copia por ventanas de bytes y lotes, reutilizando los offsets. Cada fila tiene un ordinal estable y guarda el PGN de una partida. La vista pagina por ordinal, y guardar en el editor actualiza esa fila en una transacción con comprobación de cambios concurrentes.
2. En una copia `.chad`, «Exportar copia PGN a la biblioteca» crea un PGN por bloques a partir de una vista SQLite coherente. Conserva el contenido de las partidas, no el espaciado exacto entre ellas ni el preámbulo del archivo fuente. El original queda disponible para conservar los bytes exactos.
3. Elegir una `.chad` en el explorador de aperturas. El índice se construye bajo demanda, en lotes y con un isolate persistente para reproducir las partidas. Indexa todas las posiciones alcanzables en ramas legales, sin límite de profundidad, por lo que puede ocupar más que el PGN. La cancelación revierte la construcción. Una consulta agrupada por posición, partida y continuación evita volver a reproducir la base. Editar actualiza el índice solo para la fila afectada, en la misma transacción.

**Siguiente medición:** comparar tiempo y espacio de conversión, construcción del índice de posiciones y latencia de consultas repetidas. Decidir con esos datos si convienen un diccionario de posiciones, compresión por partida o límites optativos de indexación. El flujo de copia es explícito; no migra ni elimina bases por su cuenta. Las herramientas del editor clásico (filtros, gestión en lote y búsqueda por posición desde el tablero) aún no se han trasladado a la vista nativa.
