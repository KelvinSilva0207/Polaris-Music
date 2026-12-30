# POLARIS MUSIC — VISUAL-03C
## Auditoría comparativa: Studio Preview vs Now Playing real

Fecha: 2026-12-26  
Alcance: investigación técnica y visual. No se modificó código de producción ni pruebas.  
Método: lectura directa del código actual, cálculo con las fórmulas reales del layout y revisión de las pruebas existentes. No se ejecutó la app en dispositivo ni en ventana real; las medidas son calculadas a partir de las restricciones del código.

---

## 1. Estado Git inicial y final

### Estado inicial (antes de crear este informe)

- Rama: `main`
- HEAD: `f4e59d968c64b0c853b691066c76919f154a9cd2`
- Últimos commits:
  - `f4e59d9 ci(studio): instalar headers nativos de Linux antes de ejecutar pruebas`
  - `b79b832 feat(release):Polaris Music 1.4.0+21`
  - `6024f72 chore(release): v1.3.1+20`
- Archivos modificados (`M`):
  - `lib/app/app_shell.dart`
  - `lib/features/library/presentation/library_layout.dart`
  - `lib/features/settings/presentation/settings_screen.dart`
  - `lib/features/studio/presentation/studio_preview.dart`
  - `lib/features/studio/presentation/studio_screen.dart`
  - `test/now_playing_layout_test.dart`
- Archivos sin seguimiento (`??`):
  - `VISUAL_AUDIT_REVIEW.md`
  - `_temp_start.dart`
  - `lib/core/studio/_tmp_head.dart`
  - `test/studio_preview_fidelity_test.dart`
  - `test/studio_preview_geometry_test.dart`
  - `test/visual_02b_navigation_layout_test.dart`
  - `test/visual_03a_studio_dropdowns_test.dart`
  - `update_service_original.dart`

### Estado final (después de crear este informe)

Igual que el estado inicial, más un único archivo nuevo sin seguimiento:

- `?? VISUAL-03C_COMPARATIVE_AUDIT.md`

No se modificó ningún archivo existente. No se hizo commit, push, reset ni clean. Los cambios previos de VISUAL-03B.1 y VISUAL-03B.2 quedan intactos.

---

## 2. Archivos y widgets inspeccionados

### Preview de Studio

- `lib/features/studio/presentation/studio_preview.dart`
  - `StudioPreview` (parámetros, `designSizeFor`, marco, scroll)
  - `_PreviewScrollBehavior`
  - `_PreviewFrame` / `_PreviewFrameState` (`_layoutContent`, `_buildGroup`, `_component`)
  - `_artwork`, `_title`, `_artist`, `_metadata`, `_origin`, `_lyrics`, `_progress`, `_transport`, `_playPause`, `_secondaryAction`, `_volume`, `_secondaryInfo`
  - `_PreviewVolumePainter`
- `lib/features/studio/presentation/studio_screen.dart`
  - `StudioScreen` / `_StudioScreenState` (`_draft`, `_setDraft`, layout de dos columnas a partir de 1180, construcción de `StudioPreview`)
- `lib/features/studio/presentation/studio_layout_editor.dart`
  - `StudioLayoutEditor` (edición de eje, alineación, espaciado y grupos)
- `lib/shared/widgets/polaris_surface.dart`
  - `PolarisSurface` (padding 14 usado por el preview)

### Personalización y resolución

- `lib/core/studio/now_playing_component_catalog.dart` (`NowPlayingComponentCatalog`, 16 componentes y límites)
- `lib/core/studio/now_playing_component_ids.dart` (`NowPlayingComponentId`, esenciales)
- `lib/core/studio/now_playing_layout.dart` (`NowPlayingLayoutConfig`, `NowPlayingLayoutGroupConfig`, `NowPlayingLayoutResolver`, `ResolvedNowPlayingLayout`, `ResolvedNowPlayingLayoutGroup`, `StudioLayoutAxis`, `StudioLayoutAlignment`)
- `lib/core/studio/now_playing_studio_resolver.dart` (`NowPlayingStudioResolver`, `resolveLayout`, `resolveArtworkRadius`, `resolveArtworkShadows`, `resolvePlayPauseDiameter`, `resolveColorWithOpacity`, `clampOpacity`)
- `lib/core/studio/studio_component_config.dart` (`StudioComponentConfig`, `StudioComponentScopeConfig`)
- `lib/core/studio/studio_platform.dart` (`StudioPlatform`)
- `lib/core/studio/studio_personalization.dart` / `studio_personalization_service.dart` (perfiles por plataforma)
- `lib/core/providers/app_providers.dart` (`studioCurrentPlatformProvider`, `studioPersonalizationProvider`, `nowPlayingStudioResolverProvider`)

### Now Playing real y widgets auxiliares

- `lib/features/player/presentation/now_playing_screen.dart`
  - `_PlayerLayout.fromConstraints`
  - `_PlayerType.of`
  - `_NowPlayingScreenState.build` (rama `studio.hasLayoutOverrides`)
  - `_PlayerColumn`
  - `_StudioLayout`, `_StudioGroup`, `_StudioFlex`, `_StudioTextSlot`
  - `_GlassControlSurface`
  - `_PlayerFavorite`, `_PlayerBottomRow`, `_MoreFromArtist`
  - `_PlayerTopBar`
  - `_buildStudioOriginBadge`, `_buildStudioVolumeSlot`, `_studioTextStyle`
  - `_TrackInfo`, `_LyricsPeek`, `_TrackOriginBadge`
  - `_ProgressSection`, `_CleanProgress`
  - `_TransportControls`, `_PlayPauseButton`
  - `_VolumeRow`
  - `_ABLoopButton`, `_SpeedMenu`, `_SleepMenu`
  - `_ArtworkStage`, `_PlayerStage`, `_ArtworkImage`, `_ArtworkPlaceholder`, `_SquareArtwork`, `_VinylArtwork`, `_VinylWaveArtwork`, `_Card3DArtwork`
  - `_DynamicBackdrop`
- `lib/shared/widgets/audio_progress_bar.dart` (`VolumeSlider`, `_VolumeSegmentsPainter`)
- `lib/shared/widgets/tactile_icon_button.dart` (`TactileIconButton`, `_EchoPainter`)
- `lib/features/player/presentation/animated_favorite_button.dart` (`AnimatedFavoriteButton`, `_FavoriteBurstPainter`)
- `lib/app/app_shell.dart` (`CompactThemeScope(surface: CompactSurface.player)`, `WindowTitleBar`, `SafeArea`, top bar)
- `lib/shared/widgets/window_title_bar.dart` (`WindowTitleBar`, alto 38 normal / 34 compacto)
- `lib/core/theme/compact_theme_scope.dart` (`CompactThemeScope`)
- `lib/core/theme/app_theme_config.dart` (`AppThemeConfig.defaults = polarisVioletGlass`, `artworkRadius: 32`, `progressColor`, `volumeColor`, `artworkShape`, `progressBarType`)
- `lib/core/theme/typography_theme.dart` (`buildPolarisTextTheme`)
- `lib/core/theme/theme_tokens.dart` (`PolarisTokens`)
- `lib/core/utils/formatters.dart` (`Formatters.duration`)

### Pruebas revisadas

- `test/studio_preview_geometry_test.dart` (36 casos)
- `test/studio_preview_fidelity_test.dart` (14 casos)
- `test/now_playing_layout_test.dart`
- `test/studio_layout_engine_test.dart`
- `test/studio_navigation_test.dart`
- `test/studio_stabilization_test.dart`
- `test/visual_03a_studio_dropdowns_test.dart`
- `test/support/fake_settings_service.dart`

---

## 3. Arquitectura de ambas implementaciones

### 3.1 Studio Preview

Flujo actual:

1. `StudioScreen` mantiene un borrador en memoria (`_draft`) y lo actualiza con `_setDraft` / `setState`.
2. `StudioScreen.build` crea `StudioPreview(scope: draft, platform: platform)`.
3. `StudioPreview.build`:
   - Crea `NowPlayingStudioResolver(scope)`.
   - Calcula `designSize = StudioPreview.designSizeFor(platform)`: Windows `1280×720`, Android `393×852` (`studio_preview.dart` L51-53).
   - Resuelve el layout con ese tamaño fijo, no con el tamaño real de la ventana ni del marco (`resolveLayout` L141-145).
   - Calcula el marco visual con `maxWidth = 760` / `384`, `aspect = 16/9` / `9/16`, rampa de ancho para Windows entre 800 y 1180 y tope de alto `viewport.height − kToolbarHeight − 24` (L54-144).
4. `_PreviewFrameState.build` dibuja un marco propio (degradado, borde, `ClipRRect`) con scroll interno (`Scrollbar` + `SingleChildScrollView`) y un `ConstrainedBox(minHeight: maxHeight del marco)` (L243-267).
5. `_layoutContent` reproduce la semántica de `_StudioFlex`: `Wrap` si el eje es horizontal, `Column` si es vertical, con los mismos mapeos de alineación (L281-308).
6. `_buildGroup` repite la misma estructura para cada grupo (`studio-preview-group-<id>`, L310-350).
7. `_component` construye cada componente con widgets propios del preview: no reutiliza `_PlayPauseButton`, `_CleanProgress`, `VolumeSlider`, `_PlayerFavorite`, `TactileIconButton`, `_MoreFromArtist`, `_LyricsPeek`, `_TrackOriginBadge` ni `_StudioTextSlot` del reproductor real (L352-426).
8. El preview es inerte: no observa el estado del reproductor, no lee `themeConfigProvider` ni `CompactStyleConfig`, y no está dentro de `CompactThemeScope(surface: CompactSurface.player)`.

Consecuencia arquitectónica importante:

- El preview **siempre** entra por la ruta de layout resuelto (`layout.groups` + `_layoutContent`).
- En Now Playing real esa ruta solo se usa si `studio.hasLayoutOverrides` es verdadero.

### 3.2 Now Playing real

Flujo actual:

