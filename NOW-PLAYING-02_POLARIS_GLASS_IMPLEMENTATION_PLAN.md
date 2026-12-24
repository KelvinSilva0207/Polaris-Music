# NOW-PLAYING-02 — Especificación ejecutable de Polaris Glass

Documento de análisis y planificación. Solo lectura y documentación. No se modificó código Dart, configuración, dependencias ni documentos de diseño.

Fuentes:
- `DESIGN-02_NOW_PLAYING_VISION.md`
- `DESIGN-03_NOW_PLAYING_SPECIFICATION.md`
- `NOW_PLAYING_IMPLEMENTATION_MAP.md`
- Código actual verificado en `lib/features/player/presentation/now_playing_screen.dart` y archivos relacionados.

---

## 1. Alcance de esta especificación

Esta especificación cubre la primera fase de transformación visual del reproductor:

- Fondo ambiental Polaris Glass.
- Composición principal del reproductor.
- Carátula dominante.
- Información musical.
- Superficie glass para controles.
- Adaptación inicial por espacio disponible.
- Conservación de todas las interacciones actuales.

No cubre:
- Polaris Studio.
- Un segundo motor de personalización.
- Layout definitivo de tres columnas en Windows.
- Reescritura del motor de audio.
- Rediseño completo de letras, cola o ecualizador.

---

## 2. Inventario verificado de archivos relevantes

| Archivo | Clase principal | Uso en esta fase |
|---|---|---|
| `lib/features/player/presentation/now_playing_screen.dart` | `NowPlayingScreen`, `_NowPlayingScreenState`, `_PlayerStage`, `_ArtworkStage`, `_PlayerColumn`, `_TrackInfo`, `_ProgressSection`, `_CleanProgress`, `_TransportControls`, `_DynamicBackdrop` | Archivo principal a modificar. Contiene la composición actual. |
| `lib/features/player/presentation/artwork_gestures.dart` | `ArtworkGestures` | Debe conservarse intacto. Envuelve la carátula y gestiona gestos. |
| `lib/shared/widgets/polaris_surface.dart` | `PolarisSurface` | Superficie glass disponible para el panel de controles. |
| `lib/shared/widgets/tactile_icon_button.dart` | `TactileIconButton` | Botones de transporte. Conservar. |
| `lib/shared/widgets/motion_scope.dart` | `MotionScope`, `MotionContext` | Animaciones y movimiento reducido. Solo consumo. |
| `lib/shared/widgets/track_artwork.dart` | `TrackArtwork` | Portada compacta; referencia de fallback. |
| `lib/shared/widgets/audio_progress_bar.dart` | `AudioProgressBar`, `VolumeSlider` | Referencia para variantes de progreso. No es obligatorio usarla en la primera unidad. |
| `lib/core/theme/app_theme_config.dart` | `AppThemeConfig`, `ArtworkShape`, `ProgressBarType` | Tema, forma de carátula, progreso. |
| `lib/core/theme/theme_tokens.dart` | `PolarisTokens` | Tokens de glass, radio, blur, sombras. |
| `lib/core/theme/compact_style_config.dart` | `CompactStyleConfig`, `CompactSurface` | Estilo propio del reproductor principal. |
| `lib/core/providers/compact_style_provider.dart` | `compactStyleProvider` | Proveedor del estilo compacto del reproductor. |
| `lib/core/providers/theme_provider.dart` | `themeConfigProvider`, `artworkAccentProvider` | Tema y color dominante de carátula. |
| `lib/features/player/domain/player_controller.dart` | `PlayerController`, `PlayerUiState` | Fachada de reproducción. Solo consumo. |
| `lib/core/services/audio_engine_service.dart` | `AudioEngineService` | Motor de audio. No modificar. |
| `test/now_playing_layout_test.dart` | Tests de layout | Debe actualizarse si cambia la intención visual. |

---

## 3. Estado actual verificado

### 3.1 Composición actual

`NowPlayingScreen` construye:

1. `_DynamicBackdrop` a pantalla completa.
2. `LayoutBuilder` con clave `ValueKey('player')`.
3. `Column` con `_PlayerTopBar` y un área expandida.
4. En modo normal: `Center` → `SingleChildScrollView` → `ConstrainedBox(maxWidth: 560)` → `Column`:
   - `_PlayerStage` (carátula o letras).
   - `_TrackInfo`.
   - `_LyricsPeek`.
   - `_PlayerColumn` (progreso, transporte, cola/favorito, más del artista, sueño, error).
5. En modo letras: `Column` con etapa de letras arriba y controles abajo.

La carátula se calcula así:

```text
stageSize = min(
  max(min(maxWidth - 48, 420), 160),
  max(min(maxHeight * 0.42, 420), 180),
)
```

Los controles se centran en una columna de máximo 560 dp. No hay panel glass alrededor de los controles en la composición actual. La cola y “más del artista” se abren como hojas modales.

### 3.2 Fondo actual

`_DynamicBackdrop` ya genera:
- Gradiente de tres colores.
- Dos brillos radiales.
- Onda suave.
- Viñeta.

Los colores se derivan de `background` y `coverAccent`. Esta base es reutilizable para Polaris Glass.

### 3.3 Carátula actual

`_ArtworkStage` selecciona la forma según `ArtworkShape`:
- `_SquareArtwork`
- `_VinylArtwork`
- `_VinylWaveArtwork`
- `_Card3DArtwork`

`_SquareArtwork` ya incluye halo de acento y sombra. `ArtworkGestures` envuelve la carátula y mantiene gestos, previews y búsqueda circular.

### 3.4 Información actual

`_TrackInfo` muestra:
- Título con `headlineSmall`, peso 800.
- Artista con `titleMedium` a 72 % de opacidad.
- Badge de origen cuando hay pista.

El álbum se muestra en `_PlayerTopBar`, centrado en la cabecera.

### 3.5 Controles actuales

`_PlayerColumn` incluye:
- `_ProgressSection` → `_CleanProgress`.
- `_TransportControls` con shuffle, anterior, play/pausa, siguiente, repeat.
- `_PlayerBottomRow` con cola y favorito.
- `_MoreFromArtist`.
- Badge de sueño.
- Banner de error.

Los controles ya observan solo las partes necesarias de `PlayerUiState`, lo que evita reconstrucciones por el tick de posición.

---

## 4. Diseño visual objetivo de la primera fase

### 4.1 Fondo

El fondo debe conservar la arquitectura actual, pero con una dirección más sobria:

- Base charcoal profunda, cercana a `Color(0xFF08050F)` o al `background` activo.
- Iluminación ambiental violeta derivada de `coverAccent`.
- Degradados suaves y poco saturados.
- Glows con alfa moderado.
- Viñeta para contraste de texto.
- Evitar blancos o colores muy brillantes.

Regla: el fondo debe sentirse profundo, no luminoso.

### 4.2 Carátula

La carátula debe convertirse en el elemento dominante:

- Tamaño adaptable al espacio disponible.
- Halo ambiental opcional usando `accent`.
- Bordes y sombras refinados.
- Mantener `ArtworkShape` actual.
- Mantener `ArtworkGestures`.
- Estado alternativo cuando no existe carátula: gradiente de acento e icono musical.
- Preparar transición visual entre canciones sin bloquear gestos.

La transición cruzada completa puede quedar para una unidad posterior, pero la estructura debe no impedirla.

### 4.3 Información musical

- Título con jerarquía clara y peso alto.
- Artista con menor peso visual.
- Álbum disponible en la cabecera.
- Evitar truncamientos innecesarios con `maxLines` razonables.
- Mantener legibilidad sobre el fondo ambiental.

### 4.4 Panel glass de controles

El panel de controles debe usar una superficie glass sutil:

- `PolarisSurface` o decoración equivalente.
- Transparencia moderada.
- Borde discreto.
- Sombras suaves.
- Radio coherente con `playerStyle.cornerRadius` o tokens.
- Glow opcional según `playerStyle.glow`.
- Los controles principales deben quedar claramente identificables.

