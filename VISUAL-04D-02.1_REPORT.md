# POLARIS MUSIC — VISUAL-04D-02.1

## Corrección dirigida de `VISUAL-04D-03_VALIDATION.md` sobre Windows Ambient Premium

**Fecha:** 28 de diciembre de 2026.  
**Rama:** `main` · **HEAD:** `f4e59d968c64b0c853b691066c76919f154a9cd2`  
**Remoto:** `origin https://github.com/KelvinSilva0207/Polaris-Music.git`

---

## 1. Objetivo y Alcance

Corregir con precisión los hallazgos de `VISUAL-04D-03_VALIDATION.md` (P1–P8) sobre el árbol ya modificado por `04B`, `04C-R` y `04D-02`, **sin reescribir Now Playing**, sin añadir dependencias y sin tocar Android Ambient Premium aprobado ni los componentes protegidos. Se entrega este informe y se detiene para revisión; **no se inicia VISUAL-04E ni VISUAL-05**.

`VISUAL-04D-01_AUDIT.md` continúa ausente en el repositorio; como en la fase anterior se usaron `VISUAL-04A_NOW_PLAYING_DESIGN.md`, `VISUAL-04B_REPORT.md`, `VISUAL-04D-02_REPORT.md`, `VISUAL-04D-03_VALIDATION.md` y el diff vigente como referencia.

---

## 2. Estado Git

Antes de esta ronda (`04D-02.1`) había **8 archivos modificados** y **17 sin seguimiento** preexistentes. No se ejecutaron `git reset`, `git clean`, `git stash`, checkout destructivo, commit, push, tag ni release.

Tras la ronda hay **11 archivos modificados** (los 8 previos + 3 nuevos) y los mismos **17 sin seguimiento**:

| Archivo | Cambio en 04D-02.1 |
|---|---|
| `lib/features/player/presentation/now_playing_screen.dart` | Modificado (P1, P2, P7) |
| `test/now_playing_layout_test.dart` | Modificado (P1–P7: pruebas nuevas y corregidas) |
| `lib/core/studio/now_playing_studio_resolver.dart` | **Nuevo en esta ronda**: `hasExplicitProperty` (P1) |
| `lib/core/studio/studio_component_editor_service.dart` | **Nuevo en esta ronda**: marcador de propiedades editadas y `restoreScopeProperty` (P1) |
| `lib/features/studio/presentation/studio_component_editor.dart` | **Nuevo en esta ronda**: usar `restoreScopeProperty` al restaurar una propiedad (P1) |

Archivos preexistentes modificados **sin tocar en 04D-02.1**: `lib/app/app_shell.dart`, `lib/features/library/presentation/library_layout.dart`, `lib/features/settings/presentation/settings_screen.dart`, `lib/features/stats_sync/presentation/stats_screen.dart`, `lib/features/studio/presentation/studio_preview.dart`, `lib/features/studio/presentation/studio_screen.dart`.

---

## 3. Hallazgos tratados

