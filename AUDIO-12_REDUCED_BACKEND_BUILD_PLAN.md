# AUDIO-12 - Plan de build del backend de audio reducido

Fecha: 2026-12-23 (entorno local).
Estado: **PREPARACIÓN / NO INTEGRADO / NO COMPILADO**. No se descargaron ni instalaron toolchains. No se reemplazaron DLL/`.so` del proyecto. No se modificó el flujo de reproducción ni archivos protegidos. Sin commits/push/limpieza.
Base revisada antes de actuar: `AUDIO-09_BACKEND_SPIKE_REPORT.md`, `AUDIO-10_MEDIA_KIT_VALIDATION_REPORT.md`, `AUDIO-11_BACKEND_DECISION_REPORT.md`.

## 1. Objetivo

Preparar una ruta **reproducible y aislada** para compilar un backend `libmpv/FFmpeg` reducido, compatible con `media_kit 1.2.6`, que habilite el DSP real requerido por Polaris (`volume`, `equalizer`, `alimiter` y cadena/subarmónico) sin arrastrar el build “full” (123,3 MB, licencia NO CONFIRMADA). El backend actual permanece como **fallback** (AUDIO-04B).

## 2. Hallazgo que motiva el plan (evidencia)

| Hecho | Evidencia |
|---|---|
| El DSP lavfi de Polaris falla/no procesa con el backend actual | AUDIO-05/06 (Windows real): `volume` lavfi parse fail, `alimiter` ausente, `equalizer` sin efecto PCM; `mpv_set_property_string("af")` puede devolver éxito aunque el grafo falle |
| La receta Windows de `media_kit` habilita solo `overlay` y `equalizer` | `media-kit/libmpv-win32-audio-build` `packages/ffmpeg.cmake` (commit `222494909872cafd8359ec7a1bfd1e062f4482c9`, inspeccionado): `--disable-filters --enable-filter=overlay --enable-filter=equalizer` |
| La receta Android de `media_kit` habilita solo `overlay` y `equalizer` | `media-kit/libmpv-android-audio-build` `buildscripts/scripts/ffmpeg.sh` (commit `eb0af4e4e68691aaba323d9cbaf7f00045d9b3fe`, inspeccionado): mismas flags |
| Un binario con filtros completos sí procesa PCM y carga en `media_kit` 1.2.6 | AUDIO-09/10: shinchiro 20261210, API 131079, PCM PASS para vol/EQ/limiter/cadena; spike `media_kit` PASS (play/pause/seek/stop/af hot/2 players) |
| Candidato full no apto para distribuir tal cual | AUDIO-11: 123,3 MB, licencia/config NO CONFIRMADA (probable GPL), sin SBOM, no Android runtime |

## 3. Versiones fijadas (propuesta de pin)

> Los commits/refs abajo son los **pins propuestos** para la primera build reproducible. Deben quedar congelados en el manifiesto del artefacto; cualquier cambio exige revalidación PCM+media_kit.

### 3.1 Stack de la app (no cambiar)

| Componente | Versión fijada (existente) |
|---|---:|
| Flutter / Dart (CI referencia) | 3.47.6 / 3.13.5 (AUDIO-07) |
| `media_kit` | 1.2.6 |
| `media_kit_libs_audio` | 1.0.7 |
| `media_kit_libs_windows_audio` | 1.0.9 |
| `media_kit_libs_android_audio` | 1.3.8 |

### 3.2 Recetas base (fork/copia aislada, NO upstream en producción)

| Plataforma | Repo base | Pin propuesto | Nota |
|---|---|---|---|
| Windows x64 | `media-kit/libmpv-win32-audio-build` | `222494909872cafd8359ec7a1bfd1e062f4482c9` (2024-02-28) | Observado en inspección; contiene `ffmpeg` pin y `mpv` sin pin |
| Android (todas ABIs) | `media-kit/libmpv-android-audio-build` | `eb0af4e4e68691aaba323d9cbaf7f00045d9b3fe` (2025-12-08) | Observado; define versiones en `buildscripts/include/depinfo.sh` |

