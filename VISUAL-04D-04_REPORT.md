# POLARIS MUSIC — VISUAL-04D-04

## Cierre de P9 (`artwork.scale` en Windows dos zonas) y refuerzo de P3 (continuidad de subestados)

**Fecha:** 30 de diciembre de 2026.  
**Modo:** Cambios acotados de verificación y corrección mínima (un ajuste real de 1 expresión de cálculo en producción por defecto visual probado, más tests y limpieza del comentario corrupto ya señalado). Sin commit, sin push, sin limpieza del árbol de trabajo.  
**Alcance:** Windows dos zonas (Now Playing) y sus pruebas. No se realizó VISUAL-04E ni trabajo sobre Studio Preview dos zonas.

---

## 1. Estado inicial y final de Git

| Elemento | Estado inicial (antes de 04D-04) | Estado final (al cerrar este informe) |
|---|---|---|
| Rama | `main` | `main` (sin cambio) |
| Seguimiento | `## main...origin/main` | `## main...origin/main` (sin cambio; sin `fetch`/push que altere referencias) |
| `HEAD` | `f4e59d968c64b0c853b691066c76919f154a9cd2` | `f4e59d968c64b0c853b691066c76919f154a9cd2` (sin cambio) |
| Remoto `origin` | `https://github.com/KelvinSilva0207/Polaris-Music.git` (fetch/push) | Idéntico |
| Modificados preexistentes (`git status --short` ` M`) | 11 archivos (`app_shell.dart`, `now_playing_studio_resolver.dart`, `studio_component_editor_service.dart`, `library_layout.dart`, `now_playing_screen.dart`, `settings_screen.dart`, `stats_screen.dart`, `studio_component_editor.dart`, `studio_preview.dart`, `studio_screen.dart`, `now_playing_layout_test.dart`) | Los mismos 11 archivos (no aparece ningún archivo de código nuevo como modificado) |
| No rastreados preexistentes (`??`) | 17 entradas (7 `.md` de fases previas, `_temp_start.dart`, `lib/core/studio/_tmp_head.dart`, `update_service_original.dart`, y 7 ficheros de `test/`) | Esas 17 entradas intactas **más** el único entregable nuevo `VISUAL-04D-04_REPORT.md` (`18` no rastreados en total). Ningún archivo temporal de diagnóstico de esta fase queda en el repo |

Documentos leídos para contexto previo: `VISUAL-04D-02_REPORT.md`, `VISUAL-04D-02.1_REPORT.md`, `VISUAL-04D-02.2_AUDIT.md` y `VISUAL-04D-03_VALIDATION.md`. En particular, `VISUAL-04D-02.2_AUDIT.md` dejaba **P9** como «Pendiente (no bloqueante para 04D-02, sí para cierre fino)» y **P3** como «Corregido (con limitación de cobertura)» por no afirmar subestados internos (letras abiertas, estados internos de portada/letras, scroll) durante el resize.

**Restricciones respetadas:**
- Sin commit, sin push, sin reescritura de historia, sin `git add`, sin `git restore`/`checkout` ni borrado de archivos del usuario.
- `PlayerController` (`lib/features/player/domain/player_controller.dart`), `AudioEngineService`, base de datos/migraciones, `.github/workflows`, `windows/`, `pubspec.yaml`, `pubspec.lock` y `lib/core/services/update_service.dart`: **0 cambios** en esta fase (`git diff --stat` vacío sobre esas rutas).
- Sin dependencias nuevas; sin cambios en `android/`; sin tocar límites del modelo/catálogo de Studio.

---

## 2. P9 — Cobertura dedicada de `artwork.scale` en Windows dos zonas

### 2.1 Propiedad, límites y fórmulas reales (no inventados)

En `lib/core/studio/now_playing_component_catalog.dart:52-67`, el componente `NowPlayingComponentId.artwork` (`'now_playing.artwork'`, etiqueta «Carátula») define:

```dart
StudioPropertyDefinition.number(
  key: 'scale',
  label: 'Escala',
  description: 'Tamaño relativo dentro de los límites seguros.',
  defaultValue: 1.0,
  min: 0.7,
  max: 1.2,
),
```

La prueba nueva **lee `min`, `defaultValue` y `max` dinámicamente del catálogo real** mediante `NowPlayingComponentCatalog.byId(NowPlayingComponentId.artwork)?.property('scale')` (no escribe valores inventados; además comprueba que esos valores admitidos son `0.7`, `1.0` y `1.2`, que `StudioComponentEditorService.isValidValue(...)` los acepta y que `restoreScopeProperty` vuelve a `1.0` y limpia la marca `hasExplicitProperty`).