1. `AppShell` monta `NowPlayingScreen` dentro de `CompactThemeScope(surface: CompactSurface.player)` (`app_shell.dart` L81-87). Ese scope sobrescribe acento, fondo, radio, tipografía/familia, tarjeta y opacidad del jugador.
2. En Windows, el contenido pasa por `WindowTitleBar` (alto 38) y luego `NowPlayingScreen`. En Android, `SafeArea(top: true)` y `padding: bottom = viewPadding.bottom` (`app_shell.dart` L300-316).
3. `NowPlayingScreen.build` obtiene el track, `playing`, `config` de tema, `playerStyle` de superficie compacta y `studio` resolver.
4. `LayoutBuilder` calcula `_PlayerLayout.fromConstraints(constraints)` con el tamaño real disponible.
5. Resuelve el layout Studio con `width/height = constraints reales` y `textScale = MediaQuery.textScalerOf(context).scale(1)` (`now_playing_screen.dart` L444-460).
6. Calcula `stageSize = (layout.artworkSize * studio.artworkScale).clamp(120, 420)` (L457-460).
7. Estructura general:
   - `Column`: `topBar` (alto 58: padding 10 + 48) + `Expanded`.
   - Si `showLyrics` está activo, cambia la composición (letras).
   - Si no, `Center` + `SingleChildScrollView` con padding real y `ConstrainedBox(maxWidth: layout.contentWidth)`.
8. Ramificación clave (`now_playing_screen.dart` L546-597):
   - **Sin overrides de layout** (`!studio.hasLayoutOverrides`): `Column` clásica:
     - `stage` (carátula)
     - `SizedBox(layout.stageGap)`
     - `_TrackInfo` (título, artista, metadatos, origen; espaciados internos 6/6/8)
     - `SizedBox(layout.infoGap)`
     - `_LyricsPeek` opcional
     - `SizedBox(layout.lyricsGap o infoGap)`
     - `_PlayerColumn` → `_GlassControlSurface` (panel con blur/radio/sombra) con:
       - `_ProgressSection` → `_CleanProgress`
       - `_TransportControls` en `Row` `spaceEvenly` (aleatorio, anterior, play/pausa, siguiente, repetir)
       - `_PlayerBottomRow` en `Row` `spaceBetween` (cola a la izquierda, favorito a la derecha)
     - `_MoreFromArtist` debajo
     - **Volumen no aparece en la pantalla principal**; solo existe dentro de la hoja `_MoreFromArtistSheet` (`now_playing_screen.dart` L1543).
   - **Con overrides de layout** (`studio.hasLayoutOverrides`): `_StudioLayout`:
     - Construye `slots` reales por componente (`studio-slot-<id>`).
     - Inserta cada slot en los grupos resueltos.
     - Usa `_StudioGroup` + `_StudioFlex` (`Wrap` o `Column`).
     - Incluye volumen inline (`_buildStudioVolumeSlot`) y `_MoreFromArtist` como slot.
     - No usa `_GlassControlSurface`.
9. Los controles reales observan el estado del reproductor: `playing`, `buffering`, `shuffle`, `repeat`, `isFavorite`, volumen real, posición/duración real, cola, etc.

Conclusión de arquitectura:

- Studio Preview reproduce la estructura del **camino con overrides** (`_StudioLayout`), no la composición por defecto (`!hasLayoutOverrides`).
- El preview no comparte widgets con Now Playing real: comparte el resolver y el catálogo, pero duplica estilos y construye controles propios.

---

## 4. Matriz comparativa de propiedades

Leyenda de clasificación:

- **E** = equivalencia funcional
- **D** = diferencia de representación
- **A** = ausencia en el preview (limitación)
- **P0/P1/P2/P3** = severidad del hallazgo asociado

