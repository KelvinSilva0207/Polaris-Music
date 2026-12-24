# Polaris Music — Estado

> Documento vivo. Última actualización: **2026-12-11**.
> Base verificada: **v1.3.1+20**, rama `main`, commit `6024f72`.
> Resume qué está implementado, qué es parcial y qué no existe. El detalle
> técnico vive en `POLARIS_MUSIC_ARCHITECTURE.md`,
> `POLARIS_MUSIC_AUDIO_ENGINE.md` y `POLARIS_MUSIC_DESIGN_SYSTEM.md`; el orden
> del trabajo pendiente, en `POLARIS_MUSIC_ROADMAP.md`.

## 1. Validación de la base actual

| Comprobación | Resultado | Fecha |
|---|---|---|
| `flutter test` (segunda ejecución completa) | **368/368** | 2026-12-11 |
| `flutter test` (primera ejecución completa) | 367/368; fallo intermitente en `equalizer_live_tuning_test.dart` | 2026-12-11 |
| `flutter analyze` | **No issues found** | 2026-12-11 |
| Pruebas focalizadas de la Corrección 01B | **14/14** | 2026-12-11 |
| Suite completa previa a 01B | 368/368 | 2026-12-11 |
| CI | Linux: format, analyze, test; Windows y Android: build/release | Configurado |
| Android en dispositivo real | **No ejecutado** | — |
| Windows en equipo de referencia | **No registrado formalmente** | — |

El fallo de `equalizer_live_tuning_test.dart` pasó aislado (9/9) y en la
repetición completa. Se registra como **flake probable por temporización**, no
como regresión confirmada. No debe normalizarse: ver P0.2 del roadmap.

## 2. Matriz de capacidades

Leyenda: **IMPLEMENTADO** = hay código y prueba; **PARCIAL** = funciona con un
límite o validación pendiente; **PLANIFICADO** = solo diseño o estructuras;
**NO SOPORTADO** = no existe.

### Plataforma y arranque

| Capacidad | Estado | Evidencia / límite |
|---|---|---|
| App Windows | IMPLEMENTADO | Compila y se empaqueta en CI; instalador Inno Setup |
| App Android | PARCIAL | APK compilado en CI; sin prueba en dispositivo local |
| Instancia única y cierre desde instalador | IMPLEMENTADO | `AppMutex`, `AppShutdown` |
| Arranque con recuperación ante fallo | IMPLEMENTADO | `_StartupFailureApp` muestra error y ruta de log |
| Restauración de sesión | IMPLEMENTADO | Pista, posición, cola y modo |
| Shell de cuatro secciones | IMPLEMENTADO | Reproductor, Biblioteca, Online, Ajustes |

### Audio

| Capacidad | Estado | Evidencia / límite |
|---|---|---|
| Reproducción local | IMPLEMENTADO | `media_kit`/libmpv |
| Formatos amplios | IMPLEMENTADO | 27 extensiones indexables; decodificación sujeta a FFmpeg |
| Cola, aleatorio y repetición | IMPLEMENTADO | `PlayerController` + `AudioEngineService` |
| Gapless | IMPLEMENTADO (delegado) | Playlist de mpv; sin medición de cortes en hardware |
| Crossfade de dos decks | IMPLEMENTADO | 0–12 s; excluyente con gapless |
| Recorte de silencios | IMPLEMENTADO | Offsets de `Media`; UI 0–15 s por lado |
| Repetidor A-B | IMPLEMENTADO | Salto exacto en B; se desarma al cambiar de pista |
| Velocidad 0.5×–2.0× | IMPLEMENTADO | `setSpeed` |
| Tono | IMPLEMENTADO | `Player.setPitch()` |
| Temporizador de sueño | IMPLEMENTADO | 1–480 min, fundido 1–30 s, opción al acabar pista |
| ReplayGain | IMPLEMENTADO | Etiquetas de pista con fallback a álbum; no analiza audio |
| Salida de audio seleccionable | IMPLEMENTADO | `audio-device` de mpv; vuelve a automático si desaparece |
| Perfiles de EQ por salida | IMPLEMENTADO | Scope `device:<endpoint>` |
| Sesión multimedia | IMPLEMENTADO | SMTC en Windows; notificación en Android |
| Hi-Res certificado | NO SOPORTADO | No hay validación de cadena completa ni de salida |
| Bit-perfect | NO SOPORTADO | Salida compartida del sistema; sin verificación de bits |
| WASAPI exclusivo / ASIO | NO SOPORTADO | Sin configuración ni evidencia en código |
| DSD nativo | NO SOPORTADO | DSF/DFF se escanean y decodifican vía FFmpeg; no hay ruta nativa |
| VST / plugins de audio | NO SOPORTADO | Sin runtime de plugins |
| Baja latencia medida | NO MEDIDO | Sin presupuesto ni medición documentada |