Cálculo real del escenario en `lib/features/player/presentation/now_playing_screen.dart`:
- `_WindowsDesktopMetrics` (líneas 82–145):
  - `twoZone = width >= 860 && height >= 460`; `full = width >= 1040 && height >= 600`.
  - `leftWidth = (usableWidth * (full ? 0.44 : 0.41)).clamp(220.0, 480.0)`.
  - `artworkSize = min(max(160, leftWidth - 8), innerHeight * (full ? 0.78 : 0.72)).clamp(190.0, 430.0)` (`innerHeight = max(180, height - 2*verticalPadding - 58)`).
- Ruta activa en `now_playing_screen.dart:595-618`:
  - `windowsTwoZone` es `true` solo en Windows, en `desktopMetrics.twoZone`, con `!studio.hasLayoutOverrides`.
  - `artwork.scale` es propiedad visual: no activa `hasLayoutOverrides` (verificado explícitamente en la prueba con `expect(studio.hasLayoutOverrides, isFalse)` y comprobando en el árbol la clave `player-windows-two-zone`).
  - `baseArtworkSize = windowsTwoZone ? desktopMetrics.artworkSize : layout.artworkSize` y `stageSize = (baseArtworkSize * studioArtworkScale).clamp(120.0, maxStageSize)`.

### 2.2 Defecto real encontrado durante la verificación y ajuste mínimo

La auditoría 04D-02.2 señalaba que el código ya multiplicaba por `studio.artworkScale` pero con clamp fijo `120..430`. Al medir en renderizado de widget (`flutter_tester`) con los valores admitidos del catálogo se demostró un **defecto visual real** no cubierto antes:

- En `960×600`, `baseArtworkSize = 340.824064` y `leftWidth = 348.824064`.
- Con `artwork.scale = 1.2` (valor admitido del catálogo), antes del ajuste `stageSize = (340.824064 × 1.2).clamp(120, 430) = 408.988877`, que supera `leftWidth`.
- La zona izquierda monta el escenario dentro de un ancho acotado (`SizedBox(width: leftWidth)` con `Center`), por lo que **recortaba solo la anchura** y deformaba la carátula: medida real antes del ajuste = **`348.8 × 409.0`** para el escenario (`_ArtworkStage` / `ArtworkGestures`) y **`338.8 × 399.0`** para la caja de imagen (`_ArtworkImage`), es decir, carátula **rectangular deformada** en lugar de cuadrada.

**Cambio mínimo aplicado** (`lib/features/player/presentation/now_playing_screen.dart:609-618`):

```dart
// En dos zonas el escenario vive en una columna de ancho leftWidth:
// Studio puede reducirlo o ampliarlo dentro de [120, 430], pero nunca
// por encima de ese ancho (si no, Center recorta solo el ancho y la
// carátula deja de ser cuadrada en escalas grandes como 1.2).
final double maxStageSize = windowsTwoZone
    ? math.min(430.0, desktopMetrics.leftWidth)
    : 420.0;
final double stageSize = (baseArtworkSize * studioArtworkScale)
    .clamp(120.0, maxStageSize)
    .toDouble();
```

Propiedades del ajuste:
- **No cambia límites del modelo ni del catálogo**: `min = 0.7`, `default = 1.0`, `max = 1.2` y el rango `[120, 430]` siguen intactos. Como `leftWidth` está en `[220, 480]`, `maxStageSize = min(430, leftWidth)` siempre pertenece a `[220, 430]` (dentro de `[120, 430]`).
- **Inalterado para escalas `<= 1.0`**: `baseArtworkSize <= leftWidth - 8`, por lo que `base * scale <= leftWidth` y el nuevo tope nunca reduce una escala `0.7` o `1.0`.
- **Cero impacto fuera de Windows dos zonas**: cuando `windowsTwoZone == false` (Android Ambient Premium, Windows compacto de una columna, fallback no dos-zonas, layouts de Studio con `hasLayoutOverrides`), `maxStageSize` es exactamente `420.0`, el literal que ya se usaba antes.

### 2.3 Evidencia de medición real tras el ajuste

Tamaños medidos sobre `find.byKey(ValueKey('artwork-7-squareRounded'))` (escenario) y caja `_ArtworkImage` (con `padding` de 5 dp por lado = `-10` dp, sin anillo circular en el tema por defecto `polarisVioletGlass`), todos cuadrados (`ancho == alto` dentro de `0.5` dp) y sin excepción (`tester.takeException() == null`):

