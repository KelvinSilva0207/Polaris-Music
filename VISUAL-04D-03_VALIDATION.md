# POLARIS MUSIC — VISUAL-04D-03

## Auditoría independiente de Windows Ambient Premium

**Fecha:** 28 de diciembre de 2026.  
**Modo:** Solo lectura (únicamente se creó este informe; no se modificó código fuente ni tests).  
**Base auditada:** `main`, `HEAD = f4e59d968c64b0c853b691066c76919f154a9cd2`, con cambios sin confirmar de `04B`, `04C-R` y `04D-02`.

---

## 1. Hallazgos confirmados (lo que sí cumple)

1. **Separación entre plataforma y geometría:** `NowPlayingScreen.build` separa `isAndroid`, `isWindows` y `_WindowsDesktopMetrics.fromConstraints(constraints)` de `_PlayerLayout.compositionFor(isDesktop: isWindows)`. En `960×600`, Windows activa dos zonas compactas sin alterar las claves de `_PlayerComposition`.
2. **Aislamiento de Android (VISUAL-04C-R):** verificado por `git diff` y por pruebas:
   - Todos los valores `isAndroid` en `_PlayerLayout` (padding, `contentWidth`, `heightBudget`, `artworkSize`, `stageGap`, `infoGap`, `lyricsGap`) pertenecen al trabajo previo de 04C-R y no fueron tocados por 04D-02.
   - `_PlayerColumn`, `_LyricsPeek` (`pill: android`), `_AmbientArtworkHalo` (`player-ambient-halo`) y `_DynamicBackdrop(ambientPremium: true)` permanecen intactos.
   - En `1280×800`, Android **no** activa `_WindowsTwoZoneComposition` ni `player-windows-ambient-halo`.
3. **Aislamiento de Studio, reproducción y archivos protegidos:**
   - `git diff --stat lib/core/ lib/app/ windows/ .github/ test/studio_component_catalog_test.dart test/studio_layout_engine_test.dart test/studio_now_playing_parity_test.dart` confirma **0 cambios** en `lib/core/` (`PlayerController` no está en `lib/core/` pero tampoco aparece en `git status`), `windows/`, `.github/` y tests de Studio. El único diff dentro de ese comando fue `lib/app/app_shell.dart` (`+9/-5`, preexistente desde antes de 04B).
   - `_StudioLayout` mantiene prioridad cuando `studio.hasLayoutOverrides == true` (confirmado por código y test).
   - `WindowService.normalMinimum = Size(940, 620)` no fue modificado.
   - No se añadieron dependencias.
4. **Reutilización de componentes y callbacks:** `_WindowsTwoZoneComposition` reutiliza `_PlayerStage`, `_TrackInfo`, `_LyricsPeek`, `_PlayerColumn`, `_PlayerTopBar` y `_DynamicBackdrop`, conservando reproducción, cola, favoritos, progreso, volumen (en hoja), letras, gestos, tooltips y semántica.
5. **Letras abiertas/cerradas en dos zonas:** al abrir letras, `ExpandedLyricsView` ocupa la zona izquierda, `player-windows-ambient-halo` se oculta y `_PlayerColumn` permanece en la zona derecha. Al cerrar letras, el halo reaparece.
6. **Análisis estático y pruebas existentes:** `flutter analyze` limpio y **116/116** pruebas focalizadas superadas.

---

## 2. Problemas encontrados (priorizados)

