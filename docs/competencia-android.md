# CHAD frente a los gestores de ajedrez para Android

Comparativa del flujo de biblioteca, análisis y preparación. Se basa en las funciones anunciadas en las fichas oficiales enlazadas y en la interfaz SQLite activa de CHAD; no es una prueba de rendimiento ni una comparación de planes de pago.

| Prioridad | Qué falta en CHAD | Referencia en Android | Qué añadiría primero |
|---|---|---|---|
| Alta | **Filtros avanzados en SQLite**: fecha, ECO y rango Elo por color; búsqueda por material y combinación de criterios. | [Scid on the go][scid] y [ChessPrime Database][prime]. | Fecha, ECO y Elo en el listado y en Referencia; después, material y consultas guardadas. CHAD ya busca posiciones exactas. |
| Alta | **Preparación por rival**: ficha por color, aperturas habituales, partidas recientes y búsqueda por identificador FIDE. | [ChessPrime Database][prime]. | Crear la ficha sobre el directorio de jugadores local. Dejar la identidad FIDE para archivos que aporten ese identificador o para una integración autorizada. |
| Alta | **Favoritos de partidas** con acceso directo. | [Scid on the go][scid]. | Añadir una estrella y un filtro «Favoritas»; las etiquetas actuales no ofrecen ese acceso en un toque. |
| Alta | **Base magistral consultable y actualizable**, sin importar PGN manualmente. | [ChessBase Mobile][chessbase] y [ChessPrime Database][prime] tienen catálogos online. | Permitir bases de referencia de fuentes autorizadas con actualizaciones incrementales. Descargar partidas de una cuenta Lichess o Chess.com no equivale a tener un catálogo magistral. |
| Media | **Compatibilidad de lectura con bases Scid**, aparte del intercambio por PGN. | [Scid on the go][scid]; [Chess PGN Master][pgnmaster] anuncia lectura si Scid está instalado. | Empezar por importación de solo lectura, conservando el original. |
| Media | **Autorreproducción** con pausa e intervalo ajustable. | [Scid on the go][scid] y [Chess PGN Master][pgnmaster]. | Reproducir la variante seleccionada y detenerse al salir, cambiar de línea o llegar al final. |
| Media | **Motores adicionales, y jugar una posición contra el motor**. | [Chess PGN Master][pgnmaster] anuncia ambas funciones; [Scid on the go][scid] admite motores UCI adicionales; [ChessBase Mobile][chessbase] ofrece varios motores en la nube. | Empezar por jugar contra el Stockfish ya integrado; la compatibilidad con motores adicionales es un proyecto aparte. |
| Media | **Sincronizar bases y anotaciones entre dispositivos**. | [ChessBase Mobile][chessbase] sincroniza bases en la nube; [Chess PGN Master][pgnmaster] anuncia integración con Google Drive, Nextcloud y Seafile. | Primero, copia y restauración verificables. Después, sincronización con resolución explícita de conflictos. |
| Media | **Repertorio accesible desde el flujo normal**, ligado a las líneas estudiadas en Referencia. | [ChessBase Mobile][chessbase] anuncia repertorio y tres modos de práctica. | Reactivar y conectar el repertorio local existente; no hace falta recrearlo desde cero. |
| Baja | **Tableros electrónicos Bluetooth** y **compatibilidad explícita con Chess960**. | [Chess PGN Master][pgnmaster]. | Abordarlos según demanda; requieren pruebas por protocolo o por variante, respectivamente. |

**Orden recomendado:** filtros en Referencia → ficha del rival → favoritos. Los tres aprovechan la biblioteca local y no requieren una cuenta ni un servidor.

[scid]: https://play.google.com/store/apps/details?id=org.scid.android
[prime]: https://play.google.com/store/apps/details?id=com.chessprime.database
[chessbase]: https://play.google.com/store/apps/details?id=com.chessbase.app.twa
[pgnmaster]: https://play.google.com/store/apps/details?id=com.kalab.pgnviewer
