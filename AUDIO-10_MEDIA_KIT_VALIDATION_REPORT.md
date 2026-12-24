# AUDIO-10 - Validacion de compatibilidad con media_kit y backend experimental

Fecha: 2026-12-23 (entorno local).
Alcance: experimental y aislado. No se modifico producto ni dependencias. No se tocaron `pubspec.yaml`, `pubspec.lock`, `EqualizerDsp`, `AudioEngineService`, ReplayGain, Polaris Studio, Drift, `lib/core/services/update_service.dart`, `test/now_playing_layout_test.dart`. No se reemplazaron binarios de produccion. No se modificaron workflows. Artefactos de prueba en `%TEMP%\\audio10_mk\\` y `%TEMP%\\audio09_spike\\`. Sin commits/push/ops Git destructivas.

## 1. Arquitectura experimental

- App Flutter Windows aislada: `%TEMP%\\audio10_mk` (`mk_spike`, Flutter 3.47.6 / Dart 3.13.5, `media_kit 1.2.6`, `media_kit_libs_windows_audio 1.0.9`).
- Prueba de compatibilidad real con media_kit: build Windows release del spike + ejecucion del `.exe` usando `Player`/`NativePlayer` (API real de `media_kit`), aplicando `af` via `NativePlayer.setProperty/getProperty`.
- Se ejecuto el mismo binario spike en dos modos (swap solo dentro del build aislado, no en produccion):
  - **Stock**: `libmpv-2.dll` empaquetado por `media_kit_libs_windows_audio 1.0.9` (15,525,902 B).
  - **Candidato**: `libmpv-2.dll` de `shinchiro/mpv-winbuild-cmake` release `20261210` (123,267,584 B), copiado solo en `%TEMP%\\audio10_mk\\build\\...\\Release\\`.
- Pruebas PCM DSP (filtros): harness P/Invoke API C libmpv (aislado, `%TEMP%\\audio09_spike`) contra el DLL candidato, con WAV 48kHz/16-bit/mono/stereo y 44.1kHz; salida `ao=pcm`; medicion pico/RMS + logs `all=v`. (Mismo metodo usado en AUDIO-05/06/08/09.)
- No se ejecuto dentro de la UI de Polaris ni se toco el arbol de produccion.

## 2. Compatibilidad real con media_kit (Windows)

| Comprobacion | Stock DLL (actual) | Candidato shinchiro 20261210 | Estado |
|---|---:|---:|---|
| Carga DLL / arranque proceso | OK | OK | APROBADO |
| `MediaKit.ensureInitialized()` | OK | OK | APROBADO |
| Creacion de `Player()` | OK | OK | APROBADO |
| `open(Media(wav))` + duracion/posicion | OK (dur=1000ms) | OK (dur=1000ms) | APROBADO |
| `play` | OK | OK | APROBADO |
| `pause` (posicion se mantiene) | OK (557ms -> 557ms) | OK (547ms -> 547ms) | APROBADO |
| `seek` | OK (200ms) | OK (199ms) | APROBADO |
| `setProperty('af', ...)` + `getProperty('af')` via `NativePlayer` | OK (acepta/lee) | OK (acepta/lee) | APROBADO |
| Cambio de filtros en caliente durante sesion | OK (acepta/lee) | OK (acepta/lee) | APROBADO |
| Limpiar filtros (`af=''`) | OK | OK | APROBADO |
| `stop` / `dispose` | OK | OK | APROBADO |
| Dos players simultaneos (crossfade-like): init, AF identica, play ambos, hot-change AF, volumen independiente, handover/stop/dispose | OK | OK | APROBADO |

Evidencia (ejecucion real, aislada): `result_stock2.txt` y `result_candidate2.txt` en `%TEMP%\\audio10_mk\\` (ambos `RESULT=PASS`).

**Nota critica:** que `setProperty('af')` sea aceptado/leido por media_kit **no** prueba procesamiento DSP. La evidencia DSP se basa en AUDIO-06 (stock: falla) y AUDIO-09/esta fase (candidato: PCM).

## 3. Resultados de carga e inicializacion

- APROBADO (stock y candidato): la app Flutter Windows con `media_kit 1.2.6` cargo e inicializo el reproductor con ambos DLLs sin crash observado.
- API observada (candidato): mpv API 131079 / mpv v0.42.0-269-gafd386480 / FFmpeg N-129782-ga08586ab6 (AUDIO-09). API stock: 131073 (AUDIO-06). No se observo incompatibilidad de carga en este spike.

## 4. Resultados de reproduccion

- APROBADO (stock y candidato, smoke real en media_kit): open/play/pause/seek/stop/dispose OK; posicion avanza y pausa se mantiene; eventos de posicion recibidos (`pos_events` 17-19).

## 5. Resultados PCM de cada filtro (candidato)

Fuente: harness PCM aislado sobre DLL candidato (ejecucion real). Baselines medidas: mono48 `peak=0.99899 (-0.009 dBFS) rms=0.7064 (-3.019 dBFS)`, mono44 igual, stereo48 igual (2ch).

