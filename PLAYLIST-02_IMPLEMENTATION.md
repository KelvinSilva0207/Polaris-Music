# PLAYLIST-02 — Implementación de gestión funcional de playlists normales

## Resumen
Se conectaron las operaciones de playlists normales (crear, validar, renombrar, eliminar, consultar, añadir una o varias canciones, quitar entradas y reordenar) entre la interfaz, los providers de Riverpod, `PlaylistService` y `PlaylistDao`. No se cambió el esquema de Drift ni se añadió una segunda fuente de verdad: la base de datos sigue siendo el único origen y la UI escucha streams del servicio/DAO.

Las listas inteligentes conservan su comportamiento: se siguen creando con `createSmart`, se evalúan con `PlaylistService.tracksOf` desde la biblioteca y se muestran en solo lectura en el detalle.

## Archivos modificados
- `lib/core/database/daos/playlist_dao.dart`
  - Nuevo modelo de fila `PlaylistEntryWithTrack`.
  - `watchEntries`, `entriesOf` y consulta común `_entriesQuery` ordenada por `position` e `id`.
  - `addTrack` delega en `addTracks`.
  - `addTracks` transaccional, con `skipDuplicates` y devolución de las pistas realmente añadidas.
  - `removeEntry` valida la pertenencia a la lista, devuelve las filas borradas y actualiza `updatedAt`.
  - `reorder` valida que el conjunto de ids sea exactamente el de la lista y actualiza `updatedAt`.
  - `tracksOf` reutiliza la consulta común de entradas.
- `lib/features/library/data/playlist_service.dart`
  - `PlaylistValidationException` y `validateName` (trim, no vacío, sin duplicados comparando sin mayúsculas contra listas normales e inteligentes, excluyendo la propia al renombrar).
  - Validación aplicada en `create`, `createSmart` y `rename`.
  - `addTracks`, `entriesOf`, `watchEntries`, `removeEntry` y `reorderEntries`.
  - `importM3u` usa un nombre libre con sufijo ` (2)` para no chocar con la nueva validación de duplicados.
  - `tracksOf` de listas inteligentes se mantiene sin cambios funcionales.
- `lib/features/library/presentation/library_providers.dart`
  - Nuevo `playlistEntriesProvider` (`StreamProvider.autoDispose.family<List<PlaylistEntry>, int>`).
- `lib/features/library/presentation/playlists_dialog.dart`
  - Reescrito el gestor de listas: crear con validación, abrir detalle, reproducir, menú “Más acciones” (Renombrar, Exportar M3U, Eliminar) y estados vacío/error.
  - `showAddToPlaylistDialog` y `_AddToPlaylistDialog`: selector de listas normales, listas inteligentes deshabilitadas, opción “Nueva lista” (crear y añadir), protección `_busy` contra dobles pulsaciones y snackbar de resultado.
- `lib/shared/widgets/track_tile.dart`
  - Nueva acción “Añadir a lista…” en el menú contextual, conectada a `showAddToPlaylistDialog`.
- Archivos nuevos:
  - `lib/features/library/domain/playlist_entry.dart`: `PlaylistEntry` con `entryId` y `track`.
  - `lib/features/library/presentation/playlist_name_dialog.dart`: diálogo común de nombre con validación inline (vacío/duplicado, máximo 80) y acciones Cancelar/Guardar o Crear.
  - `lib/features/library/presentation/playlist_detail_screen.dart`: detalle de lista normal editable y de lista inteligente en solo lectura.
  - `test/playlist_management_test.dart`: 10 pruebas de DAO/servicio.
  - `test/playlist_ui_test.dart`: 6 pruebas de widgets.

## Funcionalidades implementadas

### 1. Crear y renombrar
- Crear listas normales desde `PlaylistsDialog` con el diálogo de nombre.
- Renombrar desde el menú de la lista y desde la cabecera del detalle.
- Validación de nombres vacíos y duplicados (sin distinguir mayúsculas y espacios exteriores) en UI y en servicio.
- Persistencia mediante `PlaylistDao`/Drift; sin cambios de esquema.

### 2. Consultar contenido
- `PlaylistDetailScreen` muestra portada (`TrackArtwork`), título, artista, duración (`Formatters.duration`), contador de canciones y número de posición.
- Estados de carga, error con reintento y lista vacía (“Esta lista está vacía”).
- “Reproducir todo” y pulsar una canción reproducen mediante `PlayerController`/`AudioEngineService` existentes, con la cola de la playlist y el índice correcto.
- Las listas inteligentes se abren en el mismo detalle en modo solo lectura, recalculadas desde `libraryAllTracksProvider`.

### 3. Añadir canciones
- Desde el detalle: “Añadir canciones” abre un selector con búsqueda, selección múltiple y contador “Añadir (N)”.
- Las pistas ya presentes aparecen deshabilitadas con el texto “Ya está en la lista”.
- El alta usa `addTracks(..., skipDuplicates: true)`, conserva el orden de selección de la biblioteca y evita duplicados accidentales de pistas existentes o repetidas en el mismo lote.
- Desde Biblioteca: el menú de `TrackTile` ofrece “Añadir a lista…” para añadir una canción a una lista normal existente o a una lista nueva.
- Si la pista ya está en la lista, la UI informa con snackbar y no la duplica.