| Viewport | `leftWidth` (aprox.) | Base medida (`1.0`) | `scale = 0.7` (escenario / imagen) | `scale = 1.0` (escenario / imagen) | `scale = 1.2` (escenario / imagen) | Motivo del tope en `1.2` |
|---|---|---|---|---|---|---|
| `900×500` | `327.02` | `296.64` | `207.6 / 197.6` | `296.6 / 286.6` | `327.0 / 317.0` | Tope de ancho de columna izquierda (`leftWidth`); antes deformaba en alto `355.97` |
| `960×600` | `348.82` | `340.824064` | `238.6 / 228.6` | `340.8 / 330.8` | `348.8 / 338.8` | Tope de ancho de columna izquierda; antes `348.8 × 409.0` (deformado) |
| `1200×620` | `467.93` | `409.344` | `286.5 / 276.5` | `409.3 / 399.3` | `430.0 / 420.0` | Tope global `430` (`base*1.2 = 491.21 > 430`) |
| `1280×800` | `480.0` | `430.0` | `301.0 / 291.0` | `430.0 / 420.0` | `430.0 / 420.0` | Tope global `430` (base ya topada en `430`) |
| `1920×1080` | `480.0` | `430.0` | `301.0` | `430.0` | `430.0` (cuadrada, verificado por aserciones) | Tope global `430` |

Comprobaciones incluidas en el test dedicado (verificadas en los 15 pares viewport × escala):
- `artwork.scale` realmente aplicado: en `0.7` reduce respecto a la base medida sin override (`< base - 1`); en `1.0` coincide con el perfil sin override; en `1.2` coincide con `(base × scale).clamp(120, min(430, leftWidth))` dentro de `1.0` dp y escala también la caja interna de imagen (`expected - 10` dentro de `1.0` dp).
- Proporción 1:1 (cuadrada) tanto en escenario como en caja de imagen.
- Sin invasión de la zona derecha: rectángulo completo de la carátula dentro de `player-windows-left-zone` (bordes `left/top/right/bottom` con tolerancia de `0.5` dp), `leftRect.right <= rightRect.left + 0.5`, `artRect.right <= rightRect.left + 0.5`, y bloque total dentro de `maxContentWidth = 1180` (`rightRect.right - leftRect.left <= 1180.5`).
- Controles esenciales presentes (`Anterior`, `Siguiente`), halo Windows `player-windows-ambient-halo` presente con letras cerradas y halo Android `player-ambient-halo` ausente.
- Restauración desde Studio: tras `restoreScopeProperty` sobre `artwork.scale` se obtiene `artworkScale == 1.0` y `hasExplicitProperty('now_playing.artwork', 'scale') == false`.

---

## 3. P3 — Refuerzo de continuidad de subestados (sin cambio de arquitectura)

Se añadieron dos pruebas de continuidad en `test/now_playing_layout_test.dart` que redimensionan el widget vivo (mutando `tester.view.physicalSize` y `tester.binding.setSurfaceSize` con `tester.pump()`, **sin** `pumpWidget(SizedBox.shrink())` entre pasos).

### 3.1 Lo que queda verificado

1. **Identidad de `NowPlayingScreen` y claves estables:**
   - `identical(tester.state(find.byType(NowPlayingScreen)), screenState)` es `true` en **todos** los pasos: dentro de la misma composición, cruzando umbrales `.compact`/`.windows`, saliendo temporalmente a composición no dos-zonas (`800×500`) y regresando a dos zonas (`1280×800`), y tras abrir/cerrar letras.
   - Claves de carátula/letras estables del track (`id = 7`): `artwork-7-squareRounded` cuando se muestra carátula y `artwork-lyrics-7` cuando están abiertas las letras. (Se corrigió en los tests nuevos el identificador inicial mal supuesto: `_track.id` del helper es `7`, no `1`.)
2. **Escalas no extremas conservadas en caliente:**
   - Con `artwork.scale = 0.8` se verifica resize continuo `1200×620` -> `1100×600` -> `960×600` (misma composición `.compact`: escenario `base×0.8` exacto y cuadrado, y **misma instancia `State` de `ArtworkGestures`**), cruce a `1280×800` -> `1920×1080` (`base = 430`, escenario `344×344` y `State` interno nuevo que pasa a conservarse estable dentro de `.windows`), salida a `800×500` (Windows compacto de una columna: `180 × 0.8 = 144×144`, sin dos zonas) y regreso a `1280×800` (`344×344` de nuevo, sin pérdida de escala).
   - Con `artwork.scale = 0.85` tras abrir y cerrar letras se verifica `430 × 0.85 = 365.5` (`365.5×365.5`) y continuidad del `State` de `ArtworkGestures` al redimensionar después a `1920×1080`.
