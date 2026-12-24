# PLAYLIST-01 - Auditoría del sistema de listas y cola

Fecha: 2026-12-23.
Alcance: auditoría técnica de solo lectura sobre `lib/`, `test/` y documentación del proyecto.

Reglas respetadas:
- No se modificó ningún archivo existente ni se creó otro archivo que este informe (`PLAYLIST-01_AUDIT.md`).
- No se tocaron `AudioEngineService`, `EqualizerDsp`, ReplayGain, `update_service.dart`, Polaris Studio, migraciones ni `test/now_playing_layout_test.dart`.
- No se ejecutaron migraciones, pruebas, builds ni operaciones Git. La auditoría es estática (lectura de código y tests).

---

## 1. Resumen ejecutivo

El sistema de listas tiene una base de datos y un DAO razonablemente completos (`Playlists`, `PlaylistEntries`, posiciones, transacciones, cascada), pero la capa de servicio expone solo una parte y la UI todavía menos.

Estado real, en una frase por área:

| Área | Estado real |
|---|---|
| Crear/borrar listas | Funciona desde la UI. La UI no permite renombrar. |
| Añadir canciones a una lista normal | **Ausente en la UI.** Solo ocurre al importar M3U o al restaurar un respaldo. Una lista normal creada a mano queda vacía para siempre desde la interfaz. |
| Quitar/reordenar canciones de una lista | **Ausente.** El DAO tiene `removeEntry` y `reorder`, pero el servicio no los expone y la UI no los usa. |
| Persistencia Drift | Correcta en tablas y cascadas; sin restricción de unicidad por pista ni índice por `track_id`. |
| Listas inteligentes | Implementadas con 5 reglas fijas, evaluadas en memoria. No se pueden editar; el respaldo las degrada a listas normales vacías. |
| Cola actual | Implementada y conectada a `PlayerController`; añadir, reproducir a continuación, reordenar, quitar y vaciar. Tiene riesgos con pistas duplicadas y al quitar la pista actual. |
| Aleatorio y repetición | Delegados en mpv (`setShuffle`, `PlaylistMode`), con espejo `shuffledQueue`. Sin pruebas del motor para estos flujos. |
| Playlist activa | **Incompleta.** `setActivePlaylist` existe pero nunca se llama; `playlistId` de la sesión siempre queda `null`. |
| Historial | Registro funcional en `PlayHistory`, visible como "recientes" en Inicio. Se borra en cascada al eliminar la pista, sin retención y con filas de 0 ms. |
| M3U/M3U8 | Parseo y exportación básicos. Importación limitada a coincidencia exacta de ruta con pistas ya indexadas; varios casos de borde sin cubrir. |
| Canciones eliminadas/movidas | Al eliminar o mover, la entrada de lista desaparece por cascada; no hay reasociación ni estado "no disponible" en listas. |
| Pruebas | Cubren modelos puros, M3U sin base de datos, reglas inteligentes y protección del escáner. No cubren DAO de listas, servicio, UI de listas, respaldo de listas, ni gran parte de la lógica de cola del motor. |

---

## 2. Arquitectura y flujo real de datos

### 2.1 Capas y archivos

```
UI (LibraryScreen / PlaylistsDialog / NowPlayingScreen / TrackTile / HomeScreen)
  │  Riverpod: playlistServiceProvider, playlistsProvider, playerControllerProvider
  ▼
PlaylistService  (lib/features/library/data/playlist_service.dart)
  │  Traduce filas Drift a Track; confina Drift
  ├──► PlaylistDao (lib/core/database/daos/playlist_dao.dart, part de app_database.dart)
  └──► LibraryRepository.all() / SmartPlaylistRule.apply()
  │
  ▼
Drift / SQLite (AppDatabase, schemaVersion 6)
  Tablas: Playlists, PlaylistEntries, PlayHistory, Tracks
  FK ON en beforeOpen (app_database.dart:159); cascadas en PlaylistEntries y PlayHistory
  Índice: idx_playlist_entries_position (playlist_id, position) (app_database.dart:100-103)
```

Flujo de reproducción de una lista:

1. `PlaylistsDialog._play` obtiene `tracksOf(playlist)` y llama `PlayerController.playQueue(tracks)` (`playlists_dialog.dart:155-166`). No marca la lista como activa.
2. `PlayerController.playQueue` llama `AudioEngineService.setQueue(tracks, startIndex)` (`player_controller.dart:337-351`).
3. El motor guarda la cola canónica (`queue`), interpreta `index` sobre `activeQueue` (barajada si aplica) y abre la playlist nativa de mpv en orden activo (`audio_engine_service.dart:1313-1375`, `_open`).
4. `mpv` notifica cambios con `_onPlaylistChanged`, que reconstruye `shuffledQueue` y `currentTrack` (`audio_engine_service.dart:1245-1309`).
5. La UI de cola (`_QueueSheet` y `_QueueList` en `now_playing_screen.dart:1416-1505`, `3270-3420`) lee `playback.activeQueue` y llama a `moveInQueue`, `removeFromQueue`, `playAt` y `clearQueue`.
6. `PlayerController._saveSession` persiste la sesión en `settings` como JSON (`playback_session_service.dart:11-76`, `117-127`; `player_controller.dart:532-559`).
7. `PlaybackStatsRecorder` escucha el motor y escribe `PlayHistory` y `play_count`/`last_played_at` (`playback_stats_recorder.dart:52-142`).

### 2.2 Persistencia (Drift)

