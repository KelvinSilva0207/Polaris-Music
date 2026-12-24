# NOW-PLAYING-01 — Mapa de implementación del nuevo reproductor Polaris Music

Documento de análisis técnico y planificación. Solo lectura y documentación.
No se modificó código Dart, configuración, dependencias ni documentos de diseño.

Fuentes de referencia:
- `DESIGN-02_NOW_PLAYING_VISION.md`
- `DESIGN-03_NOW_PLAYING_SPECIFICATION.md`
- Código actual del proyecto Polaris Music (`lib/`)

---

## 1. Inventario real de archivos

### 1.1 Pantalla principal del reproductor

| Archivo | Clase principal | Responsabilidad |
|---|---|---|
| `lib/features/player/presentation/now_playing_screen.dart` (3578 líneas) | `NowPlayingScreen` (`ConsumerStatefulWidget`) | Pantalla completa de reproducción. Compone fondo, carátula o letras, información de pista, progreso, controles, hojas de cola y “más del artista”. Incluye muchos widgets privados (`_PlayerStage`, `_ArtworkStage`, `_PlayerColumn`, `_PlayerTopBar`, `_TrackInfo`, `_CleanProgress`, `_TransportControls`, `_PlayPauseButton`, `_QueueSheet`, `_QueueList`, `_MoreFromArtistSheet`, formas de carátula, fondo dinámico). |
| `lib/app/app_shell.dart` | `AppShell` | Monta `NowPlayingScreen` dentro de `CompactThemeScope(surface: CompactSurface.player)`. Gestiona secciones, mini reproductor, modos de ventana y restauración de sesión. |
| `lib/app/app_navigation.dart` | `AppSection` | Define la sección `player` y el proveedor `appSectionProvider`. |

### 1.2 Widgets y componentes visuales compartidos

| Archivo | Clase | Responsabilidad |
|---|---|---|
| `lib/shared/widgets/audio_progress_bar.dart` | `AudioProgressBar`, `VolumeSlider` | Barra de progreso protagonista con pulgar, hover, tooltip de tiempo y riel de volumen segmentado. Se usa en otros contextos; `NowPlayingScreen` usa su propia `_CleanProgress`. |
| `lib/shared/widgets/track_artwork.dart` | `TrackArtwork` | Carátula compacta con fallback y decodificación reducida. Usada por mini reproductor y listas. |
| `lib/shared/widgets/polaris_surface.dart` | `PolarisSurface` | Superficie glass/panel usada por hojas (cola, más del artista). |
| `lib/shared/widgets/tactile_icon_button.dart` | `TactileIconButton` | Botón táctil con eco y háptica. Usado por controles de transporte. |
| `lib/shared/widgets/track_properties_modal.dart` | `TrackPropertiesModal` | Modal de propiedades técnicas de la pista (lee `AudioEngineService.readTechnicalInfo()`). |
| `lib/shared/widgets/motion_scope.dart`, `light_motion.dart` | `MotionScope`, `MotionScale`, `MotionFade` | Adaptación de animaciones a preferencias de movimiento. |

### 1.3 Gestión de carátulas

| Archivo | Clase | Responsabilidad |
|---|---|---|
| `lib/features/player/presentation/now_playing_screen.dart` | `_ArtworkImage`, `_SquareArtwork`, `_VinylWaveArtwork`, `_Card3DArtwork`, `_VinylArtwork`, `_VinylLayout` | Renderiza carátula según `ArtworkShape`. Incluye vinilo giratorio, onda y tarjeta 3D. |
| `lib/features/player/presentation/artwork_gestures.dart` (569 líneas) | `ArtworkGestures` | Gestos sobre la carátula: horizontal anterior/siguiente, vertical letras/minimizar, borde derecho volumen, búsqueda circular cuando el progreso es anillo. Incluye previews de pistas vecinas. |
| `lib/core/utils/palette_extractor.dart` | `PaletteExtractor` | Extrae color dominante de la carátula para fondo dinámico. |
| `lib/core/providers/theme_provider.dart` | `artworkAccentProvider` | `FutureProvider.family` que expone el acento de carátula. |

### 1.4 Información de pista, artista y álbum