3. **Letras abiertas / cerradas:**
   - Al tocar «Letras» (`_showLyrics` del `State` raíz), `ExpandedLyricsView` aparece **dentro de `player-windows-left-zone`**, `player-controls` permanece en `player-windows-right-zone`, `artwork-lyrics-7` existe y `player-windows-ambient-halo` desaparece.
   - Durante todos los redimensionamientos con letras abiertas (tanto dentro de `.windows` como cruzando a `.compact` y volviendo a `1280×800`) las letras **siguen abiertas** en la zona izquierda y los controles siguen en la derecha sin solaparse (`leftZone.right <= rightZone.left + 0.5`).
   - Al cerrar con tooltip `'Volver a la carátula'`, `ExpandedLyricsView` desaparece, vuelve `artwork-7-squareRounded` y reaparece el halo Windows.
4. **Posición de reproducción / progreso simulado:**
   - Con snapshot simulado a `position = 12 s`, `duration = 60 s`, las etiquetas `00:12` y `01:00` están presentes en todos los pasos de redimensionamiento (con letras abiertas y cerradas, en dos zonas y en compacto).
5. **Scroll de letras con offset real distinto de cero:**
   - Se extendió `_FakeLyricsService` con un parámetro opcional `lines` (y `_pumpPlayer` con `lyricLines` opcional), **conservando el fixture por defecto de 2 líneas** sin tocarlo para los 21 tests preexistentes. Con 40 líneas sincronizadas (marcas cada 2 s) existe scroll real (`maxScrollExtent` muy superior a `150` px; en el fixture de prueba de referencia era `2830.85` px).
   - Se fija offset manual `jumpTo(150)` (`pixels ≈ 150.0`). En `1920×1080` -> `1600×900` -> `1280×800` (misma composición `.windows`) se afirma y cumple:
     - `identical` del `State` de `ExpandedLyricsView` y del `State` de `LyricsPanel` respecto al inicial.
     - `identical` de la instancia `ScrollPosition` (`ScrollableState.position`) respecto a la inicial.
     - `pos.pixels` sigue siendo `150.0` (`±0.5`).

### 3.2 Limitaciones reales documentadas (sin expandir arquitectura)

- **Remontaje interno al cruzar umbrales de `_PlayerComposition`:** el contenedor de composición usa la clave preexistente `player-composition-${composition.name}` (determinada por `short = height < 640` y `wide = width >= 900`, o por salir/entrar de dos zonas en la estructura padre `_PlayerContent`). Al cambiar de tier (`1280×800` `.windows` -> `1200×620` o `960×600` `.compact` -> `1280×800`) los `State` internos de `ArtworkGestures`, `ExpandedLyricsView` y `LyricsPanel` **se recrean por diseño de esa clave existente**. Lo que sobrevive intacto es el `State` de `NowPlayingScreen`, su flag `_showLyrics`, la `ValueKey` de carátula/letras, la escala aplicada y el progreso. No se modificó el esquema de claves para no alterar comportamiento/animaciones preexistentes.
- **Offset manual arbitrario tras cruce de composición:** al recrearse `LyricsPanel`, `_LyricsPanelState` arranca con `_lastActive = null` y ejecuta su auto-centrado normal de apertura (`_scrollToActive` -> `Scrollable.ensureVisible` con duración de `420 ms` y `alignment` `0.42`/`0.5`) hacia la línea activa para la posición actual (`12 s`). Por ello, tras cruzar un breakpoint de composición, el píxel manual (`150 px`) se sustituye por el encuadre de la **línea activa** (en la prueba se verifica tras completar los `420 ms` que la línea activa calculada por `LrcDocument.activeIndexAt(12 s)` tiene rectángulo intersectando visiblemente el `LyricsPanel`, que `0 <= pixels <= maxScrollExtent` y que no hay excepciones). `PageStorageKey('polaris-lyrics')` sigue presente para el bucket de `PageStorage`. **Dentro de la misma composición sí se garantiza el offset manual exacto y la misma `ScrollPosition`** (el test lo demuestra).
- **Posición de reproducción simulada estática:** los tests usan `_SnapshotEngine` con posición fija a `12 s` (no reloj real del motor de audio); `PlayerController` y `AudioEngineService` no fueron tocados.
- **Carátula sin bytes de portada embebida en el fixture:** el `Track` de prueba no aporta imagen real, por lo que se mide la geometría y estructura de `_SquareArtwork` / `_ArtworkImage` (y gestos/estados), no el muestreo de píxeles de una foto.