No se deben inventar controles nuevos ni eliminar funciones existentes.

---

## 5. Estrategia responsive inicial

No usar la diagonal física de pantalla. La composición debe decidirse por `constraints.maxWidth` y `constraints.maxHeight`.

### 5.1 Clasificación por espacio disponible

| Contexto | Condición sugerida | Composición |
|---|---|---|
| Teléfono pequeño | `width < 360` o `height < 680` | Una columna. Carátula entre 48 % y 58 % del ancho disponible. Controles compactos. Cola y herramientas en hojas. |
| Teléfono convencional | `360 <= width < 420` y `height >= 680` | Una columna. Carátula entre 58 % y 66 % del ancho. Controles normales. |
| Teléfono grande | `420 <= width < 600` | Una columna más amplia. Carátula hasta 360 dp. Controles con mayor separación. |
| Tablet Android | `width >= 600` y `height >= 800` | Una columna centrada o dos columnas simples. Carátula entre 40 % y 48 % del ancho total. Preparar panel lateral futuro. |
| Windows pequeño | `width < 900` | Una columna. Carátula adaptativa. Hojas para cola y herramientas. |
| Windows mediano | `900 <= width < 1200` | Una columna amplia o dos columnas. Carátula entre 36 % y 44 % del ancho. Sin romper gestos. |
| Windows grande | `width >= 1200` | Una columna amplia en esta fase. Reservar espacio para futuras columnas. No implementar todavía el layout de tres columnas. |

### 5.2 Reglas responsive

- La carátula no debe superar 420 dp en esta fase.
- La carátula no debe bajar de 180 dp en teléfonos.
- Los controles deben permanecer visibles en todos los tamaños.
- La cola y las herramientas pueden seguir en hojas modales.
- No ocultar play/pausa, anterior, siguiente, progreso, cola ni favorito.
- No usar `Platform.isAndroid` ni `Platform.isWindows` para decidir tamaños; usar constraints. `Platform` solo puede usarse para comportamiento de minimización o ventana.

### 5.3 Preparación para tres columnas futuras

Para no bloquear el futuro layout de Windows:
- Mantener `_PlayerStage`, `_TrackInfo` y `_PlayerColumn` como bloques independientes.
- No acoplar la carátula a la columna de controles.
- Conservar claves de widgets.
- Evitar `Expanded` anidados que impidan reorganización posterior.
- No introducir estado de layout en `PlayerController`.

---

## 6. Arquitectura de implementación

### 6.1 Separación recomendada

No dividir archivos solo para reducir líneas. La separación debe tener sentido funcional.

En la primera fase se recomienda mantener la lógica en `now_playing_screen.dart` y extraer solo si una unidad lo necesita.

Componentes que deben conservarse:
- `NowPlayingScreen`
- `_PlayerTopBar`
- `_PlayerStage`
- `_ArtworkStage`
- `ArtworkGestures`
- `_TrackInfo`
- `_ProgressSection` / `_CleanProgress`
- `_TransportControls`
- `_PlayPauseButton`
- `_PlayerBottomRow`
- `_QueueSheet`
- `_MoreFromArtistSheet`
- `_DynamicBackdrop`

Componentes nuevos posibles:
- `_PolarisGlassBackdrop`: refinamiento del fondo actual.
- `_GlassControlSurface`: envoltura glass para progreso, transporte y fila inferior.
- `_ArtworkFrame`: halo y sombra alrededor de la carátula, sin tocar gestos.

### 6.2 Responsabilidades

| Componente | Responsabilidad | Datos que recibe |
|---|---|---|
| `_PolarisGlassBackdrop` | Fondo ambiental y glows. | `accent`, `background`, `backdrop`. |
| `_PlayerStage` | Carátula o letras. | `track`, `config`, `accent`, `playing`, `size`, callbacks. |
| `_ArtworkStage` | Forma de carátula y gestos. | `track`, `config`, `accent`, `size`, callbacks, vecinos. |
| `_ArtworkFrame` | Halo y sombra visual. | `accent`, `child`, `size`. |
| `_TrackInfo` | Título, artista y badge. | `track`, `accent`, `hasTrack`. |
| `_GlassControlSurface` | Superficie glass alrededor de controles. | `child`, `accent`, `radius`, `glow`. |
| `_PlayerColumn` | Progreso, transporte, cola, favorito, herramientas. | `config`, `accent`, `controller`, `track`, callbacks. |

