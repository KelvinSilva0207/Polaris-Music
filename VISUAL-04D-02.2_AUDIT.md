# POLARIS MUSIC — VISUAL-04D-02.2

## Auditoría independiente de las correcciones 04D-02.1

**Fecha:** 29 de diciembre de 2026.  
**Modo:** Solo lectura. No se modificó código fuente ni pruebas; únicamente se creó este informe.  
**Base auditada:** `main`, `HEAD = f4e59d968c64b0c853b691066c76919f154a9cd2`, árbol de trabajo con cambios sin commit acumulados de `04B`, `04C-R`, `04D-02` y `04D-02.1`.

---

## 1. Inspección y verificación de estado

### 1.1 Informes leídos

- `VISUAL-04D-02.1_REPORT.md`
- `VISUAL-04D-02_REPORT.md`
- `VISUAL-04D-03_VALIDATION.md`

### 1.2 Estado Git real (verificado)

- Rama: `main`
- HEAD: `f4e59d968c64b0c853b691066c76919f154a9cd2`
- Remoto: `origin https://github.com/KelvinSilva0207/Polaris-Music.git`
- `git status --short`: **11 archivos modificados, 16 sin seguimiento**.

Archivos modificados reales:
- `lib/app/app_shell.dart`
- `lib/core/studio/now_playing_studio_resolver.dart`
- `lib/core/studio/studio_component_editor_service.dart`
- `lib/features/library/presentation/library_layout.dart`
- `lib/features/player/presentation/now_playing_screen.dart`
- `lib/features/settings/presentation/settings_screen.dart`
- `lib/features/stats_sync/presentation/stats_screen.dart`
- `lib/features/studio/presentation/studio_component_editor.dart`
- `lib/features/studio/presentation/studio_preview.dart`
- `lib/features/studio/presentation/studio_screen.dart`
- `test/now_playing_layout_test.dart`

### 1.3 Coincidencia con el informe 04D-02.1

**Coincide:**
- Los 5 archivos declarados como tocados por 04D-02.1 están efectivamente modificados: `now_playing_screen.dart`, `test/now_playing_layout_test.dart`, `now_playing_studio_resolver.dart`, `studio_component_editor_service.dart`, `studio_component_editor.dart`.
- Los 6 archivos preexistentes declarados como no tocados por 04D-02.1 (`app_shell.dart`, `library_layout.dart`, `settings_screen.dart`, `stats_screen.dart`, `studio_preview.dart`, `studio_screen.dart`) siguen presentes como modificaciones previas del árbol; no hay evidencia en esta auditoría de que 04D-02.1 los haya introducido.
- No hay commit/push/tag/release.

**Discrepancia menor de informe:**
- `VISUAL-04D-02.1_REPORT.md` afirma “11 archivos modificados … y los mismos 17 sin seguimiento”. El estado real observado en esta auditoría es **11 modificados y 16 sin seguimiento**. La diferencia es de conteo (1 archivo); no afecta al código ni a los hallazgos P1–P8.

### 1.4 Diffs inspeccionados

- `git diff -- lib/core/studio/now_playing_studio_resolver.dart lib/core/studio/studio_component_editor_service.dart lib/features/studio/presentation/studio_component_editor.dart`
- `git diff --unified=5 -- lib/features/player/presentation/now_playing_screen.dart`
- `git diff --unified=5 -- test/now_playing_layout_test.dart`
- Búsquedas/lecturas dirigidas en `now_playing_screen.dart`, `studio_component_config.dart`, `studio_component_editor_service.dart`, `studio_personalization_service.dart` (vía contexto previo) y `test/now_playing_layout_test.dart`.

---

## 2. Veredicto por hallazgo