| Archivo | Clase | Responsabilidad |
|---|---|---|
| `lib/features/player/presentation/now_playing_screen.dart` | `_TrackInfo`, `_TrackOriginBadge` | Título, artista, badge de origen (local/descargada/streaming). |
| `lib/features/player/presentation/now_playing_screen.dart` | `_PlayerTopBar` | Muestra álbum en el centro, botón volver y acciones. |

### 1.5 Barra de progreso y controles

| Archivo | Clase | Responsabilidad |
|---|---|---|
| `lib/features/player/presentation/now_playing_screen.dart` | `_ProgressSection`, `_CleanProgress` | Riel lineal de progreso con tiempos, seek por toque/arrastre. Altura fija. |
| `lib/features/player/presentation/now_playing_screen.dart` | `_TransportControls`, `_PlayPauseButton` | Fila principal (shuffle, anterior, play/pausa, siguiente, repeat). |
| `lib/features/player/presentation/now_playing_screen.dart` | `_PlayerBottomRow`, `_PlayerFavorite` | Cola y favorito. |
| `lib/features/player/presentation/animated_favorite_button.dart` | `AnimatedFavoriteButton` | Corazón con animación de latido y partículas. |

### 1.6 Cola de reproducción

| Archivo | Clase | Responsabilidad |
|---|---|---|
| `lib/features/player/presentation/now_playing_screen.dart` | `_QueueSheet`, `_QueueList` | Hoja modal con cola completa, reordenamiento, quitar, vaciar, reproducir en índice, indicador de pista activa. |
| `lib/features/player/presentation/now_playing_screen.dart` | `_MoreFromArtistSheet` | Hoja con pistas del mismo artista y herramientas (volumen, velocidad, A-B, sueño, ecualizador, salida, modo puro). |

### 1.7 Letras

| Archivo | Clase | Responsabilidad |
|---|---|---|
| `lib/features/lyrics/presentation/expanded_lyrics_view.dart` | `ExpandedLyricsView` | Letras a pantalla completa dentro del reproductor. Sustituye la etapa de carátula. |
| `lib/features/lyrics/presentation/lyrics_panel.dart` | `LyricsPanel` | Panel sincronizado con resaltado de línea activa, karaoke, scroll automático, metadatos y acciones. |
| `lib/features/lyrics/presentation/lyrics_providers.dart` | `lyricsServiceProvider`, `lyricsForTrackProvider`, `lyricsActiveIndexProvider` | Resolución de letras y cálculo del índice activo. |
| `lib/features/lyrics/presentation/lyrics_editor_dialog.dart` | `LyricsEditorDialog` | Editor/sincronizador de letras. |
| `lib/features/lyrics/presentation/in_artwork_lyrics.dart` | (clase local) | Componente existente; no aparece referenciado por `NowPlayingScreen` en el código actual (no verificado si se usa en otras pantallas). |

### 1.8 Ecualizador y controles secundarios

| Archivo | Clase | Responsabilidad |
|---|---|---|
| `lib/features/player/presentation/now_playing_screen.dart` | `_PlayerTools` | Botones de ecualizador, salida de audio y modo puro, con animación de barras. |
| `lib/features/equalizer/presentation/equalizer_providers.dart` | `equalizerControllerProvider` | Estado del ecualizador y modo puro. |
| `lib/features/equalizer/presentation/equalizer_screen.dart` | `EqualizerScreen` | Pantalla completa de ecualizador. |
| `lib/features/player/presentation/audio_output_sheet.dart` | `AudioOutputSheet` | Selector de salida de audio. |
| `lib/features/player/presentation/audio_output_providers.dart` | `audioOutputSelectionProvider` | Estado de salida de audio. |

### 1.9 Adaptación Android/Windows

| Archivo | Clase | Responsabilidad |
|---|---|---|
| `lib/app/app_shell.dart` | `AppShell` | Incluye `WindowTitleBar` en Windows, `SafeArea` en Android, modos mini/teléfono/isla. |
| `lib/features/player/presentation/now_playing_screen.dart` | `_NowPlayingScreenState._minimizePlayer` | En Windows minimiza o muestra isla; en móvil cambia a sección biblioteca. |
| `lib/core/services/window_service.dart` | `WindowService` | Modos de ventana, fondo, side hidden. |