---

## 4. Limpieza menor realizada

- El comentario duplicado/corrupto señalado en `VISUAL-04D-02.2_AUDIT.md` quedó normalizado en `test/now_playing_layout_test.dart:1143-1144`:
  ```dart
  // Primera composición: crea la instancia real de NowPlayingScreen sin
  // desmontar en los pasos siguientes; solo cambian las dimensiones de view.
  ```
- Codificación verificada por bytes del archivo: UTF-8 **sin BOM** (primeros bytes `105, 109, 112` = `imp` de `import`) y `0` caracteres de reemplazo U+FFFD. Los caracteres `�` que muestra la consola de PowerShell al hacer `Get-Content` son solo artefacto de decodificación de consola, no del archivo.

---

## 5. Pruebas y resultados

Salidas redirigidas a archivos de log en `%TEMP%` y leídas por cola (`Get-Content -Tail`) para evitar truncado del resultado.

| Comando | Resultado | Detalle |
|---|---|---|
| `dart format test/now_playing_layout_test.dart` | OK (`0` cambios en el chequeo final) | Archivo ya formateado tras la última edición |
| `flutter analyze --no-pub test/now_playing_layout_test.dart lib/features/player/presentation/now_playing_screen.dart lib/core/studio/now_playing_studio_resolver.dart lib/core/studio/studio_component_editor_service.dart lib/features/studio/presentation/studio_component_editor.dart lib/features/studio/presentation/studio_preview.dart` | **`No issues found!`** (`10.0 s`) | 0 errores, 0 warnings, 0 lints en los 6 ficheros relevantes |
| `flutter test --no-pub test/now_playing_layout_test.dart` | **`00:21 +24: All tests passed!`** | **21/21 preexistentes** + **3/3 nuevos**. Ninguna aserción preexistente debilitada ni eliminada (p. ej., `'la carátula cambia sin transición pero conserva los gestos'` sigue con `ValueKey('artwork-7-squareRounded')` intacto) |
| `flutter test --no-pub test/now_playing_layout_test.dart test/studio_component_catalog_test.dart test/studio_layout_engine_test.dart test/studio_now_playing_parity_test.dart test/studio_preview_fidelity_test.dart test/studio_preview_geometry_test.dart` | **`00:35 +123: All tests passed!`** | Línea base previa: **120/120** (`21` layout + `14` catálogo + `11` motor layout + `7` paridad + `67` fidelidad/geometría preview). Ahora: **120 previos + 3 nuevos = 123/123 PASS** (`0` fallos) |
| `flutter test --no-pub test/studio_stabilization_test.dart test/studio_navigation_test.dart test/visual_03a_studio_dropdowns_test.dart test/tray_mini_player_content_test.dart` | **`00:15 +22: All tests passed!`** | **22/22** extra de aislamiento de Studio, navegación, dropdowns de perfiles y mini reproductor de bandeja |

**Resumen:** 123/123 en la suite de referencia (supera la línea base 120/120 por los 3 casos nuevos), 22/22 en aislamiento extra, `flutter analyze` limpio. El único residual conocido es el aviso histórico de múltiples bases de datos en pruebas de drift (`studio_preview_geometry_test.dart`), sin fallos.

---

## 6. Aislamiento de Android Ambient Premium, Studio Preview, Windows compacto y perfiles guardados

1. **Android Ambient Premium (VISUAL-04C-R intacto):**
   - La condición `windowsTwoZone` solo es cierta en Windows; en Android `maxStageSize` sigue valiendo `420.0` y `baseArtworkSize` sigue siendo `layout.artworkSize` con sus fórmulas `isAndroid` (`62 %` del ancho, clamp `168–340`), sin tocar ninguna línea `isAndroid`, `_AmbientArtworkHalo`, `_PlayerColumn` ni `_LyricsPeek`.
   - Verde en los tests preexistentes de Android de `now_playing_layout_test.dart` (`Android Ambient Premium se adapta sin overflow y conserva los controles`, `Android permite títulos de dos líneas sin overflow`, `Android conserva las letras y oculta el halo mientras están visibles`, `Android en pantalla ancha y Studio con overrides mantienen su aislamiento`) y en los casos `android` de `studio_preview_geometry_test.dart` (`320×568`, `360×640`, `393×852`, `432×960` con escalas `1.0`, `1.4`, `2.0`).
   - Verificado además que en Windows el test nuevo afirma ausencia de `player-ambient-halo` y presencia de `player-windows-ambient-halo`.