### 6.3 Dependencias entre componentes

- `_PolarisGlassBackdrop` no depende de controles.
- `_PlayerStage` no depende de `_PlayerColumn`.
- `_GlassControlSurface` solo envuelve `_PlayerColumn`.
- `_ArtworkGestures` debe permanecer dentro de `_ArtworkStage`.
- `_PlayerColumn` sigue observando `PlayerUiState` mediante Riverpod.

### 6.4 Datos y callbacks que deben preservarse

No sustituir callbacks por botones decorativos. Conservar:
- `onSeekFraction`
- `onPrevious`
- `onNext`
- `onLyrics`
- `onCloseLyrics`
- `onMinimize`
- `controller.togglePlay`
- `controller.toggleShuffle`
- `controller.cycleRepeat`
- `controller.previous`
- `controller.next`
- `controller.setVolume`
- `controller.setFavorite`
- `_openQueueSheet`
- `_openMoreSheet`

---

## 7. Protección de funcionalidades existentes

La transformación visual no debe romper:

| Funcionalidad | Punto de integración actual | Acción requerida |
|---|---|---|
| Play/Pause | `_PlayPauseButton.onPressed = controller.togglePlay` | Conservar. |
| Anterior/Siguiente | `_TransportControls` | Conservar. |
| Seek y progreso | `_CleanProgress` y `onSeekFraction` | Conservar. |
| Shuffle/Repeat | `_TransportControls` | Conservar. |
| Favoritos | `_PlayerFavorite` | Conservar. |
| Volumen | `ArtworkGestures.onVolumeDelta` y hoja de herramientas | Conservar. |
| Velocidad | `_MoreFromArtistSheet` | Conservar. |
| Cola | `_QueueSheet` | Conservar. |
| Letras | `_toggleLyrics` y `ExpandedLyricsView` | Conservar. |
| Gestos de carátula | `ArtworkGestures` | No envolver ni reemplazar. |
| Temporizador | `_SleepMenu`, `_SleepBadge` | Conservar. |
| Audio A-B | `_ABLoopButton` | Conservar. |
| Salida de audio | `AudioOutputSheet` | Conservar. |
| Ecualizador | `EqualizerScreen` | Conservar. |
| Metadatos | `TrackPropertiesModal` | Conservar. |

No modificar `AudioEngineService`. No duplicar lógica de reproducción. No sustituir callbacks funcionales por botones decorativos.

---

## 8. Plan de implementación por unidades pequeñas

### Unidad 1 — Base visual Polaris Glass

- Objetivo: entregar una versión visual reconocible de Polaris Glass sin perder funcionalidad.
- Archivos a modificar: `lib/features/player/presentation/now_playing_screen.dart`.
- Archivos nuevos: ninguno en esta unidad.
- Cambios visuales esperados:
  - Fondo charcoal profundo con glows violeta de alfa moderado.
  - Carátula dominante con tamaño ajustado.
  - Información centrada.
  - Panel glass alrededor de progreso, transporte y fila inferior.
- Funcionalidades a preservar: todas las listadas en la sección 7.
- Riesgos:
  - Desbordamiento en contenedores pequeños.
  - Pruebas existentes esperan ausencia de `PolarisSurface`.
  - Cambio de tamaño de carátula puede afectar gestos.
- Validaciones:
  - Ejecutar `flutter test test/now_playing_layout_test.dart` después de actualizar expectativas.
  - Verificar manualmente en Android y Windows.
- Criterio de finalización: la pantalla muestra fondo ambiental, carátula dominante, información y panel glass; los controles siguen funcionando; no hay excepciones.