- `Playlists`: `id`, `name` (no único), `description` (en listas inteligentes guarda el nombre de la regla), `isSmart`, `createdAt`, `updatedAt` (`tables.dart:69-77`).
- `PlaylistEntries`: `id`, `playlistId` FK a `Playlists` con `ON DELETE CASCADE`, `trackId` FK a `Tracks` con `ON DELETE CASCADE`, `position` (`tables.dart:79-87`). Sin restricción única `(playlist_id, track_id)`.
- `PlayHistory`: `id`, `trackId` FK a `Tracks` con `ON DELETE CASCADE`, `startedAt`, `msPlayed`, `completed` (`tables.dart:89-97`).
- `PlaylistDao`: `watchAll`, `getAll`, `create`, `createSmart`, `rename`, `deletePlaylist`, `addTrack` (posición = `max+1` en transacción), `removeEntry(entryId)`, `tracksOf` (JOIN + orden por `position`), `trackCount`, `trackPaths`, `reorder` (transacción) (`playlist_dao.dart:8-108`).
- La base no tiene migración pendiente para listas; `schemaVersion` es 6 (`app_database.dart:76`).

### 2.3 Intercambio M3U y respaldos

- `M3uDocument` (`m3u_parser.dart`): parsea `#EXTINF:<segundos>,<título>` y líneas de ruta/URL; resuelve rutas relativas contra la carpeta del archivo; serializa `#EXTM3U` + `#EXTINF` + ruta absoluta.
- `PlaylistService.importM3u`: crea una lista con el nombre del archivo y añade solo pistas cuya ruta normalizada coincide exactamente con una pista indexada (`playlist_service.dart:50-70`).
- `PlaylistService.exportM3u`: escribe rutas absolutas y `artista - título` (`playlist_service.dart:73-86`).
- `BackupService`: exporta listas como nombre, descripción y `trackPaths` en orden (`backup_service.dart:133-139`); al importar crea listas normales y añade las pistas cuya ruta exista (`backup_service.dart:443-461`).

---

## 3. Funcionalidades implementadas y verificadas

"Verificado" aquí significa confirmado por lectura del código y por pruebas existentes en el repositorio. En esta auditoría no se ejecutaron pruebas.

| Funcionalidad | Dónde | Estado |
|---|---|---|
| Crear lista normal | `playlists_dialog.dart:59-60`, `84-106`; `playlist_service.dart:22`; `playlist_dao.dart:14-19` | Implementado y expuesto |
| Crear lista inteligente (5 reglas fijas) | `playlists_dialog.dart:62-67`, `94-105`, `258-283`; `smart_playlist.dart:4-64` | Implementado y expuesto |
| Reproducir lista (normal o inteligente) | `playlists_dialog.dart:155-166` | Implementado; no marca lista activa |
| Exportar lista a M3U8 | `playlists_dialog.dart:168-190` | Implementado |
| Eliminar lista con confirmación | `playlists_dialog.dart:192-213`; cascada FK | Implementado; cascada implícita en BD |
| Importar M3U/M3U8 desde Biblioteca | `library_screen.dart:414-433`; `playlist_service.dart:50-70` | Implementado con límites |
| Exportar biblioteca a M3U8 | `library_screen.dart:435-451` | Implementado; exporta la vista filtrada actual |
| Añadir/eliminar/renombrar/reordenar en DAO | `playlist_dao.dart:29-33`, `58-59`, `100-108` | Existe en DAO; no todo llega al servicio/UI |
| Pistas de lista en orden | `playlist_dao.dart:61-73`; `playlist_service.dart:36-46` | Implementado |
| Listas inteligentes dinámicas | `smart_playlist.dart:28-63`; `playlist_service.dart:37-43` | Implementado; se recalcula contra la biblioteca |
| Cola: reproducir ahora / cola con contexto | `player_controller.dart:317-351`; `audio_engine_service.dart:1313-1375`, `1666-1678` | Implementado |
| Cola: añadir al final y a continuación | `player_controller.dart:356-370`; `audio_engine_service.dart:1464-1521` | Implementado |
| Cola: quitar, reordenar, vaciar | `player_controller.dart:400-409`; `audio_engine_service.dart:1581-1664` | Implementado con riesgos (ver P-06/P-07) |
| Aleatorio y repetición (off/one/all) | `audio_engine_service.dart:2349-2401`; `playback_state.dart:7-17`, `82-89` | Delegado a mpv; espejo en estado |
| Sesión: cola, índice, posición, transporte, shuffle, repeat | `playback_session_service.dart:11-127`; `player_controller.dart:490-559`; `app_shell.dart:96` | Implementado con límites (ver P-08) |
| Historial: registro y cierre de escucha | `playback_stats_recorder.dart:52-142`; `history_dao.dart:29-41` | Implementado |
| Historial visible (recientes en Inicio, top en Estadísticas) | `home_screen.dart:261-295`; `stats_screen.dart:362-395`; `stats_service.dart:62-88` | Implementado parcialmente |
| Borrar historial | `stats_screen.dart:84-114`; `stats_service.dart:202`; `history_dao.dart:114` | Implementado |
| Respaldo: incluir listas | `backup_service.dart:133-139`, `443-461` | Implementado con defectos (ver P-04) |
| Protección del escáner sobre pistas en listas | `library_scanner.dart:263-274`, `441`; `track_dao.dart:308-318`; pruebas en `library_scan_safety_test.dart` | Cubierto por pruebas |

---

## 4. Funcionalidades parciales o ausentes

### 4.1 Listas