No se encontró un layout dedicado para Android tablet o Windows de tres columnas dentro de `NowPlayingScreen`.

### 1.10 Estado de reproducción y comunicación con el motor

| Archivo | Clase | Responsabilidad |
|---|---|---|
| `lib/features/player/domain/player_controller.dart` | `PlayerController` (`StateNotifier<PlayerUiState>`) | Fachada de dominio/UI. Envuelve `PlaybackSnapshot`, gestiona cola, transporte, seek, volumen, favoritos, velocidad, sueño, A-B, crossfade/gapless/silence trim, sesión. |
| `lib/features/player/presentation/player_providers.dart` | `playerControllerProvider`, `currentTrackProvider` | Proveedores Riverpod. |
| `lib/core/models/playback_state.dart` | `PlaybackSnapshot`, `RepeatMode` | Estado inmutable del motor. |
| `lib/core/models/track.dart` | `Track` | Entidad de pista y metadatos. |
| `lib/core/services/audio_engine_service.dart` (2359 líneas) | `AudioEngineService` | Único punto que conoce `media_kit`/libmpv. Cola, shuffle, repeat, seek, volumen, errores, streams, crossfade, audio device, DSP. |
| `lib/core/providers/theme_provider.dart` | `themeConfigProvider`, `artworkAccentProvider` | Tema y acento de carátula. |
| `lib/core/providers/compact_style_provider.dart` | `compactStyleProvider`, `compactStylesProvider` | Estilos compactos por superficie (incluye `CompactSurface.player`). |
| `lib/core/theme/motion_config.dart` | `MotionConfig` | Perfil de animación y movimiento reducido. |

---

## 2. Arquitectura visual actual

### 2.1 Jerarquía de widgets

`AppShell` → `CompactThemeScope(player)` → `NowPlayingScreen` (StatefulWidget)
→ `Stack`:
  1. `_DynamicBackdrop` (gradiente, orbes, onda, viñeta).
  2. `LayoutBuilder`:
     - `_PlayerTopBar` (álbum, volver, info, menú de secciones).
     - `Expanded`:
       - Si letras activas: `Column` con `_PlayerStage` (flex 3) + scroll de `_PlayerColumn` (flex 2).
       - Si no: `Center` → scroll → `Column` con `_PlayerStage`, `_TrackInfo`, `_LyricsPeek`, `_PlayerColumn`.

`_PlayerStage` → `_ArtworkStage` (carátula con gestos) o `ExpandedLyricsView`.

`_PlayerColumn` → `_ProgressSection` → `_TransportControls` → `_PlayerBottomRow` → `_MoreFromArtist` → badge de sueño/error.

### 2.2 Distribución de componentes

- Una sola composición para cualquier ancho. No hay franja lateral ni tarjeta flotante.
- La carátula ocupa como máximo 420 dp y al menos 160 dp; su alto máximo es el 42 % del alto disponible.
- Los controles se centran en una columna con ancho máximo de 560 dp.
- La cola se abre como hoja modal (`_QueueSheet`) con altura máxima del 78 % de la ventana.
- “Más del artista” se abre como hoja modal (`_MoreFromArtistSheet`) con altura máxima del 82 %.

### 2.3 Responsividad

- `LayoutBuilder` calcula `stageSize` a partir de `constraints.maxWidth` y `constraints.maxHeight`.
- `_VolumeRow` cambia a modo compacto por debajo de 560 dp y a modo apilado por debajo de 300 dp.
- No hay breakpoints por tamaño de pantalla, orientación ni plataforma dentro de `NowPlayingScreen`.
- No hay layout de dos o tres columnas para tablet/escritorio.

### 2.4 Uso de dimensiones y restricciones

- Carátula: `stageSize = min(max(min(width-48,420),160), max(min(height*0.42,420),180))`.
- Controles: `ConstrainedBox(maxWidth: 560)`.
- Hojas: `maxHeight: height * 0.78` y `height * 0.82`.
- Progreso limpio: altura total fija de 46 dp, riel de 4 dp.

### 2.5 Separación entre lógica y presentación

