# Catálogo de aperturas

`eco.tsv` es una instantánea del proyecto [lichess-org/chess-openings](https://github.com/lichess-org/chess-openings), revisión `48a8c0e733facfdc9a3723fe882e51ec28014074`.

El proyecto publica la colección bajo la dedicación de dominio público [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). Los nombres originales están en inglés. El archivo contiene 3.865 posiciones y cubre los 500 códigos A00–E99; no pretende contener todas las variantes posibles ni ser una edición oficial de ECO.

Se generó reproduciendo las jugadas de `a.tsv` a `e.tsv` con python-chess y exportando la posición final en EPD (incluye turno, enroque y captura al paso legal). Cada fila tiene EPD, código y nombre separados por tabuladores. La aplicación usa esta instantánea sin conexión; no se actualiza automáticamente.