### 3.3 Fuentes de mpv/FFmpeg/deps (a fijar en la build)

| Componente | Windows (receta actual) | Android (receta actual) | Acción de pin |
|---|---|---|---|
| FFmpeg | `GIT_TAG ea3d24bbe3c58b171e55fe2151fc7ffaca3ab3d2` (`FFmpeg/FFmpeg`) | `v_ffmpeg=6.0` (depinfo) | **Fijar commit SHA exacto** para ambas; no usar tag flotante |
| mpv | `GIT_REPOSITORY https://github.com/mpv-player/mpv.git`, **sin `GIT_TAG`** | `v_mpv=0.35.1` (depinfo) | **OBLIGATORIO fijar commit SHA/tag inmutable** (Windows hoy es no reproducible) |
| libass/fribidi/harfbuzz/freetype/etc. | según `packages/*.cmake` | según `buildscripts/scripts/*.sh` | Registrar commit/tag+SHA256 en SBOM |
| Android NDK | N/A | `v_ndk=27.1.12297006`, SDK `11076708_latest`, build-tools `35.0.0` | Fijar versión NDK/SDK exacta en CI |
| mbedtls (Android) | N/A | `3.6.1` | Pin existente; registrar |
| libxml2 (Android) | N/A | `2.10.3` | Pin existente; registrar |

**Riesgo de reproducibilidad actual:** la receta Windows no fija `mpv` commit; la receta Android usa `v_sdk=*_latest`. Ambos deben congelarse antes de declarar build reproducible.

## 4. Configuración propuesta (mínima)

### 4.1 Principio

Partir de la receta `media_kit` (misma familia que el backend actual) y **solo añadir filtros DSP faltantes**. No habilitar `--enable-gpl` ni `--enable-nonfree`. No habilitar encoders/video features innecesarios.

### 4.2 FFmpeg - flags a conservar

Conservar (Windows/Android, ya presentes): `--disable-gpl --disable-nonfree --enable-version3 --enable-static --disable-shared --enable-avfilter --enable-avutil --enable-avcodec --enable-avformat --enable-swresample --disable-muxers --disable-encoders --disable-programs --disable-doc --disable-postproc --disable-filters` + decodificadores/demuxers/parsers/protocols/audio existentes.

### 4.3 FFmpeg - filtros a añadir (delta mínimo)

| Filtro | Motivo (uso real) | Prioridad |
|---|---|---|
| `volume` | Preamp/ganancia de `EqualizerDsp` y subharmonic `volume=` | **Obligatorio** |
| `equalizer` | Bandas gráficas y peaking paramétrico | **Obligatorio** (ya existe) |
| `alimiter` | Anti-clipping/limitador final de cadena | **Obligatorio** |
| `bass` | Parametric lowShelf | Obligatorio para paridad paramétrica |
| `treble` | Parametric highShelf | Obligatorio para paridad paramétrica |
| `lowpass` | Parametric lowpass + subharmonic | Obligatorio (subharmonic) |
| `highpass` | Parametric highpass | Obligatorio (paridad paramétrica) |
| `asplit` | Subharmonic | Obligatorio (subharmonic) |
| `amix` | Subharmonic | Obligatorio (subharmonic) |
| `asetrate` | Subharmonic (octava abajo) | Obligatorio (subharmonic) |
| `atempo` | Subharmonic (compensa duración) | Obligatorio (subharmonic) |
| `aresample` | Plomería/subharmonic | Obligatorio |
| `aformat` | Plomería lavfi | Recomendado |
| `abuffer` / `abuffersink` | Plomería lavfi | Recomendado |
| `anull` | Diagnóstico/fallback | Recomendado |

**No incluir:** `acompressor` (falló en AUDIO-09), `loudnorm`/`dynaudnorm` (no usados), filtros de video, `--enable-gpl` components.