2. **Studio Preview intacto:**
   - `lib/features/studio/presentation/studio_preview.dart` **no se editó** en 04D-04 (solo conserva su diff preexistente anterior a esta fase); sigue usando `studio.artworkScale.clamp(0.7, 1.2)` y sin componer dos zonas Windows (pendiente previsto para una fase futura tipo 04E, fuera de alcance aquí).
   - `studio_preview_fidelity_test.dart` y `studio_preview_geometry_test.dart` pasan (dentro de los `123/123`, `67` casos entre ambos) y `studio_now_playing_parity_test.dart` pasa (`7/7`).
   - `artwork.scale` sigue sin activar `hasLayoutOverrides`, por lo que `_StudioLayout` solo se activa cuando corresponde (verificado en los tests preexistentes `Android en pantalla ancha y Studio con overrides mantienen su aislamiento` y `Windows dos zonas da prioridad a alineacion explicita de Studio`).
3. **Windows compacto de una columna intacto:**
   - Para `800×500` (y cualquier tamaño con `windowsTwoZone == false`), `maxStageSize` es `420.0` (literal idéntico al previo), `stageSize` mantiene `clamp(120.0, 420.0)` y la disposición de una columna, sus medidas `_PlayerLayout` y el fondo (`windowsAmbient: windowsTwoZone`) siguen igual.
   - Comprobado en test vivo a `800×500` con escala `0.8` (`144×144`, sin `player-windows-two-zone`, sin excepciones) y al volver a `1280×800` recuperando dos zonas sin perder `artwork.scale`. También pasan los tests preexistentes `la composición responsive separa compacta, Android y Windows`, `Windows cambia de breakpoint al redimensionar sin excepciones` y `Windows iluminacion lateral depende de composicion activa`.
4. **Perfiles guardados y valores sin tocar:**
   - `now_playing_component_catalog.dart`, `now_playing_studio_resolver.dart` y `studio_component_editor_service.dart` **no se editaron** en esta fase (cero diff nuevo sobre sus límites o persistencia). Los tests de catálogo/editor/personalización/dropdowns de Studio (`studio_component_catalog_test.dart` 14/14, `studio_stabilization_test.dart`, `visual_03a_studio_dropdowns_test.dart` con selección, restauración y sincronización) pasan.
   - En runtime de pruebas solo se usa `FakeSettingsService` en memoria. No se ejecutó la aplicación real, por lo que **ningún perfil guardado en disco del usuario fue leído ni sobrescrito**.
   - `restoreScopeProperty` restaura el default `1.0` y limpia el marcador de propiedad explícita (comprobado en test para `0.7`, `1.0`, `1.2`).

---

## 7. Inspección visual en Windows — resultado y limitaciones

**Resultado honesto: NO se realizó validación visual en la ventana real de la aplicación Windows (`.exe` nativa sobre el compositor de Windows) y este informe no afirma haberla realizado.** Tampoco se cambió el escalado de pantalla del sistema operativo del usuario (100 % / 125 % / 150 %).

Detalle de viabilidad y del intento realizado:
- El entorno sí dispone de sesión interactiva de usuario (`SessionId = 1`, `UserInteractive = True`, `explorer.exe` en sesión 1) y `flutter devices` lista el dispositivo `windows`, pero **no existe build previo** en `build/windows`.
- Compilar y abrir la app real sobre el escritorio del usuario tendría efectos reales no deseados: usaría el directorio de datos real del usuario (`path_provider`), base de datos y perfiles guardados reales, y `PlayerController` crea un temporizador periódico de sesión (`3 s`) que persiste la sesión al reproducir/cerrar; además, probar 125 %/150 % reales en Windows implica cambiar el DPI de la pantalla del SO o la configuración por monitor del usuario, y controlar por automatización ciega una ventana visible puede interferir con su trabajo. Por prudencia y por la restricción de no alterar perfiles/valores guardados, **no se lanzó la app real**.
- Se intentó una alternativa no invasiva de inspección visual de imagen: un test temporal (`ZZ CAPTURE VISUAL 04D04`) que cargaba `Segoe UI` real de `C:\Windows\Fonts` vía `FontLoader` y capturaba PNG con `RenderRepaintBoundary.toImage` guardados en `%TEMP%\polaris_visual_04d04` (para luego leerlos visualmente). **Colgó** en la espera de finalización del motor gráfico dentro del `FakeAsync` de `flutter test` (0 PNGs escritos en ambos intentos, incluso envolviendo `FontLoader.load()` en `tester.runAsync`, con timeout de 4–5 min en cada uno).
  - Limpieza completa verificada tras el intento: se detuvieron únicamente los procesos de ese test colgado (`flutter_tester.exe`, `dart.exe`, `dartvm.exe` y shells del comando), se borró la carpeta temporal vacía de capturas, se eliminó íntegramente el bloque temporal y sus imports temporales del archivo de test, y se confirmó con `rg` (`0` coincidencias de `ZZ CAPTURE`, `ZZ PROBE`, `FontLoader`, `PolarisSegoe`, `CAPTURED`), `dart format` (`0` cambios), `flutter analyze` (`No issues found!`) y ejecución final de la suite (`123/123` PASS).

