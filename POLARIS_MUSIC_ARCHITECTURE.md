# Polaris Music — Arquitectura

> Documento vivo. Última actualización: **2026-12-11**.
> Base: **v1.3.1+20**, commit `6024f72`, rama `main`.
> Describe la implementación real. Las ideas no implementadas se marcan como
> pendientes; no se presentan como arquitectura existente.

## 1. Stack real

| Área | Tecnología | Versión declarada |
|---|---|---|
| UI y estado | Flutter + Riverpod | Flutter 3.47.6; `flutter_riverpod ^2.6.1` |
| Inyección de servicios | GetIt | `get_it ^9.3.0` |
| Audio | `media_kit` sobre libmpv | `media_kit ^1.2.6` |
| Sesión multimedia | `audio_service` / `smtc_windows` | `^0.18.19` / `1.1.0` |
| Base de datos | Drift + SQLite | `drift ^2.35.4`; esquema **v5** |
| Red | Dio | `^5.11.1` |
| Metadatos | `audio_metadata_reader` | `^1.8.1` |
| Escritorio | `window_manager`, `tray_manager`, `nativeapi` | `^0.6.0`, `^0.8.3`, `^0.5.10` |
| Empaquetado | Inno Setup 6 + GitHub Actions | Instalador `.exe` y APK |

La app se distribuye solo para **Windows** y **Android**. El job Linux de CI se
usa para analyze/test, no para publicar una app Linux.

## 2. Mapa de capas

```
lib/
  app/        arranque visual, shell y navegación
  core/       base de datos, DI, modelos, providers, servicios, tema, utilidades
  features/   módulos funcionales
  shared/     widgets reutilizables sin reglas de negocio
```

| Capa | Responsabilidad | Ejemplos |
|---|---|---|
| `lib/app` | Componer la experiencia: shell, secciones, navegación, restauración inicial | `app.dart`, `app_shell.dart`, `app_navigation.dart` |
| `lib/core/database` | Esquema Drift, DAOs, guardas y copias | `app_database.dart`, `tables.dart`, `database_guard.dart` |
| `lib/core/services` | Servicios de larga vida y plataforma | `audio_engine_service.dart`, `media_session_service.dart`, `backup_service.dart` |
| `lib/core/theme` | Tokens, presets, tipografía, movimiento, superficies compactas | `app_theme_config.dart`, `theme_tokens.dart`, `compact_style_config.dart` |
| `lib/core/utils` | Lógica pura y reutilizable | `equalizer_dsp.dart`, `replay_gain.dart`, `lrc_parser.dart`, `file_utils.dart` |
| `lib/features/*/data` | Repositorios, fuentes, escáner, persistencia específica | `library_repository.dart`, `online_music/data/*` |
| `lib/features/*/domain` | Modelos, controladores y casos de uso | `player_controller.dart`, `equalizer_controller.dart`, `stream_retry.dart` |
| `lib/features/*/presentation` | Pantallas, providers y widgets del módulo | `now_playing_screen.dart`, `settings_screen.dart` |
| `lib/shared` | Piezas visuales comunes | `artwork`, superficies, estados vacíos, list tiles |

Regla práctica: la UI de presentación no crea `Player` de `media_kit` ni abre
Drift directamente. El acceso a audio pasa por `AudioOutputEngine`; el acceso a
biblioteca pasa por repositorios y DAOs. Las únicas importaciones de Drift en
`features` están en la capa `data` (`library_repository.dart`,
`library_scanner.dart`).

La arquitectura es **por capas pragmática**, no Clean Architecture estricta:
conviven GetIt para servicios globales y Riverpod para estado de pantalla, y
algunos servicios de `core` conocen modelos de features.

## 3. Arranque

Secuencia real en `lib/main.dart`:

1. `WidgetsFlutterBinding.ensureInitialized()`.
2. Límites de caché de imágenes: 500 entradas y 48 MiB.
3. `AppLog.initialize()`.
4. `BetaCrashLogger.initialize()` + `install()`; los avisos online se enrutan
   al registro Beta sin contar como errores.