| Caso | Entrada | `af` aceptada | Grafo/init (log) | Salida PCM | Estado |
|---|---|---:|---:|---|---|
| Baseline | mono 48k | N/A | N/A | igual a entrada | APROBADO |
| Baseline | mono 44.1k | N/A | N/A | igual a entrada | APROBADO |
| Baseline | stereo 48k | N/A | N/A | igual a entrada (2ch) | APROBADO |
| Ganancia +12dB | mono 44.1k | SI | `Parsed_volume_0 ... volume_dB:12.000000` | float32 peak 3.97694 (+11.991 dB), rms 2.81214 | APROBADO |
| Ganancia -6dB | stereo 48k | SI | `Parsed_volume_0 ... volume_dB:-6.000000` | float32 peak 0.50067 (-6.009 dBFS), rms 0.35403 | APROBADO |
| EQ 1 banda (+4dB 100Hz) | stereo 48k | SI | `Parsed_equalizer_0` coeficientes presentes | peak 1.00003 (0 dBFS), rms 0.72156 (-2.835 dBFS), delta vs baseline | APROBADO |
| EQ 2 bandas (+4dB 100Hz, -3dB 1kHz) | mono 44.1k | SI | 2 filtros equalizer | peak 0.97061 (-0.259 dBFS), rms 0.66632 (-3.526 dBFS) | APROBADO |
| Limitador (volume +12dB + alimiter 0.89) | stereo 48k | SI | volume+alimiter parseados | peak 0.89004 (-1.012 dBFS), rms 0.62785 (-4.043 dBFS) | APROBADO |
| Cadena combinada (-2dB + EQ + alimiter) | stereo 48k | SI | volume+equalizer+alimiter | peak 0.87109 (-1.199 dBFS), rms 0.57437 (-4.816 dBFS) | APROBADO |
| Cadena tipo Polaris (preamp +2 bandas + alimiter) | mono 48k | SI | 4 nodos parseados | peak 0.89129 (-1.0 dBFS), rms 0.6286 (-4.032 dBFS) | APROBADO |

Stock DLL: NO re-probado por PCM aqui; AUDIO-06 ya demostro falla/no-efecto para cadena Polaris (referencia). Estado stock DSP: **FALLA (evidencia previa)**.

## 6. Cadena completa de Polaris (compatibilidad)

Cadena representativa generada por `EqualizerDsp` (forma): `volume=<preamp>dB` + N `equalizer=f=...:t=q:w=...:g=...` + `alimiter=limit=...:level=disabled`.

| Elemento de cadena Polaris | Evidencia en candidato | Estado |
|---|---|---|
| Preamp (`volume` dB) | APROBADO en PCM (+/-) | APROBADO |
| Bandas graficas (`equalizer`) | APROBADO 1 y 2 bandas; sintaxis igual a la usada por `EqualizerDsp` | APROBADO (parcial por muestreo) |
| Filtros parametricos (misma familia `equalizer`) | Sintaxis compatible (mismo filtro); no se probo cada Q/frecuencia posible | APROBADO (por equivalencia de filtro/sintaxis) |
| Anti-clipping / limitador final (`alimiter`) | APROBADO (techo ~0.89/-1dBFS) | APROBADO |
| Modo EQ desactivado (`af=''`) | APROBADO en media_kit y PCM baseline | APROBADO |
| Cambio de cadena en caliente | APROBADO en media_kit (set/get durante sesion) | APROBADO |
| Subharmonic (`asplit/lowpass/highpass/volume/asetrate/atempo/amix`) | NO PROBADO en este spike; AUDIO-06 mostro ausencia en stock; algunos componentes (`lowpass/highpass/asplit/amix/volume/aresample`) existen en candidato segun AUDIO-09, pero cadena subharmonic completa no ejecutada end-to-end | NO PROBADO |

No se modifico `EqualizerDsp`.

## 7. Pruebas estereo y distintas frecuencias

- 44.1 kHz mono: APROBADO (baseline + gain + EQ2 con delta PCM).
- 48 kHz mono: APROBADO.
- 48 kHz stereo: APROBADO (baseline + gain -6dB + EQ + limiter + combined).
- 44.1 kHz stereo / otras tasas: NO PROBADO.

## 8. Pruebas de filtros en caliente

- APROBADO (media_kit, stock y candidato): secuencia `af='' -> volume -> equalizer -> alimiter -> combined -> ''` aplicada con `setProperty` y leida con `getProperty` en sesion activa.
- APROBADO (media_kit, 2 players): cambio de `af` en ambos players mientras ambos reproducen.
- Cambio caliente con verificacion PCM por frame-a-frame durante la misma reproduccion: NO PROBADO (PCM se valido por ejecuciones separadas).

## 9. Pruebas de dos reproductores y crossfade

- APROBADO (aislado, media_kit real): dos `Player`/`NativePlayer` creados, AF identica seteada en ambos, ambos en play, cambio de AF en caliente, volumen independiente (30/70), stop de uno + continuidad del otro, dispose de ambos sin excepcion observada.
- Crossfade real de `AudioEngineService` (logica de produccion): NO PROBADO (no se modifico/ejecuto `AudioEngineService`).