| Propiedad | Resolver / catálogo | Studio Preview | Now Playing real | Resultado |
|---|---|---|---|---|
| Eje global (vertical/horizontal) | `NowPlayingLayoutResolver._resolveUnsafe`: horizontal solo si `config.axis == horizontal && !compact && width >= 720 && height >= 480`. `now_playing_layout.dart` ~L488-510 | `_layoutContent` usa `Wrap` si `layout.axis == horizontal`, `Column` si vertical. Resuelve con tamaño fijo (`designSizeFor`): Windows 1280×720, Android 393×852 (`studio_preview.dart` L51-53, L141-145, L281-308) | Resuelve con constraints reales (`now_playing_screen.dart` L446-456) y solo aplica layout con overrides (`hasLayoutOverrides`, L546). Sin overrides usa siempre `Column` clásica | **D (P1)**: el preview puede mostrar eje horizontal cuando la ventana real es compacta (p. ej. Windows 800×420 / 800×600) y no puede reflejar el cambio de rama sin overrides |
| Eje por grupo | `group.axis == horizontal && !compact && width >= 720` en `_resolveUnsafe` | `_buildGroup` usa `Wrap`/`Column` según `group.axis` (L310-350) | `_StudioGroup` → `_StudioFlex` usa `group.axis` (`now_playing_screen.dart` L1049-1065, L1100-1146). Solo en rama con overrides | **D (P1)** cuando la rama real es clásica; **E** estructural en rama con overrides |
| Alineación horizontal | `horizontalAlignment` llega sin degradar a `ResolvedNowPlayingLayout` | `_main`/`_wrapMain`/`_cross`/`_wrapCross` replican mapeos de `_StudioFlex` | `_StudioFlex._main/_cross/_wrapMain/_wrapCross` idénticos (`now_playing_screen.dart` L1084-1130) | **E** en estructura; **D** en medición real por eje resuelto con distinto tamaño/compacto |
| Alineación vertical | `verticalAlignment` llega sin degradar | `ConstrainedBox(minHeight: alto del marco)` + `Column` con `mainAxisAlignment` (`studio_preview.dart` L243-267, L301-306) | `_StudioLayout` calcula `minHeight` (L1017-1020) pero `_StudioFlex` **no lo aplica como restricción**; solo elige `MainAxisSize.max` si `minHeight > 0` (L1141-1146). Además está dentro de `SingleChildScrollView`, con alto ilimitado | **D (P1)**: el preview sí alinea verticalmente; el reproductor real no puede hacerlo en la rama con overrides. El preview no reproduce el comportamiento real |
| Orden de grupos y componentes | `NowPlayingLayoutConfig.sanitized`: orden y asignación por grupos; `resolve` filtra visibilidad y conserva orden | `_layoutContent` recorre `layout.groups`; `_buildGroup` recorre `group.componentIds` | `_StudioLayout` construye `slots` y itera `resolved.groups` (`now_playing_screen.dart` L1021-1044). Sin overrides, orden fijo clásico | **E** en rama con overrides; **D (P0)** en perfil por defecto (ver hallazgo P0-1) |
| Espaciado global | `spacing = baseSpacing(compact ? 4 : 8) * spacingScale` con topes | `spacing: _gap(layout.spacing)` en raíz y grupos (`studio_preview.dart` L288, L317) | En rama con overrides: `_StudioFlex(spacing: resolved.spacing)`. Sin overrides: `stageGap` 12/18/24, `infoGap` 4/6/10, `lyricsGap` 10/14/18, gaps internos de `_TrackInfo`, `_PlayerColumn` 6/8 y 2/4 | **E** con overrides; **D (P0)** en perfil por defecto: el preview usa 8 px entre todo, el real usa los gaps clásicos |
| Espaciado por grupo | `group.spacingScale` multiplicado por `spacing` y acotado | `_buildGroup` usa `group.spacing` (L317) | `_StudioGroup` usa `group.spacing` (L1056-1064) | **E** en estructura; **D** si cambia `compact` por tamaño real |
| Visibilidad de componentes | `_visible()` impide ocultar esenciales; `resolveLayout` arma `hiddenIds` y excluye del layout | `layout.groups` ya viene filtrado; `_component` no vuelve a comprobar visibilidad (`studio_preview.dart` L352-426) | Sin overrides: comprueba `metadataVisible`, `originBadgeVisible`, `lyricsPeekVisible`, `shuffleVisible`, `repeatVisible`, `queueButtonVisible`, `favoriteButtonVisible`, `secondaryInfoVisible` en cada bloque. Con overrides: slots condicionales (`now_playing_screen.dart` L794-1005) | **E** para ocultar opcionales; **D (P0)** para volumen en perfil por defecto: el preview lo muestra siempre que esté visible; el real no lo muestra en pantalla principal sin overrides |
| Escala de carátula | `artwork.scale` 0.7–1.2 | `configuredSide = (wide ? 132 : 188) * scale`; luego `min(configuredSide, contentWidth)` (`studio_preview.dart` L428-453) | `stageSize = (layout.artworkSize * studio.artworkScale).clamp(120, 420)`; `layout.artworkSize` se calcula con ancho/alto reales y presupuesto de altura (`now_playing_screen.dart` L457-460, `_PlayerLayout.fromConstraints` L85-122) | **D (P1)**: base y límites son distintos; el tamaño relativo cambia con la ventana real |
| Radio de carátula | `resolveArtworkRadius(base, cornerRadiusScale)` (escala 0.5–1.5) | Base fija **18** (`studio_preview.dart` L434-437) | Base `config.artworkRadius`; por defecto `AppThemeConfig.defaults = polarisVioletGlass` usa **32** (`app_theme_config.dart` L540). Además `_SquareArtwork` usa padding 5 y radio interior `radius - 5` | **D (P2)**: con escala 1 el preview dibuja radio 18 y el real 32 (tema por defecto) |
| Sombra de carátula | `resolveArtworkShadows(base, enabled, intensity)` | Sombra base única: accent 0.22, blur 16, offset (0,6) (`studio_preview.dart` L438-447) | Dos sombras base en `_SquareArtwork`: accent 0.28 blur 40 spread 2 + `shadowColor` 0.45 blur 28 offset (0,18) (`now_playing_screen.dart` L4007-4025) | **D (P2)**: misma regla de habilitar/intensidad, distinta sombra base y distinto efecto visual |
| Opacidad de carátula | `artwork.opacity` 0.5–1.0 | `Opacity(opacity.clamp(0.5, 1.0))` (L448-450) | `_maybeOpacity(studio.artworkOpacity, ...)` en `_PlayerStage` (`now_playing_screen.dart` L3787-3790) | **E** dentro de límites del catálogo |
| Forma / animación de carátula | `animationEnabled`; el tema decide `ArtworkShape` | Siempre cuadrado con degradado y círculos; `animationEnabled` no se lee (`studio_preview.dart` L428-480) | `config.artworkShape`: `squareRounded`, `circle`, `circleVinyl`, `vinylWave`, `card3D`; `animationEnabled` se aplica al vinilo (`now_playing_screen.dart` L3625-3665) | **D (P1/P2)**: el preview ignora la forma del tema; animación es limitación aceptable si la forma es estática (ver P3) |
| Escala/opacidad/alineación/líneas/color de título | `titleScale`, `titleOpacity`, `titleAlign`, `titleMaxLines`, `titleColor` | `_title`: `headlineSmall`, `letterSpacing -0.3`, `height 1.12`, peso `tokens.typography?.headline`, sin `maxWidth` (L546-568) | Con overrides: `_StudioTextSlot` con `_PlayerType.of(context, narrow: resolved.compact)` → `titleLarge` si compacto, `headlineSmall` si no; `letterSpacing -0.3`, `height 1.12`; `maxWidth` 280/520 (`now_playing_screen.dart` L782-797, L1152-1187). Sin overrides: `_TrackInfo` con `narrow`/`wide` reales → `titleLarge`, `headlineSmall` o `headlineMedium` (`_PlayerType.of`, L206-214) | **D (P2)**: el preview no adapta el rol tipográfico al ancho/compacto real (en Windows ancho el real usa `headlineMedium`, `letterSpacing -0.5`; en Android 320/360 el real usa `titleLarge`) |
| Escala/opacidad/alineación/líneas/color de artista | `artistScale`, `artistOpacity`, `artistAlign`, `artistMaxLines`, `artistColor` | `_artist`: `titleMedium`, peso metadata, `height 1.3`, `letterSpacing 0.1`; opacidad vía `resolveColorWithOpacity` (L570-594) | Con overrides: `_StudioTextSlot` con `type.artist` y color `resolveColorWithOpacity` (`now_playing_screen.dart` L813-829). Sin overrides: `_TrackInfo` equivalente y oculta si `artist.isEmpty` | **E** en valores; **D** en rol si cambia el tamaño real resuelto (el preview siempre usa `titleMedium`) |
| Metadatos | `metadataScale`, `metadataOpacity`, `metadataAlign`, `metadataVisible` | Texto fijo `FLAC · 24-bit · 96 kHz`, `labelMedium`, peso metadata, `height 1.2`, `letterSpacing 0.15`, color `inkAlpha(opacity)` (L596-616) | Texto real `_technicalLabelFor(track)` (formato/kbps/kHz) o vacío; `_StudioTextSlot`/`_TrackInfo` con `type.meta` (L1778-1790, L830-845, L1924-1935) | **E** en estilo; **A** en datos reales (limitación de muestra) (P3) |
| Insignia de origen | `originBadgeVisible`, `originBadgeScale`, `originBadgeOpacity` | Siempre `cloud_done_rounded` + `Descargada`, color `inkAlpha(0.64)`, fondo `ink 0.06`, borde 0.25, padding 8/3, radio 20; escala 0.8–1.2, opacidad 0.4–1.0 (`studio_preview.dart` L618-660) | `_TrackOriginBadge`: `Local` (`offline_pin_rounded`), `Descargada` (`cloud_done_rounded`), `Streaming` (`cloud_queue_rounded`, color acento y fondo acento 0.14); mismo padding/radio/tipografía; `_buildStudioOriginBadge` aplica opacidad y escala (`now_playing_screen.dart` L1811-1822, L1977-2015) | **E** para el estado `Descargada`; **A** para `Local`/`Streaming` (P3, datos de muestra) |
| Acceso a letras | `lyricsPeekVisible`, `lyricsPeekOpacity` | `_lyrics`: `ConstrainedBox(minHeight: 40)`, icono 17, separación 8, texto `labelLarge` peso lyrics, `height 1.2`, `letterSpacing 0.1` (L662-694) | `_LyricsPeek`: `TextButton.icon` con padding horizontal 12/vertical 4, `minimumSize(0, 32)`, icono 17, label `type.action` (`labelLarge`, peso lyrics, `height 1.2`, `letterSpacing 0.1`), color `inkAlpha(0.72)` (`now_playing_screen.dart` L1953-1975); con overrides envuelto en `minHeight: 40` | **D (P3/P2)**: misma lectura visual, distinto padding/área táctil (TextButton vs Row) y ancho efectivo |
| Progreso: escala/opacidad/color | `progressScale`, `progressOpacity`, `progressAccentColor` | `Transform.scale` + `Opacity`; color `progressAccentColor ?? context.accent` (`studio_preview.dart` L696-840) | `_ProgressSection`: `Transform.scale` + `Opacity`; `effectiveAccent = progressAccentColor ?? accent` (L2017-2047). El `accent` real difiere según rama: sin overrides `config.usesDynamicPalette ? accent : config.progressColor` (L663-665), con overrides `accent` del jugador | **D (P1)** si el tema personaliza `progressColor` o el jugador tiene acento propio (`CompactThemeScope`): el preview usa el acento global de Studio |
| Progreso: riel, pulgar y tiempos | `progressShowTimes` | Riel 24/5, pulgar fijo 10, fracción fija **0.36**, textos fijos `2:34` y `7:12`, sin buffering ni gestos (`studio_preview.dart` L706-840) | `_CleanProgress`: riel 24/5, pulgar 10→12 en hover/drag, fracción real posición/duración, `Formatters.duration` → `02:34` / `07:12`, `--:--` sin duración, estado buffering con `LinearProgressIndicator`, `Semantics(slider)` y gestos de seek (`now_playing_screen.dart` L2050-2338) | **D (P2)**: formato de tiempo sin ceros iniciales y estado sin duración ausente. Fracción fija, buffering y seek son **A (P3)** de vista previa; el buffering sí cambia el icono play/pausa real |
| Transporte anterior/siguiente | `sizeScale` 0.8–1.4, `opacity` 0.5–1.0 | `Icon` desnudo con `Opacity`, tamaño `(32 * scale).clamp(24, 40)` (`studio_preview.dart` L843-883) | Con overrides: `TactileIconButton` (IconButton dentro de `Stack` con eco y escala) con el mismo icono/tamaño/opacidad (`now_playing_screen.dart` L878-935). Sin overrides: `_TransportControls` con los mismos tamaños (`now_playing_screen.dart` L2403-2450) | **E** en icono y valores; **D (P2)** en caja/área táctil: `IconButton` real ocupa como mínimo 48×48 con padding; el `Icon` del preview ocupa solo el glifo, lo que cambia el espacio entre controles en `Wrap`/`Column` |
| Play/Pausa | `sizeScale` 0.8–1.4, `emphasis` 0.5–1.0; `resolvePlayPauseDiameter` | `_playPause`: base `layout.compact ? 48 : 68` resuelto con tamaño fijo; halo `diameter+10` accent 0.20; disco degradado, sombra accent 0.40 blur 22 spread 2 offset (0,6); icono `diameter * 0.56`; opacidad = énfasis; icono según `playing` (`studio_preview.dart` L885-946) | Con overrides: `_PlayPauseButton` con base `resolved.compact ? 48 : 68` y los mismos tamaño/halo/degrado/sombra/icono (`now_playing_screen.dart` L936-950, L2496-2588). Sin overrides: `_TransportControls` calcula base dinámica `min(68, max(44, available - 48*4 - 14))` (L2370-2376) | **E** en rama con overrides cuando `compact` coincide; **D (P1)** en el resto: p. ej. Android 320 real usa base 62 (sin overrides) o 48 (con overrides) y el preview usa 68; además el preview no muestra buffering ni estado deshabilitado |
| Aleatorio | `shuffleVisible`, `shuffleSizeScale`, `shuffleOpacity` | Icono `shuffle_rounded`, tamaño `(24 * scale).clamp(18, 32)`, color `inkAlpha(0.54)` siempre inactivo (`studio_preview.dart` L843-883) | Icono y tamaño equivalentes; color `shuffle ? accent : inkAlpha(0.54)`; `TactileIconButton`; tooltip y estado real (`now_playing_screen.dart` L954-967, L2389-2402) | **E** en estado inactivo; **A (P3)** estado activo/tooltip |
| Repetir | `repeatVisible`, `repeatSizeScale`, `repeatOpacity` | Icono `repeat_rounded` siempre, tamaño `(24 * scale).clamp(18, 32)`, color `inkAlpha(0.54)` (`studio_preview.dart` L843-883) | `repeat == RepeatMode.one ? repeat_one_rounded : repeat_rounded`; color acento si no está desactivado; tooltip por modo (`now_playing_screen.dart` L968-983, L2431-2448) | **E** en estado desactivado; **A (P3)** estados `all`/`one` e icono `repeat_one` |
| Cola | `queueButtonVisible`, `queueButtonOpacity` | `Opacity` + `SizedBox(40×40)` + `Icon(queue_music_rounded, size 20, inkAlpha 0.68)` (`studio_preview.dart` L948-964) | Con overrides: `Opacity` + `IconButton` mínimo 40×40, icono 20, color `inkAlpha(0.68)` (sin `shrinkWrap` en ese slot; L985-997). Sin overrides: `_PlayerBottomRow` con `minimumSize 40`, `tapTargetSize.shrinkWrap`, tooltip `Cola (n)` (`now_playing_screen.dart` L1319-1336) | **E** visual básica; **D (P2)** área táctil/tooltip y posición en fila (`spaceBetween` vs columna del grupo `actions`) |
| Favorito | `favoriteButtonVisible`, `favoriteButtonOpacity` | `Opacity` + `SizedBox(40×40)` + `Icon(favorite_border_rounded, 26, inkAlpha 0.54)` (`studio_preview.dart` L966-982) | `_PlayerFavorite` → `AnimatedFavoriteButton`: `IconButton(iconSize: 26)`, icono `favorite_rounded` / `favorite_border_rounded`, color acento si es favorito, `inkAlpha(0.54)` si no, `inkAlpha(0.24)` deshabilitado; latido/partículas al añadir; tooltip (`animated_favorite_button.dart` L90-140, `now_playing_screen.dart` L1266-1298) | **E** en estado no favorito; **A (P3)** favorito activo y animación; **D (P2)** caja/tamaño efectivo (SizedBox 40 vs IconButton) |
| Volumen | `volumeVisible`, `volumeScale` 0.8–1.2, `volumeOpacity` 0.4–1.0 | `_volume`: fila propia con círculo 31×31 (icono 17), riel de 28 segmentos con `_PreviewVolumePainter` y 65 % fijo, texto 65 %; `ConstrainedBox(minHeight: 40)`, escala 0.8–1.2, opacidad 0.4–1.0 (`studio_preview.dart` L988-1051, L1093-1135) | Con overrides: `_buildStudioVolumeSlot` → `_VolumeRow` → `VolumeSlider` real: círculo 31 (padding 7 + icono 17), 28 segmentos con `_VolumeSegmentsPainter`, porcentaje real, estados mute/hover/rueda; además `_VolumeRow` añade `_SpeedMenu`, `_ABLoopButton` y `_SleepMenu` y apila en ancho < 300 (`now_playing_screen.dart` L2617-2673, `audio_progress_bar.dart` L377-636). Sin overrides: volumen solo en la hoja `_MoreFromArtistSheet` (`now_playing_screen.dart` L1543) | **D (P1/P0 en perfil por defecto)**: pintor y medidas base equivalentes, pero el real añade 3 controles que el preview no dibuja; en perfil por defecto el real ni siquiera muestra volumen en la pantalla principal |
| Información secundaria | `secondaryInfoVisible`, `secondaryInfoOpacity` | `ConstrainedBox(minHeight: 36)`, `Row` centrada, icono 18 accent 0.72, separación 8, texto fijo `Más del artista` (`studio_preview.dart` L1053-1090) | `_MoreFromArtist`: `GestureDetector` + `TextButton.icon` con `minimumSize(160×36)`, padding horizontal 12, icono 18 accent 0.72, texto `type.meta` color `inkAlpha(0.62)`; etiqueta `Más del artista` o `Más del reproductor` si el artista está vacío (`now_playing_screen.dart` L1366-1408) | **E** en icono/estilo; **D (P3)** en ancho mínimo, padding y etiqueta condicional |
| Tipografía global del reproductor | `Theme.of(context)` + `CompactThemeScope(player)` + tokens | Usa `Theme.of(context)` del árbol de Studio (`headlineSmall`, `titleMedium`, `labelMedium`, `labelSmall`, `labelLarge`) y `tokens.typography` | Está dentro de `CompactThemeScope(surface: CompactSurface.player)`, que cambia acento, fondo, radio, tipografía/familia y pesos (`compact_theme_scope.dart` L28-64); además `_PlayerType.of` adapta roles por `narrow`/`wide` | **D (P1)**: si el usuario personaliza la superficie del reproductor o usa tipografía propia del reproductor, el preview no lo refleja |
| Color/acento y superficies | Tema global + `CompactStyleConfig.player` + `AppThemeConfig` | Usa `context.accent`, `context.tokens.secondary`, `context.inkAlpha`, `context.tokens.panelOverlay` del tema global de Studio; marco propio con degradado y borde (`studio_preview.dart` L214-440) | Usa `playerStyle.accent ?? (dynamic ? coverAccent : config.accent)`, `config.progressColor`/`volumeColor`, `CompactThemeScope`, `_DynamicBackdrop` y `_GlassControlSurface` (blur, radio, sombra) | **D (P1/P2)**: el acento, fondo, radio y superficie del jugador real no se reproducen |
| Estados de la pista (datos) | No forman parte del resolver salvo visibilidad/estilo | Título/artista de muestra (`StudioPreview` admite `sampleTitle`/`sampleArtist`); metadatos, origen, tiempos, volumen y 65 % fijos (`studio_preview.dart` L31-42, L596-840, L988-1051) | Datos reales de `Track`, `PlayerUiState`, cola, favorito, repetición, buffering, error, sleep | **A (P3)** limitación propia de una vista previa; el preview no permite simular más estados que `playing` |
| Interactividad | — | Sin gestos de control; solo scroll; controles sin `onTap` (`studio_preview.dart` L946, L948-982, L988-1051) | Seek, play/pausa, anterior/siguiente, aleatorio, repetir, cola, favorito, volumen, herramientas, gestos de carátula, letras | **A (P3)** aceptable por definición de vista previa; `playing` existe pero `StudioScreen` no lo expone |