Lo que **sí** queda verificado (pruebas de widgets automatizadas con renderizado de árbol y layout reales de Flutter en `flutter_tester`, **sin** inspección visual de imagen ni compositor nativo):
- Resoluciones: `800×500`, `900×500`, `960×600`, `1100×600`, `1200×620`, `1280×800`, `1600×900`, `1920×1080` (más `1280×440` y tamaños móviles en tests preexistentes), midiendo rects, tamaños de carátula/imagen, no solapamiento de zonas, ancho máximo `1180` y ausencia de overflow/excepciones.
- Letras abiertas y cerradas, título/artista largos y escalado de texto `textScale` (`1.0` y `1.5` verificados en `960×600 mantiene accesibles controles esenciales y letras` y `Windows tolera título/artista largos, texto ampliado y letras en dos zonas`; también en tests preexistentes).
- Redimensionado en caliente continuo, maximización lógica (`1920×1080`) y conmutación entre composiciones.
- **Limitación explícita pendiente:** compositor nativo de Windows, materialización real de fuentes/imágenes en ventana del SO, escalado DPI del SO al `100 %`, `125 %` y `150 %` en ventana nativa, y comportamiento interactivo con ratón/maximización nativa de Windows siguen pendientes de una pasada manual en un perfil de pruebas aislado.

---

## 8. Archivos modificados en VISUAL-04D-04

Respecto al árbol inicial de esta fase (que ya venía sucio de 04B/04C-R/04D-02/04D-02.1), esta fase tocó **únicamente** dos archivos de código/tests y añadió este informe:

1. `lib/features/player/presentation/now_playing_screen.dart`
   - Único cambio de esta fase: líneas `609-618`, cálculo de `maxStageSize = windowsTwoZone ? math.min(430.0, desktopMetrics.leftWidth) : 420.0` y su comentario explicativo para `stageSize`. (El resto del diff de este archivo frente a `HEAD` pertenece a fases anteriores ya presentes al iniciar.)
2. `test/now_playing_layout_test.dart`
   - Líneas `1143-1144`: limpieza del comentario corrupto del test de resize.
   - Líneas `100-119`, `185`, `231`: soporte opcional de líneas LRC en el fake de tests (`lines` en `_FakeLyricsService`, `lyricLines` en `_pumpPlayer`); por defecto sigue devolviendo exactamente las 2 líneas originales, por lo que el fixture preexistente no cambia.
   - Imports añadidos al inicio (usados por los nuevos tests): `now_playing_component_catalog.dart` y `lyrics_panel.dart`.
   - Helpers locales dentro de `main()` y **3 tests nuevos** (sin tocar aserciones preexistentes):
     - `Windows dos zonas aplica artwork.scale (min/default/max) sin desbordes` (inicia en línea `1731-1732`).
     - `Windows dos zonas conserva artwork.scale al redimensionar en caliente` (línea `1926-1927`).
     - `Windows dos zonas conserva letras, progreso y scroll al redimensionar` (línea `2103-2104`).
3. `VISUAL-04D-04_REPORT.md` (nuevo, sin rastrear): este informe.

No quedan en el repositorio archivos temporales de esta fase (`ZZ PROBE`, `ZZ PROBE2`, `ZZ CAPTURE`, `_tmp_check.dart`, logs — estos últimos solo en `%TEMP%` fuera del repo). Los archivos temporales/dudosos **preexistentes** (`_temp_start.dart`, `lib/core/studio/_tmp_head.dart`, `update_service_original.dart`) siguen intactos sin borrar, conforme a la restricción de no eliminar archivos del usuario ni limpiar el árbol.

---

## 9. Riesgos y pendientes

