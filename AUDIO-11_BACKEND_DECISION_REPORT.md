# AUDIO-11 - Decision de backend y distribucion

Fecha: 2026-12-23 (entorno local).
Alcance: evaluacion y decision. **No autoriza integracion en produccion.** Sin cambios de codigo/deps/workflows/binarios. No se tocaron `pubspec.yaml`, `pubspec.lock`, `EqualizerDsp`, `AudioEngineService`, ReplayGain, Polaris Studio, Drift/migraciones, `lib/core/services/update_service.dart`, `test/now_playing_layout_test.dart`. Sin commits/push/ops Git destructivas.

## 0. Evidencia base (AUDIO-05..10)

| Evidencia | Estado |
|---|---|
| AUDIO-05/06 (stock Windows `libmpv-2.dll`, mpv v0.36.0-403-g652a1dd907, FFmpeg n6.0, API 131073, 15.5 MB) | Cadena lavfi de Polaris falla/no procesa; `alimiter` no disponible; `equalizer` no configura efectivamente. `setProperty('af')` puede devolver exito aunque falle el grafo. **FALLA DSP real.** |
| AUDIO-07 (inventario) | Stack actual: `media_kit 1.2.6`, `media_kit_libs_audio 1.0.7`, `media_kit_libs_windows_audio 1.0.9`, `media_kit_libs_android_audio 1.3.8`. CI Flutter 3.47.6, sin rebuild de libmpv. |
| AUDIO-08 (spike alternativas) | Candidatos media-kit audio 20251213 y video 20261123: tampoco proveen `volume` lavfi/`alimiter` funcional ni EQ efectivo. **No viable.** |
| AUDIO-09 (prototipo aislado) | Candidato `shinchiro/mpv-winbuild-cmake` release `20261210`, `mpv-dev-x86_64-20261210-git-afd386480c.7z` (`libmpv-2.dll` 123,267,584 B). Runtime: mpv `v0.42.0-269-gafd386480`, FFmpeg `N-129782-ga08586ab6`, API 131079. PCM real APROBADO para `volume` +/- , `equalizer` 1/2 bandas, `alimiter` (techo ~0.89 / -1.012 dBFS), cadena combinada. |
| AUDIO-10 (compatibilidad media_kit, aislado) | El mismo candidato carga y funciona con `media_kit 1.2.6` en Windows (init/open/play/pause/seek/stop/dispose, `set/get af` en caliente, 2 players/crossfade-like). **Compatibilidad funcional APROBADA.** DSP PCM candidato APROBADO. |
| Pendientes | Android runtime real; licencia exacta del artefacto; cadena subharmonic end-to-end; crossfade real de `AudioEngineService`; validacion en app real; decision de tamano/distribucion. |

## 1. Licencia y procedencia (artefacto exacto)

### 1.1 Procedencia verificada
- Fuente: GitHub Releases oficial `shinchiro/mpv-winbuild-cmake`, tag `20261210` (publicado 2026-12-10T00:52:09Z).
- Asset usado en AUDIO-09: `mpv-dev-x86_64-20261210-git-afd386480c.7z` (32,156,873 B), SHA256 `9f7cb0c52e4e1297aa5ab2e33fe59273b81646a8d93b9361042d8d4c875d3af5` (segun API de release GitHub). AUDIO-09 descargo desde URL oficial de release.
- Workflow de build publicado: `https://github.com/shinchiro/mpv-winbuild-cmake/actions/runs/48435676886` (referenciado por la release). No se audito el log completo ni se reprodujo la build.

### 1.2 Configuracion/componentes (evidencia observable, no manifiesto completo)
- El repo `mpv-winbuild-cmake` construye mpv + FFmpeg + dependencias con toolchain mingw-w64 (CMake). README lista paquetes incluidos: FFmpeg, x264, x265 (multilib), dav1d, aom, libvpx, lame, ogg/vorbis/opus, libass/freetype/harfbuzz/fribidi, rubberband, libsoxr, libplacebo, vulkan/shaderc/spirv, libdvd*, libbluray, libarchive, libssh, libsrt, libjxl, libmodplug, uavs3d, davs2, etc. (lista amplia, "full" multimedia).
- El binario candidato mostro en runtime FFmpeg `N-129782-ga08586ab6` y filtros lavfi (`volume/equalizer/alimiter/lowpass/highpass/aresample`) funcionales (AUDIO-09).
- **NO CONFIRMADO**: el manifiesto exacto de opciones FFmpeg (`--enable-gpl/--enable-nonfree/--enable-*`), la lista exacta de bibliotecas enlazadas en ese asset especifico, y si incluye codecs/componentes GPL (p.ej. x264/x265/gpl). El README del proyecto no publica una licencia "del binario" unica; el build hereda licencias de componentes.