### Unidad 2 — Halo y estado sin carátula

- Objetivo: refinar el marco de carátula y el estado sin portada.
- Archivos a modificar: `now_playing_screen.dart` (`_SquareArtwork`, `_ArtworkImage`).
- Cambios visuales: halo más suave, sombra refinada, fallback con gradiente e icono.
- Funcionalidades a preservar: gestos, previews, formas de carátula.
- Riesgos: afectar formas no cuadradas.
- Validaciones: cambio entre carátulas, pista sin portada, movimiento reducido.
- Criterio de finalización: carátula se ve dominante y el fallback es claro.

### Unidad 3 — Adaptación por espacio disponible

- Objetivo: aplicar breakpoints por constraints.
- Archivos a modificar: `now_playing_screen.dart` (cálculo de `stageSize` y composición).
- Cambios visuales: tamaños de carátula por categoría, separación y padding.
- Funcionalidades a preservar: todos los controles.
- Riesgos: overflow en tamaños pequeños.
- Validaciones: tamaños 320x560, 390x844, 412x915, 600x900, 900x700, 1280x800.
- Criterio de finalización: no hay desbordamientos y los controles permanecen visibles.

### Unidad 4 — Tipografía e información musical

- Objetivo: mejorar jerarquía de título, artista y álbum.
- Archivos a modificar: `now_playing_screen.dart` (`_TrackInfo`, `_PlayerTopBar`).
- Cambios visuales: pesos, tamaños, espaciado y truncamiento.
- Funcionalidades a preservar: badge de origen, letras, minimizar.
- Riesgos: textos largos.
- Validaciones: títulos largos, artista largo, álbum largo.
- Criterio de finalización: legibilidad clara sin desbordes.

### Unidad 5 — Progreso y tiempos

- Objetivo: refinar la barra de progreso manteniendo precisión.
- Archivos a modificar: `now_playing_screen.dart` (`_CleanProgress`) o integrar `AudioProgressBar`.
- Cambios visuales: thumb visible al interactuar, hover en Windows, riel consistente.
- Funcionalidades a preservar: seek por toque/arrastre, tiempos.
- Riesgos: doble implementación de progreso.
- Validaciones: seek preciso, arrastre, hover.
- Criterio de finalización: progreso usable en móvil y escritorio.

### Unidad 6 — Controles y accesibilidad

- Objetivo: ajustar jerarquía y tamaño táctil de controles.
- Archivos a modificar: `now_playing_screen.dart` (`_TransportControls`, `_PlayerBottomRow`).
- Cambios visuales: tamaño mínimo de 48 dp cuando sea posible, separación clara.
- Funcionalidades a preservar: todas las acciones.
- Riesgos: layout en pantallas pequeñas.
- Validaciones: toque en Android, atajos en Windows.
- Criterio de finalización: controles accesibles y funcionales.

### Unidad 7 — Letras y cola sin regresiones

- Objetivo: mantener letras y cola operativas dentro del nuevo layout.
- Archivos a modificar: `now_playing_screen.dart`, `lyrics_panel.dart` solo si es necesario.
- Cambios visuales: letras como etapa principal, hojas sin cambios estructurales.
- Funcionalidades a preservar: letras sincronizadas, karaoke, cola.
- Riesgos: rendimiento de letras.
- Validaciones: letras sincronizadas, cola larga, reordenamiento.
- Criterio de finalización: sin bloqueos ni regresiones.

### Unidad 8 — Animaciones y estados especiales

- Objetivo: añadir transición suave de carátula y estados vacíos.
- Archivos a modificar: `now_playing_screen.dart`, consumo de `motion_config.dart`.
- Cambios visuales: crossfade de 250 ms, placeholder “Sin reproducción”, carga.
- Funcionalidades a preservar: movimiento reducido.
- Riesgos: rendimiento en Windows.
- Validaciones: movimiento reducido, cambio de pista.
- Criterio de finalización: animaciones suaves y estados visibles.

---

## 9. Validación

### 9.1 Pruebas que pueden automatizarse

