# AUDIO-09 - Investigacion y prototipo de backend libmpv/FFmpeg personalizado

Fecha: 2026-12-23 (entorno local).
Alcance: experimental y aislado. Sin modificar producto ni dependencias. No se tocaron `pubspec.yaml`, `pubspec.lock`, `EqualizerDsp`, `AudioEngineService`, ReplayGain, Polaris Studio, Drift, `lib/core/services/update_service.dart`, `test/now_playing_layout_test.dart`. No se reemplazaron binarios actuales. No se modificaron workflows. Artefactos de prueba solo en `%TEMP%\audio09_spike\`. Sin commits/push/ops Git destructivas.

## 1. Resumen ejecutivo

- **Resultado: VIABLE (Windows x64, prototipo aislado) / ANDROID ARM64: NO PROBADO (ruta documentada, no validada en runtime).**
- Se encontro un backend libmpv/FFmpeg precompilado (shinchiro `mpv-winbuild-cmake` dev x86_64, 2026-12-10) que, en pruebas PCM reales, **si** procesa los 3 filtros obligatorios (`volume`, `equalizer`, `alimiter`) y la cadena combinada.
- A diferencia de los binarios probados en AUDIO-08 (media-kit audio/video), este build incluye `lavfi volume` y `alimiter` funcionales y `equalizer` con inicializacion/configuracion efectiva y diferencia PCM medible.
- No se recomienda integracion en produccion sin validacion independiente (AUDIO-10), prueba dentro de la app/`media_kit`, y validacion runtime Android real.

## 2. Arquitectura del backend propuesto

- Reproductor: `media_kit` (Dart) -> `mpv`/libmpv (C) -> FFmpeg/libavfilter (lavfi) -> salida de audio.
- DSP de Polaris se aplica via propiedad `af` de mpv (cadena `lavfi=[...]`), como ya hace `AudioEngineService`.
- Backend candidato: reemplazar solo el binario nativo `libmpv-2.dll` (Windows) por uno compilado con FFmpeg/libavfilter que incluya los filtros requeridos. **No realizado en este spike** (solo prueba aislada).
- Integracion esperada: compatible a nivel API C de libmpv (`mpv_set_property_string`/`mpv_initialize`/`mpv_command`) segun versionado API observado (ver riesgos).

## 3. Configuracion de compilacion investigada / usada

### 3.1 Herramientas locales (bloqueo de compilacion local)
- Presentes: `git`, `python` (stub), `7z`, `curl`, `tar`.
- Ausentes: `cmake`, `ninja`, `meson`, `gcc/g++/clang`, `cl` (MSVC), `pkg-config`, `nasm/yasm`, `make`, `sh`/MSYS2 toolchain.
- **No se compilo localmente** por falta de toolchain. No se improvisaron instalaciones.

### 3.2 Build reproducible de referencia (origen del prototipo probado)
- Proyecto: `shinchiro/mpv-winbuild-cmake` (GitHub Actions / CMake + mingw-w64 cross/Windows build system).
- Release usado: `20261210` (published 2026-12-10T00:52:09Z).
- Artefacto: `mpv-dev-x86_64-20261210-git-afd386480c.7z` (32,156,873 bytes).
- Contenido relevante: `libmpv-2.dll` (123,267,584 bytes), headers `mpv/*.h`, `libmpv.dll.a`.
- Procedencia/verificacion: descargado desde GitHub Releases oficial del repo; hash SHA256 publicado en release no embebido en API consultada aqui, pero artefacto descargado directamente de release URL oficial. (Para integracion real: fijar hash/asset ID y verificar SHA256.)

### 3.3 Opciones de compilacion relevantes (segun proyecto shinchiro, a confirmar en fuente del release)
- FFmpeg se construye con `libavfilter` habilitado (evidencia runtime: filtros lavfi disponibles/procesan).
- El proyecto shinchiro habilita un set amplio de codecs/filtros (build "full" de mpv). **No se verifico el archivo de opciones exacto del commit de release** (limitacion de red/tiempo); se confirma por comportamiento real del binario.
- Implicacion: para reproducir, usar el pipeline de `shinchiro/mpv-winbuild-cmake` fijando commit/tag, o build propio con `--enable-avfilter` y filtros de audio habilitados (`volume`, `equalizer`, `alimiter`, etc.), verificando luego con `-filters`/prueba PCM.

## 4. Versiones y procedencia de dependencias

| Componente | Valor observado | Evidencia |
|---|---|---|
| libmpv (candidato) | `mpv v0.42.0-269-gafd386480` | `mpv_get_property_string("mpv-version")` runtime |
| FFmpeg (candidato) | `N-129782-ga08586ab6` | `mpv_get_property_string("ffmpeg-version")` runtime |
| mpv client API | `131079` | `mpv_client_api_version()` runtime |
| Plataforma probada | Windows x64 | host + DLL x86_64 |
| Binario actual (referencia) | mpv `v0.36.0-403-g652a1dd907`, FFmpeg `n6.0`, libavfilter `9.3.100`, API `131073` | AUDIO-06 / build local |

## 5. Filtros disponibles (evidencia runtime)

| Filtro | Disponible | Grafo inicializa | PCM efectivo | Sintaxis probada OK | Nota |
|---|---:|---:|---:|---|---|
| `volume` (lavfi) | SI | SI | SI | `volume=12.00dB`, `volume=-6.00dB`, `volume=volume=3.981072:precision=fixed` | `precision=fixed` produce salida 16-bit; sin precision puede pasar a float (observado en ganancia +/-) |
| `equalizer` | SI | SI | SI | `equalizer=f=100:t=q:w=1:g=4.00`, forma nombrada `frequency/width_type/width/gain` | cambia RMS/pico segun banda |
| `alimiter` | SI | SI | SI | `alimiter=limit=0.89:level=0`, `alimiter=limit=0.89:level=disabled` | limita pico a ~0.89 (-1.01 dBFS) en senal caliente |
| `lowpass` | SI | SI | SI | `lowpass=f=500` | atenua 440 Hz (pico -2.01 dBFS, RMS -5.06 dBFS) |
| `highpass` | SI | SI | SI | `highpass=f=2000` | atenua fuerte 440 Hz (-20.09 dBFS pico) |
| `acompressor` | NO DISPONIBLE/NO FUNCIONAL (params probados) | FALLA init | N/A | `acompressor=limit=...`, `acompressor=threshold=...` | `Audio filter initialized failed!` (params/soporte no confirmado) |
| `amix` | SI | SI | SI (mezcla observable) | `asplit=2[a][b];[a][b]amix=inputs=2:normalize=0` | salida float32, pico ~0.53 (escala cambia) |
| `asplit` | SI (como parte de grafo) | SI | SI (usado con amix) | ver amix | |
| `aresample` | SI | SI | SI (passthrough 48k->48k) | `aresample=48000` | salida igual a baseline |
| `anull` | NO PROBADO | NO PROBADO | NO PROBADO | - | |

## 6. Resultados de pruebas PCM (obligatorias)

Entrada de referencia: seno 440 Hz, 1.0 s, 48 kHz, mono, 16-bit PCM, amplitud 0.999. Baseline: peak 0.99899 (-0.009 dBFS), RMS 0.70640 (-3.019 dBFS), n=48000.

| # | Escenario | af aceptada (`set_property`) | Filtro reconocido | Grafo inicializa | Delta PCM medible | Resultado esperado | Estado |
|---|---|---:|---:|---:|---:|---:|---|
| 1 | Baseline sin filtros | SI (cadena vacia) | N/A | N/A | N/A (referencia) | referencia estable | **APROBADO** |
| 2 | Ganancia positiva (`volume=12.00dB`) | SI | SI (`Parsed_volume_0`) | SI | SI (float32 peak 3.9769, rms 2.8121; ~+12 dB) | aumento grande de nivel | **APROBADO** |
| 3 | Ganancia negativa (`volume=-6.00dB`) | SI | SI | SI | SI (float32 peak 0.5007, rms 0.3540; ~-6 dB) | atenuacion ~6 dB | **APROBADO** |
| 4 | EQ 1 banda (`equalizer f=100 g=+4dB`) | SI | SI (`Parsed_equalizer_0`) | SI | SI (peak 1.00003/0 dBFS, rms 0.72156, +0.19 dBFS RMS vs baseline) | cambio espectral/nivel en 440 Hz cercano a 100 Hz? efecto pequeno pero medible | **APROBADO (con matiz)** |
| 5 | EQ varias bandas (100 Hz +4dB, 1000 Hz -3dB) | SI | SI (2 filtros) | SI | SI (peak 0.97113, rms 0.66629, -0.508 dBFS vs baseline) | cambio medible distinto a 1 banda | **APROBADO** |
| 6 | Limitador ante senal que supera umbral (`volume=12dB + alimiter limit=0.89`) | SI | SI (`Parsed_volume_0`, `Parsed_alimiter_1`) | SI | SI (peak 0.89004 = -1.012 dBFS; sin limitador seria ~3.98) | pico limitado cerca de 0.89 | **APROBADO** |
| 7 | Cadena combinada (`volume=-2dB + equalizer + alimiter limit=0.89`) | SI | SI (3 filtros) | SI | SI (peak 0.87109, rms 0.57437; distinto a baseline) | cadena completa procesa | **APROBADO** |

### Pruebas adicionales (soporte)

| Escenario | Estado | Evidencia PCM/log |
|---|---:|---|
| `volume` named `volume=3.981072:precision=fixed` | APROBADO | peak 1.00003 (clipping 16-bit), rms 0.94478 (~+2.5 dBFS RMS vs baseline; consistente con +12dB clipado) |
| `volume` named negativo | APROBADO | peak 0.4995 (-6.029 dBFS), rms 0.3532 (-9.04 dBFS) |
| `equalizer` named params | APROBADO | igual a eq1 (peak 1.00003, rms 0.72156) |
| `alimiter` solo (`level=disabled`) | APROBADO | peak 0.89004 (-1.012 dBFS) |
| `acompressor` (limit/threshold params probados) | **FALLÓ** init | `Audio filter initialized failed!` (no se confirmo sintaxis alternativa) |
| `lowpass f=500` sobre 440 Hz | APROBADO | fuerte atenuacion (peak -2.014 dBFS, rms -5.062 dBFS) |
| `highpass f=2000` sobre 440 Hz | APROBADO | atenuacion muy fuerte (-20.09 dBFS) |
| `aresample=48000` | APROBADO | passthrough exacto |
| `asplit+amix` | APROBADO | grafo inicializa y procesa (float32, rms ~0.5) |

## 7. Logs / evidencia de inicializacion (resumen)

- `af` aceptada: `mpv_set_property_string` retorno `0` en casos probados.
- Evidencia de grafo real (ejemplos):
  - `Parsed_volume_0 ... volume:3.981072 volume_dB:12.000000`
  - `Parsed_equalizer_0 ... a=... b=...` (coeficientes calculados)
  - `Parsed_alimiter_1` + auto-insert de `auto_aresample` entre nodos
  - cadena combinada: `Parsed_volume_0`, `Parsed_equalizer_1`, `Parsed_alimiter_2` presentes en log.
- Casos con fallo: `acompressor` -> `Audio filter initialized failed!`.
- Nota: algunos filtros producen salida float32 (`ao-pcm` WAV float). Esto es comportamiento de pipeline/format negotiation, no evidencia de no-procesamiento; los valores confirman el efecto.

## 8. Tamano y dependencias de binarios

| Binario | Tamano | Observacion |
|---|---:|---|
| Actual Windows (`libmpv-2.dll` build) | 15,525,902 B | no soporta DSP requerido |
| Candidato shinchiro dev x86_64 20261210 `libmpv-2.dll` | 123,267,584 B | ~7.9x mayor; incluye mucho mas (codecs/filters) |
| Candidato media-kit audio 20251213 (AUDIO-08) | 20,416,512 B | no soporta DSP requerido |
| Candidato media-kit video 20261123 (AUDIO-08) | 57,195,008 B | no soporta DSP requerido |

Riesgo de tamano: el binario funcional encontrado es significativamente mayor. Puede impactar instalador/zip Windows y distribucion.

## 9. Licencias y redistribucion (analisis preliminar)

- mpv: GPLv2+ (o LGPLv2.1+ segun build/opciones; builds comunes de shinchiro suelen ser GPL por componentes habilitados). **Requiere verificacion exacta de la configuracion del build.**
- FFmpeg: LGPL/GPL segun componentes; un build "full" de shinchiro tipicamente habilita componentes GPL (x264/x265/etc.). **Asumir GPL salvo prueba contraria.**
- Implicaciones si GPL: redistribucion del binario obliga a cumplir GPL (oferta/codigo fuente correspondiente, avisos, compatibilidad de licencia del conjunto distribuido). Debe revisarse antes de integrar.
- El proyecto Polaris debe confirmar politica de licencias antes de empaquetar un binario GPL.

## 10. Viabilidad Windows x64

**VIABLE (tecnico, prototipo aislado).**

Evidencia:
- Los 3 filtros obligatorios disponibles e inicializan.
- Ganancia + y -: cambios PCM medibles y coherentes.
- EQ 1 y 2 bandas: cambios PCM medibles.
- Limitador: techo efectivo ~0.89 (-1.012 dBFS) ante senal amplificada a ~+12 dB.
- Cadena combinada: procesa.
- Sin crashes/bloqueos observados durante la bateria de pruebas.

Limitaciones:
- No probado dentro de `media_kit`/Flutter app real.
- Diferencia de API/ABI/version (API 131079 vs 131073 actual; mpv 0.42.0 vs 0.36.0) => riesgo de incompatibilidad con `media_kit 1.2.6`.
- Tamano grande.
- `acompressor` no inicializo con params probados (no obligatorio; `alimiter` si funciona).
- Salida float32 en algunos caminos (normal, pero validar consumidor/ao).

## 11. Viabilidad Android ARM64

**NO PROBADO (no viable de declarar). BLOQUEO PARCIAL para runtime.**

Hallazgos:
- No hay `adb`/dispositivo/emulador en el entorno; no se ejecuto runtime Android.
- Existe ruta tecnica: builds Android de mpv/libmpv (p.ej. media-kit `libmpv-android-audio-build`, o proyectos equivalentes) pueden compilarse con FFmpeg/libavfilter y filtros habilitados; requiere NDK/toolchain y configuracion de build.
- Los binarios Android actuales inspeccionados (AUDIO-07) no mostraban `alimiter` en strings (indicio negativo, no definitivo).
- Para declarar viable en Android se necesita: compilar/obtener `.so` arm64 con filtros habilitados, empaquetar en APK de prueba, ejecutar harness/logcat en dispositivo real y validar PCM/efecto.

## 12. Automatizacion posible en GitHub Actions

- SI, factible.
- Windows: workflow que compile libmpv+FFmpeg (mingw-w64/MSYS2 o toolchain de shinchiro-mpv-winbuild-cmake) con matriz de opciones fijadas; publique artefacto `libmpv-2.dll` + hash + manifiesto de filtros (`ffmpeg -filters`/prueba mpv). Cache de toolchain.
- Android: workflow con NDK + scripts de build (media-kit android build scripts) para arm64-v8a/armeabi-v7a/x86_64; publicar `.jar/.so` por ABI.
- Requisito: fijar versiones/commits, guardar hashes, correr harness PCM de smoke test en Windows CI (runner Windows) antes de aceptar artefacto.
- Coste: mantenimiento alto (toolchains, tiempos de build largos, licencias).

## 13. Limitaciones y riesgos

- No se compilo desde fuente en este entorno (bloqueo de toolchain local). Se valido un binario precompilado de terceros.
- No se verifico la configuracion exacta de compilacion del binario candidato (solo comportamiento observado).
- Compatibilidad con `media_kit 1.2.6` no probada (API 131079 vs 131073; posible ABI drift). Debe probarse en rama aislada antes de integrar.
- Tamano del DLL candidato muy superior (123 MB vs 15.5 MB).
- Licencia potencialmente GPL: riesgo legal/distribucion.
- `acompressor` no funciono con parametros probados; si se quisiera como fallback de `alimiter`, requiere investigacion de sintaxis/build.
- Android sin evidencia runtime.
- Las pruebas PCM fueron mono 48kHz 1s; no se probaron todas las combinaciones (stereo, sample rates variados, seeks/crossfade real en app).

## 14. Recomendacion tecnica para AUDIO-10

1. **Validacion independiente (AUDIO-10) en rama aislada/no-productiva**: probar el DLL candidato con el mismo harness + pruebas adicionales (stereo, 44.1/48k, cadena exacta de Polaris, clip real con senal caliente, crossfade simulado, cambio de `af` en caliente).
2. Probar compatibilidad de carga con la version de `media_kit` usada (solo swap de DLL en entorno de prueba local, sin commitear binarios). Confirmar que `NativePlayer.setProperty('af',...)` aplica y que no hay crash.
3. Si compatible, definir estrategia de empaquetado/licencia: aceptar GPL y cumplir obligaciones, o producir build LGPL propio con filtros necesarios.
4. Para Android: reproducir build con filtros habilitados y validar en dispositivo real con logcat + evidencia de procesamiento (no strings). No declarar soporte sin runtime.
5. Solo despues de Windows+Android runtime OK y decision de licencia: planificar AUDIO-11 de integracion minima.

## 15. Matriz de estado

| Item | Estado |
|---|---|
| Baseline PCM (Windows, candidato) | APROBADO |
| `volume` +ganancia | APROBADO |
| `volume` -ganancia | APROBADO |
| `equalizer` 1 banda | APROBADO (efecto medible) |
| `equalizer` varias bandas | APROBADO |
| `alimiter` con senal sobre umbral | APROBADO |
| Cadena combinada vol+eq+alimiter | APROBADO |
| `lowpass` | APROBADO |
| `highpass` | APROBADO |
| `acompressor` (params probados) | FALLÓ init |
| `amix`/`asplit` | APROBADO |
| `aresample` | APROBADO |
| Compilacion local desde fuente | BLOQUEADO (sin toolchain) |
| Configuracion exacta del build candidato | NO PROBADO (solo inferida por comportamiento) |
| Compatibilidad real con `media_kit 1.2.6` | NO PROBADO |
| Windows integrado en app | NO PROBADO |
| Android ARM64 runtime | NO PROBADO |
| Android build con filtros habilitados | NO PROBADO |
| Licencia verificada para redistribucion | NO PROBADO / RIESGO |

## Conclusion

**VIABLE CON LIMITACIONES** (tecnico Windows x64 demostrado en prototipo aislado; integracion/licencia/Android pendientes). Existe al menos un backend Windows (shinchiro mpv-winbuild 20261210, mpv v0.42.0 / FFmpeg N-129782-ga08586ab6) que supera las pruebas PCM obligatorias para `volume`, `equalizer` y `alimiter`. No se recomienda integracion en produccion sin AUDIO-10.
