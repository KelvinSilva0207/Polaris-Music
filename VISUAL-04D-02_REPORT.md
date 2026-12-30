# POLARIS MUSIC — VISUAL-04D-02

## Implementación de Windows Ambient Premium

**Fecha:** 28 de diciembre de 2026.  
**Ruta:** `C:\Users\Usuario\Documents\Proyecto Programacion\Polaris-Music`.  
**Clasificación:** **[C]** confirmado en código/ejecución; **[H]** pendiente de validación visual física ejecutando la app.

> **Nota sobre la referencia solicitada:** El archivo `VISUAL-04D-01_AUDIT.md` **no existe** en el repositorio ni en el árbol de trabajo (verificado por lectura directa y búsqueda recursiva `*04*`). Se utilizaron como referencia técnica real `VISUAL-04A_NOW_PLAYING_DESIGN.md` (§3 — Propuesta concreta Windows), `VISUAL-04B_REPORT.md`, el diff vigente de `now_playing_screen.dart` (que ya contiene Android Ambient Premium 04C-R sin confirmar en `HEAD`) y `lib/core/services/window_service.dart`.

---

## 1. Estado Git inicial y final

### 1.1 Estado inicial [C]

- **Rama:** `main`
- **HEAD:** `f4e59d968c64b0c853b691066c76919f154a9cd2` (`ci(studio): instalar headers nativos de Linux antes de ejecutar pruebas`)
- **Archivos rastreados modificados (preexistentes, sin commit):**
  - `lib/app/app_shell.dart`
  - `lib/features/library/presentation/library_layout.dart`
  - `lib/features/player/presentation/now_playing_screen.dart` (`577 insertions(+), 176 deletions(-)`)
  - `lib/features/settings/presentation/settings_screen.dart`
  - `lib/features/stats_sync/presentation/stats_screen.dart`
  - `lib/features/studio/presentation/studio_preview.dart`
  - `lib/features/studio/presentation/studio_screen.dart`
  - `test/now_playing_layout_test.dart`
- **Archivos sin seguimiento (preexistentes):** `VISUAL-03C_COMPARATIVE_AUDIT.md`, `VISUAL-04A_NOW_PLAYING_DESIGN.md`, `VISUAL-04B_REPORT.md`, `VISUAL_AUDIT_REVIEW.md`, `_temp_start.dart`, `lib/core/studio/_tmp_head.dart`, `test/player_controller_test.dart`, `test/studio_preview_fidelity_test.dart`, `test/studio_preview_geometry_test.dart`, `test/support/fake_platform_player.dart`, `test/visual_02b_navigation_layout_test.dart`, `test/visual_03a_studio_dropdowns_test.dart`, `update_service_original.dart`.

### 1.2 Estado final [C]

- **Rama y HEAD sin cambios:** `main` / `f4e59d968c64b0c853b691066c76919f154a9cd2`.
- **Únicos archivos tocados en esta tarea:**
  - `lib/features/player/presentation/now_playing_screen.dart` (modificado)
  - `test/now_playing_layout_test.dart` (modificado)
  - `VISUAL-04D-02_REPORT.md` (creado)
- Todos los demás cambios preexistentes y archivos sin seguimiento permanecen intactos.
- No se realizó commit, push, tag, release ni operación destructiva de Git.

---

## 2. Archivos modificados

| Archivo | Cambio | Motivo |
|---|---|---|
| `lib/features/player/presentation/now_playing_screen.dart` | Añadidos `_WindowsDesktopMetrics`, `_WindowsTwoZoneComposition`, `_WindowsAmbientArtworkHalo`; parámetros opcionales `alignStart` y `showAlbum` en `_TrackInfo` (por defecto `false`); parámetro opcional `windowsAmbient` en `_DynamicBackdrop` (por defecto `false`); conexión en `NowPlayingScreen.build` y `_PlayerContent`. | Implementar la composición de dos zonas para escritorio Windows sin alterar Android, `_StudioLayout`, la reproducción ni los contratos existentes. |
| `test/now_playing_layout_test.dart` | Parámetro opcional `NowPlayingStudioResolver? studio` en `_pumpPlayer` (por defecto `null`) y 4 pruebas nuevas cubriendo la matriz completa de Windows, redimensionamiento, texto largo/`textScale: 1.5`, letras en dos zonas y aislamiento Android/Studio. | Verificar geometría, restricciones, transiciones de breakpoint y ausencia de regresiones. |
| `VISUAL-04D-02_REPORT.md` | Nuevo informe. | Entregable de la fase. |