1. **GIT-01 (consolidación/publicación en `origin/main`) sigue pendiente y sin autorización de commit/push.** Bloqueado además por la decisión pendiente del usuario sobre `lib/features/settings/presentation/settings_screen.dart` (línea `hintText` «Buscar ajustes…» con sospecha de mojibake en diff: excluir el archivo o autorizar normalización mínima) y por la exclusión obligatoria de temporales/dudosos (`_temp_start.dart`, `lib/core/studio/_tmp_head.dart`, `update_service_original.dart`, etc.). Nada de eso se tocó aquí.
2. **Límite geométrico con escalas grandes en ventanas dos zonas estrechas:** con `artwork.scale > 1.0` en tamaños próximos al mínimo de dos zonas (`900×500`, `960×600`), la carátula crece respecto a `1.0` (`296.6 -> 327.0` y `340.8 -> 348.8` dp) pero se topa en `leftWidth` para no deformarse ni invadir la zona derecha. Es la restricción segura intencional documentada en código, no un fallo de aplicación de `artwork.scale`.
3. **Estados efímeros internos al cruzar tiers `_PlayerComposition`:** remontan `ArtworkGestures`/`ExpandedLyricsView`/`LyricsPanel` por la clave `player-composition-<name>` preexistente (y `LyricsPanel` recentra la línea activa al montarse). Estado raíz, letras abiertas/cerradas, claves, progreso y escala sí se conservan. Cambiar ese esquema de claves queda fuera de alcance por riesgo de regresión.
4. **Observación P1 residual ya anotada en 02.2 (no afecta a P9):** en perfiles legados sin lista `explicitProperties`, un valor de *alineación* guardado igual al default del catálogo se interpreta como no explícito. `artwork.scale` no depende de `hasExplicitProperty` para aplicarse (`studio.artworkScale` multiplica directamente), por lo que P9 no tiene esa ambigüedad.
5. **`WindowService.normalMinimum` (`Size(940, 620)` según validaciones previas) no fue modificado:** en uso real con ese mínimo normal la ventana no baja de ahí salvo estado maximizado/ajustado por el SO, aunque el layout de dos zonas soporta sin desbordes tamaños menores (`900×500`) como defensa adicional.
6. **Inspección visual nativa pendiente:** falta comprobación visual en ventana Windows real con DPI del SO `100 %/125 %/150 %` (ver sección 7). Residuales documentales históricos: `VISUAL-04D-01_AUDIT.md` no existe; `studio_preview.dart` sigue sin previsualizar dos zonas (previsto para una fase posterior, no 04D-04).

---

## 10. Recomendación

1. **Dar P9 por cerrado en cobertura y comportamiento:** queda probado con valores reales del catálogo (`0.7`, `1.0`, `1.2`, leídos dinámicamente y restaurables a default) que la escala se aplica a la carátula en Windows dos zonas, conserva su proporción cuadrada gracias al tope mínimo `maxStageSize`, respeta `[120, 430]`, no desborda ni invade la zona derecha, sobrevive al resize en caliente (incluso cruzando composiciones y entrando/saliendo de dos zonas) y no altera Android Ambient Premium, Studio Preview, Windows compacto ni perfiles guardados.
2. **Dar el refuerzo solicitado de P3 por completado con las limitaciones documentadas:** quedan probados explícitamente `_showLyrics` (letras abiertas/cerradas), progreso simulado (`00:12`/`01:00`), identidad del `State` de `NowPlayingScreen` y de las `ValueKey` de carátula/letras, identidad del `State` de `ArtworkGestures` dentro de composición estable, e identidad de `LyricsPanel`/`ExpandedLyricsView`/`ScrollPosition` con offset manual no nulo (`150 px`) dentro de composición estable, documentando el comportamiento preexistente al cruzar tiers de composición sin tocar su arquitectura de claves.
3. **Antes de publicar GIT-01:**
   - Resolver la decisión sobre `settings_screen.dart` y hacer commit solo con **rutas explícitas** revisadas (nunca `git add -A`/`.`), excluyendo temporales/dudosos y archivos protegidos. No hacer commit/push hasta autorización expresa.
   - Como paso recomendado fuera de este entorno (o en ventana aparte usando un directorio de datos de pruebas aislado que no apunte a los perfiles reales del usuario), realizar una breve pasada visual manual en la app Windows real a `100 %`, `125 %` y `150 %` en `960×600`, `1280×800` y `1920×1080` con letras abiertas/cerradas y `artwork.scale = 1.2` para complementar la cobertura geométrica automatizada.

**Fin de VISUAL-04D-04.** Se detiene aquí el trabajo: sin `git add`, sin commit, sin push y sin limpieza de archivos del árbol.