### 4. Eliminar y reordenar
- Quitar una entrada llama a `removeEntry` y elimina solo la relación playlist-pista; la pista permanece en Biblioteca.
- Reordenado con `ReorderableListView.builder` y asa de arrastre (`ReorderableDragStartListener`).
- Cada entrada usa `ValueKey<int>(entry.entryId)`, de modo que pistas repetidas en varias posiciones tienen claves estables y se pueden quitar o reordenar por separado.
- El nuevo orden se persiste en Drift y se refleja al reabrir la lista.

### 5. Integración
- UI → providers → `PlaylistService` → `PlaylistDao` → Drift, sin estado duplicado.
- Tema y componentes existentes (`PolarisSurface`, `TrackArtwork`, estilos de acento) para mantener coherencia visual.
- Sin cambios en `AudioEngineService`, `EqualizerDsp`, ReplayGain, actualizador, `AUDIO-08` ni `test/now_playing_layout_test.dart`.
- Sin migraciones Drift.

## Pruebas ejecutadas y resultados reales

### Servicio y DAO
Comando:
```
flutter test test/playlist_management_test.dart test/playlists_m3u_test.dart --no-pub -r expanded --concurrency=2
```
Resultado: **16 pruebas aprobadas, 0 fallos, salida 0** (10 de `playlist_management_test.dart` + 6 de `playlists_m3u_test.dart`).

Cubren: crear/renombrar/eliminar, validación de nombres vacíos y duplicados (incluidas listas inteligentes), añadir una y varias en orden con deduplicación, lista vacía, metadatos/portada/duración, quitar entrada sin borrar la pista y validación de pertenencia, pistas repetidas por `entryId`, reordenar con persistencia y rechazo de órdenes inválidos, eliminar lista conservando pistas, y listas inteligentes evaluando su regla.

### Interfaz (widget tests)
Comando en el árbol real:
```
flutter test test/playlist_ui_test.dart --no-pub -r expanded
```
Resultado: **falla en compilación, salida 1**, por un problema preexistente ajeno a PLAYLIST-02: `lib/core/services/update_service.dart` está codificado en UTF-16LE y el compilador de Dart lo interpreta como UTF-8 (`lib/core/services/update_service.dart:1:1: Error: Unable to decode bytes as UTF-8`). Ese archivo está excluido de cambios por las restricciones de la tarea, por lo que no se modificó. Cualquier test que importe `service_locator.dart` queda bloqueado en el árbol real.

Validación equivalente en copia temporal aislada:
- Se copiaron `lib/`, `test/`, `assets/`, `pubspec.*`, `analysis_options.yaml`, `.metadata` y el `package_config.json` a `%TEMP%\polaris_pl_mirror`.
- En la copia se convirtió únicamente `update_service.dart` de UTF-16 a UTF-8. El archivo original del proyecto no se tocó.
- Comando en la copia: `flutter test test/playlist_ui_test.dart --no-pub -r expanded`.
- Resultado: **6 pruebas aprobadas, 0 fallos, salida 0**. La copia temporal se eliminó al terminar.

Las 6 pruebas de widgets cubren: crear con validación de vacío/duplicado, renombrar y eliminar desde `PlaylistsDialog`; añadir varias canciones, orden visible, pistas existentes deshabilitadas, quitar entrada sin borrar de Biblioteca, y reordenado mediante arrastre real del asa con persistencia y actualización de la UI; reproducir toda la lista y una canción con fake engine comprobando cola e índice; pistas repetidas con claves estables y borrado individual; listas inteligentes en solo lectura; y “Añadir a lista…” desde `TrackTile` con prevención de duplicados.

### Análisis y formato
- `dart format --output=none --set-exit-if-changed` sobre los 10 archivos tocados/nuevos: **salida 0**, sin cambios pendientes.
- `flutter analyze` sobre los 10 archivos tocados/nuevos: **“No issues found!”, salida 0**.

## Confirmación de listas inteligentes
- No se alteró la lógica de evaluación de listas inteligentes (`PlaylistService.tracksOf` mantiene la consulta desde la biblioteca y `SmartPlaylistRule`).
- Las listas inteligentes se muestran en solo lectura en el detalle y se recalculan desde `libraryAllTracksProvider`.
- Siguen disponibles las acciones existentes del gestor (abrir, reproducir, renombrar, exportar M3U, eliminar) y no se permite añadir canciones ni reordenar en ellas.
- Verificado con 6 pruebas M3U existentes, la prueba de servicio de listas inteligentes y la prueba de UI de solo lectura, todas aprobadas.

## Problemas pendientes
1. **Bloqueo de tests de UI en el árbol real**: `lib/core/services/update_service.dart` está corrupto en UTF-16LE y no se puede tocar en esta tarea. Corregir su codificación en una tarea aparte desbloqueará la ejecución directa de `test/playlist_ui_test.dart` y otros tests que usan `service_locator`.
2. **Revisión visual en dispositivo**: no se ejecutó la app en Android ni Windows con una biblioteca real; la UI se validó con widget tests y un motor de audio falso. Queda pendiente una comprobación visual/manual del tema premium en ambos tamaños de pantalla.
3. **`setActivePlaylist`**: no estaba cableado en la UI y quedó fuera del alcance; el estado de “lista activa” sigue pendiente de otra tarea.
4. **Duplicados**: el modelo y `addTrack` siguen admitiendo duplicados (útil para importaciones/respaldos), mientras la UI evita duplicados accidentales con `skipDuplicates: true`. Si se desea prohibirlos globalmente, debe definirse una regla de producto.
5. **Importaciones/backups**: se conserva `addTracks` con opción de duplicados; no se modificó el formato de respaldo.