### 4.4 FFmpeg - codecs/demuxers delta

Añadir para cubrir `AppConstants.audioExtensions` no explícitos en la receta base: `--enable-demuxer=caf`, `--enable-decoder=amrnb`, `--enable-decoder=amrwb`, `--enable-decoder=speex` (LGPL-compatible; confirmar en commit fijado).

### 4.5 mpv - configuración

Conservar: `-Dlibmpv=true -Dgpl=false` (Windows meson) y equivalente Android. No habilitar Lua/JS/video outputs innecesarios más allá de lo que la receta base ya requiere para `media_kit`. Asegurar `audio-device`/`af`/`ao` funcionales.

### 4.6 Compatibilidad ABI / `media_kit`

- Objetivo: cargar con `media_kit 1.2.6` (`NativePlayer`/`Player`, `ensureInitialized`, `setProperty/getProperty('af')`, `setAudioDevice`, dos instancias).
- AUDIO-10 mostró carga con API 131079 (candidato) vs 131073 (stock): **no asumir** compatibilidad completa; gate obligatorio.
- No cambiar API Dart ni paquetes.

## 5. Procedimiento de compilación reproducible (Windows x64 primero)

> **No ejecutado** (toolchain ausente / sin autorización). Pasos para ejecutar en CI aislada o host autorizado.

### Paso 0 — Control previo
- Confirmar autorización para usar toolchain y clonar fuentes (no en este entorno).
- Fijar commits (`win_build_commit`, `mpv_commit`, `ffmpeg_commit`) y crear manifiesto.

### Paso 1 — Obtener receta en directorio aislado
```bash
git clone https://github.com/media-kit/libmpv-win32-audio-build.git /tmp/audio12-win
cd /tmp/audio12-win
git checkout 222494909872cafd8359ec7a1bfd1e062f4482c9
```

### Paso 2 — Fijar `mpv` commit (reproducibilidad)
Editar copia aislada `packages/mpv.cmake`: añadir `GIT_TAG <mpv_commit_fijado>` y registrar SHA.

### Paso 3 — Aplicar parche de filtros (copia aislada)
```bash
python3 patch_windows_ffmpeg_filters.py /tmp/audio12-win/packages/ffmpeg.cmake
git diff -- packages/ffmpeg.cmake > /tmp/audio12-win/changes.diff
```
Parche preparado: `%TEMP%\audio12_prep\patch_windows_ffmpeg_filters.py` (añade los filtros de §4.3 y codecs §4.4; verifica `--disable-gpl/--disable-nonfree`; crea backup).

### Paso 4 — Compilar (Ubuntu/mingw, según receta media-kit)
```bash
cmake -S /tmp/audio12-win -B /tmp/audio12-win-build -G Ninja \
  -DCMAKE_INSTALL_PREFIX=/tmp/audio12-win-install \
  -DTARGET_ARCH=x86_64-w64-mingw32 \
  -DCOMPILER_TOOLCHAIN=gcc
cmake --build /tmp/audio12-win-build --target mpv
```
Herramientas esperadas (no instaladas aquí): `cmake`, `ninja`, `meson>=1.3`, `gcc-mingw-w64-x86-64`, `pkg-config`, `nasm/yasm`, `python3`, `git`, `7z`. Plantilla CI aislada: `%TEMP%\audio12_prep\ci_template_reduced_backend.yml` (**no en `.github/workflows`**).

### Paso 5 — Empaquetar evidencia
- `sha256sum libmpv-2.dll > libmpv-2.dll.sha256`
- Guardar `ffmpeg -version/-filters` (o manifiesto mpv), `mpv --version`, `git diff`, SBOM (`depinfo`/cmake refs + hashes), tamaño.

### Paso 6 — Gate (ver §7). No copiar a `build/` del proyecto ni a paquetes de producción.

## 6. Estrategia Android y ABIs (posterior)