| ID | Veredicto | Evidencia | Nota |
|---|---|---|---|
| **P1** | **Corregido con observación menor** | `NowPlayingStudioResolver.hasExplicitProperty` (`now_playing_studio_resolver.dart:100-111`) solo devuelve `true` si hay clave almacenada y: (a) existe `extra['explicitProperties']` como lista => usa marcador; (b) sin marcador (perfil legado) => compara con `defaultValue` del catálogo. `_TrackInfo` consulta `hasExplicitProperty` para `title/artist/metadata.alignment` y solo fuerza izquierda cuando `alignStart && !*Explicit` (`now_playing_screen.dart:2395-2440`). Cuando hay override explícito, adapta `CrossAxisAlignment` por `titleAlign` y envuelve el texto en `SizedBox(width: double.infinity)` para que `TextAlign` tenga efecto real. `StudioComponentEditorService.updateScopeProperty` marca explícito (`_withExplicit(..., markExplicit: true)`) y `restoreScopeProperty` aplica default y limpia marca (`markExplicit: false`, elimina `explicitProperties` si queda vacío). El editor de Studio usa `restoreScopeProperty` en el botón de restaurar propiedad (`studio_component_editor.dart:215-219`). `StudioComponentConfig.fromJson/toJson/copyWith` preservan `extra`; `sanitize()` hace round-trip por JSON y conserva `extra`. | La prueba cubre default, `normalizedScope`, izquierda/centro/derecha explícitos y restauración. **Observación:** en perfiles legados sin marcador, un valor guardado igual al default del catálogo se interpreta como no explícito (fallback por comparación). Esto es inevitable sin marcador histórico; para `alignment` el default de catálogo es `center`, por lo que un perfil antiguo que hubiera guardado `center` explícitamente se comportaría como “no personalizado” y en Windows dos zonas caería al default visual izquierdo. El caso inverso (izquierda/derecha explícitas, distintas del default) sí queda bien detectado por el fallback. |
| **P2** | **Corregido** | `NowPlayingScreen.build` calcula `windowsTwoZone = desktopMetrics != null && desktopMetrics.twoZone && !studio.hasLayoutOverrides` (`now_playing_screen.dart:592-595`) y pasa `windowsAmbient: windowsTwoZone` (`now_playing_screen.dart:688`). `ambientPremium: isAndroid` se mantiene (`now_playing_screen.dart:687`). `_DynamicBackdrop` solo pinta el resplandor lateral cuando `windowsAmbient && !ambientPremium` (`now_playing_screen.dart:5639-5655`); sus parámetros de Android (`ambientPremium`) siguen controlando fondo/viñeta/glows. El halo de portada Windows solo se monta con `windowsTwoZone && !showLyrics` (`636-642`); Android conserva su propio halo con `isAndroid && !showLyrics` (`630-635`). | La prueba verifica presencia en `1280×800` (dos zonas) y ausencia en `800×500`, `1280×440` y Android `1280×800`, además de `player-ambient-halo` presente en Android. |
| **P3** | **Corregido (con limitación de cobertura)** | El test usa `tester.binding.setSurfaceSize(...)` + `tester.view.physicalSize` y `expand: true` (`_pumpPlayer` renderiza `const NowPlayingScreen()` directo, sin `SizedBox.shrink()` entre pasos). Captura `initialState = tester.state(find.byType(NowPlayingScreen))` y en cada paso afirma `identical(..., initialState) == true`, presencia de `NowPlayingScreen` y conmutación de `player-windows-two-zone` (`test/now_playing_layout_test.dart:1135-1167`). | **Limitación:** la prueba demuestra identidad del `State` de `NowPlayingScreen`, pero no afirma identidad de estados internos de portada/letras/barra (`_VinylArtworkState`, `ExpandedLyricsView`, `_CleanProgressState`) ni abre letras antes de redimensionar para comprobar preservación de `_showLyrics`. Como no hay remount del `NowPlayingScreen`, la preservación de estado es esperable, pero no está demostrada explícitamente para esos subestados. También el comentario del test quedó duplicado/garbled (`línea ~1133`: “Primera composiciPrimera composición…”), defecto cosmético sin efecto funcional. |
| **P4** | **Verificado / reforzado** | La prueba `960x600 mantiene accesibles controles esenciales y letras` (`test/now_playing_layout_test.dart:1534-1624`) ejecuta `textScale` 1.0 y 1.5, con `showProbe: false` y tamaño real 960×600. Comprueba presencia de título, artista, `00:12`, `01:00`, tooltip `Anterior`, icono play, tooltip `Siguiente`, `Letras` y `player-bottom-row`; además exige `rightRect.bottom <= 600.5`, `transportRect.bottom <= 600.5` y `bottomRowRect.bottom <= 600.5` antes de `ensureVisible`. Luego hace `ensureVisible('Siguiente')` y confirma ausencia de excepción. | Esto sí prueba que controles clave están dentro del viewport sin scroll en ambos escalados (no solo “sin overflow exception”). No cubre `940×620` (mínimo normal) ni valida visualmente el resultado. |
| **P5** | **Corregido** | `_pumpPlayer` añade `showProbe` y `expand` (`test/now_playing_layout_test.dart:167-259`). Con `showProbe: false` monta `SizedBox(width: size.width, height: size.height, child: NowPlayingScreen())`; con `expand: true` monta solo `NowPlayingScreen()`. Los escenarios geométricos Windows nuevos usan `showProbe: false`; el de redimensionamiento usa `expand: true`. | Elimina el sesgo de ~20 dp del `_SectionProbe` en los casos sensibles. Las pruebas antiguas mantienen el comportamiento por defecto. |
| **P6** | **Corregido** | La aserción en la matriz Windows usa `rightRect.right - leftRect.left <= 1180.5` (`test/now_playing_layout_test.dart:1038-1041`). | Incluye `zoneGap`; representa la geometría real del bloque completo. |
| **P7** | **Corregido** | `_WindowsDesktopMetrics` calcula `rowWidth = leftWidth + zoneGap + rightWidth` y `headerWidth = math.min(rowWidth, innerWidth + horizontalPadding * 2)` (`now_playing_screen.dart:128-163`). `NowPlayingScreen` usa `desktopMetrics.headerWidth` para el `topBar` en dos zonas (`661-662`). | La prueba compara `topBarRect.left/right` con `leftRect.left/rightRect.right` con tolerancia `8.0` (`test/now_playing_layout_test.dart:1625-1660`), coherente con el padding interno de 8 dp del `_PlayerTopBar`. La alineación queda acotada; la tolerancia es laxa pero no enmascara el defecto original (~43 dp). |
| **P8** | **Aceptado como decisión documentada (no defecto demostrado)** | `full` sigue siendo booleano por `width >= 1040 && height >= 600` y gobierna saltos discretos (`leftFraction 0.44/0.41`, `maxByHeight 0.78/0.72`, `infoGap 12/8`, `lyricsGap 18/10`, `compact` derivado). `horizontalPadding`, `verticalPadding`, `zoneGap` y `artworkSize` son continuos/clamp. | No se observó evidencia de overflow/rotura en las pruebas existentes. El cambio sería de calibración visual; mantenerlo es razonable mientras no haya defecto observable. |
| **P9** | **Pendiente (no bloqueante para 04D-02, sí para cierre fino)** | No existe prueba dedicada de `artwork.scale` en Windows dos zonas (`rg artwork.scale` en `test/now_playing_layout_test.dart` sin coincidencias). El código sí aplica escala: `stageSize = (baseArtworkSize * studioArtworkScale).clamp(120.0, windowsTwoZone ? 430.0 : 420.0)` y usa `studio.artworkScale`. | **Gravedad:** baja/media de cobertura. **Causa:** no se añadió caso de prueba. **Bloqueo:** no bloquea la corrección de P1–P8 ni la seguridad de Android/Studio, pero deja sin protección automática una propiedad de Studio en la composición nueva de Windows. |