| Severidad | ID | Problema real verificado | Ubicación |
|---|---|---|---|
| **Media** | P1 | **Overrides de alineación de Studio ignorados en Windows dos zonas:** `_TrackInfo` con `alignStart: true` fuerza `TextAlign.left` en título, artista y metadatos aunque el usuario haya personalizado `title.alignment`, `artist.alignment` o `metadata.alignment` en Polaris Studio **sin** cambiar el layout (`studio.hasLayoutOverrides` solo evalúa `!layout.isDefault`). | `now_playing_screen.dart:2391–2405` |
| **Media** | P2 | **Resplandor lateral izquierdo activo también en modo columna de Windows:** `NowPlayingScreen.build` pasa `windowsAmbient: isWindows` a `_DynamicBackdrop` en lugar de `windowsTwoZone`. En `800×500` y `360×520` (fallback a una columna centrada), el gradiente lateral en `Alignment(-0.52, -0.04)` se pinta asimétricamente detrás de una carátula centrada. | `now_playing_screen.dart:576–582` |
| **Media** | P3 | **Falso positivo parcial en el test de redimensionamiento:** `Windows cambia de breakpoint al redimensionar sin excepciones` ejecuta `await tester.pumpWidget(const SizedBox.shrink());` entre cada paso, por lo que **destruye y remonta** `NowPlayingScreen` en vez de redimensionar el widget vivo y comprobar preservación de estado (`_showLyrics`, `_lastCoverAccent`). | `test/now_playing_layout_test.dart:1110–1135` |
| **Media** | P4 | **Posible ocultamiento por scroll no detectado en estrés (`960×600 @ 1.5`):** `rightZone` envuelve `rightColumn` en `SingleChildScrollView`, que absorbe cualquier exceso vertical sin lanzar excepción de overflow. La prueba solo comprueba `tester.takeException() == null`, sin verificar si controles esenciales o `player-bottom-row` siguen visibles sin scroll. | `now_playing_screen.dart` (`_WindowsTwoZoneComposition`) y `test/now_playing_layout_test.dart:1158–1175` |
| **Baja** | P5 | **Tamaños efectivos de test desplazados ~20 dp por `_SectionProbe`:** `_pumpPlayer` sitúa `const _SectionProbe()` encima de `Expanded(child: SizedBox(width: size.width, height: size.height, child: NowPlayingScreen()))`. Como `Expanded` impone restricciones `tight`, `NowPlayingScreen` recibe `physicalSize.height - alto(_SectionProbe)` (~`580 dp` en `960×600`, ~`420 dp` en `1280×440`, ~`780 dp` en `1280×800`). | `test/now_playing_layout_test.dart:230–248`, `970–1135` |
| **Baja** | P6 | **Aserción de ancho total incompleta en dos zonas:** el test comprueba `leftRect.width + rightRect.width <= 1180.5` omitiendo `zoneGap`. Lo exacto es `rightRect.right - leftRect.left <= 1180.5`. | `test/now_playing_layout_test.dart:1025–1030` |
| **Baja** | P7 | **Desalineación horizontal leve entre `topBar` y las dos zonas en `1280×800`+:** `topBar` usa `headerWidth = innerWidth + horizontalPadding * 2` (`innerWidth = 1180`), mientras la `Row` centrada ocupa `leftWidth + zoneGap + rightWidth` (`480 + 53.1 + 560 = 1093.1` en `1280×800`), dejando ~`43 dp` por lado entre los bordes de la cabecera y los bordes del contenido. | `now_playing_screen.dart` (`_WindowsDesktopMetrics`) |
| **Baja** | P8 | **Saltos discretos al cruzar `1040×600`:** el cambio booleano `full` varía de golpe `leftFraction` (`0.41 → 0.44`), `maxByHeight` (`0.72 → 0.78`), `infoGap` (`8 → 12`), `lyricsGap` (`10 → 18`) y `compact` (`true → false`). No es grave, pero no es estrictamente continuo. | `now_playing_screen.dart` (`_WindowsDesktopMetrics`) |
| **Baja** | P9 | **Sin prueba dedicada de `artwork.scale` en Windows dos zonas:** tampoco se valida en el widget real que el `topBar` alinee el álbum o que el cambio de `textScale` en `1280×800` mantenga visibles los controles sin scroll. | `test/now_playing_layout_test.dart` |

---

## 3. Diferencias entre `VISUAL-04D-02_REPORT.md` y el código/tests reales

1. **«Fórmulas continuas para evitar saltos bruscos al redimensionar» (§4 del informe):** parcialmente inexacto — `horizontalPadding`, `verticalPadding` y `zoneGap` sí son continuos, pero `leftFraction`, `maxByHeight`, `infoGap`, `lyricsGap` y `compact` saltan de forma discreta al cruzar `width == 1040` o `height == 600` (ver P8).
2. **«`windowsAmbient` exclusivo de la composición de escritorio» (§5):** impreciso — el flag pasado a `_DynamicBackdrop` es `isWindows`, no `windowsTwoZone`, por lo que también se pinta en ventanas Windows estrechas en modo columna (ver P2).
3. **«Redimensionamiento continuo probado» (§6):** el test remonta desde cero (`pumpWidget(SizedBox.shrink())`) entre cada paso, no redimensiona el estado vivo (ver P3).
4. **«`960×600` y `1280×440` probados» (§6–7):** debido a `_SectionProbe` dentro de `_pumpPlayer`, los altos efectivos recibidos por `NowPlayingScreen` fueron aproximadamente `580 dp` y `420 dp`, respectivamente (ver P5).
5. **Diff acumulado en `now_playing_screen.dart`:** el `git diff --stat` total muestra `1160 insertions(+), ...` frente a `577 insertions(+), 176 deletions(-)` previos (04B + 04C-R). El incremento de 04D-02 fue **+583 líneas** aprox. (código + formateo), no solo el resumen conceptual breve del informe.

**Separación clara del diff en `now_playing_screen.dart`:**
- **Preexistente (04B + 04C-R):** `_PlayerComposition`, `isAndroid` en `_PlayerLayout`, `_PlayerContent`, `_LyricsComposition`, `_ClassicComposition`, parámetro `android` en `_PlayerColumn`/`_GlassControlSurface`/`_PlayerBottomRow`/`_PlayerTopBar`/`_TrackInfo`/`_ProgressSection`/`_CleanProgress`/`_TransportControls`, `_LyricsPeek(pill:)`, `_AmbientArtworkHalo` y `_DynamicBackdrop(ambientPremium:)`.
- **Nuevo en 04D-02:** `_WindowsDesktopMetrics`, `_WindowsTwoZoneComposition`, `_WindowsAmbientArtworkHalo`, `isWindows`/`windowsTwoZone` en `NowPlayingScreen.build` y `_PlayerContent`, `alignStart`/`showAlbum` en `_TrackInfo` y `windowsAmbient` en `_DynamicBackdrop`.