### 1.3 Evaluacion de licencia (conservadora)
- **mpv**: GPLv2+ por defecto (partes LGPL posibles segun build, pero distribuciones completas suelen ser GPL). NO CONFIRMADO para este binario concreto.
- **FFmpeg**: LGPLv2.1+ o GPLv2+ segun flags/componentes. La presencia tipica de x264/x265/GPL filters en builds "full" hace **probable** que el binario resultante sea **GPL**. **NO CONFIRMADO** sin manifiesto/config exacta.
- Componentes listados incluyen varios con licencias copyleft/mixtas (GPL/LGPL/BSD/MIT/Apache/etc.). La licencia efectiva del binario distribuido es la mas restrictiva aplicable a los componentes enlazados.

### 1.4 Obligaciones si resulta GPL (escenario probable)
- Proveer aviso de licencia y copyright.
- Ofrecer codigo fuente completo correspondiente (incluyendo scripts/config de build y versiones exactas de dependencias) a los receptores.
- Cualquier modificacion al binario/FFmpeg/mpv distribuido debe mantenerse bajo terminos GPL compatibles.
- Atribuciones/notices de terceros componentes.
- Riesgo para distribucion comercial/cerrada de Polaris: **alto** si el binario es GPL (obliga a cumplir GPL sobre el binario distribuido; revisar impacto legal total con asesoramiento).

### 1.5 Usar binario existente vs compilar propio
| Opcion | Pros | Contras |
|---|---|---|
| Usar binario shinchiro tal cual | Rapido para validar; ya demostrado en PCM/media_kit | Licencia/config NO CONFIRMADA; 123 MB; incluye mucho innecesario; dependencia de tercero; riesgo supply-chain; no hay SBOM exacto |
| Compilar propio (reproducible) | Control de flags/licencia/tamano/filtros; SBOM y hash fijables; puede apuntar a LGPL | Requiere toolchain/CI/mantenimiento; tiempo; responsabilidad de redistribucion igual |

**Conclusion licencia:** **NO CONFIRMADO / RIESGO ALTO** para distribucion. No declarar apto para distribuir. Requisito previo a cualquier integracion: obtener manifiesto de componentes+flags o producir build propio con configuracion/licencia verificadas.

## 2. Tamano y alternativas

### 2.1 Impacto
- Windows DLL actual: 15.5 MB. Candidato validado: 123.3 MB (+107.8 MB, ~7.9x).
- Impacto esperado: incremento similar en zip/instalador Windows (ademas de compresion; aun significativo). Descomprimido instalado: +~108 MB aprox solo por DLL.
- Android: no medido; los .so actuales son ~2.5-6 MB por ABI (AUDIO-07). Un build "full" comparable podria crecer sustancialmente (NO PROBADO).

### 2.2 Posibilidad de backend reducido
Viable tecnicamente (a validar): build propio FFmpeg/libmpv habilitando solo lo necesario.
- Minimo DSP requerido: `libavfilter` + filtros `volume`, `equalizer`, `alimiter` (y `aresample`/`aformat/abuffer/abuffersink` que suelen ser internos); opcionalmente `lowpass/highpass/asplit/amix/atempo/asetrate` para subharmonic.
- Desactivar codecs/video/features no usados (video, subtitle complejo, dispositivos innecesarios, protocolos no requeridos) puede reducir mucho.
- Debe medirse con build real; no estimar sin compilar.

### 2.3 Dependencias nativas adicionales
- Windows: DLL(s) libmpv (y posiblemente runtime deps segun build). Actual entrega una sola `libmpv-2.dll`.
- Android: `libmpv.so` por ABI (arm64-v8a, armeabi-v7a, x86, x86_64 segun alcance).