---

## 3. Calidad de las pruebas

**Fortalezas:**
- P1 prueba el contrato relevante: default, perfil normalizado, explícitos izquierda/centro/derecha y restauración.
- P2 prueba la condición de composición (dos zonas / compacto / vertical / Android) y no solo la ausencia de crash.
- P3 prueba identidad real de `State` de `NowPlayingScreen` durante redimensionamiento en caliente.
- P4 comprueba bounds reales dentro de 600 px y no solo ausencia de excepciones.
- P6 mide geometría total con gap.
- P7 comprueba alineación de cabecera contra la fila real.

**Debilidades / riesgos de prueba:**
- P3 no prueba preservación de estado interno visible (`_showLyrics`, letras abiertas, identidad de subestados de portada/progreso) tras el resize; solo identidad del `State` raíz.
- P4 no cubre `940×620` ni `1280×800` con `textScale` alto.
- P7 usa tolerancia amplia (`8 dp`) aunque el defecto original era mucho mayor.
- P9 sigue sin cobertura para `artwork.scale` en dos zonas.
- Hay un comentario duplicado/garbled en `test/now_playing_layout_test.dart` cerca del test de redimensionamiento (cosmético, pero indica edición manual frágil).

No se detectaron aserciones debilitadas para forzar verde en P1–P7; al contrario, P3/P4/P6 endurecen lo auditado por 04D-03.

