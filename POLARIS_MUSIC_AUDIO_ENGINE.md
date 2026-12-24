# Polaris Music — Motor de audio

> Documento vivo. Última actualización: **2026-12-11**.
> Base: **v1.3.1+20**, commit `6024f72`.
> Describe lo que el motor hace hoy. No certifica calidad de estudio, Hi-Res,
> bit-perfect ni baja latencia: esas capacidades **no están demostradas**.

## 1. Implementación

| Elemento | Realidad |
|---|---|
| Motor | `AudioEngineService` implementa `AudioOutputEngine` |
| Backend | `media_kit` sobre libmpv |
| Inicialización | `MediaKit.ensureInitialized()` antes de crear `Player` |
| Buffer de demuxer | 8 MiB por deck |
| Salida | Dispositivo que elija mpv / el sistema; selección explícita vía `audio-device` |
| DSP | Cadena de filtros `af`/`lavfi` de mpv |
| Sesión | `audio_service` en Android, `smtc_windows` en Windows |
| Plataformas | Windows y Android |

El motor encapsula la cola, el estado de reproducción, los errores y los
reintentos de streaming. La UI no habla con libmpv directamente.

## 2. Cadena de señal

Representación conceptual; el orden exacto dentro de mpv no se documenta aquí
como especificación:

```
archivo local o stream resuelto
  -> mpv: demux + decodificación (FFmpeg)
  -> filtro af opcional (EQ, paramétrico, sub-armónico, limitador)
  -> volumen efectivo de la app
  -> salida de audio del sistema (modo compartido)
```

El volumen efectivo combina:

```
volumen del usuario
  x ganancia ReplayGain (si existe etiqueta)
  x ganancia de crossfade (durante el fundido)
  x fundido del temporizador de sueño
```

`ReplayGain.effectiveVolume()` recorta el resultado a 0–100 para evitar
silencios o clipping por exceso.

## 3. Capacidades de reproducción

| Capacidad | Estado | Evidencia / límite |
|---|---|---|
| Formatos locales amplios | **IMPLEMENTADO** | Extensiones de escaneo: MP3, FLAC, WAV, AAC, M4A, ALAC, OGG, Opus, WMA, AIFF, APE, WV, MKA, DSF, DFF, MPC, MP2, MP4, WebM, CAF, AMR, AC3, DTS, TTA, SPX. La decodificación real depende de FFmpeg/libmpv. |
| Cola y orden | **IMPLEMENTADO** | Cola activa, orden original, aleatorio y repetición |
| Gapless | **IMPLEMENTADO** | Delegado a la reproducción de playlist de mpv; no hay motor gapless propio |
| Crossfade | **IMPLEMENTADO** | Dos decks mpv; 0–12 s; usa la salida elegida |
| Gapless + crossfade | **EXCLUYENTE** | Activar uno desactiva el otro |
| Recorte de silencios | **IMPLEMENTADO** | Offsets `start`/`end` de `Media`; la UI expone 0–15 s por lado |
| Repetidor A-B | **IMPLEMENTADO** | En `PlayerController`, no en el filtro DSP; se desarma al cambiar de pista |
| Velocidad | **IMPLEMENTADO** | 0.5×–2.0× |
| Tono | **IMPLEMENTADO** | `Player.setPitch()` de mpv |
| Temporizador de sueño | **IMPLEMENTADO** | 1–480 min; fundido configurable de 1–30 s; puede terminar al acabar la pista |
| ReplayGain | **IMPLEMENTADO** | Etiquetas de pista con fallback a álbum; si no hay etiqueta no normaliza |
| Restauración de sesión | **IMPLEMENTADO** | Pista, posición, cola y modo |
| Sesión multimedia | **IMPLEMENTADO** | Notificación/bloqueo en Android; SMTC en Windows |
| Salida de audio seleccionable | **IMPLEMENTADO** | `audio-device` de mpv; vuelve a automático si el dispositivo desaparece |
| Perfiles de EQ por salida | **IMPLEMENTADO** | Scope `device:<endpoint>` con fallback global |

## 4. DSP y ecualizador

`EqualizerDsp.buildFilter()` construye la cadena `af`. Si no hay procesamiento,
devuelve `''`.

### Modos y controles

| Elemento | Implementación |
|---|---|
| EQ gráfico | Diseños de 5, 10, 15, 20 y 31 bandas, más diseño personalizado |
| Ganancia por banda | −12 dB a +12 dB |
| Preamplificador | Compensación manual |
| EQ paramétrico | Peaking, low shelf, high shelf, low pass y high pass |
| Sub-armónico | Rama con `asetrate` + `atempo` + limitador; tasa interna 48 kHz |
| Anti-clip | Atenuación automática según pico estimado + 1 dB de margen; tope de 24 dB; limitador final |
| Modo puro | Bypass total: no inserta ni el limitador |
| Fallback | Plan de cadenas alternativas si libmpv rechaza la cadena pedida |
| Aviso de degradación | `audioFilterDegraded` / `dspDegraded` en la UI |

### Disponibilidad

- El DSP real requiere que `Player.platform` sea `NativePlayer`.
- Si la plataforma no ofrece libmpv nativo, la UI avisa y el preset se conserva,
  pero no se aplica sonido procesado.
- La cadena se reafirma al cambiar de pista para que mpv no la pierda.
- Un rechazo de `af` no se trata como fallo de apertura de la pista.

### Qué no hace

- No mide ni corrige la respuesta acústica de la sala.
- No es un ecualizador de fase lineal.
- No ofrece convolución, VST ni plugins de audio.
- No garantiza que el sub-armónico sea transparente; es un efecto.

