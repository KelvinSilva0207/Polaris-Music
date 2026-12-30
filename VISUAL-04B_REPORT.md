# POLARIS MUSIC — VISUAL-04B

## Preparación estructural del rediseño Ambient Premium

**Fecha:** 28 de diciembre de 2026.
**Ámbito:** estructura privada de composición de Now Playing real. No se implementó el rediseño visual completo.
**Clasificación:** **[C]** = confirmado en el código; **[H]** = hipótesis pendiente de ejecutar la app.

---

## 1. Estado Git inicial y final

### 1.1 Estado inicial [C]

- Ruta: `C:/Users/Usuario/Documents/Proyecto Programacion/Polaris-Music`.
- Rama: `main`.
- HEAD: `f4e59d968c64b0c853b691066c76919f154a9cd2` (`ci(studio): instalar headers nativos de Linux antes de ejecutar pruebas`).
- Remoto: `origin https://github.com/KelvinSilva0207/Polaris-Music.git`.
- Archivos modificados (preexistentes, sin confirmar en Git):
  - `lib/app/app_shell.dart`
  - `lib/features/library/presentation/library_layout.dart`
  - `lib/features/settings/presentation/settings_screen.dart`
  - `lib/features/stats_sync/presentation/stats_screen.dart`
  - `lib/features/studio/presentation/studio_preview.dart`
  - `lib/features/studio/presentation/studio_screen.dart`
  - `test/now_playing_layout_test.dart`
- Archivos sin seguimiento (preexistentes): `VISUAL-03C_COMPARATIVE_AUDIT.md`, `VISUAL-04A_NOW_PLAYING_DESIGN.md`, `VISUAL_AUDIT_REVIEW.md`, `_temp_start.dart`, `lib/core/studio/_tmp_head.dart`, `test/player_controller_test.dart`, `test/studio_preview_fidelity_test.dart`, `test/studio_preview_geometry_test.dart`, `test/support/fake_platform_player.dart`, `test/visual_02b_navigation_layout_test.dart`, `test/visual_03a_studio_dropdowns_test.dart`, `update_service_original.dart`.
- Diff inicial: 7 archivos modificados, `1339 insertions(+), 319 deletions(-)`. `studio_preview.dart` concentraba `1266` inserciones y `278` eliminaciones.

### 1.2 Estado final [C]

- Rama y HEAD sin cambios (`main`, `f4e59d9`).
- Estado final respecto al inicial: se añade `M lib/features/player/presentation/now_playing_screen.dart`; `test/now_playing_layout_test.dart` sigue modificado y ahora incluye las pruebas nuevas de esta fase; se añade `?? VISUAL-04B_REPORT.md`.
- El resto de archivos modificados y untracked permanece igual. Ningún archivo preexistente se restauró, eliminó ni sobrescribió fuera de los dos archivos de trabajo de esta fase.
- No se hizo commit, push, tag, release, reset, clean, stash ni checkout destructivo.

---

## 2. Resultado de la investigación de VISUAL-03E–03I

### 2.1 Qué hay realmente en el repositorio [C]

- **No existen informes** `VISUAL-03D`…`VISUAL-03I` en la raíz ni en el repositorio. Solo hay `VISUAL-03C_COMPARATIVE_AUDIT.md`, `VISUAL-04A_NOW_PLAYING_DESIGN.md` y `VISUAL_AUDIT_REVIEW.md`.
- `VISUAL-03C_COMPARATIVE_AUDIT.md` (sección 11) enumera **03D–03I como propuestas futuras**, no como fases ejecutadas. Por tanto, no hay un informe que documente sus resultados.
- En `HEAD` (`f4e59d9`), `studio_preview.dart` tiene **477 líneas** y contiene `SingleChildScrollView(physics: const NeverScrollableScrollPhysics())`: no tiene rama clásica/personalizada ni geometría nueva.
- En el árbol de trabajo, `studio_preview.dart` está **modificado y sin confirmar**: tiene **1465 líneas** (`+1266 / -278`), fecha 2026-12-27 01:07. Los tests `test/studio_preview_fidelity_test.dart` (1559 líneas, 2026-12-26 17:10) y `test/studio_preview_geometry_test.dart` (328 líneas, 2026-12-26 15:45) están **sin seguimiento**; no están en `HEAD`.
- Conclusión: los cambios acumulados de Studio Preview **sí existen**, pero están en el árbol de trabajo (modificados/untracked) y no en Git. El comentario de `VISUAL-04A` («no hay archivos de las fases 03E–03I») es correcto solo respecto a informes: no hay informes, pero sí código de esas fases en el árbol de trabajo.

