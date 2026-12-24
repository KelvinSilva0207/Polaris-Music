# AUDIO-07 - Evaluacion de backend y binarios DSP nativos

Fecha: 2026-12-23 (entorno local).
Alcance: solo investigacion/diagnostico. Sin cambios de producto, sin actualizar dependencias, sin modificar `pubspec.yaml`/`pubspec.lock`, sin tocar `EqualizerDsp`/`AudioEngineService`/ReplayGain/Polaris Studio/Drift, sin tocar `lib/core/services/update_service.dart` ni `test/now_playing_layout_test.dart`. Sin commits/push/ops Git destructivas.

## 1. Contexto confirmado (evidencia previa)

- AUDIO-04B: fallback seguro probado por mocks Dart (no prueba DSP nativo).
- AUDIO-06 (nativo Windows, binario real): la cadena DSP lavfi de Polaris falla en inicializacion/configuracion del grafo; `alimiter` no disponible; `volume` lavfi no aceptado con la sintaxis usada; `equalizer` no configuro correctamente; no se midio procesamiento EQ efectivo. `mpv` builtin `volume` tampoco existe en ese build. `mpv_set_property_string("af")` puede devolver exito aunque el filtro falle despues (solo almacena propiedad).

## 2. Inventario (verificado en repo/local)

### Dependencias (pubspec/lock, sin cambios)
| Paquete | Version (pubspec.lock) | Rol |
|---|---:|---|
| `media_kit` | 1.2.6 | API reproductor (Dart) |
| `media_kit_libs_audio` | 1.0.7 | Meta-paquete libs audio |
| `media_kit_libs_windows_audio` | 1.0.9 (transitivo) | Binario nativo Windows |
| `media_kit_libs_android_audio` | 1.3.8 (transitivo) | Binarios nativos Android |
| `media_kit_libs_linux` | 1.2.1 (transitivo) | No usado por target actual |
| `media_kit_libs_macos_audio` | 1.1.4 / iOS 1.1.4 | No usados por target actual |

Fuente declarada: pub.dev (lock). Cache local: `%LOCALAPPDATA%\Pub\Cache\hosted\pub.dev\media_kit-*` (mismas versiones).

### Integracion en codigo (solo lectura)
- `lib/core/services/audio_engine_service.dart`: usa `media_kit` `Player/NativePlayer`, escribe DSP via `NativePlayer.setProperty('af', filter)` y lee `af` (read-back). Deteccion de no-soporte: `platform is NativePlayer`.
- Windows plugin registrado: `media_kit_libs_windows_audio` (CMake generado). Android consume libs nativas via paquete Flutter.

### Binarios nativos inspeccionados (local build)
| Plataforma | Artefacto | Tamano / fecha (local) | Version runtime observada |
|---|---|---:|---|
| Windows x64 | `build/windows/x64/runner/Release/libmpv-2.dll` (=Debug) | 15,525,902 B, 2023-09-24 | `mpv v0.36.0-403-g652a1dd907`, FFmpeg `n6.0`, libavfilter `9.3.100`, mpv API `131073` (verificado por API mpv real) |
| Windows (paquete dev) | `build/windows/x64/mpv-dev-x86_64-20230924-git-652a1dd.7z` | 5,392,413 B | Nombre indica 20230924 git-652a1dd (coherente) |
| Android arm64-v8a | `build/app/intermediates/.../arm64-v8a/libmpv.so` (release merged/stripped) | 6,215,848 B, 2026-11-23 (local) | Version exacta mpv/FFmpeg no extraida (sin herramienta fiable en entorno) |
| Android otras ABIs | armv7/x86/x86_64 `libmpv.so` presentes | (en build) | No inspeccionadas en runtime |

### CI / distribucion (solo lectura)
- `.github/workflows/ci.yml`: Flutter 3.47.6 stable; Windows `flutter build windows --release` + Inno Setup; Android APK release firmado (`flutter build apk --release`) con JDK 17; publica zip/installer/apk. No paso de reconstruccion de libmpv/FFmpeg.
- `android/app/build.gradle.kts`: applicationId fijo, firma release por keystore/env; sin config especial de libmpv.
- `.github/workflows/studio_tests.yml`: tests Studio.

## 3. Evidencia de compatibilidad DSP (nativa / binario)

### 3.1 Windows - VERIFICADO en ejecucion real (negativo para cadena actual)
Metodo: P/Invoke contra `libmpv-2.dll` real + carga de WAV PCM 16-bit 48kHz mono generado localmente; `ao=null/vo=null` para init de grafo y `ao=pcm` para captura de salida; logs mpv `all=v`.

