# PLAYLIST-04 — Importación y exportación M3U/M3U8 (informe)

Fecha: 2026-12-24.

## Archivos modificados

- `lib/core/utils/m3u_parser.dart`
  - Lectura tolerante a codificación (UTF-8 y Latin-1/Windows-1252), eliminación de BOM, saltos Windows/Unix, `#EXTINF`, rutas relativas/absolutas, URIs `file://`.
  - Escritura UTF-8 con `flush`.
- `lib/features/library/data/playlist_service.dart`
  - `importM3u` transaccional, normalización de rutas sin distinguir mayúsculas/minúsculas, conservación de repeticiones legítimas, omisión de pistas ausentes, detección de coincidencias ambiguas y de entradas omitidas (URLs remotas).
  - Nuevo resultado `M3uImportResult` (alias `M3uImportSummary`, `M3uImportReport`) con contadores e identificadores.
  - `exportM3u` conserva el orden y escribe rutas absolutas en UTF-8.
  - Conflictos de nombres resueltos con sufijo incremental `(2)` mediante `_freeName`.
- `lib/features/library/presentation/library_screen.dart`
  - Mensajes de importación ampliados con pistas importadas, no encontradas, ambiguas y omitidas.
- `PLAYLIST-04_M3U_IMPORT_EXPORT_REPORT.md`
  - Este informe.

## Comportamiento

- Importar M3U/M3U8 crea una lista normal; las listas inteligentes no se convierten.
- Solo se importan pistas cuya ruta coincide de forma unívoca con una pista indexada.
- Se conserva el orden del archivo y las repeticiones legítimas.
- Las pistas ausentes, las coincidencias ambiguas (varias pistas con la misma ruta) y las URLs remotas se omiten e informan.
- Archivos inexistentes o vacíos no crean lista y no lanzan error.
- Conflictos de nombres de lista se resuelven con sufijo incremental.
- La exportación escribe UTF-8, conserva el orden y usa rutas absolutas.

## Pruebas ejecutadas

```
flutter test test/playlists_m3u_test.dart test/playlist_management_test.dart test/playlist_backup_restore_test.dart --no-pub
```

Resultado: 24 aprobadas, 0 fallos.

```
dart format --output=none --set-exit-if-changed lib/core/utils/m3u_parser.dart lib/features/library/data/playlist_service.dart lib/features/library/presentation/library_screen.dart
flutter analyze lib/core/utils/m3u_parser.dart lib/features/library/data/playlist_service.dart lib/features/library/presentation/library_screen.dart
```

Resultado: formato correcto y análisis sin issues.

## Limitaciones reales

- No se realizó revisión visual en Android/Windows ni ejecución de la app con biblioteca real.
- `update_service.dart` sigue corrupto en UTF-16 (problema preexistente, no tocado), lo que bloquea tests de widgets que importan `service_locator.dart` en el árbol real.
- La coincidencia de rutas se basa en la ruta normalizada; las URLs remotas se conservan en el parseo pero no se importan.
- La exportación usa rutas absolutas; no hay opción de rutas relativas en esta fase.
- No se modificó el sistema de backup/restore ni la UI de listas más allá de los mensajes de importación.