- La presentación observa `PlayerUiState` mediante `ref.watch(...select(...))`.
- La lógica de reproducción está en `PlayerController` y `AudioEngineService`.
- La personalización visual se consume desde `AppThemeConfig`, `CompactStyleConfig`, `MotionConfig` y `PolarisTokens`.
- La extracción de paleta y el fondo dinámico viven en utilidades y proveedores, no en widgets.

### 2.6 Dependencias del estado del reproductor

`NowPlayingScreen` depende de:
- `playerControllerProvider` (pista, reproducción, buffering, shuffle, repeat, posición, duración, cola, sueño, error).
- `themeConfigProvider` (forma de carátula, paleta, progreso).
- `compactStyleProvider(CompactSurface.player)` (acento, fondo, forma de carátula propia).
- `artworkAccentProvider` (color dominante).
- `motionConfigProvider` (animaciones).
- `appSectionProvider` (navegación).
- `windowStateProvider` / `windowServiceProvider` (minimizar, segundo plano).
- `equalizerControllerProvider`, `audioOutputSelectionProvider` (herramientas).

### 2.7 Problemas que dificultarían implementar DESIGN-03

1. Archivo monolítico de 3578 líneas con muchos widgets privados; cualquier cambio de layout toca un solo archivo grande.
2. Una sola composición para todos los tamaños y plataformas; DESIGN-03 exige layouts distintos por teléfono pequeño/convencional/grande, tablet, horizontal y Windows.
3. No hay panel glass explícito alrededor de información/controles; el diseño actual evita tarjetas y recuadros.
4. La carátula no ocupa el ~55-75 % del ancho/alto según el tamaño; el cálculo actual limita a 420 dp.
5. No hay layout de tres columnas para Windows ni paneles reorganizables/movibles/ocultables.
6. La cola solo existe como hoja modal; no hay panel lateral persistente ni vista previa de 3 pistas.
7. Las letras sustituyen la carátula en lugar de convivir en un panel lateral/expandible según especificación.
8. No hay crossfade de carátula al cambiar de pista (el código actual evita transición a propósito).
9. El placeholder sin pista usa el marcador `_idleTrack` con título “—”, no el mensaje “Sin reproducción”.
10. Los objetivos táctiles y densidades no se adaptan por plataforma; algunos botones usan 32-40 dp.
11. La personalización futura (Polaris Studio) necesitará componentes identificables y movibles; el layout actual no expone zonas seguras ni IDs de componentes.

---

## 3. Comparación con DESIGN-03

| Característica | Estado actual | Trabajo necesario |
|---|---|---|
| Polaris Glass | Parcial | Existe el sistema de superficies glass y el fondo dinámico, pero `NowPlayingScreen` no construye un panel glass que contenga información, progreso y controles. Hay que introducir una superficie glass para el bloque central sin romper el fondo ambiental. |
| Artwork dominante | Parcial | La carátula se adapta, pero su tamaño máximo es 420 dp y su alto máximo es el 42 % del espacio. Falta aplicar las proporciones de DESIGN-03 (60-75 % en móvil, 40-45 % en horizontal/Windows). |
| Controles principales | Existente | Play/pausa, anterior y siguiente ya existen y llaman a `PlayerController`. Hay que reorganizarlos en filas según la jerarquía de DESIGN-03 y mantener los callbacks. |
| Progreso y tiempos | Existente | `_CleanProgress` muestra riel, tiempo actual y duración. Falta thumb visible al interactuar, estados hover/press y variantes por lenguaje visual si se desea. |
| Cola de reproducción | Parcial | Existe cola completa en hoja modal con reordenamiento, quitar y vaciar. Falta panel lateral persistente en Windows/tablet, vista previa de 3 pistas y acceso por gesto vertical. |
| Letras | Existente | Existen letras sincronizadas, karaoke, descarga, importación y edición. Falta integrarlas como panel expandible/lateral según diseño y estados vacíos. |
| Diseño Android | Parcial | No hay breakpoints para teléfono pequeño/convencional/grande/tablet ni adaptación a orientación vertical/horizontal. |
| Diseño Windows | Ausente/Parcial | No hay layout de tres columnas ni paneles reorganizables/ocultables/movibles ni densidades compacta/cómoda/espaciosa. Solo se añade la barra de título de Windows. |
| Adaptación horizontal | Ausente/Parcial | No hay composición específica para horizontal; la carátula y los controles siguen en columna. |
| Estados especiales | Parcial | Existen buffering, error, cola vacía y letras vacías. Falta placeholder “Sin reproducción”, sin carátula explícito, carga sobre carátula y modo compacto automático. |
| Animaciones | Parcial | Existen animaciones de carátula, gestos, play/pausa, favorito y fondo. Falta transición cruzada de carátula de 250 ms al cambiar de pista y pulso opcional respetando movimiento reducido. |