- **Añadir pistas a una lista desde la UI: ausente.** `TrackTile` solo ofrece reproducir, cola, a continuación, propiedades, editar y quitar de biblioteca (`track_tile.dart:23-35`). `PlaylistService.addTrack` (`playlist_service.dart:31-32`) solo lo usa internamente `importM3u`.
- **Ver contenido de una lista: ausente.** No hay pantalla ni diálogo que liste las pistas de una lista; solo se puede reproducir o exportar a ciegas.
- **Renombrar: ausente en servicio/UI.** `PlaylistService.rename` existe (`playlist_service.dart:27-28`) pero no tiene llamadas en `lib/`.
- **Quitar una pista de una lista: ausente.** `PlaylistDao.removeEntry` (`playlist_dao.dart:58-59`) no está expuesto en el servicio.
- **Reordenar pistas de una lista: ausente.** `PlaylistDao.reorder` requiere `entryIdsInOrder` (`playlist_dao.dart:100-108`), pero ni `tracksOf` ni el servicio exponen los ids de entrada, y la UI no lo usa.
- **Editar la regla de una lista inteligente: ausente.** Se elige al crear (`playlists_dialog.dart:94-105`) y no se puede cambiar.
- **Estado "lista activa": parcial.** Existe `PlayerUiState.activePlaylistId`, `PlayerController.setActivePlaylist` y persistencia en sesión (`player_controller.dart:483-487`, `538-556`), pero **ningún punto del código llama a `setActivePlaylist`** (búsqueda en todo `lib/`). Reproducir desde una lista no la marca como activa.
- **Eliminar la lista activa / renombrar / actualizar lista mientras suena:** no hay flujo que reconozca la lista en reproducción.

### 4.2 Cola

- **Vaciar cola:** disponible en la hoja (`now_playing_screen.dart:1481-1487`) y persiste sesión vacía (`player_controller.dart:405-409`).
- **Búsqueda/filtro en la cola:** ausente.
- **Límite de tamaño o deduplicación:** ausente; se pueden añadir duplicados.
- **Guardar cola como lista:** ausente.
- **Restaurar la posición dentro del orden barajado:** ausente. La sesión guarda `shuffle=true` pero no `shuffledQueue`; al restaurar se baraja de nuevo (`player_controller.dart:510-516`; mpv `playlist-shuffle`).
- **Asociar la cola a una lista:** ausente; `activePlaylistId` nunca se asigna.

### 4.3 Historial

- **Vista dedicada de historial:** ausente. Hay "Escuchado recientemente" en Inicio (5 pistas, `home_screen.dart:261-295`) y "Más escuchadas" en Estadísticas (10 pistas, `stats_screen.dart:362-395`). No hay lista completa con fechas.
- **Retención o límite:** ausente; `PlayHistory` crece sin límite.
- **Limpieza de filas de 0 ms:** ausente; se crean al abrir una pista y se quedan si nunca suena (`playback_stats_recorder.dart:100-122`).
- **Historial en respaldos:** ausente; `BackupService` no exporta `PlayHistory` (`backup_service.dart`, sin referencias a historial).

### 4.4 Canciones eliminadas o movidas

- **Estado "no disponible" en listas:** ausente. Al eliminar la pista (manual o escaneo completo), la entrada desaparece por cascada y no queda rastro en la lista.
- **Reasociación de archivo movido:** ausente. El escáner identifica pistas por ruta (`tracks.dart` / `track_dao.dart:120-151`); una ruta nueva crea fila nueva y la antigua se borra, perdiendo la entrada de lista.
- **Pistas ausentes en M3U:** la importación las omite en silencio; no se informa de cuántas faltaron (`playlist_service.dart:52-70`).
- **Pistas eliminadas en cola:** si la pista está en la cola y se borra de la biblioteca, la cola conserva el objeto `Track` hasta que el motor intenta abrirla.

---

## 5. Problemas encontrados (con archivo y línea)

Severidad: **Alta** = bloquea el uso normal o pierde datos; **Media** = comportamiento incorrecto o riesgo claro; **Baja** = UX/robustez.

### P-01 (Alta) Una lista normal creada en la UI nunca puede recibir pistas
- Crear lista normal: `playlists_dialog.dart:59-60`, `84-106`; `playlist_service.dart:22`.
- `PlaylistService.addTrack` (`playlist_service.dart:31-32`) no tiene ningún llamador en UI; solo lo usa `importM3u` (`playlist_service.dart:67`).
- El menú de pista (`track_tile.dart:23-35`) no incluye "Añadir a lista".
- Resultado: el flujo "Nueva lista" crea una lista vacía permanente; solo se llena una lista normal importando un M3U o restaurando un respaldo.

### P-02 (Alta) Renombrar, quitar canciones y reordenar dentro de una lista no llegan al usuario
- `PlaylistService.rename` sin llamadas (`playlist_service.dart:27-28`).
- `PlaylistDao.removeEntry(int entryId)` (`playlist_dao.dart:58-59`) no está expuesto en `PlaylistService`.
- `PlaylistDao.reorder(int playlistId, List<int> entryIdsInOrder)` (`playlist_dao.dart:100-108`) no está expuesto; además no recibe la lista de entradas desde `tracksOf` (`playlist_dao.dart:61-73` devuelve solo `TrackRow`).
- `reorder` no valida que los `entryIdsInOrder` pertenezcan a `playlistId` ni que estén todos; con ids ajenos reescribe posiciones de otra lista (si se llama desde código futuro). Tampoco actualiza `Playlists.updatedAt` (`playlist_dao.dart:100-108`), a diferencia de `addTrack` (`playlist_dao.dart:53-55`).