### 2.4 Ruta CI reproducible
- Windows: MSYS2/mingw-w64 o clang toolchain (como shinchiro) en GitHub Actions; fijar commits de mpv/FFmpeg/deps; cache; producir artefacto + SHA256 + manifiesto de filtros + smoke PCM test.
- Android: NDK + scripts (estilo media-kit/android build) por ABI; mismo manifiesto/hash/smoke.
- Coste: alto (mantenimiento continuo, tiempos de build, rotacion de seguridad).

### 2.5 Alternativa si full es muy pesado
- Compilar backend reducido (preferida). 
- Mantener backend actual con DSP degradado/honesto (estado actual real). 
- No hay alternativa de "bump de paquete" demostrada (AUDIO-08 descarto candidatos media-kit disponibles).

## 3. Estrategia multiplataforma

### 3.1 Opciones

| Opcion | Windows x64 | Android ARM64 | Evaluacion |
|---|---|---|---|
| A. Mantener actual | Sin DSP real (demostrado) | Sin evidencia/posible igual | Seguro pero no cumple DSP real |
| B. Usar shinchiro full en Windows | Tecnico viable (AUDIO-10) | No aplica | Licencia/tamano/riesgo; no multiplataforma |
| C. Build propio reducido (Windows primero) | Viable si se compila y pasa PCM+media_kit | Requiere build Android separado | Mejor control; requiere trabajo |
| D. Build propio reducido Windows+Android | Objetivo final | Objetivo final | Correcto pero mayor coste |
| E. Capacidades por plataforma (DSP solo donde se pruebe) | Posible | Posible | Aceptable solo con deteccion real + UI honesta + fallback |

### 3.2 Herramientas/dependencias para build propio (referencia)
- Windows: MSYS2/MinGW-w64 o LLVM/clang-mingw, CMake/Ninja/Meson, Python, yasm/nasm, pkg-config, git; rust toolchain si se habilitan componentes que lo pidan (shinchiro lo usa para algunos paquetes) - para build reducido puede evitarse.
- Android: Android NDK, CMake/Ninja, scripts de cross-compile FFmpeg/mpv; por ABI.
- Verificacion: lista de filtros (`avfilter`/mpv), prueba PCM automatizada, hash/SBOM.

### 3.3 Compatibilidad esperada con media_kit
- AUDIO-10 mostro carga OK con media_kit 1.2.6 usando mpv API 131079 (candidato) vs 131073 (stock). **No garantiza** compatibilidad total para todas las funciones/versiones.
- Regla: cualquier binario nuevo debe pasar smoke test de carga + API + playback + `af` + dispose en app aislada con la version exacta de `media_kit` fijada.

### 3.4 Mantenimiento
- Alto: seguir mpv/FFmpeg/security fixes, reconstruir por plataforma, revalidar PCM y compatibilidad media_kit.

### 3.5 Capacidades DSP diferentes por plataforma / fallback
- Permitido solo con deteccion real por capacidad (no por OS).
- Si falta filtro/cadena: marcar DSP **no disponible/degradado** honestamente, desactivar ganancia positiva no protegida (garantia AUDIO-04B), mantener reproduccion.
- Nunca mostrar "proteccion activa" sin evidencia de limitador activo.

## 4. Integracion futura (diseno, NO implementar)

Ruta minima segura (solo despues de gates de seccion 6):

1. **Backend packaging**: binarios propios verificados (hash/SBOM/licencia) por plataforma; swap en build experimental aislado, no en produccion.
2. **Deteccion de capacidades real** (runtime): al iniciar audio, probar cadena minima segura en backend real (o consultar filtros disponibles) y confirmar con criterio robusto: `af` aplicado + sin error de grafo en log/resultado + (cuando sea posible) smoke PCM interno/diagnostico. Cachear resultado por version de backend.
3. **Modelo de estado**: `active` / `degraded_no_limiter` / `degraded_no_eq` / `unavailable` / `error`. Exponer a UI y logs.
4. **Aplicacion de filtros**: mantener `EqualizerDsp` como fuente de cadena; validar compatibilidad de sintaxis contra backend seleccionado (la sintaxis actual funciona en candidato shinchiro; en stock falla). No cambiar silenciosamente config de usuario.
5. **Guardrails AUDIO-04B**: si no hay limitador confiable, neutralizar ganancia positiva/preamp positivo; no dejar AF parcialmente aplicada; no silenciar; reintento solo por cambio real de backend/capacidad, no loop.
6. **ReplayGain**: preservar formula/orden; aplicar solo cuando cadena segura este confirmada.
7. **Crossfade 2 decks**: aplicar misma cadena validada a ambos players; en handover verificar estado; fallback sincronizado.
8. **Cambio en caliente**: `setProperty('af')` en reproduccion; confirmar read-back y estado; si falla, rollback a ultimo filtro seguro.
9. **Recuperacion**: ante error de init/grafo, degradar, registrar diagnostico, no crashear, mantener playback.
10. **Rollout**: feature flag / canal interno, telemetry local/logs de diagnostico, Windows primero solo tras gate completo; Android separado.