---

## 5. Matriz comparativa de dimensiones

### Supuestos de cálculo

- **Studio Preview**: se calcula dentro de `StudioScreen` real.
  - ListView con padding horizontal 20 (`studio_screen.dart` L323).
  - `PolarisSurface` del preview con padding 14 (`studio_preview.dart` L66).
  - En ancho < 1180: una columna → ancho disponible del marco = `viewport.width − 40 − 28`.
  - En ancho ≥ 1180: dos columnas, preview flex 5/12 con separación 16 → ancho interior = `(viewport.width − 40 − 16) * 5/12 − 28`.
  - En Windows < 1180 se aplica la rampa `smoothCap` desde 800 hasta 1180 (`studio_preview.dart` L112-127).
  - Altura del marco = `min(ancho / aspect, viewport.height − 56 − 24)` (L133-140).
  - El layout se resuelve SIEMPRE con `designSizeFor`: Windows 1280×720; Android 393×852 (L51-53, L141-145).
  - Padding interno del marco: Windows 20, Android 16 (`_PreviewFrameState.build`, L213).
  - Carátula base: Windows 132, Android 188, multiplicada por `artworkScale` y limitada a `contentWidth` (L428-453).
  - Play/pausa base: `layout.compact ? 48 : 68` según el layout resuelto con el tamaño de diseño (L885-891).

- **Now Playing real**:
  - Windows: `WindowTitleBar` alto 38 (`window_title_bar.dart` L39) → constraints de `NowPlayingScreen` = `W × (H − 38)`. El `topBar` ocupa 58 (padding 10 + 48) (`now_playing_screen.dart` L1736-1742) y el contenido útil con scroll es `H − 38 − 58`.
  - Android: se asume `viewPadding` = 0 para la tabla base. En dispositivo real, `SafeArea(top: true)` y `padding: bottom = viewPadding.bottom` (`app_shell.dart` L300-316) restan barra de estado y navegación al alto disponible; el ancho no cambia.
  - `_PlayerLayout.fromConstraints` usa `width` y `height` de esas constraints (`now_playing_screen.dart` L85-122):
    - `narrow = width < 380`; `short = height < 640`; `wide = width >= 900`; `compact = narrow || short`.
    - `horizontalPadding = narrow ? 16 : (wide ? 36 : 20)`; `verticalPadding = short ? 8 : (wide ? 20 : 12)`.
    - `contentWidth = min(wide ? 720 : 560, max(120, width − horizontalPadding*2))`.
    - `artworkSize = clamp(min(width*0.58, heightBudget), 180, 420)`, luego `min(artworkSize, max(contentWidth−8, 140))`.
    - `heightBudget`: `wide → max(height−440, height*0.30)`; `short → max(height−390, height*0.30)`; resto `min(height*0.52, max(height*0.36, height−360))`.
  - Diámetro play sin overrides (`_TransportControls`): `min(68, max(44, available − 48*4 − 14))`, donde `available` es el ancho interior de `_GlassControlSurface` (contenido − padding 10×2 en compacto, 14×2 en normal).
  - Diámetro play con overrides (`_StudioLayout`): base `compact ? 48 : 68`.
  - Espaciado por defecto: `compact ? 4 : 8` multiplicado por `spacingScale`.

### Tabla Android

| Ventana | Preview: marco / contenido / layout resuelto | Real: constraints / compact / padding / contentWidth / carátula / transporte / alto útil | Diferencia principal |
|---|---|---|---|
| **320×568** | Marco 252×448; contenido 220; diseño 393×852 → no compacto, vertical, spacing 8; carátula 188×escala; play base 68 | Constraints 320×568; `narrow=true`, `short=true`, `compact=true`; padding 16/8; `contentWidth=288`; `heightBudget=178` → carátula **180**; spacing 4; vertical; sin overrides play base **62**, con overrides base **48**; alto útil 510 | Preview no es compacto: spacing 8 vs 4, play 68 vs 62/48, carátula 188 vs 180, rol de título equivocado, contenido 220 vs 288 |
| **360×640** | Marco 292×519.1; contenido 260; diseño 393×852 → no compacto, vertical, spacing 8; carátula 188; play 68 | Constraints 360×640; `narrow=true`, `short=false`, `compact=true`; padding 16/12; `contentWidth=328`; `heightBudget=280` → carátula **208.8**; spacing 4; vertical; sin overrides play base **68**, con overrides base **48**; alto útil 582 | Preview no compacto; carátula menor; play 68 vs 48 con overrides; spacing 8 vs 4 |
| **393×852** | Marco 325×577.8; contenido 293; diseño 393×852 → no compacto, vertical, spacing 8; carátula 188; play 68 | Constraints 393×852; `narrow=false`, `short=false`, `compact=false`; padding 20/12; `contentWidth=353`; `heightBudget=443.04` → carátula **227.94**; spacing 8; vertical (ancho < 720); play 68; alto útil 794 | Caso más cercano: coincide compacto/spacing/play/rol; difieren carátula (188 vs 227.9), ancho de contenido (293 vs 353) y alto disponible (578 vs 794) |
| **432×960** | Marco 364×647.1; contenido 332; diseño 393×852 → no compacto, vertical, spacing 8; carátula 188; play 68 | Constraints 432×960; `compact=false`; padding 20/12; `contentWidth=392`; `heightBudget=499.2` → carátula **250.56**; spacing 8; vertical; play 68; alto útil 902 | Coincide compacto/spacing/play; difieren carátula (188 vs 250.6), contenido (332 vs 392) y alto (647 vs 902) |

En Android real con barras del sistema, el alto disponible es menor que la ventana. En el preview, el tope de alto usa `kToolbarHeight + 24` sobre el viewport completo y no considera `MediaQuery.viewPadding` del sistema; el preview puede quedar parcialmente fuera del área visible y depende del scroll exterior de Studio.

### Tabla Windows