| Item | Plan |
|---|---|
| Receta base | `media-kit/libmpv-android-audio-build` pin `eb0af4e4e68691aaba323d9cbaf7f00045d9b3fe` + parche `%TEMP%\audio12_prep\patch_android_ffmpeg_filters.py` |
| ABIs | `arm64-v8a` (primero), `armeabi-v7a`, `x86_64`, `x86` (según soporte actual del paquete 1.3.8) |
| NDK/SDK | Fijar `v_ndk`/`v_sdk`/build-tools (no `latest`) |
| Salida | `default-<abi>.jar`/`.so` con SHA256 + manifiesto por ABI |
| Compatibilidad | Mantener `ao=opensles`, `audio-device`, ABI de `media_kit_libs_android_audio 1.3.8` |
| Validación runtime | **Obligatoria en dispositivo real/emulador** con logcat + evidencia de grafo/PCM/efecto; sin inferir desde Windows |
| Riesgo | Tamaño por ABI, diferencias de audio output/latencia, ausencia de toolchain en entorno actual |

## 7. Matriz de pruebas PCM / compatibilidad

Herramienta preparada: `%TEMP%\audio12_prep\verify_pcm_and_manifest.ps1` (auto-test PASS sobre candidato full conocido; **no ejecutada sobre backend reducido**).

| # | Prueba | Método / criterio PASS | Estado (backend reducido) |
|---|---|---|---|
| P1 | Baseline PCM 48 kHz mono | salida = referencia (pico/RMS dentro de tolerancia) | PENDIENTE |
| P2 | Baseline 44.1 kHz mono | idem | PENDIENTE |
| P3 | Baseline 48 kHz estéreo | idem (2ch) | PENDIENTE |
| P4 | Volumen +12 dB | `volume` parseado en grafo + pico/RMS aumenta ~+12 dB (o clip medible) | PENDIENTE |
| P5 | Volumen -6 dB | atenuación ~-6 dB | PENDIENTE |
| P6 | EQ 1 banda | `equalizer` en grafo + delta RMS/pico medible vs baseline | PENDIENTE |
| P7 | EQ 2 bandas | delta distinto a 1 banda | PENDIENTE |
| P8 | Limitador señal caliente | `volume=+12dB,alimiter=0.89` => pico <= ~0.90 (-1 dBFS aprox) | PENDIENTE |
| P9 | Cadena combinada | `volume+equalizer+alimiter` sin error de grafo + delta PCM | PENDIENTE |
| P10 | Cadena tipo Polaris | `volume + 2x equalizer + alimiter` (sintaxis `EqualizerDsp`) | PENDIENTE |
| P11 | Manifiesto filtros core | `volume,equalizer,bass,treble,lowpass,highpass,alimiter` presentes en grafo | PENDIENTE |
| P12 | Subarmónico completo | `asplit/lowpass/volume/aresample/asetrate/atempo/amix/alimiter` sin error de grafo | PENDIENTE |
| P13 | Hot-change `af` | dos contextos cambian cadena en caliente; `af` leído refleja cambio | PENDIENTE |
| P14 | Dos instancias simultáneas | 2 `mpv_handle`/2 `Player` con AF independiente + volumen independiente | PENDIENTE |
| P15 | Compatibilidad `media_kit` 1.2.6 | spike `%TEMP%\audio10_mk`: load/init/open/play/pause/seek/stop/dispose + af hot | PENDIENTE |
| P16 | Crossfade real (app aislada) | dos decks `AudioEngineService`, cambio de filtros durante fundido, sin crash/leak | PENDIENTE |
| P17 | ReplayGain + DSP | gain efectivo no rompe ni se duplica; orden seguro | PENDIENTE |
| P18 | Fallback AUDIO-04B | filtro no soportado => degradación honesta, sin ganancia positiva desprotegida | PENDIENTE |
| P19 | Android runtime arm64 | logcat + evidencia PCM/grafo en dispositivo real | PENDIENTE |

