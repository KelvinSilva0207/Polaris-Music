# Polaris Music — Roadmap técnico

> Documento vivo. Última actualización: **2026-12-11**.
> Base verificada: **v1.3.1+20**, rama `main`, commit `6024f72`.
> Complementa `README.md`; no repite instrucciones de instalación ni el detalle
> del módulo online, que viven en `README_ONLINE_MUSIC.md` y en
> `POLARIS_MUSIC_ARCHITECTURE.md`.

## 1. Propósito y reglas

Este roadmap ordena el trabajo pendiente a partir de lo que el código y las
pruebas demuestran, no de la visión del README.

Reglas:

- Toda capacidad se etiqueta como **IMPLEMENTADO**, **PARCIAL**,
  **PLANIFICADO** o **NO SOPORTADO**.
- Una intención no se convierte en hecho hasta que exista código, prueba o
  validación manual registrada.
- No se propone migrar de tecnología sin una limitación reproducida y medida.
- Las afirmaciones de audio (Hi-Res, bit-perfect, baja latencia, estudio) solo
  se aceptan con medición y dispositivo de referencia.
- Cada cambio de fase actualiza `POLARIS_MUSIC_STATUS.md` y, si cambia el
  diseño, el documento temático correspondiente.

## 2. Punto de partida verificado

| Dato | Valor |
|---|---|
| Versión | `1.3.1+20` |
| Flutter / Dart | 3.47.6 stable / SDK `^3.13.5` |
| Plataformas | Windows y Android |
| Motor de audio | `media_kit` sobre libmpv |
| Persistencia | Drift + SQLite, esquema v5 |
| Estado de UI | Riverpod + GetIt |
| Pruebas | 64 archivos, 368 casos |
| CI | GitHub Actions: analyze/test en Linux, build Windows y Android |
| Release | Instalador Inno Setup + APK por tag `v*` |

Validación de referencia (2026-12-11):

- `flutter test`: **368/368** en la segunda ejecución completa.
- En la primera ejecución completa del mismo día se observó **1 fallo
  intermitente** en `test/equalizer_live_tuning_test.dart`; el caso pasa aislado
  y en la repetición completa. Se registra como flake, no como regresión
  confirmada.
- `flutter analyze`: sin incidencias en la validación de la Corrección 01B.

Detalle completo en `POLARIS_MUSIC_STATUS.md`.

## 3. Estado de las fases declaradas

| Fase | Alcance declarado | Evidencia real | Lectura |
|---|---|---|---|
| 1 — Núcleo | Capas, Drift, escáner, reproductor, cola, mini, isla, EQ, estadísticas, respaldos, onboarding, updater, bandeja | Servicios, pantallas y pruebas existen | **IMPLEMENTADO** con validación Android pendiente en dispositivo |
| 2 — Temas y Now Playing | Tokens, presets, acabados, personalización, DSP, persistencia | `AppThemeConfig`, `PolarisTokens`, `CustomizationScreen`, `EqualizerDsp` y pruebas | **IMPLEMENTADO**; el README describe 3 temas y el catálogo real tiene 10 |
| 3 — UI y propiedades | Progreso, volumen, modal de propiedades, micro-animaciones | Widgets y `track_technical_info_test.dart` | **IMPLEMENTADO** |
| 4 — Audio avanzado y respaldo | Perfiles por salida, crossfade, recorte de silencios, A-B, respaldo v2 | `AudioDeviceProfileService`, `AudioEngineService`, `BackupService` y pruebas | **IMPLEMENTADO**; latencia de crossfade depende del equipo |
| Corrección 01/01B | Escaneo atómico ante recorridos incompletos | `library_scanner.dart`, `file_utils.dart`, `library_scan_safety_test.dart` | **IMPLEMENTADO localmente, sin commit ni release** |

La fase 4 no convierte al motor en profesional ni bit-perfect. Son mejoras de
reproducción sobre libmpv en modo de salida compartido del sistema.

## 4. Trabajo inmediato

### P0 — Cerrar la base actual

| # | Tarea | Por qué | Criterio de cierre |
|---|---|---|---|
| P0.1 | Revisar y commitear la Corrección 01/01B | Está validada pero sin commit; el árbol mezcla cambios del escáner con cambios previos del reproductor | Diff limitado a `file_utils.dart`, `library_scanner.dart` y la prueba de seguridad; 14/14 focalizadas, 368/368 y analyze limpio |
| P0.2 | Estabilizar el flake de EQ | Un fallo intermitente en CI erosiona la confianza y puede ocultar una carrera real | Reproducir en varias ejecuciones; corregir solo con causa demostrada; documentar el resultado |
| P0.3 | Resolver `DatabaseGuard.prepare(targetSchemaVersion: 3)` frente a esquema v5 | La guarda de arranque no cubre migraciones v4/v5; la copia sigue ocurriendo en `onUpgrade`, pero la intención no está alineada | Decisión escrita: actualizar el objetivo a 5 o justificar el 3; prueba que cubra la ruta elegida |
| P0.4 | Alinear README y documentación nueva | README dice 3 temas y el catálogo real tiene 10; el módulo online ya no es solo Audius | README apunta a estos documentos y no contradice capacidades verificadas |