### DSP y ecualizador

| Capacidad | Estado | Evidencia / límite |
|---|---|---|
| EQ gráfico | IMPLEMENTADO | Diseños de 5, 10, 15, 20 y 31 bandas + personalizado |
| Ganancia por banda | IMPLEMENTADO | −12 dB a +12 dB |
| EQ paramétrico | IMPLEMENTADO | Peaking, shelves, low/high pass |
| Sub-armónico | IMPLEMENTADO | `asetrate` + `atempo` + limitador; efecto, no transparencia garantizada |
| Anti-clip | IMPLEMENTADO | Atenuación por pico + limitador; tope 24 dB |
| Modo puro | IMPLEMENTADO | Bypass total, incluido el limitador |
| Fallback de filtros | IMPLEMENTADO | Cadenas alternativas y aviso de degradación |
| Corrección acústica de sala | NO SOPORTADO | No hay medición ni convolución |
| EQ de fase lineal | NO SOPORTADO | No implementado |

### Biblioteca y metadatos

| Capacidad | Estado | Evidencia / límite |
|---|---|---|
| Escaneo de carpetas | IMPLEMENTADO | `LibraryScanner` |
| Escaneo atómico (01B) | IMPLEMENTADO local | Un recorrido incompleto no escribe nada; **sin commit** |
| Índice incremental persistente | IMPLEMENTADO | Evita releer archivos sin cambios |
| Escritura de metadatos | IMPLEMENTADO | `MetadataEditorService`; depende del writer del contenedor (OGG conserva el tag previo) |
| Carátulas | IMPLEMENTADO | Lectura, caché y cambio desde propiedades |
| Listas y M3U | IMPLEMENTADO | Importación/exportación y entradas ordenadas |
| Listas inteligentes | IMPLEMENTADO | Reglas persistidas |
| Letras | IMPLEMENTADO | LRCLIB, incrustadas y sidecar `.lrc` |
| Estadísticas y Wrapped | IMPLEMENTADO | `PlayHistory` + `PlaybackStatsRecorder` |
| Recomendaciones | IMPLEMENTADO | Derivadas del historial local |
| Respaldo JSON/ZIP | IMPLEMENTADO | v1 y v2, importación transaccional |
| Scrobbling Last.fm | IMPLEMENTADO | Opcional; requiere API key y autorización |
| Sincronización en nube | PLANIFICADO | Sin backend ni modelo de conflicto |

### Online y descargas

| Fuente | Búsqueda | Tendencias | Stream | Descarga | Estado |
|---|---|---|---|---|---|
| Audius | Sí | Sí | Sí | Sí | IMPLEMENTADO |
| YouTube Music | Sí | Sí | Sí | Sí | IMPLEMENTADO |
| SoundCloud | Sí | Sí | Sí | Sí | PARCIAL: exige token OAuth del usuario |
| Spotify | Sí | No | No | No | PARCIAL: solo catálogo con token |
| Tidal | Sí | No | No | No | PARCIAL: solo catálogo con token |

| Capacidad | Estado | Evidencia / límite |
|---|---|---|
| Cola de descargas | IMPLEMENTADO | Máximo 2 simultáneas, progreso y cancelación |
| Deduplicación por `externalId` | IMPLEMENTADO | Evita descargas repetidas |
| Registro automático en biblioteca | IMPLEMENTADO | La descarga aparece como pista local |
| Referencias online sin URLs firmadas | IMPLEMENTADO | Tablas `OnlineReferences` / `OnlineReferenceTracks` |
| Disponibilidad real de APIs | NO VERIFICADO | Las pruebas usan HTTP simulado; depende de terceros y región |

### Temas, tipografía y movimiento

| Capacidad | Estado | Evidencia / límite |
|---|---|---|
| Catálogo de temas | IMPLEMENTADO | 10 en `catalog`; 12 valores en `AppThemePreset` |
| Accesos rápidos | IMPLEMENTADO | 3 en `builtInPresets` |
| Lenguajes visuales | IMPLEMENTADO | 11 valores en `DesignLanguage` |
| Acabados glass/liquid/matte | IMPLEMENTADO | `SurfaceFinish` |
| Estilos de tarjeta y carátula | IMPLEMENTADO | glass, neumórfico, flat; 5 formas de carátula |
| Tipografía | IMPLEMENTADO | 3 familias base, importación, escala 0.80–1.40 y pesos |
| Movimiento | IMPLEMENTADO | Perfiles Bajo/Medio/Alto, 4 categorías y modo puro visual |
| Superficies compactas | IMPLEMENTADO | isla, mini, teléfono y reproductor con tokens propios |
| Preferencia del sistema de reducir movimiento | NO VERIFICADO | No se encontró integración explícita |
| Auditoría formal de contraste | NO VERIFICADO | Sin herramienta de accesibilidad registrada |
| Rendimiento de blur/isla | NO MEDIDO | Sin presupuesto de frame ni memoria |