Estados usados: Existente, Parcial, Ausente/Parcial, No verificado. Los casos marcados como no verificados se indican cuando no se pudo confirmar en el código inspeccionado.

---

## 4. Integración con el motor de reproducción

### 4.1 Mapa de controles a motor

| Funcionalidad visual | Método de `PlayerController` | Método de `AudioEngineService` | Riesgo |
|---|---|---|---|
| Play/Pause | `togglePlay()` | `playOrPause()` | Bajo si se mantiene la llamada. |
| Pista anterior | `previous()` | `previous()` | Bajo. |
| Pista siguiente | `next()` | `next()` | Bajo. |
| Seek | `seek()` / `seekFraction()` | `seek()` / `seekToProgress()` | Medio: el recorte de silencio convierte posiciones. |
| Shuffle | `toggleShuffle()` | `toggleShuffle()` | Medio: cambia orden de cola. |
| Repeat | `cycleRepeat()` / `setRepeat()` | `cycleRepeat()` / `setRepeat()` | Bajo. |
| Favorito | `setFavorite()` | `updateFavorite()` + persistencia en `LibraryRepository` | Medio: actualiza cola y pista actual. |
| Volumen | `setVolume()` | `setVolume()` | Medio: throttle de guardado en settings. |
| Velocidad | `setSpeed()` | `setSpeed()` | Bajo. |
| Cola: reproducir en índice | `playAt()` | `playIndex()` | Bajo. |
| Cola: quitar | `removeFromQueue()` | `removeAt()` | Bajo. |
| Cola: reordenar | `moveInQueue()` | `moveInQueue()` | Bajo. |
| Cola: vaciar | `clearQueue()` | `clearQueue()` + sesión vacía | Medio: persiste sesión vacía. |
| Metadatos | `updateTrackMetadata()` | `updateMetadata()` | Medio: actualiza cola y pista. |
| Temporizador de sueño | `startSleepTimer()`, `sleepAtEndOfTrack()`, `cancelSleepTimer()` | `setFadeFactor()` | Medio: afecta volumen efectivo. |
| Repetidor A-B | `markLoopA()`, `markLoopB()`, `clearLoop()` | Seek en posición A al llegar a B | Medio: usa `positionStream`. |
| Crossfade/gapless/silence trim | `setCrossfade()`, `setGaplessEnabled()`, `setSilenceTrim()` | Configuración de mpv | Alto: exclusión mutua. |
| Salida de audio | (a través de `AudioOutputSheet`) | `setAudioDevice()` | Medio. |
| Ecualizador/modo puro | (a través de `equalizerControllerProvider`) | `setAudioFilter()` | Alto: degradación de DSP. |

### 4.2 Componentes que pueden rediseñarse sin tocar el motor

- Fondo ambiental y backdrop.
- Formas y tamaño de carátula.
- Panel glass y layout de información/controles.
- Barra de progreso visual (manteniendo `onSeekFraction`).
- Hojas de cola y más del artista.
- Letras y su panel.
- Botones y su disposición.
- Animaciones y transiciones visuales.
- Adaptación por plataforma y tamaño.

### 4.3 Componentes con dependencias delicadas

- `ArtworkGestures`: gestos complejos, búsqueda circular, previews; no debe perderse.
- `PlayerController`: timers, sesión, sueño, A-B; la UI debe seguir llamando los mismos métodos.
- `AudioEngineService`: no debe modificarse para el rediseño visual.
- `lyricsActiveIndexProvider`: depende del tick de posición; cambios de layout no deben añadir listeners extra.
- `artworkAccentProvider`: FutureProvider por ruta; cambios de carátula dependen de él.
- `CompactStyleConfig` y `AppThemeConfig`: el nuevo diseño debe seguir consumiéndolos, no duplicarlos.