### 2.2 Correspondencia por fase en el árbol de trabajo [C]

| Fase propuesta en 03C | ¿Presente? | Evidencia real |
|---|---|---|
| **03D — Paridad de la composición por defecto** | **Sí** | `studio_preview.dart` ramifica con `studio.hasLayoutOverrides`: `_classicContent` (claves `studio-preview-classic`, panel glass, transporte en fila, fila inferior) y `_layoutContent` (claves `studio-preview-custom`). Pruebas en `studio_preview_fidelity_test.dart`, grupo «layout predeterminado y personalizado (VISUAL-03D)». |
| **03E — Tamaño efectivo de pantalla y geometría** | **Parcial** | El marco se ajusta al `viewport` (ancho, alto útil, relación, tope `maxFrameHeight`), hay scroll con ratón/táctil, carátula cuadrada y suavizado del salto 1179→1180 px. Pero la resolución del layout sigue usando `designSizeFor` con tamaños fijos 393×852 y 1280×720, que era justamente lo que 03E pedía derivar del viewport. La matriz geométrica cubre 8 resoluciones y **no incluye 1600×900**. |
| **03F — Tema del jugador, tipografía y acabado** | **Parcial** | `_PreviewGlassSurface` replica el panel glass con `CompactStyleConfig.defaultsFor(CompactSurface.player)`; no lee el `CompactStyleConfig` vivo ni `CompactThemeScope`. El comentario del widget dice que «todavía no lee Diseños compactos (fase posterior)». No usa `Formatters.duration` ni reproduce cajas táctiles/TextButton reales. |
| **03G — Estados simulables** | **Parcial** | `StudioPreview` acepta `playing`, `sampleTitle` y `sampleArtist`. Solo se simula el icono play/pausa y los textos de muestra. `StudioScreen` no pasa `playing`. No hay simulación de favorito, aleatorio, repetir, buffering ni mute. |
| **03H — Alineación vertical y unificación opcional** | **Parcial / no unificada** | El preview aplica alineación vertical en `_layoutContent` (`mainAxisAlignment: _main(...)`) y tiene pruebas de ella. No comparte widget con el Now Playing real: la composición clásica del preview sigue duplicada. No hay aprobación ni informe de unificación. |
| **03I — Suite de paridad continua** | **No** | No existe harness común preview/real. `test/studio_now_playing_parity_test.dart` (tracked) solo prueba helpers del resolver. |

---

## 3. Diagnóstico de la arquitectura actual

### 3.1 Now Playing real (`lib/features/player/presentation/now_playing_screen.dart`) [C]

- `NowPlayingScreen` (`ConsumerStatefulWidget`) concentra estado local (`_showLyrics`, `_lastCoverAccent`), lectura de providers (`playerControllerProvider`, `themeConfigProvider`, `compactStyleProvider(CompactSurface.player)`, `nowPlayingStudioResolverProvider`, `artworkAccentProvider`) y toda la composición en `build`.
- Capas: `_DynamicBackdrop` → `LayoutBuilder(key: 'player')` → columna con `_PlayerTopBar` (alto 58) y `Expanded` con el contenido.
- `_PlayerLayout.fromConstraints`: umbrales `narrow < 380`, `short < 640`, `wide >= 900`, `compact = narrow || short`; calcula paddings, `contentWidth` (560/720), `artworkSize` (180–420), gaps y `headerWidth`.
- `_PlayerType.of`: deriva roles tipográficos del `TextTheme` del tema; título `titleLarge`/`headlineSmall`/`headlineMedium` según ancho.
- Construcción del cuerpo en `build`: crea `stage` (`_PlayerStage`, carátula con gestos o `ExpandedLyricsView`), `controls` (`_PlayerColumn`: `_GlassControlSurface` con progreso, transporte y fila inferior, más `_MoreFromArtist`, sueño y error) y `topBar`.
- Ramas de contenido antes de esta fase:
  1. `showLyrics`: `Column` con `stage` (`flex: 3`) y `controls` (`flex: 2`) en scroll.
  2. `studio.hasLayoutOverrides`: `_StudioLayout`, que arma los 16 slots con `_StudioGroup`/`_StudioFlex` y permite volumen inline.
  3. Clásica (`!hasLayoutOverrides`): `Column` centrada dentro de `Center > SingleChildScrollView > ConstrainedBox(maxWidth)` con `stage`, gap, `_TrackInfo`, gap, `_LyricsPeek` opcional, gap y `controls`.