| ID | Estado | Cambio / evidencia |
|---|---|---|
| **P1** Alineación de Studio ignorada en dos zonas | **Corregido** | `NowPlayingStudioResolver.hasExplicitProperty(componentId, key)` distingue una edición explícita del valor por defecto del catálogo. `_TrackInfo` aplica `TextAlign.left` solo cuando `alignStart == true` y no hay override explícito de `title.alignment` / `artist.alignment` / `metadata.alignment`; ante override explícito adapta `CrossAxisAlignment` y da ancho completo al texto para que `TextAlign` tenga efecto real. Para no alterar el esquema ni la persistencia de perfiles Studio, el marcador se guarda en el `extra` ya existente de `StudioComponentConfig` (`explicitProperties`), que hace round-trip sin cambios de migración; `StudioComponentEditorService.restoreScopeProperty` limpia el marcador al pulsar «Restaurar propiedad». Perfiles persistidos antes del marcador siguen funcionando por comparación con el default del catálogo. Prueba dedicada: default sin personalizar, default tras `normalizedScope`, izquierda/centro/derecha explícitos y restauración, verificando `TextAlign` de título, artista y álbum y `CrossAxisAlignment` de la columna. |
| **P2** Resplandor lateral en modo columna de Windows | **Corregido** | `NowPlayingScreen.build` pasa `windowsAmbient: windowsTwoZone` (y no `isWindows`) a `_DynamicBackdrop`; `ambientPremium: isAndroid` permanece intacto. Prueba dedicada: resplandor presente en `1280×800` (dos zonas), ausente en `800×500` (compacto), `1280×440` (vertical) y Android `1280×800`, donde además se verifica que `player-ambient-halo` sigue presente. Sin regresiones en los parámetros de `_DynamicBackdrop`. |
| **P3** Falso positivo por remontaje en el test de breakpoints | **Corregido** | `test/now_playing_layout_test.dart` inicializa `tester.binding.setSurfaceSize(steps.first.size)` + `expand: true` y en cada pasomuta `tester.view.physicalSize` y `setSurfaceSize` **sin** `pumpWidget(SizedBox.shrink())`, verificando `identical(tester.state(find.byType(NowPlayingScreen)), initialState)`, una sola instancia montada, cambio de `player-windows-two-zone` y ausencia de excepciones en `1920×1080`, `1280×800`, `960×600`, `800×500`, `1280×440` y vuelta a `1280×800`. |
| **P4** Posible ocultamiento por scroll en `960×600 @ 1.5` | **Verificado sin defecto demostrable; prueba reforzada** | Se comprobó a `textScale` 1.0 y 1.5 que en `960×600` están presentes título, artista, `00:12`, `01:00`, «Anterior», play, «Siguiente», «Letras» y `player-bottom-row`, y que `player-transport` y `player-bottom-row` terminan dentro de `600.5 dp` **sin scroll** (`rightZone.bottom <= 600.5`), además de `ensureVisible(Siguiente)` sin excepción. No se redujeron tamaños de forma arbitraria ni se modificó la producción para este punto. |
| **P5** Desplazamiento ~20 dp por `_SectionProbe` | **Corregido** | `_pumpPlayer` incorpora `showProbe` y `expand`; los escenarios que exigen tamaños geométricos exactos usan `showProbe: false` y el test de redimensionamiento usa `expand: true`, de modo que `NowPlayingScreen` recibe literalmente el `Size` solicitado. |
| **P6** Aserción de ancho total incompleta | **Corregido** | La aserción pasó de `leftRect.width + rightRect.width <= 1180.5` a `rightRect.right - leftRect.left <= 1180.5`, incluyendo `zoneGap`. |
| **P7** Desalineación de `topBar` (~43 dp por lado en `1280×800`) | **Corregido** | `_WindowsDesktopMetrics` expone `rowWidth = leftWidth + zoneGap + rightWidth` y `headerWidth = math.min(rowWidth, innerWidth + horizontalPadding * 2)`, de modo que la cabecera se centra sobre el bloque real de dos zonas. Prueba dedicada verifica en `1280×800` que `topBarRect.left`/`right` coinciden con `leftRect.left`/`rightRect.right` dentro del padding propio de 8 dp del `_PlayerTopBar`. |
| **P8** Saltos discretos al cruzar `1040×600` | **No es defecto real demostrable (documentado)** | El booleano `full` (`width >= 1040 && height >= 600`) alterna deliberadamente entre dos modos de densidad: dos zonas compactas (`leftFraction 0.41`, `maxByHeight 0.72`, `infoGap 8`, `lyricsGap 10`, `compact: true`) y dos zonas estándar (`0.44`, `0.78`, `12`, `18`, `compact: false`). `horizontalPadding`, `verticalPadding`, `zoneGap` y `artworkSize` ya son continuos. La evidencia de las pruebas no muestra overflow, controles ocultos ni rotura de estado al cruzar el breakpoint (`960×600 @ 1.5` y redimensionamiento en caliente). Interpolar estos valores obligaría a recalibrar tamaño de portada y espaciados ya validados sin un fallo observable que justifique el riesgo de regresión; se conserva el breakpoint explícito. |
| **P9** Sin prueba dedicada de `artwork.scale` / `topBar` / `textScale` en dos zonas | **Pendiente (fuera del alcance P1–P8)** | No se añadió cobertura nueva para `artwork.scale` en dos zonas en esta micro-ronda. Sí quedaron cubiertos el alineamiento de `topBar` (P7) y el `textScale` en `960×600` (P4). |