- `flutter test test/now_playing_layout_test.dart`.
- Verificar que no hay excepciones con `tester.takeException()`.
- Verificar claves:
  - `ValueKey('player')`
  - `ValueKey('player-controls')`
  - `ValueKey('player-transport')`
  - `ValueKey('player-bottom-row')`
  - `ValueKey('player-more-from-artist')`
- Verificar que play/pausa, anterior y siguiente siguen presentes.
- Verificar que la cola y el favorito siguen en la fila inferior.

### 9.2 Verificaciones visuales que requieren ejecutar la app

- Fondo charcoal y glows violeta.
- Panel glass visible.
- Carátula dominante.
- Jerarquía de texto.
- Ausencia de desbordamientos en tamaños pequeños.
- Gestos de carátula.
- Rendimiento en Windows.

No afirmar que algo fue probado si solo se ha inspeccionado código.

---

## 10. Restricciones

- Solo lectura y documentación.
- No modificar archivos Dart.
- No modificar configuración.
- No añadir dependencias.
- No ejecutar builds.
- No realizar commits ni push.
- No modificar DESIGN-02 ni DESIGN-03.
- No iniciar la implementación.
- No realizar otra auditoría general.

---

## 11. Orden recomendado de implementación

1. Unidad 1 — Base visual Polaris Glass.
2. Unidad 2 — Halo y estado sin carátula.
3. Unidad 3 — Adaptación por espacio disponible.
4. Unidad 4 — Tipografía e información musical.
5. Unidad 5 — Progreso y tiempos.
6. Unidad 6 — Controles y accesibilidad.
7. Unidad 7 — Letras y cola sin regresiones.
8. Unidad 8 — Animaciones y estados especiales.

---

## 12. Primera unidad exacta que debe ejecutarse

**Unidad 1 — Base visual Polaris Glass.**

### Archivos implicados

- `lib/features/player/presentation/now_playing_screen.dart` (único archivo a modificar).
- Lectura de soporte, sin modificar:
  - `lib/core/theme/app_theme_config.dart`
  - `lib/core/theme/theme_tokens.dart`
  - `lib/core/theme/compact_style_config.dart`
  - `lib/shared/widgets/polaris_surface.dart`
  - `lib/core/providers/theme_provider.dart`
  - `lib/core/providers/compact_style_provider.dart`

### Cambios exactos sugeridos para la primera unidad

1. En `_DynamicBackdrop`:
   - Reducir saturación de los glows.
   - Usar alfa moderado para los brillos violeta.
   - Mantener el gradiente y la viñeta.

2. En `_NowPlayingScreenState.build`:
   - Ajustar `stageSize` para que la carátula sea dominante:
     ```text
     stageSize = clamp(
       min(maxWidth * 0.62, maxHeight * 0.48),
       200,
       380,
     )
     ```
   - Mantener la composición de una columna.
   - Envolver `controls` en `_GlassControlSurface` o `PolarisSurface`.

3. Añadir `_GlassControlSurface` en el mismo archivo:
   - Usar `PolarisSurface`.
   - Padding de 16 dp.
   - Radio desde `playerStyle.cornerRadius` o `context.tokens.panelRadius`.
   - Glow si `playerStyle.glow` es verdadero.

4. Conservar todas las claves existentes.

5. No modificar callbacks.

### Riesgos principales

- Las pruebas actuales esperan que no haya `PolarisSurface` dentro del reproductor.
- El panel glass puede aumentar la altura y causar overflow en contenedores de 420x520.
- El cambio de tamaño de carátula puede afectar previews de gestos.

### Criterios de aceptación

- La pantalla carga sin excepciones.
- El fondo es charcoal profundo con iluminación violeta moderada.
- La carátula es visualmente dominante.
- La información se mantiene centrada y legible.
- Existe una superficie glass alrededor de los controles.
- Play/pausa, anterior, siguiente, progreso, cola y favorito funcionan.
- Los gestos de carátula siguen activos.
- No se modificó `AudioEngineService` ni `PlayerController`.