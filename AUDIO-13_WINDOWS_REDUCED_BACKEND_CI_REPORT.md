# AUDIO-13 — Windows x64 Reduced Backend CI Spike

Fecha: 2026-12-24 (preparación local).
Estado: **PREPARADO / NO EJECUTADO EN CI / NO VALIDADO**. No se descargaron toolchains, no se compiló el backend, no se sustituyeron DLL del proyecto ni se modificó el flujo de reproducción. Sin commits/push/limpieza.

## 1. Base revisada

- `AUDIO-09_BACKEND_SPIKE_REPORT.md`: candidato full shinchiro 20261210 PASS en PCM (volume/EQ/alimiter/cadena) pero no integrado; `acompressor` falló.
- `AUDIO-10_MEDIA_KIT_VALIDATION_REPORT.md`: compatibilidad `media_kit 1.2.6` PASS (aislado) con candidato full; 2 players/hot af PASS; Android runtime NO PROBADO; licencia/tamaño bloqueantes.
- `AUDIO-11_BACKEND_DECISION_REPORT.md`: decisión `COMPILAR BACKEND REDUCIDO`; no integrar.
- `AUDIO-12_BACKEND_BUILD_PREPARATION.md` / `AUDIO-12_REDUCED_BACKEND_BUILD_PLAN.md`: causa raíz confirmada (recetas media-kit solo habilitan `overlay,equalizer`), configuración mínima propuesta, harness preparado.

## 2. Reproducibilidad (pins)

| Item | Valor fijado | Evidencia / nota |
|---|---|---|
| Receta Windows | `media-kit/libmpv-win32-audio-build@222494909872cafd8359ec7a1bfd1e062f4482c9` (2024-02-28) | pin AUDIO-12; workflow input default |
| FFmpeg | `ea3d24bbe3c58b171e55fe2151fc7ffaca3ab3d2` | pin en `packages/ffmpeg.cmake` de la receta |
| mpv | `0897604298120c3f197fa151ff85c9b5213c26f6` (2024-02-28, mpv master <= fecha receta) | **Resuelto para reproducibilidad**; la receta original no fijaba `GIT_TAG`. Compatibilidad **PENDIENTE** de prueba por build real. |
| Runner | `windows-2022` (`workflow_dispatch`) | fijo en workflow; no `latest` para la imagen lógica |
| Toolchain action | `msys2/setup-msys2@v2` | action fijada por major; revisión de pin SHA recomendada antes de ejecución confiable |
| Paquetes MSYS2 | `mingw-w64-x86_64-{toolchain,cmake,ninja,meson,pkgconf,nasm,yasm,python}` + `git/make/unzip/p7zip` | `update: false`; versiones efectivas deben capturarse en logs/manifest del run |
| Flags críticos | FFmpeg `--disable-gpl --disable-nonfree --enable-version3 --disable-filters` + filtros delta; mpv `-Dgpl=false -Dlibmpv=true` | verificados por parche/manifest |

**Bloqueo de reproducibilidad residual:** la resolución de `mpv_commit` es razonada (commit de mpv en/antes de la fecha de la receta) pero **no validada por compilación**. Si falla, fijar un SHA alternativo compatible y registrar ambos en el reporte de la corrida.

## 3. Workflow experimental creado

Archivo: `.github/workflows/audio13_windows_backend_spike.yml` (nuevo, independiente; no modifica `ci.yml` ni otros workflows).

Comportamiento:
- `workflow_dispatch` manual, Windows x64 (`windows-2022`).
- Checkout de receta en `_audio13/recipe` (aislado).
- Pin de mpv commit en copia aislada (`tools/audio13_backend_spike/pin_mpv_commit.ps1`).
- Parche de filtros FFmpeg en copia aislada (`tools/audio13_backend_spike/patch_windows_ffmpeg_filters.py`).
- Captura de evidencia de flags/commits.
- Configura/build con CMake+Ninja (MSYS2). No copia DLL a `build/` del proyecto.
- Ejecuta harness PCM (`tools/audio13_backend_spike/verify_pcm_and_manifest.ps1`) solo si se produjo `libmpv-2.dll`.
- Valida manifiesto+PCM (`tools/audio13_backend_spike/validate_manifest_and_pcm.ps1`).
- Sube artifacts (`manifest.json`, `pcm_report.json`, logs, DLL experimental). No crea release.

## 4. Validación DSP (harness)

El harness `verify_pcm_and_manifest.ps1` comprueba por PCM/estado de grafo:
- Baseline 48k mono / 44.1k mono / 48k estéreo.
- Volumen +12 dB y -6 dB (delta PCM medible).
- EQ 1 banda y 2 bandas (delta RMS/peak medible).
- Limitador con señal caliente (`volume +12dB + alimiter 0.89` => pico <= ~0.90).
- Cadena combinada y cadena tipo Polaris (`volume + equalizer + alimiter`).
- Manifiesto de filtros core (`volume,equalizer,bass,treble,lowpass,highpass,alimiter`) y subarmónico (`asplit,amix,asetrate,atempo,aresample,lowpass,volume,alimiter`).
- Hot-change de `af` y dos contextos mpv independientes (volumen independiente + cadenas distintas/actualizadas).
- Errores de grafo (`No such filter` / init failed / config failed) = FAIL.