**Sin cambios:** `lib/core/services/window_service.dart` (mínimo normal `Size(940, 620)` conservado), `PlayerController`, `AudioEngineService`, `StudioLayout`/`_StudioLayout`, catálogo de Studio, perfiles, persistencia, temas, `studio_preview.dart`, `settings_screen.dart`, workflows y dependencias.

---

## 3. Arquitectura implementada

- **Separación estricta entre plataforma y geometría:**
  - `isWindows = defaultTargetPlatform == TargetPlatform.windows`
  - `isAndroid = defaultTargetPlatform == TargetPlatform.android`
  - `_PlayerLayout.compositionFor(isDesktop: isWindows)` conserva exactamente sus claves previas (`player-composition-compact`, `player-composition-android`, `player-composition-windows`).
  - `_WindowsDesktopMetrics.fromConstraints(constraints)` evalúa **ancho y alto reales** del `LayoutBuilder` de forma independiente a `_PlayerComposition`. Así, `960×600` (bajo el umbral `short < 640`, pero con 960 px de ancho real) puede usar dos zonas compactas sin cambiar la clave de `_PlayerComposition`.
- **`_WindowsTwoZoneComposition`:**
  - **Zona izquierda (`player-windows-left-zone`):** carátula cuadrada dominante y proporcional (`_PlayerStage` con todos los gestos intactos), envuelta en `_WindowsAmbientArtworkHalo`. Con letras abiertas (`showLyrics == true`), la zona izquierda pasa a mostrar `ExpandedLyricsView` sin halo.
  - **Zona derecha (`player-windows-right-zone`):** bloque editorial alineado a la izquierda (`_TrackInfo` con `alignStart: true, showAlbum: true` mostrando título, artista, álbum, metadatos técnicos e insignia de origen), `_LyricsPeek` (reutilizado con `pill: false` y opacidad `0.72` conservada) y `_PlayerColumn` completo (progreso, tiempos, transporte, cola, favorito, «Más del artista», volumen en hoja, sueño y errores). Envuelto en `SingleChildScrollView` para garantizar ausencia de overflow con texto ampliado o ventanas de estrés.
- **Reutilización:** `_PlayerStage`, `_TrackInfo`, `_LyricsPeek`, `_PlayerColumn`, `_PlayerTopBar` y `_DynamicBackdrop` se reutilizan sin duplicar lógica ni controles.
- **Studio primero:** `windowsTwoZone` exige `!studio.hasLayoutOverrides`. Si el usuario tiene overrides de layout en Studio, `_StudioLayout` mantiene prioridad total.

---

## 4. Breakpoints y reglas de adaptación

En `_WindowsDesktopMetrics` (solo con `isWindows && !isAndroid`):

| Escenario | Condición real (`LayoutBuilder`) | Composición | Carátula | Zona derecha |
|---|---|---|---|---|
| **Escritorio amplio** (`1280×800`, `1600×900`, `1920×1080`) | `width >= 1040 && height >= 600` | Dos zonas completas (`full = true`) | `min(leftWidth - 8, innerHeight * 0.78)`, acotada `[190, 430]` | Hasta `560 dp`, alineada a la izquierda |
| **Escritorio compacto / estrés** (`960×600`, `940×620` mínimo normal) | `width >= 860 && height >= 460` | Dos zonas compactas (`full = false`) | `min(leftWidth - 8, innerHeight * 0.72)`, acotada `[190, 430]` | Hasta `560 dp`, alineada a la izquierda |
| **Estrecha o baja / estrés** (`800×500`, `1280×440`, `360×520`) | `width < 860 || height < 460` | Fallback a una columna clásica adaptable | Presupuesto `_PlayerLayout` | `_ClassicComposition` sin overflow |