| Ventana | Preview: marco / contenido / layout resuelto | Real: constraints / compact / padding / content / carátula / transporte / alto útil | Diferencia principal |
|---|---|---|---|
| **800×420** | Disponible 732; rampa t=0 → marco 732×340 (limitado por alto); contenido 692; diseño 1280×720 → no compacto, spacing 8; carátula 132; play 68 | Constraints 800×382; `short=true`, `compact=true`; padding 20/8; `contentWidth=560`; `heightBudget=114.6` → carátula **180**; spacing 4; vertical forzado; sin overrides play 68, con overrides 48; alto útil 324 | Preview no compacto y con 692 de contenido frente a 560 real; si el usuario elige eje horizontal, el preview lo muestra y el real lo fuerza vertical; spacing 8 vs 4; play 68 vs 48 con overrides |
| **800×600** | Marco 732×411.8; contenido 692; diseño 1280×720 → no compacto, spacing 8; carátula 132; play 68 | Constraints 800×562; `short=true`, `compact=true`; padding 20/8; `contentWidth=560`; `heightBudget=172` → carátula **180**; spacing 4; vertical forzado; sin overrides play 68, con overrides 48; alto útil 504 | Igual que 800×420: preview no compacto, horizontal posible, spacing 8 vs 4, carátula 132 vs 180 |
| **1024×768** | Disponible 956; t=0.591 → marco 571.1×321.2; contenido 531.1; diseño 1280×720 → no compacto, spacing 8; carátula 132; play 68 | Constraints 1024×730; `wide=true`, `compact=false`; padding 36/20; `contentWidth=720`; `heightBudget=290` → carátula **290**; spacing 8; horizontal permitido; play 68; alto útil 672 | Ambos permiten horizontal y no compactos, pero el contenido del preview es 531 vs 720; carátula 132 vs 290; el `Wrap` horizontal parte líneas antes en el preview |
| **1280×720** | Dos columnas: marco 482×271.1; contenido 442; diseño 1280×720 → no compacto, spacing 8; carátula 132; play 68 | Constraints 1280×682; `wide=true`, `compact=false`; padding 36/20; `contentWidth=720`; `heightBudget=242` → carátula **242**; spacing 8; horizontal permitido; play 68; alto útil 624 | Mismo estado compacto/axis/play, pero carátula 132 vs 242, contenido 442 vs 720 y alto de marco 271 vs 624; con eje horizontal el `Wrap` real dispone de mucho más ancho |
| **1600×900** | Dos columnas: marco 615.3×346.1; contenido 575.3; diseño 1280×720 → no compacto, spacing 8; carátula 132; play 68 | Constraints 1600×862; `wide=true`, `compact=false`; padding 36/20; `contentWidth=720`; `heightBudget=422` → carátula **420**; spacing 8; horizontal permitido; play 68; alto útil 804 | Carátula 132 vs 420; contenido 575 vs 720; alto 346 vs 804 |

### Resumen geométrico

1. El único caso donde el estado `compact`, el espaciado, el diámetro de play y el rol tipográfico coinciden es Android 393×852 (y parcialmente 432×960, sin insets).
2. En el resto de tamaños el preview resuelve con un estado que el Now Playing real no tiene en esa ventana:
   - Windows 800×420 y 800×600: el real es compacto y vertical; el preview es no compacto y permite horizontal.
   - Android 320×568 y 360×640: el real es compacto; el preview es no compacto.
   - Windows 1024/1280/1600: el real es `wide` (título `headlineMedium`, letterSpacing −0.5); el preview usa `headlineSmall` y −0.3.
3. El contenido del preview es siempre más estrecho que el contenido real (`contentWidth` real máximo 720; preview 442 en 1280×720). En layouts horizontales el `Wrap` del preview envuelve grupos en más filas que el real.
4. La carátula del preview es fija por plataforma (132 Windows / 188 Android) y no reproduce el presupuesto de altura real (180–420 Windows; 180–250.6 en los Android medidos).
5. El preview siempre usa su marco como ventana de scroll; el real reserva 58 de top bar (y 38 de title bar en Windows) y tiene un área útil mayor, con scroll de pantalla.
6. La prueba geométrica actual no cubre 1600×900 ni mide la pantalla real.

---

## 6. Diferencias visuales y geométricas

### 6.1 Widgets compartidos o duplicados

| Elemento | Preview | Real | ¿Compartido? |
|---|---|---|---|
| Resolver de propiedades y layout | `NowPlayingStudioResolver` | `NowPlayingStudioResolver` | Sí |
| Catálogo de límites/defaults | `NowPlayingComponentCatalog` | mismo | Sí |
| Layout flex | `_layoutContent` / `_buildGroup` (propios) | `_StudioFlex` / `_StudioGroup` | No: lógica mapeada de forma paralela |
| Texto título/artista/metadatos | `_title`, `_artist`, `_metadata` | `_StudioTextSlot` / `_TrackInfo` + `_PlayerType` | No |
| Progreso | `_progress` propio | `_ProgressSection` → `_CleanProgress` | No: duplicado con diferencias |
| Transporte | `_transport` / `_playPause` propios | `TactileIconButton` / `_PlayPauseButton` | No |
| Cola/favorito | `_secondaryAction` propio | `IconButton` / `_PlayerFavorite` → `AnimatedFavoriteButton` | No |
| Volumen | `_volume` + `_PreviewVolumePainter` | `_VolumeRow` + `VolumeSlider` + `_VolumeSegmentsPainter` | No: painter duplicado con la misma fórmula de 28 segmentos |
| Origen | `_origin` propio | `_TrackOriginBadge` | No |
| Letras | `_lyrics` propio | `_LyricsPeek` (`TextButton.icon`) | No |
| Información secundaria | `_secondaryInfo` propio | `_MoreFromArtist` (`TextButton.icon`) | No |
| Carátula | `_artwork` con degradado + círculos | `_ArtworkStage` con imagen/placeholder y 5 formas | No |
| Superficie de controles | Sin panel | `_GlassControlSurface` (solo rama sin overrides) | No |
| Fondo | Marco con degradado y borde | `_DynamicBackdrop` + glow | No |

### 6.2 Diferencias visuales confirmadas por código

1. **Tipografía:** el preview fija `headlineSmall` y letterSpacing −0.3; el real usa `titleLarge` en compacto/narrow, `headlineSmall` en normal y `headlineMedium` con −0.5 en ancho. En Android 320/360 y Windows ≥1024 el título del preview no coincide en tamaño/rol.
2. **Roles de texto:** `_StudioTextSlot` real limita el ancho a 280/520; el preview no aplica `maxWidth`. El preview usa `_roleStyle` con `tokens.typography?.headline`; el real usa `_PlayerType` con `CompactThemeScope(player)`.
3. **Tiempos del progreso:** el real muestra `02:34` y `07:12` (o `--:--`); el preview muestra `2:34` y `7:12` fijos. Es una diferencia directa de formato y de estado.
4. **Botón play/pausa:** halo, disco, degradado, sombra e icono coinciden en geometría base; el real añade `AnimatedSwitcher`, spinner de buffering, estado deshabilitado (opacidad 0.45), `Semantics`, gesto táctil y base dinámica sin overrides. El preview no tiene buffering ni estado deshabilitado.
5. **Botones de transporte:** el real envuelve cada icono en `IconButton` (caja mínima táctil de 48, ripple/eco/animación), el preview usa `Icon` desnudo. El espacio ocupado y el hover/press cambian, sobre todo en `Wrap` horizontal.
6. **Cola y favorito:** el real usa `IconButton` con tooltip y área táctil; el preview usa `SizedBox(40×40)`. El favorito real tiene estado activo (corazón lleno con acento) y animación de partículas; el preview siempre muestra `favorite_border_rounded` con `inkAlpha(0.54)`.
7. **Volumen:** el pintor de 28 segmentos y las medidas del riel coinciden; el real añade botones de velocidad, A-B y sueño en la misma fila, estados mute/hover/rueda y porcentaje real; el preview muestra 65 % fijo y sin esos botones. El real apila por debajo de 300 de ancho; el preview no.
8. **Carátula:** el preview ignora `ArtworkShape`, `artworkRadius` del tema (base 18 vs 32), la sombra base real (una sombra suave vs dos sombras), el marco de 5 px, la imagen real y el placeholder real (radial, icono 0.34 size, `onColor` al 0.9). El preview dibuja degradado lineal, 3 círculos y nota al 0.30.
9. **Panel de controles:** sin overrides, el real envuelve progreso/transporte/fila inferior en `_GlassControlSurface` (radio, blur, borde, sombra). El preview no dibuja ese panel nunca; se parece solo a la rama con overrides, que tampoco lo tiene.
10. **Fondo:** el real usa `_DynamicBackdrop` con acento de carátula/fondo del tema; el preview usa un degradado fijo `accent 0.20 → #0B0B12 → secondary 0.12` con borde.
11. **Color de progreso/volumen:** el preview usa `context.accent`; el real sin overrides usa `config.progressColor` y `config.volumeColor` si el tema no es dinámico, y con overrides usa el acento del jugador (`playerStyle.accent` o tema). Un tema personalizado con `progressColor` distinto se ve distinto.
12. **Letras e información secundaria:** mismo icono y estilos base; el real usa `TextButton.icon` con padding 12 horizontal y mínimo 32/160 de ancho, el preview usa `Row` sin ese padding. La etiqueta real cambia a `Más del reproductor` si no hay artista; el preview fija `Más del artista`.
13. **Origen:** el preview solo representa `Descargada` en color tinta; el real cambia icono/color/fondo para `Local` y `Streaming` (acento). El orden de `Transform.scale` y `Opacity` también difiere (real: escala exterior, opacidad interior; preview: opacidad exterior, escala interior).
14. **Tema de superficie del jugador:** `CompactThemeScope(surface: CompactSurface.player)` cambia acento, fondo, radio, tipografía/familia y pesos del real; el preview no está dentro de ese scope.

---

## 7. Limitaciones aceptables

Se revisaron las limitaciones reportadas en VISUAL-03B.2:

| Limitación | Estado verificado | Valoración |
|---|---|---|
| Animación de carátula | `StudioPreview` no lee `artworkAnimationEnabled`; la carátula del preview es cuadrada estática. En real, la animación solo aplica a formas de vinilo (`_VinylArtwork`, `_ArtworkStage`) | **Aceptable** como vista previa estática, siempre que se acepte que la forma de carátula del tema no está representada (esa ausencia es P1/P2) |
| Aleatorio y repetición | El preview siempre pinta el icono inactivo; no hay estado activo ni `repeat_one` | **Aceptable** para una vista previa de diseño; no impide personalizar tamaño/opacidad/visibilidad. Sería una mejora P3 poder simular un estado |
| Repetir una pista | No representado (`Icons.repeat_one_rounded` no existe en el preview) | **Aceptable** como estado de muestra no configurable; P3 |
| Buffering | El preview no muestra spinner ni cambia el icono de play; el real muestra `CircularProgressIndicator` en el disco | **Aceptable** para vista previa; el usuario no puede ver ese estado sin reproducción real (P3) |
| Favorito activo/inactivo | El preview siempre muestra el corazón vacío; no hay forma de ver el lleno con acento | **Aceptable** como muestra, pero limita comprobar contraste del estado activo (P3) |
| Datos reales de canción | Título/artista de muestra configurables por parámetro; metadatos (`FLAC · 24-bit · 96 kHz`), origen (`Descargada`), tiempos (`2:34`/`7:12`), volumen (`65 %`) fijos. `StudioScreen` no pasa `sampleTitle`/`sampleArtist`, así que el editor siempre muestra los valores por defecto | **Aceptable** por definición de vista previa; el formato de tiempos y la falta de `--:--` sí son inconsistencias P2; datos reales P3 |
| Controles no incluidos en el catálogo | Velocidad, repetidor A-B, temporizador de sueño, barra superior, herramientas de audio, letras expandidas y gestos no existen en el catálogo ni en el preview | **Aceptable** como alcance del catálogo; sí afecta la fidelidad visual del volumen real porque esos tres botones ocupan espacio en la misma fila (`_VolumeRow`). Requiere decisión de producto (P2/P3) |
| Interactividad del preview | Los controles del preview son inertes; solo hay scroll. `playing` existe como parámetro, pero `StudioScreen` siempre usa `playing: false` | **Aceptable** por definición de vista previa; se recomienda exponer al menos un conmutador de estado simulado si se quiere comprobar play/pausa (P3) |

Limitaciones adicionales observadas que no estaban en la lista de VISUAL-03B.2:

- El preview no lee `themeConfigProvider` ni `compactStyleProvider(CompactSurface.player)`.
- El preview no conoce `MediaQuery.viewPadding` del sistema Android ni el `WindowTitleBar` de Windows.
- El preview no permite pausar/activar el icono desde `StudioScreen` (parámetro `playing` fijo en `false`).
- El preview no muestra los estados de error, sleep ni notificaciones del reproductor (fuera del catálogo; aceptable).

---

## 8. Defectos confirmados

Todos los hallazgos siguientes están confirmados por lectura del código actual. No se midieron en dispositivo real ni con capturas; las diferencias de tamaño son derivadas de las fórmulas y restricciones citadas.

### P0 — Defecto crítico

#### P0-1. El perfil por defecto de Studio Preview no representa la composición por defecto de Now Playing

- **Evidencia preview:**
  - `StudioPreview.build` siempre resuelve el layout y `_PreviewFrameState` siempre renderiza `layout.groups` con `_layoutContent`/`_buildGroup` (`studio_preview.dart` L141-145, L281-350).
  - El layout por defecto tiene los grupos con `axis: StudioLayoutAxis.vertical` (`now_playing_layout.dart` `NowPlayingLayoutGroupConfig.playback`, `actions`, `secondary`).
  - Por tanto, en el perfil por defecto el preview muestra:
    - reproducción en columna: progreso, anterior, play/pausa, siguiente, aleatorio, repetir (uno debajo de otro);
    - acciones en columna: cola y favorito uno debajo de otro;
    - volumen visible en la pantalla principal;
    - espaciado uniforme de 8 px (no compacto) entre todos los elementos.
- **Evidencia real:**
  - `NowPlayingScreen.build` solo usa `_StudioLayout` si `studio.hasLayoutOverrides` es verdadero; si el layout es `defaults`, usa la `Column` clásica (`now_playing_screen.dart` L546-597).
  - En la rama clásica:
    - `_TransportControls` pinta los cinco controles en una `Row` `spaceEvenly`, en orden aleatorio, anterior, play, siguiente, repetir (`now_playing_screen.dart` L2340-2455).
    - `_PlayerBottomRow` pinta cola y favorito en una `Row` `spaceBetween`, en los extremos (`now_playing_screen.dart` L1300-1358).
    - El volumen no está en la pantalla principal; solo está en la hoja `_MoreFromArtistSheet` (`now_playing_screen.dart` L1543).
    - Los gaps son `stageGap`, `infoGap`, `lyricsGap` (12/18/24, 4/6/10, 10/14/18 según tamaño), no 8 uniforme (`_PlayerLayout.fromConstraints`, L137-157).
    - Progreso, transporte y fila inferior van dentro de `_GlassControlSurface` con panel, blur y sombra (`now_playing_screen.dart` L649-699).
- **Impacto:** un usuario con el perfil por defecto (sin tocar Layout) ve en Studio un reproductor con transporte vertical y volumen inline, mientras Now Playing real tiene transporte horizontal, cola/favorito en fila y volumen en la hoja inferior. La representación no es fiel en el caso más común.
- **Cobertura actual:** las pruebas del preview prueban que el preview sigue `layout.groups`; no comparan con `NowPlayingScreen`. `now_playing_layout_test.dart` prueba la rama clásica real a 420×520, pero no la compara con el preview.
- **Corrección futura posible sin tocar Now Playing real:** rama en el preview según `studio.hasLayoutOverrides` que reproduzca la composición clásica cuando no haya overrides (mismos gaps, fila de transporte, fila inferior, volumen fuera de la pantalla principal, superficie).

### P1 — Diferencias importantes de fidelidad

#### P1-1. El layout se resuelve con un tamaño fijo de diseño, no con la ventana real

- `StudioPreview.designSizeFor(platform)` devuelve Windows 1280×720 y Android 393×852 (`studio_preview.dart` L51-53); `build` llama a `resolveLayout(width: designSize.width, height: designSize.height, ...)` (L141-145).
- Now Playing real resuelve con `constraints.maxWidth/maxHeight` reales (`now_playing_screen.dart` L446-456).
- El resolver decide `compact` y eje horizontal con `width`, `height` y `textScale` (`now_playing_layout.dart` L~488-510: `compact = width < 380 || height < 640 || textScale >= 1.8`; horizontal si `!compact && width >= 720 && height >= 480`).
- Consecuencias confirmadas:
  - Windows 800×420 real: constraints 800×382 → `compact=true`, eje forzado vertical. Preview: diseño 1280×720 → `compact=false`; si el perfil pide horizontal, el preview muestra horizontal.
  - Windows 800×600 real: constraints 800×562 → `compact=true`, vertical forzado. Preview no compacto y permite horizontal.
  - Android 320×568 y 360×640 reales: `compact=true` por `narrow` (y `short` en 320). Preview: diseño 393×852 → `compact=false`, spacing 8 y play base 68.
- **Clasificación:** P1. Afecta eje, compacto, espaciado, rol tipográfico y diámetro de play en ventanas donde el estado real difiere del estado de diseño.

#### P1-2. El contenido y la carátula del preview no corresponden al tamaño real disponible

- Preview: contenido = ancho del marco − padding (442 en 1280×720; 293 en Android 393×852). Carátula = `(wide ? 132 : 188) * artworkScale` limitada al contenido (`studio_preview.dart` L428-453).
- Real: `contentWidth = min(wide ? 720 : 560, width − 2*horizontalPadding)` y `artworkSize` según `width*0.58` y presupuesto de altura (ver matriz de dimensiones; `now_playing_screen.dart` L85-122, L457-460).
- Ejemplos:
  - Windows 1280×720: real `contentWidth=720`, carátula 242; preview contenido 442, carátula 132.
  - Windows 1600×900: real carátula 420; preview 132.
  - Android 393×852: real carátula 227.94; preview 188; contenido real 353, preview 293.
  - Android 320×568: real compacto con carátula 180 y play base 62 (sin overrides) o 48 (con overrides); preview carátula 188 y play 68.
- En layouts horizontales, el `Wrap` del preview tiene menos ancho disponible (442 vs 720 en 1280×720) y puede partir grupos en más filas que el real.
- **Clasificación:** P1. La proporción carátula/controles y el número de filas del layout horizontal no son fieles al tamaño real.

#### P1-3. La alineación vertical no tiene el mismo efecto en el preview y en Now Playing real

- Preview: envolvió el contenido en `ConstrainedBox(minHeight: alto del marco)` y usa `Column` con `mainAxisAlignment` (`studio_preview.dart` L243-267, L301-306). La prueba `alineación vertical coloca el contenido arriba o abajo...` valida esto en el preview.
- Real: `_StudioLayout` calcula `minHeight = constraints.maxHeight.isFinite ? maxHeight − 96 : (compact ? 280 : 460)` (L1017-1020), pero está dentro de un `SingleChildScrollView` (alto máximo infinito). `_StudioFlex` no envuelve en `ConstrainedBox` ni aplica `minHeight` como restricción; solo elige `MainAxisSize.max` si `minHeight > 0` (L1141-1146). En un scroll vertical sin restricción de alto, `MainAxisSize.max` no crea espacio libre y `mainAxisAlignment` no tiene efecto visible.
- **Clasificación:** P1. El preview sí alinea el contenido verticalmente; el reproductor real con overrides no. El preview no representa el comportamiento real, y las pruebas actuales solo validan el preview. Corregir la paridad exige decidir si se cambia el preview o se corrige el `_StudioFlex` real (esto último toca Now Playing real y requiere aprobación aparte).

#### P1-4. El preview ignora el tema y la superficie compacta del reproductor

- `NowPlayingScreen` se monta dentro de `CompactThemeScope(surface: CompactSurface.player)` (`app_shell.dart` L81-87). Ese scope sobrescribe `accent`, `background`, `surface`, `panelRadius`, `glassOpacity`, `glassBlur`, `borderColor`, tipografía/familia y pesos (`compact_theme_scope.dart` L28-64).
- El acento real es `playerStyle.accent ?? (config.usesDynamicPalette ? coverAccent : config.accent)` (`now_playing_screen.dart` L402-403), y el progreso/volumen pueden usar `config.progressColor`/`config.volumeColor` (L663-665, L1545).
- `StudioPreview` está fuera de ese scope; usa `context.accent`, `context.inkAlpha`, `context.tokens` del tema global de Studio y nunca lee `themeConfigProvider` ni `compactStyleProvider(CompactSurface.player)`.
- La forma de carátula (`config.artworkShape`) y el tipo de progreso circular (`config.progressBarType`) tampoco se leen en el preview.
- **Clasificación:** P1. Cualquier personalización de «Diseños compactos → Principal» (acento, fondo, tipografía, radio, tarjeta) o del tema del jugador no se ve en el preview.