---

## 5. Plan de implementación por fases

### Fase 1 — Estructura visual base de Polaris Glass

- Objetivo: crear la base visual con fondo ambiental y un panel glass que contenga información, progreso y controles, manteniendo todos los callbacks actuales.
- Archivos existentes a modificar: `lib/features/player/presentation/now_playing_screen.dart`.
- Archivos nuevos posibles: `lib/features/player/presentation/now_playing/polaris_glass_layout.dart` (solo si se decide extraer; no implementar aún).
- Dependencias: `AppThemeConfig`, `CompactStyleConfig`, `PolarisSurface`, `PaletteExtractor`.
- Riesgos: romper la composición única actual; pérdida de gestos si se reestructura mal.
- Pruebas necesarias: compilación, ejecución manual en Android y Windows, verificación de play/pause/seek.
- Criterios de aceptación: fondo ambiental visible, panel glass con información/controles, sin pérdida de funcionalidad.

### Fase 2 — Artwork y ambiente visual

- Objetivo: hacer la carátula dominante con halo, sombra y fondo derivado de la carátula; añadir transición cruzada de 250 ms al cambiar de pista.
- Archivos existentes a modificar: `now_playing_screen.dart` (etapa de carátula y `_DynamicBackdrop`), `artwork_gestures.dart` (solo si se necesita ajustar previews).
- Dependencias: `PaletteExtractor`, `artworkAccentProvider`, `ArtworkShape`.
- Riesgos: rendimiento en Windows; decodificación de imágenes.
- Pruebas necesarias: cambio de pista, gestos, movimiento reducido.
- Criterios de aceptación: carátula dominante, halo visible, transición suave, sin jank.

### Fase 3 — Información de pista y controles

- Objetivo: reorganizar título, artista, álbum, controles principales y secundarios según la jerarquía de DESIGN-03.
- Archivos existentes a modificar: `now_playing_screen.dart` (`_TrackInfo`, `_TransportControls`, `_PlayerBottomRow`).
- Dependencias: `PlayerController`, `AnimatedFavoriteButton`, `TactileIconButton`.
- Riesgos: objetivos táctiles inferiores a 48 dp; accesibilidad.
- Pruebas necesarias: toque en Android, atajos en Windows.
- Criterios de aceptación: jerarquía clara, botones accesibles, funciones intactas.

### Fase 4 — Progreso y tiempos

- Objetivo: barra de progreso con thumb visible al interactuar, tiempos en extremos y variantes por lenguaje visual.
- Archivos existentes a modificar: `now_playing_screen.dart` (`_CleanProgress`) o integrar `AudioProgressBar`.
- Dependencias: `onSeekFraction`, `PlayerController.seekFraction`.
- Riesgos: doble implementación de progreso (`_CleanProgress` y `AudioProgressBar`).
- Pruebas necesarias: seek preciso, arrastre, hover en Windows.
- Criterios de aceptación: progreso usable y preciso en móvil y escritorio.

### Fase 5 — Cola y letras

- Objetivo: añadir panel de cola (persistente en Windows/tablet, hoja en móvil) y letras expandibles/laterales.
- Archivos existentes a modificar: `now_playing_screen.dart` (`_QueueSheet`), `lyrics_panel.dart`, `expanded_lyrics_view.dart`.
- Archivos nuevos posibles: componentes de panel de cola reutilizable.
- Dependencias: `PlayerController`, `lyricsForTrackProvider`, `lyricsActiveIndexProvider`.
- Riesgos: rendimiento de listas largas; scroll y auto-scroll de letras.
- Pruebas necesarias: cola larga, reordenamiento, letras sincronizadas.
- Criterios de aceptación: cola usable, letras sincronizadas, sin bloqueos.

### Fase 6 — Adaptación Android