### Integración y extras

| Capacidad | Estado | Evidencia / límite |
|---|---|---|
| Bandeja y mini reproductor (Windows) | IMPLEMENTADO | `TrayService`, `WindowService` |
| Atajos globales (Windows) | IMPLEMENTADO | `GlobalHotkeyService` |
| Widget Android | PARCIAL | Código y puente existen; sin validación en launcher real |
| Android Auto | PARCIAL | Árbol de `audio_service`; sin prueba en vehículo |
| Actualización Windows | IMPLEMENTADO | Instalador desde GitHub Releases |
| Actualización Android | IMPLEMENTADO | APK desde GitHub Releases |
| Plugins externos | PLANIFICADO | Solo tabla `Plugins` y respaldo; sin runtime ni UI |
| macOS / Linux / web | NO SOPORTADO | Sin plataforma, empaquetado ni servicios equivalentes |

## 3. Cambios locales pendientes

Estado de Git en la fecha de este documento:

| Archivo | Estado | Nota |
|---|---|---|
| `lib/core/utils/file_utils.dart` | Modificado | Corrección 01/01B |
| `lib/features/library/data/library_scanner.dart` | Modificado | Escaneo atómico |
| `test/library_scan_safety_test.dart` | Sin seguimiento | Pruebas de atomicidad |
| `lib/features/player/presentation/now_playing_screen.dart` | Modificado | Cambio previo del reproductor; **no tocar** |
| `test/now_playing_layout_test.dart` | Modificado | Cambio previo del reproductor; **no tocar** |
| `POLARIS_MUSIC_*.md` | Sin seguimiento | Documentación de esta etapa |

No se hizo commit ni push. La Corrección 01B está validada, pero no forma parte
de la release `1.3.1+20`.

## 4. Incoherencias y deuda registrada

| Tema | Estado | Impacto |
|---|---|---|
| `DatabaseGuard.prepare(targetSchemaVersion: 3)` con esquema v5 | Abierto | La guarda no cubre la intención de migraciones v4/v5; la copia sigue en `onUpgrade` |
| `monolithMinimal` en `builtInPresets` pero no en `catalog` | Abierto | La galería no muestra un tema que sí está en accesos rápidos |
| README declara “tres temas base” | Desactualizado | El catálogo real tiene 10 y el enum 12 |
| `README_ONLINE_MUSIC.md` describe solo Audius | Desactualizado | Faltan SoundCloud, Spotify, Tidal y YouTube Music |
| Tabla `Plugins` sin runtime | Abierto | Expectativa de una función inexistente |
| Flake de `equalizer_live_tuning_test.dart` | Observado | 1 fallo en 2 ejecuciones completas; pasa aislado |
| Android sin validación local | Abierto | CI solo garantiza compilación |
| Salida de audio sin modo declarado | Abierto | No se puede afirmar exclusividad, bit-perfect ni resampling |

## 5. Dudas que no deben convertirse en afirmaciones

- No se sabe qué modo de salida usa mpv en cada dispositivo Windows; no se
  afirma WASAPI exclusivo ni resampling concreto.
- No hay medición de latencia de arranque, cambio de pista o crossfade.
- No hay validación auditiva del sub-armónico ni del anti-clip.
- No se ha probado el widget ni Android Auto en hardware real.
- No se ha verificado la preferencia del sistema para reducir animaciones.
- No se ha auditado el contraste de los 10 temas del catálogo.
- No se ha comprobado la disponibilidad de las APIs online con credenciales
  reales ni en distintas regiones.
- No se ha decidido si los plugins se implementan o se retiran de la promesa.

## 6. Cómo actualizar este documento

1. Cambiar la fecha y la base verificada al inicio.
2. Ejecutar `flutter test` completo y `flutter analyze`; registrar el resultado
   real, incluidos fallos intermitentes.
3. Mover una capacidad de estado solo con código, prueba o validación manual
   registrada.
4. Al cerrar una deuda, marcarla como cerrada con fecha; no borrar el historial.
5. Si cambia una capacidad, actualizar también el documento temático y el
   roadmap.
6. No añadir afirmaciones de audio, accesibilidad o rendimiento sin medición.