---

## 4. Resultados de análisis y pruebas (re-ejecutados en esta auditoría)

| Comando | Código | Resultado exacto |
|---|---|---|
| `flutter analyze lib/features/player/presentation/now_playing_screen.dart test/now_playing_layout_test.dart` | `0` | **`No issues found! (ran in 24.0s)`** |
| `flutter test test/now_playing_layout_test.dart test/studio_component_catalog_test.dart test/studio_layout_engine_test.dart test/studio_now_playing_parity_test.dart` | `0` | **`00:18 +49: All tests passed!`** (`now_playing_layout_test`: 17/17; `studio_component_catalog_test`: 14/14; `studio_layout_engine_test`: 11/11; `studio_now_playing_parity_test`: 7/7) |
| `flutter test test/studio_preview_fidelity_test.dart test/studio_preview_geometry_test.dart` | `0` | **`00:21 +67: All tests passed!`** |
| `git diff --stat lib/core/ lib/app/ windows/ .github/ test/studio_component_catalog_test.dart test/studio_layout_engine_test.dart test/studio_now_playing_parity_test.dart` | `0` | Solo `lib/app/app_shell.dart` (`+9/-5`, preexistente). Resto: sin cambios. |

*(Total re-ejecutado en esta auditoría: **116/116 pruebas en verde** y `flutter analyze` con 0 issues.)*

---

## 5. Revisión visual real en Windows

**No ejecutada.** En esta auditoría de solo lectura no se lanzó la aplicación compilada en Windows ni se capturaron pantallas para **940×620**, **1280×800**, **1600×900** ni **1920×1080**. Por tanto, no se declara validación visual física de proporciones, contraste, halos ni fluidez al arrastrar la ventana.

---

## 6. Riesgos pendientes

1. Si un usuario personaliza `title.alignment` / `artist.alignment` / `metadata.alignment` en Studio sin alterar el layout, Windows dos zonas no respetará esa alineación (P1).
2. En ventanas Windows estrechas (`< 860` o `< 460` de alto), el resplandor lateral izquierdo queda descentrado respecto a la columna clásica (P2).
3. Sin validación visual real en `940×620` (mínimo normal) y `960×600 @ 1.5`, existe riesgo de que la zona derecha requiera scroll en ventanas compactas con texto grande (P4).
4. `VISUAL-04D-01_AUDIT.md` sigue ausente en el repositorio.
5. `studio_preview.dart` sigue sin mostrar el layout de dos zonas de Windows (previsto para una fase posterior tipo 04E).
6. El árbol de trabajo acumula cambios sin commit de múltiples fases (`04B`, `04C-R`, `04D-02`, además de los demás archivos modificados).

---

## 7. Recomendación

**CORREGIR (ajustes pequeños y dirigidos antes de aprobar definitivamente VISUAL-04D-02 y pasar a VISUAL-04E).**

La arquitectura general es limpia, segura, aislada de Android y Studio, y compila/pasa 116/116 pruebas. Sin embargo, antes de cerrarla recomiendo una micro-ronda de corrección (`04D-02.1`) que resuelva únicamente:
1. **P1:** en `_TrackInfo`, respetar overrides explícitos de `studio.*Align` aunque `alignStart == true` (p. ej. usando alineación izquierda solo cuando no haya override explícito del usuario, o comprobando el valor guardado).
2. **P2:** pasar `windowsAmbient: windowsTwoZone` (no `isWindows`) a `_DynamicBackdrop` para que el resplandor lateral izquierdo aparezca solo con dos zonas.
3. **P3, P4, P5, P6:** reforzar `test/now_playing_layout_test.dart` para: redimensionar **en caliente** sin desmontar el widget, descontar o aislar `_SectionProbe` al fijar tamaños exactos, comprobar `rightRect.right - leftRect.left <= 1180.5`, y verificar visibilidad sin scroll en `1280×800` y `940×620`.
4. **Opcional (P7–P8):** alinear `topBar` con el ancho real de la `Row` (`leftWidth + zoneGap + rightWidth + horizontalPadding * 2`) y suavizar el salto en `1040×600`.

Después de eso, ejecutar una **revisión visual real en Windows** (`940×620`, `1280×800`, `1600×900`, `1920×1080`) antes de iniciar VISUAL-04E.

---

## 8. Confirmación de restricciones

- Solo lectura sobre código y pruebas; únicamente se creó `VISUAL-04D-03_VALIDATION.md`.
- No se corrigió ningún problema todavía.
- No se realizó commit, push, tag, release ni operación Git destructiva.
- No se inició VISUAL-04E.