#### P1-5. El volumen en la pantalla principal solo existe en la rama con overrides, y el preview no representa los controles adicionales reales

- En real sin overrides, el volumen solo vive en la hoja `_MoreFromArtistSheet` (`now_playing_screen.dart` L1543). En real con overrides, `_buildStudioVolumeSlot` inserta `_VolumeRow` → `VolumeSlider` + `_SpeedMenu` + `_ABLoopButton` + `_SleepMenu` (`now_playing_screen.dart` L1824-1841, L2617-2673).
- El preview siempre muestra el volumen en la pantalla principal si `volumeVisible` es verdadero, y solo dibuja el riel + porcentaje; no incluye velocidad, A-B ni sueño, ni el apilado por debajo de 300 de ancho.
- **Clasificación:** P1 para el perfil por defecto (está incluido en P0-1); P2 para la fila de volumen con overrides por los tres controles ausentes.

### P2 — Inconsistencias visuales moderadas

#### P2-1. Radio, sombra, forma y placeholder de carátula distintos

- Preview: radio base 18, sombra única accent 0.22/blur 16/offset (0,6), sin marco de 5 px, sin imagen ni placeholder real, sin formas de tema; degradado lineal + 3 círculos + icono 24 % (0.20 size, blanco 0.30) (`studio_preview.dart` L428-480).
- Real por defecto (`AppThemeConfig.defaults = polarisVioletGlass`): `artworkRadius: 32`, forma `squareRounded`, `_SquareArtwork` con padding 5, radio interior `radius − 5`, dos sombras base (accent 0.28 blur 40 spread 2; shadowColor 0.45 blur 28 offset (0,18)) y `_ArtworkPlaceholder` radial con icono `0.34 * size` y `onColor` al 0.9 (`app_theme_config.dart` L529-545; `now_playing_screen.dart` L3989-4051, L3946-3987).
- **Clasificación:** P2. Con `cornerRadiusScale = 1`, el radio visible difiere 18 vs 32; sombra, marco y placeholder son distintos.

#### P2-2. Formato y estados de los tiempos de progreso

- Preview: `2:34` y `7:12` literales (`studio_preview.dart` L814-833).
- Real: `Formatters.duration` devuelve `mm:ss` con ceros (`02:34`, `07:12`) y `--:--` cuando no hay duración; `_CleanProgress` además tiene estado de buffering, pulgar 10→12 en hover/drag y `Semantics(slider)` (`formatters.dart` L8-16; `now_playing_screen.dart` L2090-2335).
- **Clasificación:** P2. El formato de texto y el estado sin duración son diferencias visuales directas; buffering/seek/`Semantics` son limitaciones P3 de interactividad, aunque buffering sí cambia el icono central del play.

#### P2-3. Rol tipográfico y ancho máximo de textos distintos

- Preview: título siempre `headlineSmall`, letterSpacing −0.3, sin `maxWidth`; artista `titleMedium`; metadatos `labelMedium` (`studio_preview.dart` L546-616).
- Real: con overrides, `_PlayerType.of(context, narrow: resolved.compact)` → `titleLarge` si compacto, `headlineSmall` si no; `_StudioTextSlot` limita a 280/520 (`now_playing_screen.dart` L782-797, L1152-1187). Sin overrides, `_PlayerType.of(context, narrow: layout.narrow, wide: layout.wide)` → `titleLarge` en `<380`, `headlineSmall` en normal, `headlineMedium` con −0.5 en `>=900` (`now_playing_screen.dart` L162-230, L1853-1915).
- **Clasificación:** P2. El tamaño/rol del título no coincide en Android 320/360 ni en Windows ≥1024 (sin overrides) ni en layouts compactos con overrides.

#### P2-4. Caja, área táctil y espaciado de controles

- Preview: `Icon` desnudo para transporte (sin caja de 48), `SizedBox(40×40)` para cola y favorito, `Row`/`TextButton` propio para letras e información secundaria.
- Real: `TactileIconButton` → `IconButton` (mínimo 48 táctil con ripple/eco/animación), `IconButton` para cola (40 mínimo + shrinkWrap en fila inferior) y favorito (`IconButton` iconSize 26), `TextButton.icon` para letras (`minimumSize(0, 32)`, padding 12) y `_MoreFromArtist` (`minimumSize(160, 36)`, padding 12) (`tactile_icon_button.dart` L125-150; `animated_favorite_button.dart` L90-110; `now_playing_screen.dart` L1330-1345, L1953-1975, L1366-1408).
- **Clasificación:** P2. Cambia el ancho total y las separaciones efectivas de los controles dentro de `Wrap`/`Column`, además de la respuesta visual al pulsar.

#### P2-5. Fondo, panel de controles y superficies

- Real sin overrides: `_DynamicBackdrop` con acento de carátula/fondo, `_GlassControlSurface` con radio 16–36, blur, borde y sombra, y padding 10/14 (`now_playing_screen.dart` L1192-1262, L4750-4842). Real con overrides: sin `_GlassControlSurface`, pero mantiene `_DynamicBackdrop`.
- Preview: marco propio con degradado `accent 0.20 → #0B0B12 → secondary 0.12`, borde `tokens.panelBorder` y radio `tokens.panelRadius`; sin panel de controles (`studio_preview.dart` L214-440).
- **Clasificación:** P2. La atmósfera y el agrupamiento visual de progreso/transporte/acciones no coinciden con Now Playing real.

#### P2-6. El volumen real incluye controles no representados

- `_VolumeRow` real añade `_SpeedMenu`, `_ABLoopButton` y `_SleepMenu` después del slider; en ancho < 300 apila el slider y los controles en dos líneas (`now_playing_screen.dart` L2617-2673). El preview solo pinta el slider y el porcentaje.
- **Clasificación:** P2/P3. Los controles no están en el catálogo, por lo que el preview no puede configurarlos, pero su presencia cambia el ancho del riel y la lectura visual de la fila. Es una limitación de producto que conviene decidir explícitamente.

### P3 — Mejoras menores / limitaciones aceptables

- P3-1. Estados activos de aleatorio/repetir (`accent`, `repeat_one_rounded`) no representados.
- P3-2. Favorito lleno y animación de partículas no representados.
- P3-3. Buffering, estado deshabilitado sin pista y `Semantics` por control no representados.
- P3-4. Letras expandidas, gestos de carátula, barra superior, propiedades de pista, hoja de cola y hoja de más acciones no están en el preview.
- P3-5. Datos reales de pista y origen (`Local`/`Streaming`) no representados; el preview usa datos de muestra fijos.
- P3-6. Padding/etiqueta condicional de `_MoreFromArtist` y orden interno de `Opacity`/`Transform.scale` en la insignia de origen.
- P3-7. `StudioScreen` no pasa `playing` ni textos de muestra al preview; siempre se ve el icono de play y los textos por defecto.
- P3-8. No hay validación visual en dispositivo/ventana real; las medidas actuales son de código y los tests usan fuente Ahem.

---

## 9. Riesgos y posibles regresiones

1. **Riesgo de romper las pruebas de VISUAL-03B.2 si se cambia la rama por defecto:** `studio_preview_fidelity_test.dart` espera que con `_scope()` (layout defaults) el preview sea `Column` y `findsOneWidget` para todos los componentes. Una rama clásica en el preview cambiaría la estructura de widgets, las claves y las posiciones; hay que conservar las claves públicas (`studio-preview-layout`, `studio-preview-group-*`, `studio-preview-<id>`) o actualizar las pruebas en una fase autorizada.
2. **Riesgo de romper pruebas geométricas:** cambiar `designSizeFor` o las fórmulas de marco/altura afecta las 36 pruebas de `studio_preview_geometry_test.dart`, sobre todo la continuidad 1179→1180 y los límites de alto. Cualquier cambio debe mantener el acceso a todo el contenido y la carátula cuadrada.
3. **Riesgo de tocar Now Playing real:** la corrección de P1-3 (alineación vertical real) y la unificación de widgets implican modificar `now_playing_screen.dart` o widgets compartidos; la restricción de esta auditoría prohíbe tocarlo. Hay que decidir si se corrige solo el preview (haciéndolo reflejar el comportamiento real) o si se aprueba una fase que toque el widget real.
4. **Riesgo de dependencias de proveedores:** hacer que el preview lea `themeConfigProvider`, `compactStyleProvider(CompactSurface.player)` o `MediaQuery.viewPadding` añade requisitos a los tests existentes que montan `StudioPreview` con un `MaterialApp` simple sin overrides; habrá que actualizar los harness de prueba.
5. **Riesgo de tipografía/roles:** pasar a `_PlayerType` o roles por ancho cambia tamaños esperados en pruebas que validan `Text` (por ejemplo, la prueba de compacto con `textScale: 2.0` y la de perfiles Android/Windows). Revisar expectativas de tamaño y no romper la accesibilidad de texto escalado.
6. **Riesgo de tiempos y formatos:** usar `Formatters.duration` cambia `2:34`/`7:12` por horas con ceros; las pruebas de `studio_preview_fidelity_test.dart` L721-722 y L741 esperan `2:34`. Actualizar solo en la fase que corrija P2-2.
7. **Riesgo de rendimiento:** el preview es estático; añadir estados simulados/animaciones debe respetar `MotionScope`/TickerMode y no introducir animaciones continuas en el editor.
8. **Riesgo de apilamiento del volumen y los textos en 172/220 de contenido:** al adoptar medidas reales (cajas de 48, `TextButton` 160, volumen con 3 controles), el marco del preview puede necesitar más scroll; las pruebas de acceso a todo el contenido y de texto largo con x2.0 son sensibles a esto.
9. **Riesgo de falsos positivos en pruebas de paridad:** los tests usan Ahem (cada carácter ≈ fontSize) y ventanas simuladas; una prueba de paridad directa entre `StudioPreview` y `NowPlayingScreen` necesita harness con `FakeSettingsService`, `PlayerController`/`AudioEngineService` falsos y tolerancias de píxeles. No conviene afirmar paridad visual solo con pruebas de estructura.
10. **Riesgo de regresión funcional en Studio:** el preview se reconstruye con cada cambio de borrador (`_setDraft`); cualquier nueva rama o cálculo debe seguir siendo puro respecto del scope y no leer/escribir el reproductor.

---

## 10. Recomendaciones ordenadas por prioridad

