# AUDIO-08 - Spike experimental de compatibilidad DSP

Fecha: 2026-12-23 (entorno local).
Alcance: experimental, sin modificar producto ni dependencias. No se tocaron `pubspec.yaml`, `pubspec.lock`, `EqualizerDsp`, `AudioEngineService`, ReplayGain, Polaris Studio, Drift, `lib/core/services/update_service.dart`, `test/now_playing_layout_test.dart`. No se reemplazaron binarios actuales. Sin commits/push/ops Git destructivas.

## 1. Preparacion / harness

- Se reutilizo el enfoque de AUDIO-05/06: harness PowerShell + P/Invoke contra la API C de libmpv (`mpv_set_property_string("af")`, `mpv_command loadfile`, logs `all=v`), generando WAV PCM 16-bit mono 48 kHz local y capturando salida con `ao=pcm` para medir pico/RMS (comparacion entrada/salida real).
- Los binarios candidatos se descargaron y extrajeron en `%TEMP%\audio08_spike\` (aislado). **No se sustituyo** ningun binario del build (`build/windows/.../libmpv-2.dll` intacto).
- Limitacion: no hubo dispositivo/emulador Android (`adb` no disponible), por lo que no se ejecuto runtime Android. Solo Windows x64 fue probado en ejecucion real.

## 2. Candidatos probados (Windows x64)

| Candidato | Origen | Version (API/runtime) | Artefacto probado | SHA256 verificado | Tamano DLL |
|---|---|---|---|---|---|
| Actual (referencia, ya conocido) | `media_kit_libs_windows_audio 1.0.9` / build local | mpv `v0.36.0-403-g652a1dd907`, FFmpeg `n6.0`, libavfilter `9.3.100`, API 131073 | `build/.../Release/libmpv-2.dll` (no modificado) | (no re-hasheado; build existente) | 15,525,902 B |
| A. media-kit win32-audio 20251213 | GitHub `media-kit/libmpv-win32-audio-cmake` release `20251213` (`mpv-dev-x86_64-20251213-git-140ec21.7z`) | mpv `0.35.1-dirty`, FFmpeg `n6.0`, API 131072 | `%TEMP%/audio08_spike/win-audio-20251213/libmpv-2.dll` | `a4d4e82a7bf218ef939e4090e0c19e11a0f660aae9d9297a2973c1582c2239a0` (MATCH) | 20,416,512 B |
| B. media-kit win32-video 20261123 | GitHub `media-kit/libmpv-win32-video-cmake` release `20261123` (`mpv-dev-x86_64-20261123-git-b0841e8c4d.7z`) | mpv `v0.42.0`, FFmpeg `n9.1`, API 131078 | `%TEMP%/audio08_spike/win-video-20261123/libmpv-2.dll` | `437191bc801cd6f9f87c24e79a7f4afd117d07f609d196184a031634bcc1dcd3` (MATCH) | 57,195,008 B |

Notas de procedencia:
- Los paquetes Flutter actuales (`pubspec.lock`): `media_kit 1.2.6`, `media_kit_libs_audio 1.0.7`, `media_kit_libs_windows_audio 1.0.9` (descarga `mpv-dev-x86_64-20230924-git-652a1dd.7z`, MD5 en CMake del paquete), `media_kit_libs_android_audio 1.3.8` (default jars v1.1.8).
- Los candidatos A/B se probaron **fuera** de Flutter/media_kit (solo binario libmpv) para aislar capacidad DSP del binario.

## 3. Resultados PCM (ejecucion real)

Senal de entrada: seno 440 Hz, 1s, 48 kHz, mono, 16-bit PCM, amplitud 0.999. Baseline (sin `af`) medida: `peak=32734 (-0.009 dBFS), rms=23146.6 (-3.019 dBFS), n=48000`.

### Candidato A (win32-audio 20251213, mpv 0.35.1 / ffmpeg n6.0)

| Caso (af) | set_property | Resultado real | Salida PCM | Clasificacion |
|---|---:|---|---|---|
| baseline `''` | 0 | OK | peak 32734 / -0.009 dBFS (igual entrada) | Medido real |
| Polaris: `lavfi=[volume=12.00dB]` | 0 | **Falla parseo** (`No option name near '12.00dB'`) | missing | Falla real (no procesa) |
| Polaris: `lavfi=[volume=-6.00dB]` | 0 | **Falla parseo** | missing | Falla real |
| Polaris: `lavfi=[equalizer=f=100:t=q:w=1:g=4.00]` | 0 | **Grafo configura mal** (`failed to configure the filter graph`, filtro deshabilitado) | peak 32734 (passthrough, n=45952) | Sin efecto util (passthrough) |
| Polaris: 2 bandas eq | 0 | falla config / deshabilitado | passthrough | Sin efecto util |
| Polaris: `lavfi=[alimiter=limit=0.89:level=0]` | 0 | **`No such filter: 'alimiter'`** | missing | Filtro no disponible |
| Polaris: cadena completa vol+eq+alimiter | 0 | falla parseo en volume | missing | Falla real |
| Alt: `volume=volume=3.981072:precision=fixed` | 0 | **`No such filter: 'volume'`** | missing | Filtro lavfi no disponible |
| Alt: volume negativo named | 0 | `No such filter: 'volume'` | missing | No disponible |
| Alt: eq named (`frequency/width_type/...`) | 0 | falla config / deshabilitado | passthrough | Sin efecto util |
| Alt: combo volume+eq named | 0 | `No such filter: 'volume'` | missing | Falla |
| `acompressor` (limiter alternativo) | 0 | **`No such filter: 'acompressor'`** | missing | No disponible |
| `alimiter level=disabled` | 0 | `No such filter: 'alimiter'` | missing | No disponible |

### Candidato B (win32-video 20261123, mpv v0.42.0 / ffmpeg n9.1)

| Caso (af) | set_property | Resultado real | Salida PCM | Clasificacion |
|---|---:|---|---|---|
| baseline `''` | 0 | OK | peak 32734 / -0.009 dBFS | Medido real |
| Polaris: `lavfi=[volume=12.00dB]` | 0 | **Falla parseo** (`No option name near '12.00dB'`) | missing | Falla real |
| Polaris: `lavfi=[volume=-6.00dB]` | 0 | **Falla parseo** | missing | Falla real |
| Polaris: `lavfi=[equalizer=f=100:t=q:w=1:g=4.00]` | 0 | **Grafo configura mal** / deshabilitado | peak 32734 (passthrough, n=43904) | Sin efecto util |
| Polaris: 2 bandas eq | 0 | falla config / deshabilitado | passthrough | Sin efecto util |
| Polaris: `lavfi=[alimiter=limit=0.89:level=0]` | 0 | **`No such filter: 'alimiter'`** | missing | Filtro no disponible |
| Polaris: cadena completa | 0 | falla parseo en volume | missing | Falla real |
| Alt: `volume=volume=...:precision=fixed` | 0 | **`No such filter: 'volume'`** | missing | No disponible |
| Alt: eq named | 0 | falla config / deshabilitado | passthrough | Sin efecto util |
| Alt: combo volume+eq named | 0 | `No such filter: 'volume'` | missing | Falla |
| `acompressor` | 0 | **`No such filter: 'acompressor'`** | missing | No disponible |
| `alimiter level=disabled` | 0 | `No such filter: 'alimiter'` | missing | No disponible |

## 4. Interpretacion (evidencia)

- `mpv_set_property_string("af")` devuelve exito en estos casos aunque el filtro falle despues: **no es evidencia de DSP funcional**.
- En los dos candidatos nuevos (audio 20251213 y video 20261123), igual que en el binario actual:
  - `alimiter` no esta registrado.
  - `acompressor` no esta registrado.
  - `volume` (lavfi) no esta registrado como filtro usable en el grafo (`No such filter: 'volume'` al usar forma nombrada; la forma corta falla parseo).
  - `equalizer` se reconoce pero **no configura** el grafo (`failed to configure the filter graph`, filtro deshabilitado) y la salida PCM queda en passthrough (sin diferencia de pico/RMS apreciable vs baseline) => **no hay procesamiento EQ efectivo demostrado**.
- La cadena DSP actual de Polaris (`volume` + `equalizer` + `alimiter` en lavfi) **no funciona** en ninguno de los binarios Windows probados.
- El candidato "video" (mucho mas grande, FFmpeg n9.1/mpv v0.42.0) tampoco resuelve el problema; ademas aumenta mucho el tamano (~57 MB DLL) y no fue probado dentro de Flutter.

## 5. Android (no validado en runtime)

- No se pudo ejecutar runtime Android (sin `adb`/dispositivo/emulador). No se descargaron/probaron jars/so alternativos en dispositivo.
- Estado previo conocido (AUDIO-07): `media_kit_libs_android_audio 1.3.8` usa default jars v1.1.8; inspeccion de strings de `libmpv.so` arm64 mostro ausencia de `alimiter`/filtros subarmonico (indicio, no prueba runtime). **Pendiente de validacion runtime real.**

## 6. Matriz comparativa

| Candidato | Win runtime DSP (vol/EQ/limiter) | Android runtime | Tamano | Integracion con media_kit | Licencia/redistribucion | Riesgo | Veredicto |
|---|---|---|---:|---|---|---|---|
| Actual (audio 2023-09-24, mpv 0.36.0/n6.0) | Falla (demostrado antes) | No verificado | 15.5 MB | Ya integrado | mpv/FFmpeg (LGPL/GPL segun build) | DSP roto | No viable |
| A. win32-audio 20251213 (mpv 0.35.1/n6.0) | Falla (medido): vol/alimiter/acompressor no disponibles; eq sin efecto | No verificado | 20.4 MB | Requiere sustituir DLL/paquete | idem | Medio (regresion version mpv menor en tag) | **No viable** |
| B. win32-video 20261123 (mpv v0.42.0/n9.1) | Falla (medido): mismos faltantes; eq sin efecto | No verificado | 57.2 MB | Requiere cambio de paquete/binario y prueba Flutter | idem | Alto (tamano, ABI/API, no probado en app) | **No viable** |

## 7. Candidatos descartados / no probados

- Cualquier otro binario no descargado/probado: **no descartado por evidencia**, pero tampoco viable por falta de prueba. No se encontro (en esta sesion) un candidato con evidencia PCM positiva.
- Android alternativo: no probado por falta de entorno runtime.

## 8. Conclusion

**No se encontro un candidato viable demostrado en este spike.** Los dos candidatos Windows reales probados (audio reciente y video reciente de media-kit) no soportan los filtros necesarios para la cadena DSP actual (`volume` lavfi, `alimiter`/`acompressor`, y `equalizer` sin configuracion efectiva). Por lo tanto no hay base para recomendar un bump ciego de binarios.

## 9. Recomendacion para AUDIO-09

1. No integrar ningun candidato de este spike en producto.
2. Siguiente paso tecnico: obtener/compilar un build libmpv+FFmpeg con filtros de audio habilitados explicitamente (al menos `volume`, `equalizer` o `firequalizer/anequalizer`, y `alimiter` o `acompressor`), luego pasar el mismo harness PCM (aceptacion de propiedad != exito; exigir grafo OK + diferencia PCM medida).
3. Si se evalua `firequalizer`/`superequalizer` o filtros mpv builtin alternativos, validar con la misma prueba PCM (ganancia +/- , EQ, limitacion con senal caliente). No asumir por nombre.
4. Android: repetir en dispositivo real con logcat + evidencia runtime.
5. Mantener fallback seguro AUDIO-04B y estado honesto de DSP hasta tener evidencia nativa positiva en ambas plataformas.

## 10. Archivos generados/modificados

- Creado: `AUDIO-08_SPIKE_REPORT.md` (este informe).
- Artefactos temporales de prueba (descargas/logs/wav): `%TEMP%\audio08_spike\` (no limpiado, segun restriccion).

No se modifico codigo de producto ni dependencias. Sin commits/push.