## 5. Crossfade, silencios y A-B

### Crossfade

- Solo se inicia si hay pista siguiente y es reproducible.
- El deck entrante hereda la salida elegida, abre la misma cola en el índice
  siguiente y empieza a volumen 0.
- El fundido se aplica con un multiplicador de ganancia independiente del
  volumen del usuario y del fundido de sueño.
- Al terminar, el deck entrante pasa a ser el principal y el anterior se libera.
- Con crossfade desactivado no queda un deck secundario vivo.
- En equipos lentos, un crossfade muy corto puede percibirse como una pausa
  mientras el deck entrante abre el archivo.

### Recorte de silencios

- Usa los offsets de `Media`, no filtros `af`.
- No altera la curva del EQ.
- Cambiar la configuración reabre la cola para aplicar los nuevos offsets.
- El motor acepta hasta 60 s por lado; la interfaz de producto expone 0–15 s.

### Repetidor A-B

- Vive en `PlayerController`.
- Solo está activo con A, B y B posterior a A.
- Salta exactamente en B.
- Se desarma al cambiar de pista.

## 6. ReplayGain

- Lee `replayGainTrackDb` y `replayGainAlbumDb` de la pista.
- Preferencia por defecto: pista; si falta, álbum.
- Se aplica sobre el volumen efectivo, no sobre el volumen guardado.
- Se puede desactivar sin perder la etiqueta.
- No analiza archivos ni calcula ReplayGain: solo usa metadatos existentes.
- Un valor ausente o inválido deja el volumen sin normalización.

## 7. Errores y recuperación

| Situación | Comportamiento |
|---|---|
| Archivo local ilegible | Se detiene en esa pista, muestra un mensaje sin URLs y no encadena saltos |
| Fallo de apertura online | Prueba alternativas de stream si la fuente las entregó |
| URL/región no disponible | Descarta la alternativa y reporta el motivo |
| Filtro DSP rechazado | Prueba el siguiente fallback y marca degradación |
| Salida de audio desaparecida | Vuelve a la salida automática y avisa |
| Sidecar `.lrc` fallido | Se ignora sin tocar el estado de reproducción |
| Error de red | Se sanitiza antes de mostrarlo; no se filtran URLs firmadas |

## 8. Límites y afirmaciones que no se hacen

| Afirmación | Estado | Motivo |
|---|---|---|
| Hi-Res | **NO DECLARADO** | No hay validación de cadena completa ni de salida; que FFmpeg decodifique un archivo no lo convierte en Hi-Res certificado |
| Bit-perfect | **NO SOPORTADO** | No hay modo exclusivo ni verificación de bits; la salida es la compartida del sistema |
| WASAPI exclusivo / ASIO | **NO SOPORTADO** | No hay configuración ni evidencia en el código |
| DSD nativo | **NO SOPORTADO** | DSF/DFF se escanean y pueden decodificarse vía FFmpeg, pero no hay ruta DSD nativa ni bit-perfect |
| Baja latencia | **NO MEDIDO** | No hay presupuesto de latencia ni medición documentada |
| Audio de estudio / mastering | **NO SOPORTADO** | El DSP es de reproducción, no una cadena de mastering |
| Plugins de audio / VST | **NO SOPORTADO** | No existe runtime de plugins |
| Audio espacial | **NO SOPORTADO** | No hay evidencia de implementación |

El buffer de 8 MiB es una decisión de memoria para demuxer, no una promesa de
latencia.

## 9. Evidencia de pruebas

| Área | Archivos |
|---|---|
| Cadena DSP y respuesta | `equalizer_dsp_test.dart`, `frequency_response_test.dart` |
| Fallbacks y recuperación | `equalizer_dsp_fallback_test.dart`, `equalizer_engine_recovery_test.dart`, `audio_filter_message_test.dart` |
| Ajuste en vivo y precisión | `equalizer_live_tuning_test.dart`, `equalizer_precision_test.dart`, `equalizer_config_test.dart` |
| A-B, perfiles y avisos | `advanced_audio_test.dart` |
| Fallos de apertura y buffering | `audio_engine_open_failure_test.dart`, `playback_buffering_test.dart` |
| Salida de audio | `audio_output_selection_test.dart` |
| Sesión y cierre | `media_session_quit_test.dart` |
| Streaming y reintentos | `stream_retry_test.dart`, `youtube_music_source_test.dart` |

Son pruebas automatizadas de lógica y widgets. **No sustituyen** una medición
acústica ni una prueba en hardware real.

## 10. Checklist para cambiar el motor

Antes de afirmar una mejora de audio:

1. Reproducir el caso en Windows y Android reales.
2. Medir o registrar el comportamiento observable (no solo que el test pase).
3. Comprobar formatos de entrada y salida.
4. Verificar gapless/crossfade sin cortes ni doble reproducción.
5. Comprobar que el EQ y el limitador no introducen clipping audible.
6. Revisar consumo de CPU, memoria y batería en segundo plano.
7. Documentar límites y dispositivos usados.
8. No cambiar de tecnología sin una limitación reproducida.

## 11. Dudas abiertas

- No se ha verificado qué modo de salida usa mpv en cada dispositivo Windows;
  no se afirma exclusividad ni resampling concreto.
- No hay medición de latencia de arranque, cambio de pista o crossfade.
- No hay validación auditiva del sub-armónico ni del anti-clip en hardware real.
- La disponibilidad de streams online depende de APIs de terceros y de la
  región; las pruebas usan respuestas simuladas.
- El flake observado en `equalizer_live_tuning_test.dart` debe estabilizarse
  antes de considerar cerrada la base de audio.
