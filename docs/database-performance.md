# Rendimiento de la biblioteca

PGN se mantiene como formato de intercambio. La copia editable `.chad` es una base SQLite independiente inspirada en la separación de metadatos y partidas de Scid; no es compatible con archivos Scid. Por ahora cada fila conserva su partida como texto PGN, sin intentar codificar comentarios, variantes ni NAG en otro formato.

## Índice de offsets para la importación PGN

La vista «Explorar base indexada» ya lee partidas bajo demanda. Ahora construye su índice con lotes de hasta 1024 inserciones ordinarias, en vez de una llamada a SQLite por partida. La reconstrucción sigue siendo atómica. El escaneo usa los bloques de lectura directamente para las líneas completas, sin copiar sus bytes uno a uno ni esperar un `Future` por línea. La paginación busca el ordinal inicial en la clave primaria `(source, ordinal)` en vez de saltar todas las filas anteriores con `OFFSET`. No hace falta migrar el índice existente; el PGN y la vista editable no cambian.

«Importar PGN» recorre UTF-8 y genera una `.chad` sin mantener la lista de partidas en memoria. Los offsets son temporales al importar un archivo nuevo; al abrir un PGN de la biblioteca antigua, el índice de offsets puede reutilizarse. El original no se modifica y sigue siendo el único medio de conservar el archivo completo byte por byte.

Para comparar antes y después, copia el archivo del benchmark al checkout anterior y ejecuta en ambos, con el mismo SDK y equipo:

```sh
flutter test test/benchmarks/pgn_index_benchmark.dart --dart-define=CHAD_BENCH_GAMES=100000
flutter test test/benchmarks/pgn_index_benchmark.dart --dart-define=CHAD_BENCH_GAMES=1000000
```

El benchmark mide construcción, reapertura del índice persistente y latencia mediana de páginas inicial, central y final. Usa SQLite FFI en el entorno de pruebas: no sustituye medir en un Android físico en modo profile. Ahí conviene medir también partidas por segundo al importar, tiempo hasta la primera página, memoria pico, tirones de interfaz y espacio ocupado. Repetir con PGN reales que contengan comentarios, variantes y posiciones iniciales FEN; el benchmark sintético no evalúa esas cargas.

## Copias editables y explorador

1. Importar o abrir un PGN crea una base SQLite editable. Se copia por ventanas de bytes y lotes; cada fila tiene un ordinal estable. La vista pagina por clave, y guardar actualiza esa fila en una transacción que comprueba cambios concurrentes. En **Jugadores**, los índices de blancas y negras aceleran filtros exactos y búsquedas por prefijo.
2. **Exportar PGN** escribe por bloques desde una vista SQLite coherente y en Android abre el selector de documentos para elegir el destino. Conserva el contenido de las partidas, no el espaciado exacto ni el preámbulo del archivo fuente. Copiar, combinar y mover entre `.chad` usan SQLite directamente: los PGN de las partidas no pasan por Dart. El traslado verifica que ambas bases usan un journal compatible con una transacción atómica.
3. Elegir una `.chad` en el explorador de aperturas. El índice se construye bajo demanda, en lotes y con un isolate persistente para reproducir las partidas. Indexa todas las posiciones alcanzables en ramas legales, sin límite de profundidad, por lo que puede ocupar más que el PGN. La cancelación revierte la construcción. Una consulta agrupada por posición, partida y continuación evita volver a reproducir la base. Editar actualiza el índice solo para la fila afectada, en la misma transacción.

**Siguiente medición:** comparar tiempo y espacio de conversión, construcción del índice de posiciones y latencia de consultas repetidas. Decidir con esos datos si convienen un diccionario de posiciones, compresión por partida o límites optativos de indexación. La migración de PGN antiguos es bajo demanda y no elimina los originales. Las búsquedas avanzadas guardadas, similitud de partidas, estadísticas ECO y gestión de instantáneas aún requieren una migración de funcionalidad.