### P1 — Validación real

| # | Tarea | Por qué | Criterio de cierre |
|---|---|---|---|
| P1.1 | Probar Android en dispositivo | No hay SDK/JDK local; el APK solo se compila en CI | Permisos, escaneo, reproducción en segundo plano, notificación, widget, Android Auto y descargas verificados |
| P1.2 | Validar fuentes online con credenciales reales | Las pruebas usan HTTP simulado; la disponibilidad depende de terceros | Matriz por fuente: búsqueda, tendencias, stream, descarga y error de token/región |
| P1.3 | Decidir el futuro de plugins | `Plugins` existe como tabla y en respaldos, pero no hay runtime ni UI | Implementar contrato mínimo o marcar **NO SOPORTADO** y retirar la promesa del backlog |
| P1.4 | Matriz de audio por formato y salida | Hay soporte amplio vía FFmpeg, pero no una matriz reproducible | FLAC/MP3/AAC/Opus/WAV/DSF probados en Windows y Android; gapless, crossfade, EQ y ReplayGain registrados |

### P2 — Calidad medible

| # | Tarea | Por qué | Criterio de cierre |
|---|---|---|---|
| P2.1 | Medir rendimiento de blur, isla y mini | El sistema visual usa desenfoques y superficies múltiples | Tiempo de frame y memoria antes/después; modo mate como referencia |
| P2.2 | Revisar accesibilidad de temas claros y oscuros | La legibilidad se deriva de tokens, pero no hay auditoría sistemática | Contraste y escalado de texto revisados en los 10 temas del catálogo |
| P2.3 | Mantener el CI sin flakes | Un test intermitente no debe normalizarse | 5 ejecuciones consecutivas verdes antes de cerrar una fase |

## 5. Backlog condicionado (no iniciar todavía)

Estos temas no son deuda demostrada; son alcance nuevo. No deben presentarse
como pendientes inmediatos ni como capacidades existentes.

| Tema | Estado | Condición para abrirlo |
|---|---|---|
| Plugins externos | **PLANIFICADO** (solo tabla y respaldo) | Contrato de plugin, aislamiento, permisos y casos de uso definidos |
| Salida exclusiva / bit-perfect / Hi-Res | **NO SOPORTADO** | Requiere control de dispositivo, formato y medición; hoy no hay evidencia |
| DSD nativo / ASIO / WASAPI exclusivo | **NO SOPORTADO** | Solo si una limitación real de reproducción lo exige |
| macOS / Linux / web | **NO SOPORTADO** | Plataforma objetivo, empaquetado y servicios equivalentes definidos |
| Sincronización en nube entre dispositivos | **PLANIFICADO** | Modelo de conflicto, privacidad y backend decididos |
| Letras o catálogos con cuentas de usuario | **NO SOPORTADO** | No hay autenticación obligatoria; el diseño actual es local-first |

## 6. Riesgos

| Riesgo | Impacto | Mitigación |
|---|---|---|
| README desactualizado | Decisiones basadas en capacidades falsas | Estos documentos son la referencia; actualizar README al cerrar P0.4 |
| Flake de EQ | CI rojo intermitente | Repetir, aislar el debounce y corregir con causa |
| Desajuste de `DatabaseGuard` | Copia de seguridad no ejecutada en la ruta esperada | P0.3 con prueba de migración |
| APIs online cambiantes | Búsquedas o streams fallan sin cambios locales | Diagnóstico por fuente, reintentos y pruebas con respuestas grabadas |
| Android no validado localmente | Diferencias entre CI y dispositivo | P1.1 antes de declarar la fase cerrada |
| Expectativa de audio “profesional” | Promesas que el motor no cumple | Lenguaje explícito: salida compartida, sin bit-perfect ni baja latencia medida |
| Plugins solo en base de datos | Usuarios esperan una función inexistente | P1.3: implementar o retirar la promesa |

## 7. Criterio de cierre para la próxima fase

Una fase solo se cierra cuando:

1. No quedan P0 abiertos.
2. `flutter test` pasa completo en varias ejecuciones consecutivas.
3. `flutter analyze` no reporta incidencias.
4. La funcionalidad nueva tiene prueba automatizada o validación manual
   registrada en `POLARIS_MUSIC_STATUS.md`.
5. Los documentos afectados se actualizan el mismo día.
6. No se introducen afirmaciones de audio o plataforma sin evidencia.

## 8. Cómo actualizar este documento

- Cambiar la fecha y la base verificada al inicio.
- Mover tareas entre P0/P1/P2 solo con evidencia.
- No borrar riesgos resueltos: marcarlos como cerrados con fecha.
- Si una capacidad cambia de estado, actualizar también
  `POLARIS_MUSIC_STATUS.md` y la sección temática correspondiente.
- No convertir este archivo en un changelog: el detalle de releases vive en Git
  y en `README.md`.