- No existe rama por plataforma en la composición: Android y Windows usan la misma columna; `Platform.isWindows` solo decide la minimización.
- Contratos y claves protegidos por `test/now_playing_layout_test.dart`: `player`, `player-controls`, `player-transport`, `player-bottom-row`, `player-more`, `player-more-from-artist`, `player-top-bar`, tooltips (`Anterior`, `Siguiente`, `Cola (N)`, `Aleatorio`, `Repetir: …`, `Más controles del reproductor`, `Volver`, `Propiedades de la pista`), icono de pista y `ExpandedLyricsView`.

### 3.2 Studio Preview (`lib/features/studio/presentation/studio_preview.dart`) [C]

- `StudioPreview` recibe `scope` y `platform`; crea `NowPlayingStudioResolver(scope)` y resuelve con `designSizeFor(platform)` (393×852 Android, 1280×720 Windows).
- Marco `_PreviewFrame`: fondo degradado con tokens, scroll interno, `_classicContent` o `_layoutContent` según `hasLayoutOverrides`.
- Reimplementa la composición clásica (transporte en fila, fila inferior, panel glass con valores por defecto) y la personalizada (`_buildGroup`, `_component`, `_StudioFlex` equivalente con `Wrap`/`Column`).
- No lee `CompactStyleConfig` vivo ni `CompactThemeScope`; no controla reproducción real.
- Riesgo estructural: la composición clásica está duplicada entre preview y real. Cualquier cambio de composición en Now Playing debe replicarse allí (fase 04E).

### 3.3 Dependencias y restricciones [C]

- Composición ↔ tokens: `context.tokens` (`PolarisTokens`), `AppThemeConfig` (forma de carátula, tipo de progreso, paleta dinámica), `CompactStyleConfig.player` (radio, blur, opacidad, acento, fondo, forma).
- Composición ↔ Studio: `NowPlayingStudioResolver` (propiedades, visibilidad, opacidad, escala, alineación, layout resuelto), catálogo de 16 componentes y límites de opacidad/escala.
- Perfiles Android y Windows independientes en Studio (`StudioPlatformProfile`). No se tocaron.
- Restricciones geométricas vigentes: carátula `min(width·0.58, heightBudget)` con tope 180–420; play sin overrides `min(68, max(44, ancho_interior − 48·4 − 14))`; alturas fijas de cabecera 58 y fila inferior 40.
- Riesgos de duplicación: rama clásica/custom en dos archivos; si se separan composiciones Android/Windows sin un punto único, el preview y los tests pueden divergir; los tests de posición y las claves deben conservarse.

---

## 4. Archivos modificados y motivo

| Archivo | Cambio | Motivo |
|---|---|---|
| `lib/features/player/presentation/now_playing_screen.dart` | Se añadió `enum _PlayerComposition { compact, android, windows }`, `_PlayerLayout.compositionFor({required bool isDesktop})`, y los widgets privados `_PlayerContent`, `_LyricsComposition` y `_ClassicComposition`. `NowPlayingScreen.build` delega ahora el cuerpo en `_PlayerContent`. Se importó `TargetPlatform` y `defaultTargetPlatform` de `foundation`. | Separar las ramas de presentación (letras, layout personalizado de Studio y composición clásica) y dejar un punto explícito para las composiciones Android, Windows y compacta. No cambia la apariencia: las tres ramas clásicas dibujan la misma columna, con los mismos gaps, widgets, claves y orden. |
| `test/now_playing_layout_test.dart` | `_pumpPlayer` acepta `Size size` opcional (valor por defecto 420×520, igual que antes). Se añadió la prueba «la composición responsive separa compacta, Android y Windows». | Proteger la selección de composición y confirmar que `player-controls` sigue presente en cada rama. No se debilitó ni modificó ninguna expectativa existente. |
| `VISUAL-04B_REPORT.md` | Nuevo informe. | Entregable de la fase. |