### P-03 (Alta) La "playlist activa" existe en estado y sesión pero nunca se activa
- `setActivePlaylist` definido en `player_controller.dart:483-487`; ninguna llamada en `lib/`.
- `PlaylistsDialog._play` llama `playQueue(tracks)` sin id (`playlists_dialog.dart:155-166`).
- `_saveSession` guarda `playlistId: state.activePlaylistId` (`player_controller.dart:556`), que siempre será `null`.
- `restoreSession` sí restaura `activePlaylistId` (`player_controller.dart:518-522`), pero el valor guardado nunca deja de ser `null`.
- Además, si se llegara a usar, no hay validación de que la lista exista al restaurar ni limpieza al reproducir otra fuente.

### P-04 (Alta) El respaldo degrada las listas inteligentes y puede duplicar listas
- Exportación: escribe `name`, `description` y `tracks` (`backup_service.dart:133-139`), pero **no** `isSmart`. Para una inteligente, `trackPaths` devuelve lista vacía porque no tiene entradas en `PlaylistEntries` (`playlist_dao.dart:86-96`).
- Importación: usa `_playlists.create(name, description: ...)` (`backup_service.dart:448-451`), que crea `isSmart=false`; nunca usa `createSmart`. La regla guardada en `description` queda como texto y la UI muestra subtítulo de regla con icono de lista normal (`playlists_dialog.dart:114-131`).
- En modo `merge` se crea una lista nueva por cada lista del respaldo en cada importación, sin buscar por nombre ni evitar duplicados (`backup_service.dart:443-461`).
- Pistas del respaldo cuya ruta no exista en la biblioteca se omiten sin aviso al usuario (`backup_service.dart:453-459`).