1. **P0 — Paridad del perfil por defecto (solo preview):** cuando `studio.hasLayoutOverrides` sea falso, renderizar en Studio Preview la composición clásica real:
   - transporte en `Row` `spaceEvenly` con el mismo orden real (aleatorio, anterior, play/pausa, siguiente, repetir);
   - cola y favorito en `Row` `spaceBetween` en extremos;
   - volumen fuera de la pantalla principal (solo si se decide representarlo como en la hoja, o fuera del canvas);
   - gaps `stageGap`/`infoGap`/`lyricsGap` y gaps internos de `_TrackInfo`;
   - panel `_GlassControlSurface` visual (sin blur real o con blur acotado) para coincidir con el real.
   Mantener las claves del preview para no romper pruebas existentes o actualizarlas en la misma fase.

2. **P1 — Resolver con el tamaño real equivalente, no con un tamaño fijo:** calcular las constraints reales de la pantalla del reproductor a partir del viewport de la app:
   - Windows: restar el `WindowTitleBar` (38) y el top bar (58) para el alto útil; usar ancho real de ventana.
   - Android: restar `MediaQuery.viewPadding` superior e inferior; usar ancho real.
   - Si el marco del preview es una miniatura, resolver el layout con esas constraints equivalentes y después escalar la representación, o al menos usar el mismo estado `compact`/eje/`spacing`/rol que tendría la ventana real.
   - Añadir 1600×900 a la matriz de pruebas geométricas.

3. **P1 — Alinear tamaños de carátula, contenido y transporte con las fórmulas reales:**
   - derivar la carátula del presupuesto real (`width*0.58`, `heightBudget`, clamp 180–420, `contentWidth−8`) y aplicar `artworkScale` con clamp 120–420;
   - usar el diámetro real de play: base dinámica sin overrides o base 48/68 con overrides según el estado real resuelto;
   - reproducir el comportamiento de `_Wrap` con el ancho real equivalente para evitar diferencias de filas.

4. **P1 — Incorporar el tema del jugador y la superficie compacta:**
   - leer `themeConfigProvider` y `compactStyleProvider(CompactSurface.player)` en el preview;
   - aplicar acento del jugador, `config.progressColor`/`volumeColor` cuando corresponda, tipografía/familia y radio del scope del jugador;
   - usar `config.artworkRadius` como base del radio de carátula y decidir si se representa `config.artworkShape` (al menos squareRounded/circle) o se documenta como limitación;
   - replicar los nodos visuales de `_SquareArtwork` (padding 5, dos sombras, placeholder radial) sin imagen real.

5. **P1/P2 — Decidir y documentar la alineación vertical:** si el preview debe representar el comportamiento real actual, retirar el `ConstrainedBox` que hace efectiva la alineación vertical (y ajustar sus pruebas); si se prefiere que la alineación funcione, corregir `_StudioFlex` real para aplicar `minHeight` con `ConstrainedBox` o `SizedBox(height: minHeight)` — esto último requiere una fase que pueda tocar Now Playing real y aprobación explícita.

6. **P2 — Formato y estados de textos/controles:**
   - usar `Formatters.duration` y el estado `--:--` sin duración, o una muestra coherente con el formato real;
   - adoptar roles tipográficos reales por `narrow`/`wide`/`compact` y `maxWidth` 280/520;
   - replicar las cajas/áreas táctiles de `IconButton` (48 transporte, 40 cola/favorito) para que las separaciones coincidan; no es necesario que respondan, solo que ocupen el mismo espacio;
   - usar `TextButton` equivalentes para letras e información secundaria (padding, mínimo 160×36, etiqueta condicional).

7. **P2/P3 — Volumen y acciones secundarias:** decidir si el preview debe dibujar los tres botones de `_VolumeRow` (velocidad, A-B, sueño) como elementos no configurables del catálogo, o si se acepta que el riel sea más ancho. Si se acepta la limitación, documentarla en la UI o en el informe de fidelidad.

8. **P2 — Panel y fondo:** representar `_GlassControlSurface` (al menos radio, padding, borde y sombra; blur acotado) en la rama clásica y valorar un fondo de preview más cercano a `_DynamicBackdrop` sin consultar la carátula real.

9. **P3 — Estados simulables:** exponer en `StudioScreen` un conmutador de `playing` y, si se quiere, muestras de favorito/aleatorio/repetido/buffering para revisar estados activos. Mantener el preview inerte para el resto de controles.

10. **Pruebas de paridad (fase posterior):** añadir pruebas que monten `StudioPreview` y `NowPlayingScreen` con el mismo perfil y tamaño lógico (o con constraints equivalentes) y comparen:
    - rama clásica vs preview sin overrides: estructura de fila de transporte, fila inferior, ausencia/presencia de volumen, gaps;
    - rama con overrides: tipo de raíz (`Wrap`/`Column`), alineaciones, espaciado, orden, carátula y play;
    - formato de tiempos, roles de título y colores de tema;
    - perfiles Android/Windows con ventanas problema 320×568, 360×640, 800×420, 800×600, 1024×768, 1280×720, 1600×900.

---

## 11. Propuesta de fases pequeñas para implementar las correcciones

Cada fase debe ser pequeña, verificable con `flutter analyze --no-fatal-infos` y las pruebas de Studio existentes, y no debe tocar Now Playing real salvo aprobación explícita.

- **VISUAL-03D — Paridad de la composición por defecto en Studio Preview.**
  - Alcance: `studio_preview.dart` únicamente (y pruebas de preview si hacen falta claves).
  - Cambio: rama `!studio.hasLayoutOverrides` que replique la composición clásica real (stage, info, letras, panel, transporte en fila, fila inferior, más del artista; volumen fuera del canvas principal). Mantener la rama actual con overrides.
  - Verificación: conservar VISUAL-03B.1/B.2; añadir prueba de estructura clásica del preview.

- **VISUAL-03E — Tamaño efectivo de pantalla y geometría de carátula/transporte.**
  - Alcance: `studio_preview.dart` (cálculo de constraints equivalentes, `compact`, eje, `spacing`, `maxTextWidth`, carátula y diámetro de play) y pruebas geométricas.
  - Cambio: dejar de resolver con 1280×720/393×852 fijos; derivar ancho/alto equivalentes del viewport y del chrome real; aplicar fórmulas reales de carátula, contenido y límites; ampliar matriz a 1600×900 y casos compactos Windows.
  - Verificación: pruebas de eje/compacto en 800×420, 800×600, 320×568, 360×640, 393×852, 432×960, 1600×900.

- **VISUAL-03F — Tema del jugador, tipografía y acabado visual.**
  - Alcance: `studio_preview.dart` y, si se decide compartir estilos, widgets nuevos de solo lectura (sin tocar `now_playing_screen.dart`).
  - Cambio: leer tema/compact style del jugador; aplicar acento/color de progreso/volumen, radios y sombras reales de carátula, placeholder; roles tipográficos adaptativos; cajas de controles de 48/40/160; `TextButton` visuales; formatear tiempos con `Formatters.duration`; representar panel/glass de la rama clásica.
  - Verificación: pruebas de estilos y roles; revisión visual manual en Android y Windows.

- **VISUAL-03G — Estados simulables y limitaciones de interacción.**
  - Alcance: `studio_preview.dart`, `studio_screen.dart` y pruebas de UI.
  - Cambio: exponer `playing` y, opcionalmente, muestras de favorito/aleatorio/repetido/buffering; documentar en la vista previa qué estados no se simulan; decidir la representación de los botones de velocidad/A-B/sueño del volumen.
  - Verificación: pruebas de cambio de estado sin reiniciar Studio.

- **VISUAL-03H — Alineación vertical y unificación opcional con Now Playing real (requiere aprobación).**
  - Alcance: decidir entre alinear el preview al comportamiento real actual o corregir `_StudioFlex` real.
  - Cambio: si se aprueba tocar el reproductor, aplicar `minHeight` efectivo en `_StudioFlex` y compartir el widget de layout; si no, retirar la alineación efectiva del preview y ajustar sus pruebas.
  - Verificación: prueba de paridad real/preview de alineación vertical y no regresión de `now_playing_layout_test.dart`.

- **VISUAL-03I — Suite de paridad continua.**
  - Alcance: solo pruebas.
  - Cambio: harness común que monta `StudioPreview` y `NowPlayingScreen` con el mismo perfil y tamaño equivalente; pruebas de matriz de propiedades, rama clásica vs overrides, temas, 1600×900 y estados.
  - Verificación: ejecutar suite completa de Studio/reproductor sin modificar producción.

---

## Resumen ejecutivo

- **Fortaleza:** Studio Preview y Now Playing real comparten catálogo, resolver de propiedades, límites, reglas de visibilidad y semántica de ejes/alineaciones/espaciado. En la rama con overrides de layout, el preview reproduce la estructura de `_StudioLayout` con fidelidad alta en valores configurados (escalas, opacidades, colores, visibilidad, orden y grupos).
- **Hallazgo crítico (P0):** con el perfil por defecto (sin overrides de layout), Now Playing real usa una composición clásica distinta (transporte en fila, cola/favorito en fila, volumen fuera de la pantalla principal, gaps propios y panel glass), mientras el preview siempre renderiza el layout resuelto por grupos (transporte en columna, volumen inline). El preview no representa el caso más común.
- **Hallazgos P1 principales:** resolución con tamaño fijo de diseño en vez de la ventana real; carátula/contenido de dimensiones muy distintas; alineación vertical efectiva en preview pero no en el real; tema/superficie compacta del jugador ignorada por el preview; ausencia de los controles extra del volumen y del volumen en la pantalla principal según la rama.
- **Hallazgos P2:** radio de carátula (18 vs 32 por defecto), sombra, placeholder y forma; tiempos `2:34`/`7:12` vs `02:34`/`07:12`; rol tipográfico y `maxWidth`; cajas/áreas táctiles de controles; panel/degradado; controles extra de volumen.
- **Pruebas:** las 36 geométricas y las 14 de fidelidad validan el preview contra el resolver y su propia estructura, pero ninguna compara el preview con `NowPlayingScreen`. No hay cobertura de 1600×900, paridad de rama clásica, alineación vertical real, tema de jugador ni estados activos.
- **Informe:** `VISUAL-03C_COMPARATIVE_AUDIT.md` en la raíz del repositorio.
- **Código de producción y pruebas:** sin modificaciones en esta fase. Solo se creó este informe.