- Objetivo: implementar breakpoints por tamaño de teléfono y tablet, portrait/landscape.
- Archivos existentes a modificar: `now_playing_screen.dart`, posiblemente `app_shell.dart`.
- Dependencias: `MediaQuery`, `Platform.isAndroid`.
- Riesgos: duplicación de layouts; mantenimiento.
- Pruebas necesarias: tamaños pequeños/medianos/grandes, tablet, horizontal.
- Criterios de aceptación: cumple las proporciones de DESIGN-03 para Android.

### Fase 7 — Adaptación Windows

- Objetivo: layout de tres columnas con paneles ocultables/movibles y densidades compacta/cómoda/espaciosa.
- Archivos existentes a modificar: `now_playing_screen.dart`, `app_shell.dart`.
- Dependencias: `WindowService`, `CompactStyleConfig`.
- Riesgos: complejidad de paneles reorganizables; interacción con Polaris Studio futuro.
- Pruebas necesarias: redimensionamiento de ventana, ocultar/mostrar paneles.
- Criterios de aceptación: tres columnas por encima de 1200 px, dos entre 900-1200 px, una por debajo de 900 px.

### Fase 8 — Animaciones y estados especiales

- Objetivo: añadir transiciones de pista, estados vacíos, carga y modo compacto automático; respetar movimiento reducido.
- Archivos existentes a modificar: `now_playing_screen.dart`, `motion_config.dart` (solo consumo, no cambio de contrato).
- Dependencias: `MotionConfig`, `context.motion`.
- Riesgos: animaciones costosas en Windows.
- Pruebas necesarias: movimiento reducido, ventana pequeña.
- Criterios de aceptación: estados especiales visibles y animaciones suaves.

### Fase 9 — Integración con la personalización futura

- Objetivo: preparar IDs de componentes, zonas seguras y puntos de extensión para que el futuro motor de personalización controle apariencia y distribución, sin crear un segundo motor.
- Archivos existentes a modificar: `now_playing_screen.dart` y componentes nuevos.
- Dependencias: `AppThemeConfig`, `CompactStyleConfig`, `CompactStyleController`.
- Riesgos: sobrediseño; acoplamiento con Polaris Studio no implementado.
- Pruebas necesarias: cambio de tema y estilo compacto se refleja en Now Playing.
- Criterios de aceptación: componentes consumen tokens existentes; no hay motor de personalización nuevo.

---

## 6. Primera fase recomendada y sus archivos exactos

Recomendación: Fase 1 (estructura visual base de Polaris Glass).

Archivos exactos a tocar en esa fase (solo cuando se autorice implementación):
- `lib/features/player/presentation/now_playing_screen.dart` (archivo principal).
- Lectura de soporte (sin modificar): `lib/core/theme/app_theme_config.dart`, `lib/core/theme/compact_style_config.dart`, `lib/shared/widgets/polaris_surface.dart`, `lib/core/utils/palette_extractor.dart`, `lib/core/providers/theme_provider.dart`.

No se recomienda tocar en la Fase 1:
- `lib/features/player/domain/player_controller.dart`
- `lib/core/services/audio_engine_service.dart`
- `lib/features/lyrics/presentation/lyrics_panel.dart` (salvo integración visual mínima)
- `lib/app/app_shell.dart`

---

## 7. Problemas y riesgos

- El archivo principal es muy grande y concentra demasiadas responsabilidades.
- No hay pruebas automatizadas visibles para el layout de Now Playing en el inventario inspeccionado (no verificado si existen tests específicos).
- La ausencia de layouts por plataforma/orientación obliga a un rediseño estructural, no solo estético.
- El sistema de personalización ya es extenso; el nuevo diseño debe reutilizarlo para no duplicar arquitectura.
- La extracción de paleta y el fondo dinámico dependen de archivos locales; pistas online pueden no tener carátula.
- Los gestos de carátula son complejos y deben preservarse intactos.

---

## 8. Confirmación de restricciones

- No se modificaron archivos Dart.
- No se modificaron configuraciones ni dependencias.
- No se ejecutaron builds.
- No se realizaron commits ni push.
- No se modificaron `DESIGN-02`, `DESIGN-03` ni documentos BASE.
- No se inició la implementación.
- Solo se creó este documento de análisis: `NOW_PLAYING_IMPLEMENTATION_MAP.md`.