### P-05 (Media) Limitaciones de M3U/M3U8
- Lectura con `File.readAsString()` (UTF-8 por defecto) en `m3u_parser.dart:81`: un `.m3u` heredado en Latin-1/Windows-1252 con acentos lanza `FileSystemException`/error de decodificación y aborta la importación entera (capturado como snackbar en `library_screen.dart:430-432`).
- Coincidencia exacta por `p.normalize(path)` (`playlist_service.dart:56-62`): no normaliza mayúsculas/minúsculas, así que en Windows una diferencia de mayúsculas o barras no coincide. Tampoco decodifica URIs `file:///...`; `m3u_parser.dart:55-56` las deja intactas y nunca coincidirán con la ruta indexada.
- URLs (`http`, `content:`) se conservan en el parseo (`m3u_parser.dart:55-60`), pero `importM3u` solo busca rutas de la biblioteca local (`playlist_service.dart:53-62`), así que se descartan sin aviso.
- Si solo coincide parte del M3U, se crea igualmente la lista con esas pistas; el retorno solo indica cuántas se encontraron y no cuántas se omitieron (`playlist_service.dart:63-70`; `library_screen.dart:423-428`).
- `importM3u` crea la lista y añade pista a pista sin una transacción externa que englobe todo (`playlist_service.dart:64-69`): un fallo a mitad deja una lista parcial.
- No se comprueba si ya existe una lista con ese nombre; `Playlists.name` no es único (`tables.dart:71`), se crean duplicadas.
- Exportación con rutas absolutas (`playlist_service.dart:73-86`): no portable entre equipos y en Windows escribe separadores `\`. No hay opción de rutas relativas.

### P-06 (Media) Duplicados en listas y en la cola
- `PlaylistEntries` no tiene restricción única `(playlist_id, track_id)` ni `addTrack` comprueba duplicados (`tables.dart:79-87`; `playlist_dao.dart:37-56`). La importación M3U deduplica dentro del archivo (`playlist_service.dart:58-62`), pero el respaldo y cualquier futura UI pueden duplicar.
- La cola permite duplicados: `addToQueue` añade siempre (`audio_engine_service.dart:1464-1487`); el menú "Añadir a la cola" se puede pulsar varias veces (`track_tile.dart:257-265`).
- La hoja de cola usa `ReorderableListView` con clave `ValueKey<int>(track.id)` (`now_playing_screen.dart:3300-3305`, `3405`). Con dos entradas de la misma pista, las claves se repiten; Flutter puede lanzar "Duplicate keys found" y la lista no se construye bien. No se tiene en cuenta que la cola admite duplicados.

### P-07 (Alta) `removeAt` desincroniza la cola canónica con la activa si hay duplicados y deja casos límite al quitar la pista actual
- En `audio_engine_service.dart:1617-1651`:
  - La cola canónica elimina **todas** las coincidencias por `id` y `path` con `removeWhere` (`1627-1631`), mientras que la cola activa elimina solo el índice elegido (`1623`). Si hay dos copias de la misma pista, `queue` pierde 2 y `activeQueue` pierde 1; al desactivar aleatorio o guardar sesión desaparece la copia restante.
  - Al quitar la pista actual no se reproduce explícitamente la nueva pista ni se ajusta `playing`; solo se actualiza `currentTrack`/`index` y se llama `_player.remove(index)` (`1637-1650`). El resultado sonoro depende de cómo reaccione libmpv al quitar la entrada actual (no verificado aquí).
  - Al quitar la última pista que suena (`updatedActive` vacío), `currentTrack` pasa a `null`, pero `index` conserva el valor anterior y `playing` no se fuerza a `false`; queda a la espera del siguiente evento de mpv.
- `insertNext` calcula la nueva posición con `appendedIndex = active.length` (`audio_engine_service.dart:1515-1518`) asumiendo que `_player.add` añade al final de la playlist nativa; con aleatorio activo libmpv puede insertar en otra posición y el espejo `shuffledQueue` quedaría desfasado hasta el siguiente evento (no verificado).
- `moveInQueue` (`audio_engine_service.dart:1581-1615`) mueve en el espejo y llama `_player.move(from, to)`; si el espejo se desfasó antes, el movimiento se aplica sobre índices distintos. No hay prueba del motor real.

### P-08 (Media) Sesión y cola: reanudación ambigua, streaming y URLs persistentes
- `resolveTracks` descarta rutas que ya no están en la biblioteca (`player_providers.dart:20-29`). Si la pista objetivo guardada ya no existe, `restoreSession` usa `session.index.clamp(0, tracks.length - 1)` (`player_controller.dart:499-509`), con lo que puede reanudar **otra pista** en una cola acortada.
- La sesión guarda `playback.queue.map((t) => t.path)` (`player_controller.dart:538-540`) para todas las pistas, incluidas pistas online cuyo `path` es la URL de streaming (`track.dart:80-101`). Esas URLs firmadas/caducables quedan guardadas en `settings` (`keyPlaybackSession`) y, como el respaldo exporta los ajustes globales salvo claves `online.` (`backup_service.dart:118-121`), pueden viajar dentro de un respaldo.
- Al restaurar, las pistas online no se resuelven contra la biblioteca y desaparecen de la cola (`player_providers.dart:20-29`), aunque `shuffle`/`repeat` y la posición se apliquen después (`player_controller.dart:510-517`).
- `_saveSession` localiza el índice canónico con `indexWhere` por `id` (`player_controller.dart:543-553`): con pistas repetidas en la cola siempre elige la primera coincidencia.
- No se guarda el orden barajado, solo el booleano `shuffle`; al reiniciar se rebaraja (`player_controller.dart:510-516`, `audio_engine_service.dart:2359-2393`).

### P-09 (Media) Exportar M3U desde Biblioteca exporta solo los resultados filtrados
- `library_screen.dart:408-411` toma `libraryTracksProvider`, que aplica la búsqueda actual (`library_providers.dart` y "libraryTracksProvider" con `query`). El mensaje dice "Biblioteca exportada a M3U" (`library_screen.dart:450`), lo que sugiere biblioteca completa; si hay búsqueda activa, se exporta solo el subconjunto filtrado.
- En `PlaylistsDialog._export`, si la lista está vacía se vuelve sin avisar (`playlists_dialog.dart:168-172`).

### P-10 (Media) Historial: filas vacías, cascada que borra estadísticas y métricas engañosas
- Al abrir una pista se inserta fila (`playback_stats_recorder.dart:100-108`); si nunca llega a sonar, `_finish` retorna antes de actualizarla (`playback_stats_recorder.dart:120-123`) y la fila queda con `msPlayed=0` para siempre. `recent()` no filtra `ms_played > 0` (`history_dao.dart:43-58`), así que Inicio puede mostrar escuchas de 0 ms.
- `PlayHistory.trackId` es FK con `ON DELETE CASCADE` (`tables.dart:92-93`): eliminar una pista borra su historial. `totalListeningMs` y `listeningByDay` (`history_dao.dart:61-103`) dejan de contar ese tiempo; el "Wrapped" y el tiempo total bajan retroactivamente al borrar o limpiar pistas de la biblioteca.
- `ListeningStats.totalPlays` se calcula sumando los 30 últimos días de `byDay` (`stats_service.dart:73-76`), pero la etiqueta dice "Reproducciones" sin período (`home_screen.dart` `_StatsRow`). `completedPlays` suma `playCount` de solo el top 25 (`stats_service.dart:77-83`). Son métricas imprecisas, no del todo relacionadas con listas pero sí con el historial.
- No hay poda/retención de `PlayHistory` (`history_dao.dart`), solo borrado completo (`clearHistory`, línea 114).

### P-11 (Media) Canciones eliminadas o movidas: las listas pierden entradas sin aviso
- El escáner borra pistas ausentes solo si el escaneo es completo y hay carpetas configuradas (`library_scanner.dart:263-274`, `441`); esto está bien probado (`library_scan_safety_test.dart`). En ese borrado, `deleteMissingPaths` → `deleteByIds` (`track_dao.dart:303-318`) dispara las cascadas de `PlaylistEntries` y `PlayHistory`: la lista se queda sin la pista, sin indicador de "faltante".
- Un archivo movido dentro de las carpetas vigiladas se indexa como fila nueva (ruta nueva) y la fila vieja se elimina en el siguiente escaneo completo; la entrada de lista no se reasocia.
- Al "Quitar de la biblioteca" desde `TrackTile` (`track_tile.dart:274-303` → `deleteTracks`), ocurre lo mismo: desaparecen sus entradas de lista y su historial.
- Si se abre una lista con una pista cuya ruta ya no existe antes de reescanear, el motor retiene el error local (`_holdFailedLocal`) y no salta sola a la siguiente (`audio_engine_service.dart`, flujo de fallo de apertura).

### P-12 (Baja/Media) UX y robustez de la UI de listas
- `PlaylistsDialog` usa `SizedBox(width: 520)` fijo (`playlists_dialog.dart:32`) sin adaptación a pantallas estrechas; las listas largas solo se limitan a `maxHeight: 360` en el contenido (`playlists_dialog.dart:47`). No se ha comprobado visualmente en 320/384 px.
- No muestra número de pistas ni permite entrar en la lista; las acciones se reducen a reproducir, exportar y eliminar (`playlists_dialog.dart:135-150`).
- `_export` no informa de error si falla la escritura; `_play` sí avisa si está vacía (`playlists_dialog.dart:155-166`).
- El subtítulo de una lista inteligente con regla desconocida cae a "Lista personalizada" (`playlists_dialog.dart:113-131`); una lista normal no tiene subtítulo descriptivo.
- `SmartPlaylistRule.recentlyAdded` filtra a 30 días (`smart_playlist.dart:41-47`), pero la descripción mostrada es "Últimas incorporadas a la biblioteca" sin mencionar el límite. `mostPlayed` incluye pistas con 0 reproducciones al final (`smart_playlist.dart:34-36`).
- `tracksOf` para listas inteligentes llama a `_repository.all()` y aplica la regla en memoria en cada reproducción/exportación (`playlist_service.dart:37-43`), sin caché ni paginación. Con bibliotecas grandes es coste O(n) cada vez; aceptable ahora, a vigilar.

---

## 6. Pruebas existentes y carencias

No se ejecutaron pruebas en esta auditoría; esta sección se basa en leer los archivos de `test/`.

### 6.1 Pruebas existentes relacionadas

| Archivo | Qué cubre | Qué no cubre |
|---|---|---|
| `test/playlists_m3u_test.dart` | Parseo M3U (`EXTINF`, rutas relativas, URLs, filtro `keep`), ida y vuelta de `serialize`, y las 5 reglas de `SmartPlaylistRule` en memoria. | `PlaylistService.importM3u`/`exportM3u` con archivos y Drift; codificaciones no UTF-8; `file://`; mayúsculas en Windows; DAO de listas. |
| `test/library_scan_safety_test.dart` | Conserva pistas y relaciones (incluida una lista) si el escaneo es incompleto; al eliminar ausentes en escaneo completo, `playlistDao.trackCount` pasa a 0; no limpia sin carpetas. | Creación/renombrado/borrado de listas, reordenado, `removeEntry`, duplicados, cascada directa desde `TrackTile`. |
| `test/shuffle_state_test.dart` | Modelo `PlaybackSnapshot`: `activeQueue`, `hasNext`/`hasPrevious`, `shuffledOrder`, `copyWith`. | Lógica real del motor (`setShuffle`, `setRepeat`, `next`/`previous`, `_onPlaylistChanged`) con un reproductor falso. |
| `test/playback_session_test.dart` | Serialización JSON de `PlaybackSession` y valores por defecto ante datos corruptos. | `PlayerController.restoreSession`, `_saveSession`, resolución de rutas, pistas ausentes, pistas online. |
| `test/player_enqueue_queue_test.dart` | `enqueueQueue` con cola vacía (setQueue sin autoplay) y con cola activa (addToQueue). | Resto de operaciones de cola (`addToQueue` directo, `insertNext`, `removeAt`, `moveInQueue`, `clearQueue`). |
| `test/audio_engine_crossfade_cancel_test.dart` | Shuffle y repeat aplicados al deck entrante y cancelación de crossfade. | No prueba la cola ni el avance normal de pistas. |
| `test/advanced_audio_test.dart` | `BackupSummary.total` suma `playlists`; nada de exportar/importar listas reales. | Contenido de listas en el respaldo, `isSmart`, duplicados. |
| `test/now_playing_layout_test.dart` | Layout del reproductor (no relacionado con la lógica de cola). | Hoja de cola, reordenado, claves duplicadas. |