Fórmulas continuas para evitar saltos bruscos al redimensionar:
- `horizontalPadding = (width * 0.036).clamp(24.0, 56.0)`
- `verticalPadding = (height * 0.03).clamp(10.0, 28.0)`
- `maxContentWidth = 1180.0` (centrado en pantallas panorámicas)
- `innerHeight = max(180.0, height - verticalPadding * 2 - 58)`
- `zoneGap = (innerWidth * 0.045).clamp(24.0, 56.0)`
- `leftWidth = ((innerWidth - zoneGap) * (full ? 0.44 : 0.41)).clamp(220.0, 480.0)`
- `rightWidth = min(560.0, max(240.0, innerWidth - zoneGap - leftWidth))`
- `stageSize = (artworkSize * studio.artworkScale).clamp(120.0, 430.0)` (en dos zonas)

No se modificó `WindowService.normalMinimum = Size(940, 620)`.

---

## 5. Decisiones visuales

- **Carátula protagonista a la izquierda:** cuadrada, proporcional al alto y ancho útiles, con tope de `430 dp` para no desbordar ni dominar ventanas compactas.
- **Halo ambiental exclusivo de Windows (`player-windows-ambient-halo`):** `RadialGradient` sutil mezclando el color de la portada (`coverAccent`) con un toque de violeta Polaris (`#8B5CF6` al 16 %), atenuado según la luminancia de la portada para evitar brillos excesivos en carátulas claras. Se oculta automáticamente al abrir letras.
- **Resplandor lateral en `_DynamicBackdrop`:** solo se añade cuando `windowsAmbient && !ambientPremium`, usando un `RadialGradient` posicionado en `Alignment(-0.52, -0.04)` sin `BackdropFilter` extra y sin alterar ningún parámetro de Android (`ambientPremium`).
- **Jerarquía editorial derecha:** alineación izquierda, línea de álbum dedicada (`player-windows-album`), metadatos e insignia agrupados con `Wrap` alineado al inicio, y panel de controles reutilizando `_PlayerColumn` con tope de `560 dp` para no estirar la barra de progreso en 1600×900 o 1920×1080.
- **Contraste y contención:** sin blur adicional, sin tarjetas nuevas repetidas; se mantiene el diseño existente de `_GlassControlSurface`, `_LyricsPeek` (opacidad `0.72` en Windows) y gap de progreso (`8 dp` normal / `6 dp` compacto).

---

## 6. Pruebas agregadas

En `test/now_playing_layout_test.dart`:

1. **`Windows Ambient Premium usa dos zonas adaptativas y fallback sin overflow`:** matriz `800×500`, `960×600`, `1280×800`, `1600×900`, `1920×1080`. Verifica presencia/ausencia de `player-windows-two-zone` y `player-windows-ambient-halo`, ausencia de `player-ambient-halo` (Android), posición relativa izquierda→derecha, tope `<= 560 dp` en zona derecha, conjunto `<= 1180 dp`, carátula cuadrada que cabe en su zona y alto útil, álbum secundario, controles, tooltips y ausencia de overflow.
2. **`Windows cambia de breakpoint al redimensionar sin excepciones`:** secuencia `1920×1080 → 1280×800 → 960×600 → 800×500 → 1280×440 → 1280×800`, verificando conmutación correcta entre dos zonas y una columna y ausencia de excepciones.
3. **`Windows tolera título/artista largos, texto ampliado y letras en dos zonas`:** prueba `960×600` con `textScale: 1.5` y metadatos extensos sin overflow; y en `1280×800` abre letras (`ExpandedLyricsView` en zona izquierda, controles en zona derecha, halo Windows oculto) y vuelve a la carátula (halo reaparece).
4. **`Android en pantalla ancha y Studio con overrides mantienen su aislamiento`:** verifica que Android `1280×800` nunca activa `player-windows-two-zone` ni `player-windows-ambient-halo` (conserva `player-ambient-halo`); y que Windows `1280×800` con `studio.hasLayoutOverrides == true` renderiza `_StudioLayout` (`studio-layout-group-layout.artwork`) en lugar de dos zonas.