**Sin cambios en esta fase:** `studio_preview.dart`, `studio_screen.dart`, `now_playing_studio_resolver.dart`, catálogo de componentes, tokens, `CompactStyleConfig`, `PlayerController`, `AudioEngineService`, audio/DSP, base de datos, migraciones, `update_service.dart`, workflows, perfiles y persistencia.

---

## 5. Estructura resultante

```
NowPlayingScreen.build
├─ _DynamicBackdrop
└─ LayoutBuilder('player')
   ├─ _PlayerLayout.fromConstraints
   ├─ _PlayerComposition (compact | android | windows)   ← nuevo
   ├─ stage (_PlayerStage) + controls (_PlayerColumn) + topBar (_PlayerTopBar)
   └─ Column: topBar + Expanded(_PlayerContent)          ← nuevo
      └─ _PlayerContent
         ├─ showLyrics → _LyricsComposition               ← nuevo (mismos flex 3/2 y scroll)
         ├─ studio.hasLayoutOverrides → _StudioLayout     ← sin cambios
         └─ clásica → Center > SingleChildScrollView > ConstrainedBox
            └─ _ClassicComposition(key: 'player-composition-<rama>')  ← nuevo
               └─ Column: stage → _TrackInfo → _LyricsPeek? → controls
```

- `_PlayerComposition`:
  - `compact` si `layout.compact` (ancho < 380 o alto < 640).
  - `windows` si la plataforma es Windows (`defaultTargetPlatform`) y `layout.wide` (ancho ≥ 900).
  - `android` en el resto.
- En esta fase las tres ramas devuelven la **misma** `Column` clásica. La única diferencia observable es la clave del `KeyedSubtree`: `player-composition-compact`, `player-composition-android` o `player-composition-windows`.
- Las claves existentes (`player`, `player-controls`, `player-transport`, `player-bottom-row`, `player-more-from-artist`, etc.) se conservan intactas.
- La rama de letras y la rama personalizada se movieron sin alterar sus constraints: el `Center > SingleChildScrollView > ConstrainedBox` sigue envolviendo el contenido clásico y el layout Studio.

---

## 6. Qué queda preparado para Android y Windows

- **Android:** la rama `android` y la rama `compact` ya tienen un lugar propio (`_ClassicComposition`). La fase 04C puede cambiar jerarquía, cabecera, carátula, fila meta+origen y asa de hoja dentro de esas ramas sin tocar estado, controles ni Studio.
- **Windows:** la rama `windows` se activa solo con plataforma Windows y ancho de escritorio. En 04B dibuja la columna clásica actual; 04D puede sustituir su interior por la composición de dos zonas y definir los umbrales finos (860/1000/560, etc.) en `compositionFor`.
- **Compacta:** se mantiene como rama separada reutilizable en teléfonos estrechos/bajos y ventanas bajas.
- **Classic y Custom:** `hasLayoutOverrides` sigue decidiendo antes de la composición clásica. `_StudioLayout`, `_StudioGroup`, `_StudioFlex`, sus claves (`studio-slot-*`, `studio-layout-group-*`) y el resolver no cambiaron.
- **Letras:** `_LyricsComposition` conserva el reparto `flex 3`/`flex 2` y el scroll de controles.
- **Contratos intactos:** identificadores públicos, perfiles Android/Windows, persistencia, resolución de layouts, tokens y `CompactStyleConfig` no se tocaron.

---

## 7. Tests ejecutados y resultados

Comando de Flutter: `/c/Users/Usuario/flutter/bin/flutter`.

### 7.1 Línea base (antes de los cambios) [C]

- `flutter test test/now_playing_layout_test.dart test/studio_preview_fidelity_test.dart test/studio_preview_geometry_test.dart`:
  - Resultado: **75 pruebas superadas**, 0 fallos (el primer intento agotó el tiempo durante `pub get`; la ejecución en segundo plano terminó con `+75: All tests passed!`).
- No se ejecutó `flutter analyze` en la línea base; la primera medición de análisis fue después de los cambios.

### 7.2 Después de los cambios [C]