### 6.2 Carencias principales

1. **DAO de listas:** no hay pruebas de `create`, `createSmart`, `rename`, `deletePlaylist` con cascada, `addTrack` (posición creciente), `removeEntry`, `reorder`, `trackCount`, `trackPaths`.
2. **Servicio de listas:** no hay pruebas de `PlaylistService` contra una base en memoria (`AppDatabase.forTesting(NativeDatabase.memory())`): importar M3U con coincidencias/parciales/duplicados, exportar, listas inteligentes que cambian con la biblioteca.
3. **Respaldo de listas:** no se prueba export→import de listas normales, inteligentes ni merge repetido.
4. **Cola del motor:** no hay pruebas con reproductor falso para `addToQueue` (duplicados), `insertNext`, `moveInQueue`, `removeAt` (actual, última, duplicada), `clearQueue`, `next`/`previous` en los tres modos de repetición, `setShuffle` y persistencia de `shuffledQueue`.
5. **Controlador:** no hay pruebas de `restoreSession` (pista ausente, pistas online, índice) ni de `setActivePlaylist` (cuando se cablee).
6. **UI:** no hay pruebas de `PlaylistsDialog` (crear, borrar, lista vacía) ni de `_QueueList` con pistas repetidas.
7. **Historial:** no hay pruebas de `HistoryDao`/`PlaybackStatsRecorder` (umbral, filas de 0 ms, cierre al cambiar de pista, cascada al borrar pista).
8. **Nota de entorno:** en la sesión previa constaba que los tests que importan `lib/core/services/update_service.dart` no compilan por un archivo corrupto preexistente (no tocado aquí). No se ha verificado en esta auditoría.

---

## 7. Propuesta de implementación (tareas pequeñas y ordenadas)

Cada tarea debe ir precedida de su prueba (o incluirla) y no requiere tocar `AudioEngineService`, `EqualizerDsp`, ReplayGain ni Studio. Las tareas 1–4 no necesitan migración de esquema; las que puedan necesitarla se marcan.