**Regla:** `setProperty('af') == 0` **no** aprueba ninguna prueba DSP (AUDIO-06).

## 8. Controles de tamaño, licencias, procedencia y ABI

| Control | Criterio | Estado |
|---|---|---|
| Tamaño | Medir DLL/`.so` por ABI; comparar con 15,5 MB (stock Win) y 123,3 MB (full). Presupuesto: definir antes de integrar (recomendación: objetivo <30 MB Win, sujeto a medición real) | NO DISPONIBLE |
| Licencia FFmpeg | Mantener `--disable-gpl --disable-nonfree`; verificar con `ffmpeg -version`/configure log/SBOM que no entraron componentes GPL/nonfree | PENDIENTE |
| Licencia mpv | `-Dgpl=false`; revisar `Copyright` y archivos enlazados | PENDIENTE |
| Linkado estático | FFmpeg enlazado estáticamente en `libmpv-2.dll`: cumplir obligaciones LGPL (fuente correspondiente, avisos, relinkado/oferta) | NO CONFIRMADO |
| Procedencia | Commits fijados + SHA256 de artefactos + `changes.diff` + SBOM + fuente de receta | PENDIENTE |
| Patentes codecs | Riesgo de distribución según jurisdicción/codec (aviso FFmpeg legal) | PENDIENTE revisión |
| ABI Windows | x64, compatible con carga actual (`libmpv-2.dll`) y `media_kit` Windows audio 1.0.9 | PENDIENTE |
| ABI Android | arm64-v8a/armeabi-v7a/x86_64/x86 según paquete; empaquetado como jars/ABI compatibles | PENDIENTE |
| Fallback | Mantener binarios actuales intactos; cualquier experimento fuera de `build/` producción | CUMPLIDO (plan) |

## 9. Bloqueos reales

- **Toolchain no disponible en host:** falta `cmake`, `ninja`, `meson`, `gcc/clang`, `pkg-config`, `nasm/yasm`, `make`, `sh/bash`, NDK/SDK, `adb`. (MSYS2 ausente; `python` stub de Store.)
- **Política de tarea:** no instalar toolchains ni descargar componentes pesados automáticamente.
- **Reproducibilidad incompleta en receta base:** Windows no fija commit de `mpv`; Android usa `v_sdk=*_latest`.
- **Sin dispositivo Android para runtime.**
- **Sin decisión legal** sobre distribución LGPL/GPL/patentes.

## 10. Siguiente paso (no ejecutar AUDIO-13)

1. Autorizar ejecución en CI aislada (o host con toolchain) para compilar **Tier 1 Windows x64** con commits fijados.
2. Generar artefacto + SHA256 + SBOM + manifiesto.
3. Ejecutar `verify_pcm_and_manifest.ps1` y spike `media_kit 1.2.6`; registrar PASS/FAIL con evidencia.
4. Si Windows PASS: compilar Android `arm64-v8a` y validar runtime real.
5. Revisión legal/licencias antes de cualquier integración.

**Mientras tanto:** backend actual + AUDIO-04B (DSP degradado/honesto). No se declara DSP real activo. 

## 11. Artefactos preparados (aislados)

- `%TEMP%\audio12_prep\patch_windows_ffmpeg_filters.py` — parche FFmpeg Windows (copia aislada).
- `%TEMP%\audio12_prep\patch_android_ffmpeg_filters.py` — parche FFmpeg Android.
- `%TEMP%\audio12_prep\verify_pcm_and_manifest.ps1` — gate PCM/manifiesto/hot-change/2 contextos (auto-test PASS sobre candidato full).
- `%TEMP%\audio12_prep\ci_template_reduced_backend.yml` — plantilla CI aislada (no instalada en workflows).
- `%TEMP%\audio12_verify_selftest\pcm_report.json` — evidencia del auto-test del harness (candidato shinchiro full, no backend reducido).