---

## 7. Resultados de pruebas y análisis

| Comando | Código | Resultado exacto |
|---|---|---|
| `dart format lib/features/player/presentation/now_playing_screen.dart test/now_playing_layout_test.dart` | `0` | `Formatted 2 files (2 changed) in 0.39 seconds.` |
| `flutter analyze lib/features/player/presentation/now_playing_screen.dart test/now_playing_layout_test.dart` | `0` | `No issues found! (ran in 26.1s)` |
| `flutter test test/now_playing_layout_test.dart test/studio_preview_fidelity_test.dart test/studio_preview_geometry_test.dart` (1.ª ejecución) | `1` | **83/84 pasaron** (`studio_preview_fidelity_test.dart` y `studio_preview_geometry_test.dart` completos sin fallos; en el test nuevo de redimensionamiento, `physicalSize` tenía `+ 120` px extra por el `Expanded` de `_pumpPlayer`, causando que `1280×440` recibiera ~540 px de alto). |
| `dart format test/now_playing_layout_test.dart` (tras corregir `physicalSize` real) | `0` | `Formatted 1 file (0 changed) in 0.13 seconds.` |
| `flutter test test/now_playing_layout_test.dart` | `0` | **`00:26 +17: All tests passed!`** |

*(No se ejecutó la aplicación real ni se afirma validación visual física.)*

---

## 8. Riesgos o limitaciones pendientes

1. **Ausencia de `VISUAL-04D-01_AUDIT.md`:** el documento de referencia no existía en el disco; conviene confirmarlo o regenerarlo si tenía decisiones específicas adicionales. [C]
2. **Validación visual física pendiente:** no se ejecutó Polaris Music en Windows ni Android real para juzgar balance óptico, halos en portadas claras/oscuras, fluidez de redimensionamiento continuo ni nitidez tipográfica. [H]
3. **Sincronización con `StudioPreview`:** `studio_preview.dart` mantiene su propia implementación separada; deberá alinearse en una fase posterior (p. ej. VISUAL-04E) si se busca paridad visual en la vista previa de Studio. [C]
4. **Prueba `1280×440` y `960×600`:** en tests, `_SectionProbe` ocupa ~20 px de altura sobre `NowPlayingScreen`; en la app real el marco de ventana y `WindowTitleBar` (38 px) descuentan un alto similar. Conviene validar visualmente el borde exacto de `460 dp`. [H]
5. **Diff acumulado sin commit:** `now_playing_screen.dart` y `test/now_playing_layout_test.dart` acumulan cambios previos de `04B` y `04C-R` junto con `04D-02`.

---

## 9. Confirmación del aislamiento Android

- Ningún valor de `isAndroid` en `_PlayerLayout` (márgenes, `contentWidth`, `heightBudget`, `artworkSize`, `stageGap`, `infoGap`, `lyricsGap`) fue modificado.
- `_PlayerColumn`, `_LyricsPeek` (`pill: android`), `_AmbientArtworkHalo` (`player-ambient-halo`) y `_DynamicBackdrop(ambientPremium: true)` permanecen idénticos a VISUAL-04C-R.
- Las pruebas `Android Ambient Premium se adapta sin overflow y conserva los controles`, `Android permite títulos de dos líneas sin overflow`, `Android conserva las letras y oculta el halo mientras están visibles` y `Android en pantalla ancha y Studio con overrides mantienen su aislamiento` pasaron sin cambios.

---

## 10. Confirmación de que Studio y la reproducción no fueron alterados

- `_StudioLayout`, `_StudioGroup`, `_StudioFlex`, `NowPlayingStudioResolver`, el catálogo de componentes, los perfiles Android/Windows y la persistencia no se modificaron.
- Cuando `studio.hasLayoutOverrides` es `true`, `_StudioLayout` mantiene prioridad sobre la composición de dos zonas (cubierto por prueba).
- `PlayerController`, `AudioEngineService`, cola, favoritos, progreso, volumen, letras, gestos, tooltips y semántica no se alteraron.
- No se añadieron dependencias ni se tocaron workflows, `window_service.dart` ni archivos protegidos.