---

## 4. Aislamiento / regresiones

- **Android Ambient Premium:** aislado por código. `isAndroid` controla `ambientPremium` y el halo Android; `windowsTwoZone` no se activa en Android (`desktopMetrics` solo se calcula para Windows no Android). La prueba específica de Android sigue presente/pasando según 04D-02.1.
- **Polaris Studio:** la prioridad de `studio.hasLayoutOverrides` sigue intacta; los cambios de Studio se limitan a marcador explícito en `extra` y restauración de propiedad. No se alteró el esquema persistido ni `now_playing_layout.dart`.
- **Reproducción/controles:** no hay cambios en `PlayerController`/`AudioEngineService`; las rutas de `onPrevious/onNext/onSeekFraction/onLyrics` y controles reutilizados siguen iguales.
- **Letras:** la composición Windows dos zonas sigue mostrando `ExpandedLyricsView` en zona izquierda y controles en derecha; el test existente lo cubre.
- **Configuración de Windows:** no se tocó `WindowService.normalMinimum` (`940×620` sigue siendo la referencia declarada) ni archivos nativos/windows config.

No se ejecutaron comandos Git destructivos.

---

## 5. Estado de P9

- **Hallazgo:** falta prueba dedicada para `artwork.scale` en Windows dos zonas (y cobertura específica limitada para esa propiedad en el layout nuevo).
- **Gravedad:** baja/media (cobertura), no funcional demostrada.
- **Causa:** la micro-ronda 04D-02.1 cerró P1–P8 y no añadió caso de escala.
- **Bloquea aprobación de VISUAL-04D:** **No bloquea** la aprobación técnica de 04D-02/02.1 como corrección de los hallazgos 04D-03; **sí conviene** añadirla antes o junto a 04D-02.3/04E para evitar regresión silenciosa.

---

## 6. Riesgos residuales

1. **Sin validación visual real en Windows** (`940×620`, `960×600`, `1280×800`, `1600×900`, `1920×1080`) ni Android físico/emulador.
2. **P3** no demuestra preservación explícita de letras abiertas/portada/progreso durante resize, solo identidad del `State` de `NowPlayingScreen`.
3. **P1 legado:** perfiles antiguos sin marcador que tengan `alignment == default` no pueden distinguir “default” de “elección explícita del default”; el fallback prioriza el comportamiento seguro de Windows.
4. **P9** sigue abierto como hueco de cobertura (`artwork.scale` en dos zonas).
5. **Comentario garbled** en `test/now_playing_layout_test.dart` (cosmético) y conteo de untracked inconsistente en el reporte 04D-02.1.
6. El árbol sigue acumulando cambios sin commit de varias fases; el diff de `now_playing_screen.dart`/tests no distingue por fase.

---

## 7. Recomendación final

**Aprobado con observaciones.**

La corrección 04D-02.1 resuelve de forma verificable los hallazgos bloqueantes P1–P7 identificados por 04D-03, mantiene el aislamiento de Android/Studio/reproducción y no introduce regresiones evidentes en los archivos protegidos inspeccionados. P8 queda razonablemente justificado y P9 no bloquea, pero debe registrarse como cobertura pendiente. Antes de iniciar VISUAL-04E, se recomienda: (1) revisión visual real en Windows, (2) añadir prueba de `artwork.scale` en dos zonas, y (3) limpiar el comentario garbled del test en una micro-corrección de higiene.

No se modificaron archivos de código/pruebas y no se inició VISUAL-04E.