5. `_start()`:
   - `AppMutex.acquire()` evita dos instancias y permite que el instalador
     cierre el proceso de bandeja.
   - `MediaKit.ensureInitialized()` antes de crear cualquier `Player`.
   - `ServiceLocator.bootstrap()`.
   - Conexión de la salida de bandeja y de la notificación Android con
     `AppShutdown`/`ServiceLocator.shutdown()`.
   - `runApp(ProviderScope(child: PolarisApp()))`.
6. `AppShell` crea cuatro secciones: **Reproductor**, **Biblioteca**,
   **Online** y **Ajustes**.
7. Tras el primer frame: restaura sesión, restaura rutas de carátulas y, si está
   activado, lanza el escaneo de inicio.

Si el arranque falla antes de `runApp`, se muestra `_StartupFailureApp` con el
error y la ruta del registro, en lugar de una ventana muda.

### Orden de `ServiceLocator.bootstrap()`

1. `DatabaseGuard.prepare(targetSchemaVersion: 3)`.
2. Apertura de `AppDatabase`; si hay corrupción, cuarentena y reintento.
3. `SettingsService`, `StoragePathsService`, `PlaybackSessionService`.
4. `AudioEngineService.initialize()`.
5. `MediaSessionService.initialize()`.
6. `SystemAudioService`, `AudioDeviceProfileService`.
7. `GlobalHotkeyService`, `WidgetBridgeService`, `ScrobbleService`.
8. `PlaybackStatsRecorder`, `WindowService`, `TrayService`.
9. `AppUpdaterService` / `UpdateService`, `BackupService`.
10. Repositorios y servicios de features: biblioteca, listas, metadatos, letras,
    estadísticas, perfiles, fuentes online, descargas, catálogo.

> **Deuda conocida:** la guarda se prepara con `targetSchemaVersion: 3`, pero
> `AppDatabase.schemaVersion` es 5. La copia previa a migrar sigue ocurriendo en
> `onUpgrade` mediante `DatabaseGuard.backupBeforeMigration()`, así que no se
> afirma pérdida de datos; sí hay una incoherencia de intención que debe
> resolverse.

## 4. Composición de dependencias

| Mecanismo | Uso | Ejemplos |
|---|---|---|
| GetIt (`sl`) | Servicios únicos de larga vida, inicialización ordenada | motor, base de datos, ajustes, ventana, bandeja, sesión multimedia |
| Riverpod | Estado de UI, controladores de pantalla, providers derivados | `playerControllerProvider`, `equalizerControllerProvider`, `themeProvider` |
| Constructores + interfaces | Aislar motores en pruebas | `AudioOutputEngine`, `DownloadQueue`, DAOs inyectados |

Convenciones:

- Un widget lee providers; no instancia servicios globales.
- Un controlador de feature coordina servicios y expone estado inmutable.
- Las pruebas sustituyen el motor o los servicios con fakes en `test/support/`.
- `ServiceLocator` es el único lugar de composición global; no debe usarse como
  localizador arbitrario dentro de widgets.

## 5. Persistencia

### Esquema Drift v5

| Tabla | Propósito |
|---|---|
| `Tracks` | Pistas locales o descargadas; ruta única, metadatos, ReplayGain, favoritos, contadores |
| `ScanFolders` | Carpetas vigiladas y último escaneo |
| `Playlists` | Listas locales e inteligentes |
| `PlaylistEntries` | Relación lista-pista con posición |
| `PlayHistory` | Historial crudo para estadísticas y Wrapped |
| `EqPresets` | Presets de EQ; `configJson` guarda la configuración completa |
| `Settings` | Clave/valor por scope (`global` o `device:<endpoint>`) |
| `Profiles` | Perfiles de usuario |
| `Lyrics` | Letras cacheadas por pista |
| `Plugins` | **Solo tabla preparada**; no hay runtime de plugins |
| `OnlineReferences` | Referencias a colecciones online sin crear filas falsas en `Tracks` |
| `OnlineReferenceTracks` | Metadatos de pistas de una referencia online, sin URLs firmadas |