---

## 4. Aislamiento y restricciones

- **Android Ambient Premium (VISUAL-04C-R) idéntico:** no se modificaron los valores `isAndroid` de `_PlayerLayout`, `_PlayerColumn`, `_LyricsPeek(pill: android)`, `_AmbientArtworkHalo` ni `_DynamicBackdrop(ambientPremium: isAndroid)`. La prueba de iluminación confirma halo Android y ausencia de resplandor lateral Windows en Android.
- **Studio:** `studio.hasLayoutOverrides` conserva su prioridad sobre la composición de dos zonas (prueba existente en verde). No se modificaron `studio_preview.dart`, `studio_screen.dart`, `studio_personalization*.dart`, `studio_component_config.dart`, `now_playing_layout.dart` ni el catálogo de componentes; el único metadato nuevo es `extra['explicitProperties']`, escrito por el editor existente y preservado por la serialización actual.
- **Archivos protegidos:** sin cambios en `PlayerController`, `AudioEngineService`, motor de audio/DSP, base de datos/migraciones, `update_service.dart`, CI/workflows/release, configuración nativa Windows ni `WindowService.normalMinimum = Size(940, 620)`. `git diff` sobre `lib/core/`, `lib/app/`, `windows/`, `android/`, `.github/`, `pubspec.yaml` y `pubspec.lock` solo muestra los dos archivos de Studio de esta ronda y el `lib/app/app_shell.dart` preexistente.
- No se añadieron dependencias ni se usó `CustomMultiChildLayout`.

---

## 5. Validación ejecutada

`dart format` sobre los 5 archivos modificados: **0 cambios pendientes** tras formatear.

`flutter analyze` sobre `lib/features/player/presentation/now_playing_screen.dart`, `lib/core/studio/now_playing_studio_resolver.dart`, `lib/core/studio/studio_component_editor_service.dart`, `lib/features/studio/presentation/studio_component_editor.dart` y `test/now_playing_layout_test.dart`: **`No issues found!`** (salida `0`).

| Archivo de prueba | Código | Resultado |
|---|---|---|
| `test/now_playing_layout_test.dart` | 0 | **+21: All tests passed!** |
| `test/studio_component_catalog_test.dart` | 0 | **+14: All tests passed!** |
| `test/studio_layout_engine_test.dart` | 0 | **+11: All tests passed!** |
| `test/studio_now_playing_parity_test.dart` | 0 | **+7: All tests passed!** |
| `test/studio_preview_fidelity_test.dart` | 0 | **+31: All tests passed!** |
| `test/studio_preview_geometry_test.dart` | 0 | **+36: All tests passed!** |

**Total: 120/120 pruebas en verde**, sin fallos ocultos.

---

## 6. Limitaciones y riesgos

1. **No se ejecutó validación visual física** en Windows (`940×620`, `1280×800`, `1600×900`, `1920×1080`) ni en Android real; los resultados son de análisis estático y pruebas de widget (`flutter test`).
2. `VISUAL-04D-01_AUDIT.md` sigue ausente en el repositorio.
3. `studio_preview.dart` todavía no representa la composición Windows de dos zonas (previsto para una fase posterior).
4. P9 (`artwork.scale` en dos zonas) queda como cobertura pendiente.
5. El árbol de trabajo acumula cambios sin commit de varias fases; conviene revisar visualmente en Windows antes de cerrar definitivamente `04D-02` o avanzar a `04E`.
6. El marcador `explicitProperties` depende de que la edición pase por `StudioComponentEditorService.updateScopeProperty`; los perfiles antiguos sin marcador se evalúan por diferencia con el default del catálogo (especialmente `alignment`, cuyo default es `'center'` y el default visual de Windows dos zonas es izquierda).

---

## 7. Confirmación de detención

Se entregan los cambios y este informe para revisión. **No se inició VISUAL-04E ni VISUAL-05**, no se realizó commit, push, tag ni release, y no se ejecutó ninguna operación Git destructiva.