| Prueba | set_property(`af`) | Parseo/grafo | Init/config filtro | Salida PCM medida | Clasificacion |
|---|---:|---:|---:|---:|---|
| `''` (sin filtro) | success | n/a | n/a | pico 32734 (-0.009 dBFS), bytes 96068 | Medido real |
| `lavfi=[volume=12.00dB,alimiter=limit=0.89:level=0]` (cadena Polaris) | success | falla (`No option name near '12.00dB'`) | falla | missing | Ejecucion real (falla) |
| `lavfi=[alimiter=limit=0.89:level=0]` | success | falla (`No such filter: 'alimiter'`) | falla | n/a | Ejecucion real (falla) |
| `lavfi=[volume=-6.00dB]` | success | falla (parseo volume) | falla | n/a | Ejecucion real (falla) |
| `lavfi=[equalizer=f=100:t=q:w=1:g=4.00]` | success | nombre reconocido | falla config (`failed to configure filter graph`, deshabilitado; aviso aresample) | salida ~passthrough (pico 32734) | Ejecucion real (sin efecto util) |
| cadena completa volume+equalizer+alimiter | success | falla en volume | falla | n/a | Ejecucion real (falla) |
| `af=volume=12.0dB` (mpv builtin, no lavfi) | error -4 (`volume doesn't exist`) | n/a | n/a | n/a | Ejecucion real (no existe) |

Busqueda en binario Windows (strings): presentes `lavfi,libavfilter,equalizer,volume,bass,anull,aformat,abuffer,abuffersink,aresample`; ausentes `alimiter,acompressor,loudnorm,dynaudnorm,lowpass,highpass,asplit,amix,asetrate,atempo`.

Conclusion Windows: el binario empaquetado no soporta la cadena DSP actual de Polaris ni provee limitador `alimiter`. No hay evidencia de procesamiento DSP efectivo.

### 3.2 Android - NO validado en ejecucion (solo inspeccion de binario)
- `adb` no disponible; sin dispositivo/emulador. No se ejecuto la app ni se capturaron logs/PCM.
- Inspeccion strings `libmpv.so` arm64: presentes `lavfi,libavfilter,equalizer,volume,bass,anull,aformat,aresample,abuffer,abuffersink`; ausentes `alimiter,acompressor,loudnorm,dynaudnorm,lowpass,highpass,asplit,amix,asetrate,atempo`.
- Limitacion critica: presencia de string != filtro registrado/funcional (contraejemplo Windows). Ausencia de `alimiter`/filtros subarmonico es indicio fuerte, pero no prueba definitiva de todo el set. Estado Android: pendiente de validacion runtime real.

## 4. Requisitos minimos DSP (matriz)

| Capacidad | Obligatoria | Estado Windows (actual) | Estado Android (actual) | Evidencia |
|---|---:|---:|---:|---|
| Ganancia/preamp real (dB, + y -) | Si | No demostrado / falla cadena actual | No verificado | Win runtime |
| EQ grafica 10 bandas | Si | No demostrado (equalizer no configuro; cadena falla) | No verificado | Win runtime |
| Filtros parametricos (freq/Q/gain) | Si (funcion existente) | No demostrado | No verificado | Win runtime |
| Limitacion real de picos (techo ~ -1 dBFS) | Si para "proteccion real" | No disponible (`alimiter` ausente) | Probablemente no (string ausente) | Win runtime + inspeccion |
| Subharmonic (lowpass/asplit/atempo/asetrate/amix) | Opcional (feature) | No viable (filtros ausentes) | Probablemente no | Inspeccion + Win runtime parcial |
| ReplayGain compatible | Si | Formula/config ok en Dart; aplicacion DSP nativa no demostrada | No verificado | Codigo/mocks |
| Crossfade ambos decks | Si | Logica Dart ok (mocks); DSP nativo no demostrado | No verificado | Mocks |
| Aplicacion en tiempo real sin reabrir pista | Si | Mecanismo `af` existe; efectividad nativa no demostrada | No verificado | Codigo/mocks |
| Estado DSP activo/degradado/no soportado verificable | Si | Parcial (read-back + fallback Dart) pero set_property enganoso | No verificado | Win runtime/codigo |

## 5. Alternativas evaluadas (comparacion)

Nota: no se actualizaron paquetes ni se compilo nada. Las filas "versiones posteriores / paquetes alternativos" son hipotesis a validar experimentalmente; no son prueba de soporte de filtros en el binario final.

| Opcion | Compat. Flutter/Dart actual | Win/Android | Filtros DSP (volume/EQ/limiter) | PCM medible | Tamano | Complejidad CI/distrib | Licencias/redistribucion | Riesgo/mantenimiento | Clasificacion |
|---|---|---|---|---|---:|---:|---|---:|---|
| A. Mantener actual (`media_kit` 1.2.6 + libs audio 1.0.7/Win1.0.9/And1.3.8) | Si (actual) | Win/Android | Insuficiente (demostrado Win) | Si por mpv (pero DSP falla) | actual | baja | mpv/FFmpeg (LGPL/GPL segun build) | Alto (DSP roto) | No viable para DSP real |
| B. Actualizar paquetes media_kit/libs a versiones mas nuevas | Probable (requiere prueba) | Win/Android segun paquete | Desconocido: debe probarse filtro por filtro en binario real | Si | similar/variable | baja-media (bump deps) | idem | Medio; puede no incluir filtros necesarios | Candidata a spike (sin evidencia aqui) |
| C. Usar bundle `*_video` / full en vez de audio | Posible pero pesado | Win/Android | Potencialmente mas codecs/filtros, no garantizado para `alimiter/volume lavfi` en build concreto | Si | mayor | media | revisar licencia/build flags | Medio-alto (tamano) | Candidata a spike |
| D. Binarios propios libmpv+FFmpeg (custom build flags) empaquetados para media_kit | Si si ABI/API compatible | Win/Android (2 builds) | Controlable (habilitar filtros requeridos) | Si | controlable | alta (toolchain, CI, NDK/MSVC) | Alta responsabilidad (LGPL/GPL, oferta de fuente, avisos) | Alto mantenimiento | Mas control; coste alto |
| E. Backend alternativo (ej. `just_audio`/`audioplayers` + DSP aparte) | Parcial | variable | EQ/limiter nativo no equivalente; requeriria nuevo pipeline | variable | variable | alta (reescritura) | variable | Muy alto (rompe arquitectura) | No recomendado |
| F. Hibrido: mantener media_kit y mover DSP a pipeline externo | Complejo | dificil en tiempo real/crossfade | posible teorico | si | mayor | muy alta | variable | Muy alto | No recomendado ahora |