**No ejecutado en esta sesión** (no se compiló DLL reducida). Auto-test local previo del harness: PASS sobre candidato full conocido (`%TEMP%\audio12_verify_selftest\pcm_report.json`), solo valida la herramienta.

## 5. Compatibilidad con media_kit 1.2.6

**No ejecutada en esta sesión.** Prueba prevista (aislada, fuera de producción): reutilizar `%TEMP%\audio10_mk` o crear app temporal en `%TEMP%`, copiar la DLL producida por CI solo dentro del build aislado, y verificar: carga, open/play/pause/seek/stop/dispose, `set/get af`, hot-change, dos `Player` simultáneos, y smoke de crossfade-like (handover). Distinguir resultado directo libmpv (harness PCM) de resultado vía `media_kit`.

## 6. Tamaño / redistribución / licencias

| Item | Estado |
|---|---|
| Tamaño DLL reducida | PENDIENTE (sin build) |
| Dependencias runtime | PENDIENTE (inspección del artefacto CI) |
| Tamaño total distribuible | PENDIENTE |
| Delta vs stock (15.5 MB) / full (123.3 MB) | PENDIENTE |
| Config FFmpeg/mpv efectiva | PENDIENTE (manifest + logs de configure) |
| Licencias | NO CONFIRMADO. Dirección: FFmpeg `--disable-gpl --disable-nonfree --enable-version3`, mpv `-Dgpl=false` (objetivo LGPL). Requiere SBOM/config real + revisión legal; linkado estático de FFmpeg dentro de `libmpv-2.dll` implica obligaciones LGPL (fuente correspondiente/oferta, avisos). No redistribuible solo por flags. |

## 7. Matriz de estado

| Prueba | Estado | Evidencia |
|---|---:|---|
| Fijar receta Windows / FFmpeg / mpv SHA | PASS (preparado) / PENDIENTE validación build | workflow + pin script; mpv SHA resuelto pero no compilado |
| Workflow experimental aislado creado | PASS | `.github/workflows/audio13_windows_backend_spike.yml` |
| Build Windows x64 DLL reducida | PENDIENTE | requiere ejecución manual de workflow |
| Volumen PCM +/- | PENDIENTE | requiere artefacto |
| EQ modificación real | PENDIENTE | requiere artefacto |
| Bass/treble | PENDIENTE | requiere artefacto |
| Low-pass/high-pass | PENDIENTE | requiere artefacto |
| Limitador (picos) | PENDIENTE | requiere artefacto |
| Cadena DSP Polaris combinada | PENDIENTE | requiere artefacto |
| Cambio de filtros en caliente | PENDIENTE | requiere artefacto |
| Dos contextos simultáneos/independientes | PENDIENTE | requiere artefacto |
| Liberación de recursos | PENDIENTE (parcial en harness: destroy) | requiere revisión completa en corrida |
| Carga/reproducción media_kit 1.2.6 | PENDIENTE | requiere artefacto + spike aislado |
| 2 reproductores media_kit / crossfade smoke | PENDIENTE | requiere artefacto + spike aislado |
| Tamaño/dependencias/licencia final | PENDIENTE / NO CONFIRMADO | requiere artefacto |

## 8. Limitaciones / bloqueos

- No se ejecutó la compilación (sin toolchain local autorizada/instalada; la build depende de GitHub Actions).
- `mpv_commit` fue fijado por criterio de fecha (<= receta) pero puede no compilar con esta receta; el workflow lo expone como input para ajuste.
- `msys2/setup-msys2@v2` está fijado por major, no por SHA; aceptable para spike, endurecer para reproducibilidad fuerte.
- La validación `media_kit` no está automatizada en el workflow (requiere Flutter + app spike); queda como paso manual con el DLL artifact.
- No hay comparación automática contra stock/full en CI (podría añadirse descargando artefactos conocidos en job aislado).
- Android no incluido.

## 9. Siguiente paso recomendado

1. Ejecutar manualmente `AUDIO-13 Windows reduced libmpv backend spike` en GitHub Actions (`workflow_dispatch`).
2. Si falla por `mpv_commit`, probar SHAs cercanos compatibles (manteniendo registro) hasta build verde.
3. Descargar artifact, revisar `manifest.json`/`pcm_report.json`/logs.
4. Si PCM PASS: ejecutar spike aislado `media_kit 1.2.6` con el DLL reducido (sin tocar producción) y registrar resultado.
5. Medir tamaño, inspeccionar dependencias (`dumpbin`/`ldd` equivalente) y preparar paquete de revisión legal (SBOM + configure + flags + sources).
6. Solo con gates verdes: planear AUDIO-14 (integración experimental aislada).

## Conclusión

**BLOQUEADO (ejecución pendiente).** La preparación técnica para compilar/validar está lista (workflow + scripts + pins + harness). No hay evidencia de build ni de DSP del backend reducido en esta sesión; por tanto no se puede declarar VIABLE/NO VIABLE.