DAOs: `TrackDao`, `FolderDao`, `PlaylistDao`, `HistoryDao`, `EqDao`,
`SettingsDao`, `ProfileDao`, `LyricsDao`, `OnlineSyncDao`.

### Migraciones y protección

- `onCreate`: crea tablas, índices y valores por defecto.
- `onUpgrade`: copia previa, luego migraciones **aditivas**:
  - v2: `source` y `externalId` en pistas.
  - v3: índices de biblioteca.
  - v4: `configJson` en presets de EQ.
  - v5: tablas de referencias online.
- No se borran ni reescriben `Tracks`, `PlaylistEntries` ni `PlayHistory` en las
  migraciones.
- `DatabaseGuard` puede aislar una base corrupta y regenerarla; la copia previa
  a migración queda en la carpeta de respaldos.
- La base se abre en isolate de fondo con `drift_flutter` + SQLite empaquetado.

### Escaneo de biblioteca

`LibraryScanner` mantiene un índice incremental persistente para no releer
archivos sin cambios. La Corrección 01B añade atomicidad:

- Si una ubicación queda incompleta, `scanAll()` devuelve antes de escribir.
- `scanPaths()` descarta toda la importación si alguna ruta queda incompleta.
- Un escaneo descartado no ejecuta `upsertScanned`, no guarda letras, no borra
  rutas ausentes, no persiste el índice y no actualiza `lastScanAt`.
- Un escaneo completo conserva el comportamiento anterior de indexación y
  limpieza.
- `deleteMissingPaths()` elimina registros de Drift, **no archivos de audio**.

## 6. Flujos principales

### Reproducción local

1. La pantalla solicita una pista/cola al `PlayerController`.
2. El controlador arma la cola y llama a `AudioEngineService.setQueue()`.
3. El motor abre el archivo con `media_kit`, aplica trim, filtro DSP y volumen
   efectivo.
4. Los estados del motor alimentan la UI, la sesión multimedia y el registro de
   estadísticas.
5. Al cambiar de pista se reafirma el filtro DSP si corresponde.

### Biblioteca

1. El escáner recorre carpetas con `FileUtils.listAudioFiles()`.
2. Lee metadatos, carátulas y letras incrustadas.
3. Compara firmas con el índice persistente.
4. Escribe en Drift dentro de la transacción de indexación.
5. La UI observa los streams del repositorio; no consulta la base directamente.

### Online

1. `MusicSourceCatalog` elige una fuente (`Audius`, `SoundCloud`, `Spotify`,
   `Tidal`, `YouTube Music`).
2. La fuente devuelve `OnlineTrack`/colecciones y declara sus capacidades
   (`canSearch`, `canTrending`, `canStream`, `canDownload`).
3. `StreamTrackUseCase` resuelve la URL y `ResilientStreamResolver` reintenta
   alternativas cuando la fuente las ofrece.
4. `MetadataAudioBridge` convierte la pista online en una pista reproducible.
5. `DownloadManager` descarga a la carpeta de música, deduplica por `externalId`
   y registra la pista en la biblioteca.
6. Las referencias de colecciones se guardan sin URLs firmadas ni tokens.

### Respaldo

`BackupService` serializa preferencias globales y por scope, perfiles, presets de
EQ, listas, favoritos, letras y temas. Exporta JSON o ZIP versionado e importa v1
y v2 de forma transaccional. Los bloques que fallan se reportan como avisos; no
se eliminan pistas de la biblioteca.

## 7. Integración de plataforma