### Fase 0 - Red de seguridad (sin cambios de producto)
- **T0.1** Añadir pruebas de DAO de listas en un archivo nuevo (`test/playlist_dao_test.dart`): CRUD, posiciones, reordenado, cascada de lista y de pista, duplicados.
- **T0.2** Añadir pruebas de `PlaylistService` con base en memoria: importar M3U (UTF-8, ruta relativa, sin coincidencias, parcial), exportar, lista inteligente frente a cambios de biblioteca.
- **T0.3** Añadir pruebas de cola con reproductor falso: duplicados, quitar actual/última, mover, vaciar, siguiente/anterior con repeat off/one/all, shuffle.
- Criterio: todo en verde antes de tocar UI; si algún test revela un fallo real de cola, se corrige en T7 con su prueba.

### Fase 1 - Gestión real de listas
- **T1.1 Entradas con id:** añadir un modelo ligero `PlaylistEntryView` (entryId, track) o un método `entriesOf(playlistId)` en `PlaylistService` + `PlaylistDao` (`playlist_dao.dart` ya tiene `PlaylistEntryRow`). Mantener `tracksOf` para reproducción/exportación.
- **T1.2 Servicio:** exponer `removeEntry(int playlistId, int entryId)` (validando pertenencia), `reorderEntries(int playlistId, List<int> entryIds)` (validando conjunto exacto y actualizando `updatedAt`), `addTrack` con política de duplicados (por defecto no duplicar o avisar) y devolver resultado booleano.
- **T1.3 Pantalla/diálogo de lista:** mostrar pistas, reordenar con arrastre (`ReorderableListView` con clave por `entryId`), quitar con confirmación ligera, renombrar, contador y estado vacío. Accesible desde cada fila de `PlaylistsDialog`.
- **T1.4 Añadir a lista desde la pista:** nueva opción en `_trackMenuItems` (`track_tile.dart:23-35`) "Añadir a lista…" que abra selector de lista con opción "Nueva lista". Para listas inteligentes, ocultar o indicar que no admite cambios manuales.
- **T1.5 Guardar cola como lista:** acción en `_QueueSheet` que cree una lista con las pistas actuales en su orden visible (canónico), deduplicando si se decide.
- Pruebas: widget/servicio para crear→añadir→reordenar→quitar→renombrar; menú de pista; lista inteligente no editable.

### Fase 2 - Lista activa y vínculo con la reproducción
- **T2.1** Llamar `setActivePlaylist(playlist.id)` al reproducir desde una lista normal o inteligente; limpiar con `setActivePlaylist(null)` al reproducir desde otra fuente (álbum, carpeta, búsqueda, online, cola).
- **T2.2** En `restoreSession`, validar que el `playlistId` exista en `playlist_dao.getAll()`; si no, limpiar. Mantener `activePlaylistId` coherente si la lista se elimina o sus pistas cambian.
- **T2.3** Mostrar la lista activa en la hoja de cola o en el reproductor y permitir "actualizar orden de la lista" solo si el usuario lo pide (no automático).
- Pruebas: controlador con motor falso verificando `PlaybackSession.playlistId` y restauración con id válido/inexistente.

### Fase 3 - Listas inteligentes editables y precisas
- **T3.1** Editar regla de una lista inteligente (cambiar `description` y seguir con `isSmart=true`), con `updateSmartRule` en DAO/servicio.
- **T3.2** Ajustar descripciones: indicar "últimos 30 días" en `recentlyAdded`; decidir si `mostPlayed` filtra `playCount > 0` o lo explica; documentar en la UI.
- **T3.3** Pruebas de reglas con límites (30 días justo, 5:00 justo, desempates) y edición de regla.

### Fase 4 - Respaldo compatible con listas inteligentes
- **T4.1** Exportar `isSmart` y, para listas normales, las entradas en orden; para inteligentes, solo regla (sin `tracks` o con `tracks: []` explícito).
- **T4.2** Importar: si `isSmart` y la regla es válida, usar `createSmart`; si no, crear normal con aviso. Mantener compatibilidad con respaldos v1/v2 sin `isSmart`.
- **T4.3** Política de merge: evitar duplicar listas por nombre o documentar que se duplican; como mínimo añadir aviso en `BackupSummary.warnings` por pistas omitidas.
- **T4.4** Pruebas de ida y vuelta (normal, inteligente, vacía, pistas ausentes, dos importaciones en merge).
- No implica migración de esquema.

### Fase 5 - M3U/M3U8 robusto
- **T5.1** Lectura tolerante a codificación: intentar UTF-8; si falla, decodificar Latin-1/Windows-1252 (`m3u_parser.dart:76-87`). Aceptar `file://` decodificando URI a ruta local.
- **T5.2** Comparación de rutas: normalizar separadores y, en Windows, comparar sin distinguir mayúsculas (`p.equals` con `p.context` o clave en minúsculas); conservar la ruta canónica de la pista.
- **T5.3** Importación transaccional y con informe: `created`, `added`, `skipped`, `missing`; devolver objeto en lugar de `int`; crear la lista solo si `added > 0` (o confirmar al usuario); evitar nombres duplicados o avisar.
- **T5.4** Exportación: opción de rutas relativas a la carpeta del M3U; mantener absolutas por defecto. Exportar desde Biblioteca la biblioteca completa o etiquetar claramente "resultados filtrados".
- Pruebas: archivos temporales con UTF-8 con BOM, Latin-1, rutas relativas, `file://`, mayúsculas, entradas mixtas y M3U vacío.

