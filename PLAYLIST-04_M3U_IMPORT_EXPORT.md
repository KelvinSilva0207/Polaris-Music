# PLAYLIST-04 — Importación y exportación M3U/M3U8

Fecha: 2026-12-23.

## Archivos modificados

- `lib/core/utils/m3u_parser.dart`
  - Lectura tolerante a codificación: intenta UTF-8 y, si falla, decodifica como Latin-1/Windows-1252.
  - Eliminación de BOM (`\uFEFF`) al parsear.
  - Conversión de URIs `file://` a ruta local.
  - Escritura en UTF-8 con `flush`.
  - Las rutas relativas se siguen resolviendo contra la carpeta del archivo.
- `lib/features/library/data/playlist_service.dart`
  - `importM3u`: coincidencia de rutas normalizada y sin distinguir mayúsculas/minúsculas; deduplicación por pista; creación e inserción en una sola transacción; las pistas ausentes se omiten sin abortar.
  - `exportM3u`: conserva el orden de las pistas y escribe rutas absolutas con metadatos `#EXTINF`.

## Comportamiento

- Importar un M3U/M3U8 crea una lista normal con el nombre del archivo (sufijo incremental si ya existe una lista con ese nombre).
- Se importan solo las pistas cuya ruta coincide con una pista indexada; el resto se omite.
- Se conserva el orden del archivo, incluidas las repeticiones deduplicadas por pista.
- Las líneas vacías y los comentarios `#EXT` (excepto `#EXTINF`) se ignoran.
- Los archivos inexistentes no lanzan error: se tratan como lista vacía.
- Las listas inteligentes no se convierten: la importación crea listas normales y la exportación evalúa la regla al momento de exportar.
- La exportación escribe UTF-8 y mantiene el orden de reproducción.

## Pruebas ejecutadas

```
flutter test test/playlists_m3u_test.dart test/playlist_management_test.dart test/playlist_backup_restore_test.dart --no-pub -r compact
```

Resultado: **24 aprobadas, 0 fallos, salida 0** (6 de `playlists_m3u_test.dart`, 10 de `playlist_management_test.dart`, 8 de `playlist_backup_restore_test.dart`).

Análisis y formato:

- `dart format --output=none --set-exit-if-changed` sobre los archivos tocados: salida 0.
- `flutter analyze` sobre los archivos tocados: "No issues found!".

## Limitaciones reales

- No se realizó revisión visual en Android/Windows ni se ejecutó la app con biblioteca real.
- La coincidencia de rutas se basa en la ruta normalizada; las URLs remotas (`http`/`https`) y `content:` se conservan en el parseo pero no se importan como pistas locales.
- La exportación usa rutas absolutas; no hay opción de rutas relativas en esta fase.
- No se modificó el sistema de backup/restore ni la UI; los mensajes de pistas ausentes en importación M3U siguen resumiéndose en el contador de pistas importadas.
- `update_service.dart` sigue corrupto en UTF-16 (problema preexistente, no tocado), lo que bloquea tests de widgets que importan `service_locator.dart` en el árbol real.
