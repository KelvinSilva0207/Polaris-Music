# AUDIO-12 - Preparación del backend reducido (libmpv/FFmpeg)

Fecha: 2026-12-23 (entorno local).
Alcance: **preparación de ruta reproducible**, sin compilar binarios nuevos, sin integrar en producción. Basado en AUDIO-09, AUDIO-10 y AUDIO-11 (leídos antes de actuar).
Restricciones cumplidas: no se reemplazaron DLL/`.so`, no se modificó el motor de audio de producción, no se instalaron toolchains ni se descargaron componentes pesados, no se tocaron `pubspec.yaml`, `pubspec.lock`, `EqualizerDsp`, `AudioEngineService`, ReplayGain, Polaris Studio, Drift/migraciones, `lib/core/services/update_service.dart`, `test/now_playing_layout_test.dart`, workflows ni cambios preexistentes. Sin commits/push ni operaciones Git destructivas. Artefactos preparados solo en `%TEMP%\audio12_prep\` y `%TEMP%\audio12_verify_selftest\`.

## 0. Resumen ejecutivo

- **Causa raíz identificada (evidencia de fuente oficial):** los builds reducidos de `media_kit` para Windows y Android compilan FFmpeg con `--disable-filters --enable-filter=overlay --enable-filter=equalizer` **únicamente**. Por eso `volume` (lavfi), `alimiter`, `bass`, `treble`, `lowpass`, `highpass`, `asplit`, `amix`, `asetrate` y `atempo` no existen en el backend actual, aunque `mpv_set_property_string("af", ...)` devuelva éxito.
- **Ruta propuesta (NUEVA, basada en evidencia):** bifurcar (fork/copia aislada) las recetas propias de `media_kit` — `media-kit/libmpv-win32-audio-build` (Windows x64) y `media-kit/libmpv-android-audio-build` (Android por ABI) — y añadir **solo** los filtros requeridos, preservando `--disable-gpl --disable-nonfree --enable-version3` (FFmpeg) y `-Dgpl=false` (mpv). Es la vía de menor riesgo de compatibilidad con `media_kit 1.2.6` y la que permite apuntar a **LGPL** en lugar del build `shinchiro` completo (123,3 MB, licencia NO CONFIRMADA, probable GPL).
- **Estado de compilación:** **NO PROBADO / BLOQUEADO** en este entorno (sin toolchain de compilación cruzada, sin autorización para instalarla ni descargar dependencias pesadas). No se afirma tamaño, rendimiento ni funcionamiento de un backend reducido.
- **Herramienta de verificación preparada y auto-verificada:** `verify_pcm_and_manifest.ps1` pasó (`OVERALL=PASS`) sobre el DLL candidato ya validado en AUDIO-09/10, demostrando que el gate PCM/manifiesto está listo para ejecutarse sobre el backend reducido cuando se compile.
- **Decisión AUDIO-11 permanecer vigente:** `COMPILAR BACKEND REDUCIDO`; sin autorización de integración. Mantener AUDIO-04B (DSP degradado/honesto) en producción.

## 1. Dependencias y capacidades realmente usadas por la aplicación

Inventario verificado en lectura (sin cambios):

| Area | Evidencia en el proyecto | Requisito para el backend |
|---|---|---|
| Reproductor | `media_kit 1.2.6`, `media_kit_libs_audio 1.0.7`; Windows `media_kit_libs_windows_audio 1.0.9` (`mpv-dev-x86_64-20230924-git-652a1dd.7z`, MD5 `cd738e16e2a19626d7cfa48801524f8c`); Android `media_kit_libs_android_audio 1.3.8` (jars `v1.1.8` por ABI) | ABI/API C de libmpv compatible con `media_kit 1.2.6` (AUDIO-10 mostró carga con API 131079 vs 131073 stock; el backend reducido debe revalidarse igual) |
| Opciones mpv que `media_kit` fija al iniciar | `lib/src/player/native/player/real.dart` (~L2389-2446): `idle`, `pause`, `keep-open`, `audio-display`, `network-timeout`, `scale`, `dscale`, `dither`, `cache`, `cache-on-disk`, `hr-seek`, `hr-seek-framedrop`, `demuxer-max-bytes`, `demuxer-max-back-bytes`, `demuxer-lavf-o`, `sub-ass`, `ao=opensles` (Android físico/API>25) / `ao=null` (emulador antiguo), `vo` opcional | No eliminar opciones ni salidas de audio (`wasapi` en Windows, `opensles` en Android) ni `demuxer-lavf-o`/protocolos de red |
| Propiedades que usa Polaris | `AudioEngineService`: `NativePlayer.setProperty('af', ...)` + `getProperty('af')`, `setAudioDevice` (`audio-device`), volumen ReplayGain aplicado en Dart, `Player.open(Media(...))` con `httpHeaders`, dos decks para crossfade | `af` con `lavfi`, `audio-device`, `volume`, decodificación local + HTTP(S), soporte de dos instancias simultáneas |
| Formatos indexados | `AppConstants.audioExtensions` (26 extensiones): `mp3, flac, wav, aac, m4a, alac, ogg, oga, opus, wma, aiff, aif, ape, wv, mka, dsf, dff, mpc, mp2, mp4, webm, caf, amr, ac3, dts, tta, spx` | Decodificadores/demuxers nativos equivalentes a la receta media-kit + `caf`, `amr*`, `speex` (ver §2) |
| DSP (fuente de cadena) | `EqualizerDsp.buildFilter()` / `buildFilterCandidates()`: `volume=<dB>dB`, N × `equalizer=f=..:t=q:w=..:g=..`, `bass`/`treble` (parametrico), `alimiter=limit=0.89:level=0`, y rama subarmónica `asplit=2[pm][sb];[sb]lowpass=...,volume=...,aresample=48000,asetrate=24000,atempo=2,aresample=48000[so];[pm][so]amix=inputs=2:duration=first:normalize=0` | Filtros listados en §2; bandas 31 Hz–16 kHz, ganancias ±12 dB, 44.1/48 kHz, mono y estéreo |
| ReplayGain | `ReplayGain`/`ReplayGainTags` (`audio_metadata_reader`, en Dart) y `ReplayGain.effectiveVolume` aplicado sobre `volume` de mpv | **No requiere filtro FFmpeg nuevo**; requiere que la cadena `af` no rompa el volumen efectivo ni el crossfade (validación de integración, §5) |

**Hallazgo decisivo (fuentes oficiales consultadas):**
- `media-kit/libmpv-win32-audio-build/packages/ffmpeg.cmake`: pinned `FFmpeg GIT_TAG ea3d24bbe3c58b171e55fe2151fc7ffaca3ab3d2`, `--disable-gpl --disable-nonfree --enable-version3`, `--disable-filters`, y solo `--enable-filter=overlay` y `--enable-filter=equalizer`. `packages/mpv.cmake`: meson `-Dgpl=false -Dlibmpv=true`, sin `GIT_TAG` fijado (punto a corregir para reproducibilidad).
- `media-kit/libmpv-android-audio-build/buildscripts/scripts/ffmpeg.sh`: mismos flags de licencia y `--enable-filter=overlay`, `--enable-filter=equalizer`; `build.sh` compila `armv7l, arm64, x86, x86_64` con NDK (API 21).
- Esto corrobora AUDIO-05/06/07/08 y explica el fallo de la cadena Polaris sin necesidad de suposiciones.

## 2. Configuración propuesta del backend reducido

### 2.1 Filtros mínimos obligatorios (Nivel 1 —cadena Polaris completa)

Añadir a la receta FFmpeg de `media-kit` (Windows y Android), conservando `--disable-filters` y el resto de la receta:

```
--enable-filter=volume
--enable-filter=equalizer          # ya presente en la receta base
--enable-filter=alimiter
--enable-filter=bass               # parametrico lowShelf
--enable-filter=treble             # parametrico highShelf
--enable-filter=lowpass            # parametrico lowpass + subharmonic
--enable-filter=highpass           # parametrico highpass
--enable-filter=asplit             # subharmonic
--enable-filter=amix               # subharmonic
--enable-filter=asetrate           # subharmonic
--enable-filter=atempo             # subharmonic
--enable-filter=aresample          # plomeria / subharmonic
--enable-filter=aformat            # plomeria lavfi
--enable-filter=abuffer            # plomeria lavfi
--enable-filter=abuffersink        # plomeria lavfi
--enable-filter=anull              # plomeria / diagnostico
```

Notas de evidencia:
- `volume`, `alimiter`, `amix`, `asetrate`, `atempo`, `aresample` y `af_biquads.c` (implementa `equalizer`, `bass`, `treble`, `lowpass`, `highpass`) declaran **LGPLv2.1+** en sus cabeceras de FFmpeg (verificado en `FFmpeg/FFmpeg master`, a confirmar sobre el commit fijado al compilar).
- `--disable-gpl` hará que FFmpeg descarte cualquier filtro/registro GPL-only: tras compilar, **obligatorio** verificar el manifiesto real (`ffmpeg -filters` + `verify_pcm_and_manifest.ps1`) y no asumir disponibilidad por el flag configurado.
- El parche propuesto NO incluye `acompressor` (falló en AUDIO-09) ni `loudnorm`/`dynaudnorm` (no usados por Polaris).

### 2.2 Codecs/demuxers y opciones de compatibilidad

- Mantener íntegramente la lista de decodificadores/demuxers/parsers/protocolos de la receta media-kit (ya cubre los formatos principales de `AppConstants.audioExtensions`, incl. `mp3`, `flac`, `pcm`, `aac`, `ac3`, `alac`, `ape`, `wavpack`, `wma*`, `dsd*`, `dca`, `mpc*`, `opus`, `vorbis`, `tta`, `matroska`, `mov`, `ogg`, `asf`, `dsf`, `wv`, `aiff`, `http/https/file/cache/data/...`).
- Añadir (no GPL): `--enable-demuxer=caf`, `--enable-decoder=amrnb`, `--enable-decoder=amrwb`, `--enable-decoder=speex` para cubrir `caf`, `amr`, `spx`.
- Mantener salidas de audio y opciones requeridas por `media_kit`: `wasapi` (Windows), `opensles` (Android), `audio-device`, `demuxer-lavf-o`, `cache`, sin desactivar `libass`/`audio-display` si `media_kit` fija `sub-ass` (Tier 1 preserva todas las dependencias de la receta base; Tier 2 solo tras validar).

### 2.3 Fijación de fuentes y reproducibilidad

| Elemento | Acción requerida |
|---|---|
| Receta Windows | Fijar commit exacto de `media-kit/libmpv-win32-audio-build` (NO `master` móvil) |
| Receta Android | Fijar commit exacto de `media-kit/libmpv-android-audio-build` (NO `master` móvil) |
| FFmpeg Windows | Mantener `ea3d24bbe3c58b171e55fe2151fc7ffaca3ab3d2` o fijar commit auditado y registrar SHA256 del tarball |
| mpv | **Añadir `GIT_TAG` fijo** en `packages/mpv.cmake` (la receta base no lo fija) y registrar hash |
| Dependencias externas | Registrar versiones/resolved commits en `SBOM.txt`; archivar `configure` line y `git diff > changes.diff` |
| Salida | `libmpv-2.dll` (Win x64) / `libmpv.so` por ABI (Android) + `.sha256` + manifiesto de filtros + `changes.diff` |

### 2.4 Niveles propuestos

| Nivel | Contenido | Riesgo | Estado |
|---|---|---|---|
| **Tier 1 (recomendado primero)** | Fork de recetas media-kit + solo filtros §2.1 + codecs §2.2 + commits fijados | Bajo: compatibilidad probada de la receta base con `media_kit`; solo se habilitan filtros | NO COMPILADO |
| **Tier 2 (opcional, solo si Tier 1 excede presupuesto)** | Recortar dependencias no-audio (libass/libplacebo/openal/imagen/video decoders, etc.) sobre Tier 1 | Medio-alto: puede romper opciones que `media_kit` fija; exige repetir todo el gate | NO COMPILADO / NO PROBADO |

No se estima tamaño final del DLL reducido: **NO DISPONIBLE** sin compilación real (referencias: 15,5 MB stock; 123,3 MB shinchiro full).

## 3. Dependencias y licencias

### 3.1 Comparativa de licencia (por qué no usar shinchiro full)

| Opción | Config | Licencia efectiva esperada | Evidencia / estado |
|---|---|---|---|
| `shinchiro/mpv-winbuild-cmake` 20261210 (AUDIO-09/10) | build "full" | **Probable GPL** (FFmpeg/mpv con componentes GPL) | **NO CONFIRMADA** (sin manifiesto/config exacta, AUDIO-11); 123,3 MB |
| **Backend reducido propuesto (Tier 1)** | FFmpeg `--disable-gpl --disable-nonfree --enable-version3`; mpv `-Dgpl=false` | **Objetivo LGPLv2.1+** (mpv sin archivos GPL-only; FFmpeg base LGPLv2.1+ con posibles libs externas LGPLv3/BSD/MIT/Apache) | Dirección documentada por fuentes oficiales; **NO CONFIRMADA hasta compilar y auditar SBOM real** |

Fuentes oficiales consultadas:
- `ffmpeg.org/legal.html`: FFmpeg base LGPLv2.1+; usar componentes GPL (`--enable-gpl`) o nonfree hace aplicar GPL a todo FFmpeg; checklist de cumplimiento LGPL (incluye distribución de código fuente correspondiente, avisos, EULA, no reversa prohibida).
- `mpv/Copyright`: mpv es GPLv2+ por defecto, pero **LGPLv2.1+ si se construye sin archivos GPL-only (`-Dgpl=false`)**, con la advertencia explícita de que el switch por sí solo no crea una concesión LGPL; requiere revisión de archivos/linkado.

### 3.2 Dependencias externas presentes en la receta base (a auditar en SBOM)

- FFmpeg `DEPENDS` (`packages/ffmpeg.cmake`): `amf-headers`, `bzip2`, `lame`, `libass`, `libpng`, `libsoxr`, `libwebp`, `libzimg`, `libmysofa`, `harfbuzz`, `opus`, `speex`, `vorbis`, `libxml2`, `libvpl`, `mbedtls`.
- mpv `DEPENDS` (`packages/mpv.cmake`): `fribidi`, `lcms2`, `libarchive`, `libass`, `libjpeg`, `libpng`, `uchardet`, `openal-soft`, `mujs`, `libplacebo`, además de `ffmpeg`.
- Matiz legal importante: la receta media-kit **enlaza estáticamente** FFmpeg dentro de `libmpv-2.dll`. El checklist LGPL de FFmpeg recomienda linkado dinámico; para linkado estático se deben cumplir las obligaciones de LGPL (disponibilidad de código fuente/codificación objeto para relinkado, avisos y documentación de build). **Requiere revisión legal antes de distribuir**; no se declara conformidad.
- Nota: los paquetes Dart `media_kit*` son MIT (ver `LICENSE` en Pub Cache), pero no cubren el binario nativo.

### 3.3 Obligaciones de redistribución (si se confirma LGPL)

- Avisos de licencia/copyright de mpv, FFmpeg y dependencias externas en la distribución y en "Acerca de"/EULA.
- Código fuente correspondiente exactamente al binario distribuido (tarballs o zip + `changes.diff` + línea de configure/meson + commits fijados), ofrecido con el binario.
- No incluir restricciones de ingeniería inversa incompatibles con LGPL.
- Evaluar patentes de codecs para distribución comercial (advertencia oficial de FFmpeg).
- **Estado:** NO CONFIRMADO / pendiente de decisión legal (AUDIO-11 gate #1).

## 4. Scripts y documentación preparados (aislados)

Todos en `%TEMP%\audio12_prep\` (fuera del árbol de producción; ninguno modifica binarios, deps ni workflows):

| Archivo | Función | Ejecución |
|---|---|---|
| `patch_windows_ffmpeg_filters.py` | Aplica los flags de filtros §2.1 + codecs §2.2 a una **copia aislada** de `packages/ffmpeg.cmake`; verifica ancla y preservación de `--disable-gpl`/`--disable-nonfree`; crea `.audio12.bak`; imprime diff para revisión | Preparado, **NO EJECUTADO** sobre receta real |
| `patch_android_ffmpeg_filters.py` | Equivalente para copia aislada de `buildscripts/scripts/ffmpeg.sh` | Preparado, **NO EJECUTADO** |
| `verify_pcm_and_manifest.ps1` | Gate objetivo: carga `libmpv-2.dll` por P/Invoke; reporta `mpv-version`, `ffmpeg-version`, `mpv_client_api_version`; ejecuta baseline (48k/44.1k mono/stereo), ganancia +12/-6 dB, EQ 1/2 bandas, limitador con señal caliente, cadena combinada, cadena tipo Polaris, manifiesto de filtros core y subarmónico, cambio de `af` en caliente + dos contextos con volumen independiente; escribe JSON con checks y `OVERALL=PASS/FAIL` | **Auto-verificado: PASS** sobre DLL candidato `shinchiro-20261210` (`%TEMP%\audio12_verify_selftest\pcm_report.json`, 123.267.584 B, 12/12 checks obligatorios + manifiesto subarmónico). **NO EJECUTADO sobre backend reducido** |
| `ci_template_reduced_backend.yml` | Plantilla aislada de GitHub Actions (Windows build + hash/SBOM + gate PCM/media_kit); **NO ubicada** en `.github/workflows` | Preparada, **NO EJECUTADA** |

**Evidencia adicional aportada por el auto-test del harness (candidato full, aislado):** la cadena subarmónica completa (`asplit`, `lowpass`, `aresample`, `asetrate`, `atempo`, `amix`, `alimiter`) inicializó sin errores de grafo y con PCM medible (`peak 0.89004`, `rms 0.6152`). Esto cierra el item "subharmonic end-to-end" **solo para el candidato full** (AUDIO-10); sigue **NO PROBADO** para el backend reducido.

## 5. Bloqueos reales

| Bloqueo | Detalle | Estado |
|---|---|---|
| Toolchain ausente | `cmake`, `ninja`, `meson`, `gcc/clang`, `cl`, `pkg-config`, `nasm/yasm`, `make`, `bash/sh`, `msys64`, Android NDK/SDK y `adb` NO disponibles en el host | **BLOQUEADO** |
| Sin autorización de instalación/descarga | AUDIO-12 prohíbe instalar toolchains o descargar componentes pesados; no se ejecutó ninguna build ni fetch de fuentes grandes | **BLOQUEADO** |
| Compilación del backend reducido | No existe artefacto reducido; tamaño, flags efectivos y resultados PCM del binario reducido son desconocidos | **NO PROBADO** |
| Licencia del binario final | Dirección LGPL documentada, pero sin SBOM/config real ni dictamen legal | **NO CONFIRMADO** |
| Android runtime | Sin dispositivo/emulador/NDK; no se puede validar `.so` ni `ao=opensles` en ejecución | **NO PROBADO** |
| Compatibilidad media_kit del binario reducido | Solo se probó el candidato full en AUDIO-10; un build reducido con la receta base debería ser más cercano al stock, pero debe validarse | **NO PROBADO** |
| Integración/crossfade real | `AudioEngineService` y ReplayGain no se ejecutaron contra backend experimental | **NO PROBADO** |
| Presupuesto de tamaño | Sin medición del binario reducido ni del instalador/APK | **NO DISPONIBLE** |

## 6. Plan de validación

### 6.1 Windows x64 (prioritario, tras autorización de build)

1. **Preparación aislada:** clonar `media-kit/libmpv-win32-audio-build` en directorio temporal, fijar commits (receta, mpv, FFmpeg), ejecutar `patch_windows_ffmpeg_filters.py`, revisar `git diff`.
2. **Compilación en CI aislada** (Ubuntu + mingw-w64/meson/ninja según plantilla), sin tocar trabajo local ni producción. Publicar `libmpv-2.dll`, `.sha256`, `SBOM.txt`, `changes.diff`, manifiesto `ffmpeg -filters`/`ffmpeg -version`.
3. **Gate PCM obligatorio:** `verify_pcm_and_manifest.ps1 -DllPath <reducido>` → exigir `OVERALL=PASS` (incluye `manifest_core` y `manifest_subharmonic` sin `No such filter` ni errores de grafo).
4. **Gate de compatibilidad `media_kit 1.2.6`:** reutilizar spike aislado `%TEMP%\audio10_mk` (swap solo en `build\...\Release\`), exigir `RESULT=PASS`: `ensureInitialized`, `Player/NativePlayer`, open/play/pause/seek/stop/dispose, `set/get af` en caliente, dos players/crossfade-like, volumen independiente.
5. **Gate de integración aislada (antes de autorizar AUDIO-13):** copia temporal de la app (worktree/directorio aparte, sin commitear) con el DLL reducido, cadena real de `EqualizerDsp` (10 bandas + paramétrico + subarmónico on/off + anti-clip + EQ off), ReplayGain, crossfade real de dos decks con cambio de filtros en caliente, recuperación/fallback AUDIO-04B y comprobación de que el estado de UI no anuncia DSP activo sin evidencia.

### 6.2 Android por ABI (posterior; sin inferir desde Windows)

1. Orden de ABIs: `arm64-v8a` primero, luego `armeabi-v7a`, `x86_64`, `x86` (o solo las definidas como objetivo de distribución). Receta: `media-kit/libmpv-android-audio-build` + `patch_android_ffmpeg_filters.py` + pinned commits, Android NDK (API 21 en `build.sh`), conservar `ao=opensles` y las opciones de `media_kit`.
2. **Gate estático por ABI:** `.so` con SHA256, SBOM, manifiesto de filtros y verificación de que `alimiter`, `volume`, `equalizer`, `asplit/amix/asetrate/atempo` están registrados y no son GPL-only.
3. **Gate runtime real (obligatorio):** APK de prueba aislada con el `.so` de `arm64-v8a` en dispositivo/emulador real; capturar logcat (`msg-level=all=v`) y evidencia de grafo/procesamiento PCM o efecto medible equivalente para el set mínimo de AUDIO-09/10 (ganancia ±, EQ, limitador con señal caliente, cadena Polaris, cambio en caliente, dos players). Repetir por ABI objetivo.
4. **Gate de integración:** crossfade real, ReplayGain y fallback AUDIO-04B en dispositivo; degradación honesta si un ABI carece de filtros.

### 6.3 Criterios de aceptación comunes

- `setProperty('af')` **nunca** es prueba suficiente: se exige ausencia de errores de grafo y delta PCM medible (AUDIO-06).
- Si el backend reducido no incluye algún filtro (p. ej. `configure` con `--disable-gpl` excluye uno), **no** declarar soporte: dejar que detección de capacidades y AUDIO-04B degraden sin ganancia positiva desprotegida.
- Sin compilación + PCM + media_kit + legal + Android runtime, **no se autoriza integración**.

## 7. Siguiente paso ejecutable

**Paso inmediato (requiere autorización explícita del usuario para instalar toolchain y ejecutar CI):**
1. Autorizar aprovisionamiento de toolchain de build en CI aislada (Ubuntu + mingw-w64/meson/ninja; sin modificar el host ni el repo de producción) y creación de un workflow **nuevo y separado** (no tocar `.github/workflows` existentes salvo autorización) o ejecución local bajo contenedor aislado.
2. Fijar commits de `media-kit/libmpv-win32-audio-build`, `mpv` y `FFmpeg`, aplicar `patch_windows_ffmpeg_filters.py` a la copia aislada y compilar el **Tier 1 Windows x64**.
3. Ejecutar `verify_pcm_and_manifest.ps1` sobre el artefacto resultante y el spike `media_kit` (`%TEMP%\audio10_mk`), adjuntando `OVERALL=PASS`, hashes y manifiesto de filtros.
4. En paralelo, someter a revisión legal la configuración LGPL resultante (`--disable-gpl`, `-Dgpl=false`, linkado estático de FFmpeg) antes de cualquier decisión de distribución.

Hasta entonces: **mantener backend actual con DSP degradado/honesto (AUDIO-04B)** y considerar **NO PROBADO** todo lo relativo al backend reducido.

## 8. Matriz final de estados

| Item | Estado |
|---|---|
| Causa raíz de falta de filtros en receta media-kit (Windows/Android) | **APROBADO** (evidencia de fuente oficial) |
| Configuración propuesta y parches preparados | **APROBADO** (preparación, no ejecución) |
| Harness `verify_pcm_and_manifest.ps1` como herramienta | **APROBADO** (auto-test PASS sobre candidato full) |
| Subarmónico end-to-end en candidato full shinchiro | **APROBADO** (aislado; nuevo evidencia AUDIO-12) |
| Compilación local/CI del backend reducido Windows | **NO PROBADO / BLOQUEADO** |
| PCM/media_kit sobre backend reducido Windows | **NO PROBADO** |
| Tamaño del backend reducido | **NO DISPONIBLE** |
| Licencia efectiva / cumplimiento LGPL del artefacto reducido | **NO CONFIRMADO** |
| Build y runtime Android ARM64 | **NO PROBADO** |
| Crossfade real y ReplayGain con backend reducido | **NO PROBADO** |
| Autorización de integración en producción | **NO AUTORIZADO** (AUDIO-11 vigente) |