- `flutter analyze lib/features/player/presentation/now_playing_screen.dart test/now_playing_layout_test.dart`:
  - Resultado: **No issues found!** (salida 0).
- `flutter test test/now_playing_layout_test.dart test/studio_preview_fidelity_test.dart test/studio_preview_geometry_test.dart`:
  - Resultado: **76 pruebas superadas**, 0 fallos (`+76: All tests passed!`, salida 0).
  - La prueba nueva es «la composición responsive separa compacta, Android y Windows»; verifica la clave de cada rama y la presencia de `player-controls`, además de ausencia de excepciones.
- `test/now_playing_layout_test.dart` ejecutado solo: 9 pruebas superadas.
- Pruebas de geometría y fidelidad de Studio ejecutadas: 67 pruebas superadas en conjunto.
- Comprobación manual de contratos por lectura y diff: claves existentes, tooltips, perfiles y archivos protegidos sin cambios.

### 7.3 No ejecutado

- Suite completa del proyecto.
- Ejecución real de la app en Android o ventana Windows.
- Casos de 1600×900 en geometría (no están en la matriz actual).

---

## 8. Riesgos pendientes

1. **Duplicación preview/real:** `studio_preview.dart` sigue teniendo su propia implementación de la composición clásica. Cuando 04C/04D cambien `_ClassicComposition`, el preview quedará desfasado hasta 04E. [C]
2. **Rama Windows aún sin dos zonas:** la estructura está separada, pero el interior de `windows` es idéntico a la columna. El beneficio visual llega en 04D. [C]
3. **Umbral `wide`:** `windows` usa el umbral actual de 900 px; la propuesta de 04A habla de 860 px. Ajustarlo en 04D requiere revisar pruebas de geometry/fidelidad. [C]
4. **Selección por plataforma en tests:** `compositionFor` usa `defaultTargetPlatform`; la prueba nueva lo sobrescribe y lo restaura. Cualquier prueba futura que fuerce tamaño debe recordar restaurar `debugDefaultTargetPlatformOverride`. [C]
5. **Letras y layout personalizado:** si el usuario tiene overrides, `_StudioLayout` sigue mandando incluso en Windows; la composición clásica de dos zonas solo aplicará sin overrides. Debe mantenerse así. [C]
6. **Personalización intacta pero acoplada a `_ClassicComposition`:** cualquier cambio en el orden de slots de la rama clásica debe conservar `lyricsPeek`, `TrackInfo` y las claves de Studio que el preview replica. [C]
7. **Riesgos visuales de las fases siguientes [H]:** contraste en temas claros, texto escalado 1.4–2.0, ventanas bajas 800×420, áreas táctiles de 44–48 dp y fluidez de blur/halos. No se validaron ejecutando la app.

---

## 9. Qué falta para VISUAL-04C (Android)

1. Aplicar la nueva jerarquía dentro de `_ClassicComposition`/rama Android y compacta: cabecera más baja, presupuesto de carátula, fila meta+origen, pastilla de letras y asa «Más del artista».
2. Decidir si la asa vive dentro de `_PlayerColumn` o en la composición, sin romper la hoja `_MoreFromArtistSheet` ni el volumen.
3. Mantener intactas las claves, tooltips y gestos que protegen `now_playing_layout_test.dart`.
4. Actualizar expectativas solo si el cambio visual es deliberado, y añadir pruebas para 320×568, 360×640, 393×852 y texto 1.4.
5. Sincronizar después `studio_preview.dart` en 04E; no antes de estabilizar la composición clásica.
6. No iniciar 04C automáticamente; requiere revisión de este informe.

---

## 10. Confirmación de operaciones Git y publicación

- No se ejecutó `git reset`, `git clean`, `git stash`, checkout destructivo ni restauración de archivos modificados.
- No se eliminaron archivos untracked.
- No se sobrescribió trabajo preexistente: los cambios de esta fase se limitan a `now_playing_screen.dart`, `test/now_playing_layout_test.dart` y el nuevo `VISUAL-04B_REPORT.md`.
- No se hizo commit, push, tag, release ni publicación.
- No se introdujeron dependencias nuevas.
- No se modificó `lib/core/services/update_service.dart`, `PlayerController`, `AudioEngineService`, audio/DSP, base de datos, migraciones ni workflows.