## 10. Licencias y obligaciones

- Candidato descargado de `shinchiro/mpv-winbuild-cmake` (release 20261210). El proyecto y sus builds suelen incluir componentes FFmpeg/mpv con licencias GPL/LGPL segun configuracion; el README del proyecto indica naturaleza GPL de distribuciones completas (verificacion final requerida sobre el artefacto exacto).
- **NO DISPONIBLE/NO CONFIRMADO en este entorno**: manifiesto exacto de componentes/licencias del artefacto `mpv-dev-x86_64-20261210-git-afd386480c.7z` (no se extrajo SBOM/licence bundle en la descarga API consultada).
- Riesgo: si el binario es GPL, redistribucion con Polaris requiere cumplir GPL (oferta de codigo fuente correspondiente, avisos, terminos). Puede ser incompatible con objetivos de distribucion cerrada/comercial segun estrategia legal del proyecto.
- Estado: **NO APROBADO para distribucion** hasta revision legal y confirmacion de licencias/componentes del binario exacto.

## 11. Tamano y posibilidades de optimizacion

| Artefacto | Tamano |
|---|---:|
| Stock `libmpv-2.dll` (media_kit windows audio 1.0.9) | 15.5 MB |
| Candidato `libmpv-2.dll` (shinchiro 20261210) | 123.3 MB |

- Impacto: +~107.7 MB solo por DLL Windows (muy alto para instalador/zip). APK Android no medido.
- Optimizacion posible (NO PROBADA): build propio reducido (solo audio + lavfi + filtros requeridos), o pipeline custom; requiere toolchain/CI y validacion funcional+legal.

## 12. Viabilidad Android ARM64

- **NO PROBADO**. Sin `adb`/dispositivo/emulador y sin toolchain NDK/entorno de build Android validado aqui.
- No hay evidencia runtime de filtros en Android. Inspeccion previa (AUDIO-07) fue solo indicio por strings.
- No se infiere compatibilidad Android desde Windows.
- Ruta tecnica posible (teorica): build libmpv/FFmpeg para Android con lavfi+filtros habilitados compatible con plugin Android de media_kit; requiere validacion runtime real.

## 13. Riesgos y bloqueos

- Compatibilidad API/ABI: candidato usa mpv API 131079 (vs 131073 stock). Funciono en spike aislado con `media_kit 1.2.6`, pero no es garantia para todos los paths/versiones.
- Licencia probablemente GPL: bloqueo de distribucion hasta aclarar.
- Tamano +107.7 MB en Windows.
- Subharmonic de cadena Polaris no validado end-to-end.
- Solo smoke test de reproduccion; no se probaron formatos reales variados, rutas largas, dispositivos de audio, WASAPI exclusivo, etc.
- `acompressor` fallo en AUDIO-09 (fallback potencial de limiter no viable sin mas trabajo).
- Android sin runtime.

## 14. Recomendacion para AUDIO-11

**No integrar en produccion aun.**

AUDIO-10 demuestra: (a) el candidato carga y funciona con `media_kit 1.2.6` en Windows (playback/control/AF hot-change/2 players) en spike aislado; (b) el candidato procesa PCM real para los filtros DSP necesarios. Pero faltan condiciones criticas para integracion segura:

1. **Legal/licencia**: confirmar licencia exacta del artefacto y obligaciones (GPL/LGPL) antes de distribuir.
2. **Tamano**: decidir si 123 MB es aceptable o construir variante minima con filtros requeridos.
3. **Android ARM64**: obtener/build y validar runtime real (obligatorio antes de declarar soporte multiplataforma).
4. **Validacion en app real aislada**: smoke en fork temporal de la app (no produccion) con `AudioEngineService`/crossfade real y cadena completa de `EqualizerDsp` (incl. subharmonic on/off), sin commitear.
5. Solo si 1-4 pasan: plan de integracion controlada (AUDIO-11) con fallback seguro ya existente.

## 15. Matriz final

| Criterio | Estado |
|---|---|
| Compatibilidad real con media_kit (Windows) | APROBADO |
| Reproduccion funcional (play/pause/seek/stop/dispose) | APROBADO |
| AF aplicado por media_kit (`setProperty/getProperty`) | APROBADO |
| Procesamiento PCM efectivo (candidato) | APROBADO |
| Cadena DSP Polaris (preamp/EQ/limiter) | APROBADO (representativa) |
| Subharmonic cadena completa | NO PROBADO |
| Cambio de filtros en caliente | APROBADO |
| Dos reproductores/crossfade-like estable | APROBADO |
| Crossfade real `AudioEngineService` | NO PROBADO |
| Ruta de distribucion legalmente viable | NO PROBADO / RIESGO GPL |
| Tamano aceptable | FALLA (impacto alto, 123 MB) |
| Android ARM64 viable | NO PROBADO |

**Conclusion AUDIO-10:** tecnicamente prometedor en Windows aislado, pero **NO satisfactorio para integracion** por bloqueos abiertos (licencia/distribucion, tamano, Android runtime, validacion en app real/crossfade real/subharmonic completo).