| Área | Windows | Android |
|---|---|---|
| Sesión multimedia | `smtc_windows` (SMTC) | `audio_service` con notificación y controles |
| Ventana | Modos normal, mini, teléfono e isla; always-on-top; ocultación lateral | UI móvil estándar |
| Bandeja | `tray_manager` con menú y mini reproductor | No aplica |
| Atajos globales | `GlobalHotkeyService` con `user32.dll` | No aplica |
| Widget | No aplica | `PolarisWidgetProvider` + puente Dart |
| Android Auto | No aplica | Árbol de navegación de `audio_service` (`polaris.queue`) |
| Actualización | Instalador Inno Setup desde GitHub Releases | APK desde GitHub Releases con `REQUEST_INSTALL_PACKAGES` |
| Permisos | Archivos locales | `READ_MEDIA_AUDIO`, notificaciones, foreground service, red |

Android no tiene SDK/JDK en el equipo local; los APK se generan en CI. El widget
y Android Auto dependen del launcher y del vehículo.

## 8. Pruebas y CI

- **64 archivos de prueba** en `test/`, **368 casos**.
- Helpers y fakes en `test/support/`.
- Cobertura funcional: escaneo seguro, índice incremental, DSP, fallback de
  filtros, crossfade, A-B, sesión, buffering, cola, listas/M3U, letras, temas,
  tipografía, movimiento, fuentes online, descargas, scrobbling, respaldo,
  sesión multimedia, widget Android y actualización.
- `.github/workflows/ci.yml`:
  - `analyze`: Flutter 3.47.6, `dart format --set-exit-if-changed`,
    `flutter analyze --no-fatal-infos`, `flutter test`.
  - `build-windows`: instala Rust para `smtc_windows`, compila y empaqueta.
  - `build-android`: compila el APK.
- Los tests de red usan respuestas simuladas; no validan disponibilidad real de
  las APIs.

## 9. Invariantes y deuda

Invariantes que deben conservarse:

- Un escaneo incompleto no confirma datos parciales.
- Las migraciones son aditivas y no destruyen biblioteca ni historial.
- La UI consume tokens de tema; no colores hardcodeados por pantalla.
- Los secretos/tokens online no se persisten en las tablas de referencias.
- Los errores de reproducción se muestran sin URLs firmadas.
- El motor se sustituye por interfaz en pruebas.

Deuda y dudas registradas:

| Tema | Estado | Impacto |
|---|---|---|
| `DatabaseGuard.prepare(targetSchemaVersion: 3)` vs esquema 5 | Abierto | Ruta de copia previa no alineada con la versión actual |
| GetIt + Riverpod sin frontera formal | Aceptado | Puede crecer el acoplamiento si se abusa de `sl` en widgets |
| Tabla `Plugins` sin runtime | Abierto | Expectativa de función inexistente |
| README desactualizado en temas y fuentes online | Abierto | Documentación contradictoria |
| `README_ONLINE_MUSIC.md` describe solo Audius | Abierto | No refleja SoundCloud, Spotify, Tidal ni YouTube Music |
| Android sin validación local | Abierto | Solo CI garantiza compilación, no comportamiento |
| Flake de `equalizer_live_tuning_test.dart` | Observado | Un fallo en 1 de 2 ejecuciones completas; pasa aislado |

## 10. Índice de archivos clave

| Tema | Archivo |
|---|---|
| Arranque | `lib/main.dart` |
| Shell y secciones | `lib/app/app_shell.dart` |
| Composición de servicios | `lib/core/di/service_locator.dart` |
| Esquema y migraciones | `lib/core/database/app_database.dart`, `tables.dart` |
| Guarda de base | `lib/core/database/database_guard.dart` |
| Motor de audio | `lib/core/services/audio_engine_service.dart` |
| DSP | `lib/core/utils/equalizer_dsp.dart` |
| ReplayGain | `lib/core/utils/replay_gain.dart` |
| Controlador del reproductor | `lib/features/player/domain/player_controller.dart` |
| Escáner | `lib/features/library/data/library_scanner.dart` |
| Temas | `lib/core/theme/app_theme_config.dart`, `theme_tokens.dart` |
| Fuentes online | `lib/features/online_music/data/*_source.dart` |
| Descargas | `lib/features/online_music/data/download_manager.dart` |
| Respaldo | `lib/core/services/backup_service.dart` |
| CI | `.github/workflows/ci.yml` |