## 5. Restricciones

Cumplidas: no se modifico codigo, deps, workflows, binarios de produccion, ni archivos protegidos. Sin commits/push/limpieza/destructivo.

## 6. Gates obligatorios para autorizar integracion futura

1. **Licencia**: manifiesto completo de componentes/flags para el binario exacto + decision legal de distribucion. Estado actual: NO CONFIRMADO.
2. **Build reproducible**: fuente/commit fijados, hash/SBOM, artefacto propio o tercero plenamente auditable.
3. **Windows**: smoke media_kit + PCM (ganancia +/- , EQ, limitador, cadena Polaris, hot-change, 2 players) PASS en binario candidato final.
4. **Android**: build ARM64 (y ABIs objetivo) + runtime real en dispositivo con misma bateria minima PASS. Estado actual: NO PROBADO.
5. **Subharmonic**: validacion end-to-end de la cadena real de Polaris (o degradacion explicita de esa funcion).
6. **Tamano**: presupuesto aceptado o build reducido validado.
7. **Regresion**: sin romper playback/ReplayGain/crossfade/UI estado honesto; AUDIO-04B intacto.

## 7. Riesgos y bloqueos

- **Bloqueo legal**: licencia del binario candidato no confirmada (probable GPL por build full). 
- **Bloqueo Android**: sin validacion runtime.
- **Riesgo tecnico**: API mpv drift (131079 vs 131073), tamano 123 MB, componentes innecesarios.
- **Riesgo producto**: mostrar DSP como activo cuando no lo es (ya mitigado conceptualmente por AUDIO-04B; debe mantenerse).
- **Riesgo mantenimiento**: mantener builds propios multiplataforma.

## 8. Decision explicita

**COMPILAR BACKEND REDUCIDO.**

Justificacion: AUDIO-09/10 demuestran que un backend libmpv/FFmpeg con filtros habilitados es tecnicamente viable en Windows y compatible con `media_kit 1.2.6`, pero el candidato precompilado full (123.3 MB) no es apto para integrar sin (a) confirmacion legal completa, (b) control de tamano/componentes, (c) reproducibilidad/SBOM, y (d) validacion Android runtime. Un build propio reducido, con solo los filtros/deps necesarios y licencia/config verificadas, es la ruta sostenible.

**No se autoriza integracion ahora.** Mientras tanto, mantener backend actual con DSP degradado/honesto (AUDIO-04B) y no anunciar DSP/limitacion real como activa.

## 9. Requisitos concretos para autorizar una futura integracion

- [ ] Definir politica de licencia aceptable (LGPL objetivo o GPL aceptada con obligaciones cumplidas).
- [ ] Producir build Windows reducido (x64) con FFmpeg/libavfilter + `volume,equalizer,alimiter` (+ dependencias minimas de subharmonic si se decide soportar) y manifiesto de flags.
- [ ] Generar SBOM + hashes + procedimiento de build reproducible en CI.
- [ ] Pasar harness PCM (obligatorios + cadena Polaris + estereo/44.1/48k + hot-change + 2 players) sobre binario reducido.
- [ ] Pasar smoke de compatibilidad media_kit 1.2.6 en app aislada.
- [ ] Producir build Android ARM64 (y ABIs definidas) con mismas capacidades.
- [ ] Pasar validacion runtime Android real (dispositivo/emulador) con evidencia de filtros/grafo/PCM o efecto equivalente verificable.
- [ ] Validar subharmonic end-to-end o desactivarlo explicitamente por capacidad.
- [ ] Confirmar presupuesto de tamano (instalador/APK).
- [ ] Ejecutar prueba de integracion aislada (no prod) con crossfade real y fallback AUDIO-04B.
- [ ] Solo entonces abrir fase de integracion (AUDIO-12+), con rollout controlado.