### Fase 6 - Cola: corrección de duplicados y casos límite
- **T6.1** Claves únicas en `_QueueList` (`now_playing_screen.dart:3405`): usar índice/posición o un id de entrada de cola, no solo `track.id`, y prueba de widget con dos copias de la misma pista.
- **T6.2** En `AudioEngineService.removeAt`: eliminar una sola aparición en la cola canónica (localizar por identidad/índice, no `removeWhere` global), revisar el caso de pista actual y última, y fijar `playing`/estado si la cola queda vacía. Añadir pruebas con reproductor falso.
- **T6.3** `insertNext` con aleatorio: tras `_player.add` y `move`, reconciliar el espejo con el evento de playlist nativo o recalcular el índice real; prueba con reproductor falso que replique el orden de mpv.
- **T6.4** Decidir política de duplicados en cola (permitir con claves únicas o evitar duplicados al añadir). Si se permiten, revisar `_saveSession`/`restoreSession` para distinguir copias (índice + ruta) y `playTrack`/`playAt`.
- **T6.5** Pruebas de `next`/`previous` en repeat off/one/all, con primera/última pista y cola vacía; y de `setShuffle`/`setRepeat` sin abrir audio real.

### Fase 7 - Sesión y pistas online
- **T7.1** No persistir URLs firmadas de streaming en `keyPlaybackSession`: guardar solo pistas persistidas o guardar un marcador no sensible (externalId) y descartar/re-resolver al restaurar. Verificar que el respaldo no las incluye.
- **T7.2** Restauración segura: si la ruta objetivo no existe, elegir la pista más cercana por posición en la cola original o detenerse, pero no reanudar otra pista por `clamp` ciego (`player_controller.dart:499-509`). Probar con rutas intermedias eliminadas.
- **T7.3** Preservar `shuffledQueue` en la sesión si se quiere restauración exacta del aleatorio; si no, documentarlo como comportamiento y cubrirlo con prueba.
- Sin migración de esquema (JSON en `settings`).

### Fase 8 - Pistas eliminadas o movidas (requiere decisión de producto; posible migración)
- **T8.1** Decisión: ¿las listas deben conservar la entrada huérfana como "no disponible" o eliminarla? Hoy se elimina por cascada.
- **T8.2** Si se conserva: añadir a `PlaylistEntries` una referencia opcional por ruta (o `trackId` nullable) y mostrar estado "Archivo no encontrado" en la lista, permitiendo quitar la entrada. Esto **sí** requiere migración aditiva de Drift y queda fuera del alcance actual.
- **T8.3** Alternativa sin migración: al detectar pista ausente en escaneo, guardar aviso en un informe de escaneo y avisar en la UI; reasociar por ruta anterior es imposible sin almacenar la ruta histórica, así que el relink completo necesita el cambio de T8.2.
- **T8.4** Mientras tanto: mostrar en `PlaylistsDialog` cuántas pistas faltan en M3U importados (T5.3) y no romper la reproducción de la lista si una pista falla (revisar flujo de `_holdFailedLocal` para permitir "saltar no disponible" explícito en listas, sin tocar el motor en esta fase de auditoría).

### Fase 9 - Historial
- **T9.1** Evitar filas de 0 ms: borrar la fila recién creada si `position <= 0` al cerrar, o no insertar hasta el primer avance real de posición; prueba del recorder.
- **T9.2** Decidir si eliminar una pista debe borrar su historial: si no, guardar ruta/título desnormalizado o una tabla histórica sin FK en cascada (requiere migración); documentar la pérdida actual si no se cambia.
- **T9.3** Vista de historial completa (fecha/hora, filtro, reproducir) y limpieza con retención opcional; corregir nombres de `totalPlays`/`completedPlays` o sus consultas (`stats_service.dart:73-83`).
- Pruebas: `HistoryDao` con base en memoria, recorder con motor falso, cascada y borrado.

### Fase 10 - UX y cierre
- **T10.1** Adaptar `PlaylistsDialog` a anchos pequeños (Constraints en vez de `width: 520` fijo), revisar en 320/384/760/1280 y tema claro/oscuro.
- **T10.2** Snackbars y errores en exportar/borrar/reordenar; estados vacíos claros; textos sin promesas falsas (p. ej. "Exportar resultados actuales").
- **T10.3** Actualizar `POLARIS_MUSIC_STATUS.md` y `POLARIS_MUSIC_ARCHITECTURE.md` cuando las tareas anteriores cierren, sin tocar código no relacionado.

Orden recomendado de ejecución: **F0 → F1 → F4 → F5 → F2 → F6 → F7 → F3 → F9 → F8 → F10**. Las tareas de F6 (cola) y F1 (listas) son las de mayor impacto; F4/F5 protegen datos del usuario; F8 es la única que puede exigir migración y debe coordinarse antes de abrirla.

---

## 8. Límites técnicos de esta auditoría

- Todo el análisis es estático (lectura de código y tests); no se ejecutó la app, ni pruebas, ni `flutter analyze`.
- El comportamiento real de `media_kit`/libmpv ante `playlist-add` con aleatorio, `remove` de la entrada actual, `move` y transiciones de fin de lista no se ha medido; los puntos marcados como "no verificado" en P-06/P-07 requieren prueba con reproductor falso y, después, validación en Android y Windows.
- No se ha revisado el diseño visual de `PlaylistsDialog` ni de la hoja de cola en dispositivo real.
- No se han abierto bases de datos reales de usuario ni se han lanzado migraciones.
- Se mantiene intacto cualquier cambio preexistente del árbol de trabajo y no se han hecho commits ni push.