## 6. Validacion experimental posible (sin modificar producto)

Realizable ahora (Windows, sin instalar nada): harness P/Invoke/CLI contra `libmpv-2.dll` cargando WAV conocido y exportando PCM (`ao=pcm`) para comparar entrada/salida (pico/RMS/diferencia). Ya se hizo parcialmente (baseline + fallos). Falta: probar builds alternativos candidatos (descargados aparte) con el mismo harness antes de tocar el producto.

No realizable aqui: Android runtime (sin adb/dispositivo/emulador). Requiere dispositivo real o emulador + APK de prueba + logcat.

## 7. Recomendacion

### Opcion recomendada (por etapas)
1. Spike controlado (sin integrar a producto): obtener 1-2 builds alternativos de libmpv/FFmpeg (p.ej. paquete media_kit libs mas reciente en branch desechable, o build mpv conocido con lavfi completo) y ejecutar el mismo harness PCM en Windows. Criterio de paso: `af` aplicado + grafo inicializado + diferencia PCM coherente para (a) volume +6dB, (b) volume -6dB, (c) equalizer 1 banda, (d) limitador real (alimiter/acompressor) con senal que recorte, (e) cadena combinada.
2. Spike Android: mismo set en dispositivo real con binario realmente cargado por APK; capturar logcat + evidencia de propiedad/grafo/procesamiento.
3. Solo si (1)(2) pasan: integrar bump de binarios/paquete (cambio minimo), mantener fallback seguro AUDIO-04B, y conservar estado honesto activo/degradado/no-soportado.
4. Si ningun build "empaquetable" provee limitador+EQ confiable en ambas plataformas: decidir producto (degradar a "EQ best-effort sin proteccion real" explicito, o invertir en build propio).

### Alternativa de respaldo
- Build propio libmpv/FFmpeg con filtros habilitados (`volume`, `equalizer`, `alimiter` o `acompressor`), manteniendo API compatible con media_kit. Solo con plan de licencias/CI.

### Por que no implementar ahora
- No hay binario candidato validado en este entorno. Cambiar codigo DSP no arregla un binario sin filtros; cambiar binario a ciegas es riesgo de regresion.

## 8. Riesgos / impacto

- Funcional: DSP actualmente no efectivo en Windows (demostrado); Android incierto.
- Producto: no se debe mostrar "DSP activo/protegido" si no hay evidencia nativa.
- Distribucion: binarios custom aumentan tamano y carga de CI; Android requiere ABIs; Windows x64.
- Legal: mpv/FFmpeg redistribuidos implican obligaciones de licencia (LGPL/GPL segun componentes/codecs) y avisos/fuentes segun corresponda.
- Mantenimiento: actualizar media_kit/libmpv puede romper API/ABI; fijar versiones y validar con harness PCM.

## 9. Plan de pruebas antes de declarar DSP funcional

1. Windows: por cada cadena (preamp+, preamp-, 1 banda, 10 bandas, parametrico, RG+preamp, subharmonic si soportado, limitador) verificar: set ok, sin error de init en log, y diferencia PCM medible vs baseline.
2. Windows: medir techo con senal caliente (seno 0 dBFS + ganancia +12 dB) y confirmar limitacion real (<0 dBFS o techo configurado) solo si hay limitador.
3. Android: repetir 1-2 en dispositivo real (logcat + PCM/medicion disponible).
4. Crossfade: dos decks, cambio de `af` durante fundido, ambos decks con cadena valida, sin reabrir pista.
5. Fallback: forzar filtro no soportado y confirmar degradacion honesta, sin ganancia positiva desprotegida.

## 10. Archivos generados/modificados por esta tarea

- Creado: `AUDIO-07_BACKEND_EVALUATION.md` (este informe).

No modificados: codigo de producto, `pubspec.yaml`, `pubspec.lock`, `EqualizerDsp`, `AudioEngineService`, ReplayGain, Polaris Studio, Drift/migraciones, `lib/core/services/update_service.dart`, `test/now_playing_layout_test.dart`. Sin commits/push. Sin operaciones Git destructivas.