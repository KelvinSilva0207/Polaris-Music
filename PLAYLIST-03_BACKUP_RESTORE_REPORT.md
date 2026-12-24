# PLAYLIST-03 — Backup y restauración de playlists

Fecha: 2026-12-23.

Alcance: corregir la exportación y restauración de listas del respaldo general
(`BackupService`) sin romper lo entregado en PLAYLIST-02.

Reglas respetadas:
- No se modificaron `AudioEngineService`, `EqualizerDsp`, ReplayGain, crossfade,
  Polaris Studio, `update_service.dart`, `asctualizador`, `AUDIO-08` ni
  `test/now_playing_layout_test.dart`.
- No se cambió el esquema Drift ni se añadieron migraciones.
- No se modificaron workflows ni `PLAYLIST-01_AUDIT.md` / `PLAYLIST-02_IMPLEMENTATION.md`.
- No se hicieron commits ni push.

---

## 1. Cambios

| Archivo | Cambio |
|---|---|
| `lib/core/services/backup_service.dart` | Formato de respaldo v3 con listas normales/inteligentes, política de conflictos, compatibilidad v1/v2, avisos de pistas ausentes y tolerancia a datos inválidos. |
| `test/playlist_backup_restore_test.dart` (nuevo) | 8 pruebas focalizadas de respaldo/restauración de listas. |
| `PLAYLIST-03_BACKUP_RESTORE_REPORT.md` (nuevo) | Este informe. |

### Formato exportado (v3)

`formatVersion` pasa de 2 a 3. La versión anterior (2) rechaza un respaldo v3 con
un mensaje claro ("creado por una versión más nueva") en lugar de degradar las
listas inteligentes en silencio.

Cada elemento de `playlists` contiene:

```json
{
  "name": "Nombre",
  "description": "...",
  "isSmart": false,
  "tracks": ["C:/Musica/a.mp3", "C:/Musica/b.mp3"]
}
```

Para listas inteligentes:

```json
{
  "name": "Favoritas",
  "description": "favorites",
  "isSmart": true,
  "smartRule": "favorites",
  "tracks": []
}
```

- Lista normal: `tracks` guarda las rutas en el orden real de la lista,
  incluidas las entradas repetidas.
- Lista inteligente: se guarda `isSmart: true` y la regla (`smartRule`).
  `description` se conserva con el nombre de la regla, igual que en la base.
- El resto de secciones del respaldo no cambia.

### Restauración

- Lista normal: se crea con `Playlists.create(name, description)` y se añaden
  las pistas con `addTracks(..., skipDuplicates: false)`, es decir, se conserva
  el contenido y el orden exactos del respaldo, incluidas pistas repetidas.
- Lista inteligente: se valida la regla con `SmartPlaylistRule.fromName` y se
  crea con `Playlists.createSmart`. La regla se sigue evaluando contra la
  biblioteca actual; no se escriben entradas manuales.
- Regla desconocida o ausente en una lista marcada `isSmart`: la lista se omite
  y se añade un aviso; el resto del respaldo continúa.
- Pistas ausentes: se omiten y se acumula un aviso por lista, por ejemplo
  `La lista "Viaje" tiene 2 pista(s) no encontrada(s) en la biblioteca`.
  La lista se crea con las pistas encontradas y no falla la restauración.
- Datos inválidos o incompletos: una sección `playlists` que no sea lista, una
  entrada que no sea objeto, una lista sin nombre, pistas que no sean cadenas o
  una sección de pistas inválida se omiten con un aviso. El resto continúa.
- Un archivo que no es JSON/ZIP válido o un ZIP sin `polaris_backup.json` siguen
  lanzando `FormatException`, como antes.
- Los avisos se muestran en el diálogo "Respaldo importado" de Ajustes
  (apartado "Avisos"), que ya existía.

## 2. Política de conflictos

Regla determinista: **la lista existente gana** (`existing wins`).

1. La identidad de una lista es su nombre tras quitar espacios exteriores y
   comparar sin distinguir mayúsculas (la misma regla que
   `PlaylistService.validateName`).
2. Al restaurar, si ya existe una lista con ese nombre (normal o inteligente):
   no se crea otra, no se modifica ni se sobrescribe; se añade el aviso
   `La lista "<nombre>" ya existe; no se sobrescribió`.
3. Si el mismo respaldo repite un nombre dentro de `playlists`, se restaura la
   primera aparición y las siguientes se omiten con el mismo aviso.
4. Si dos respaldos consecutivos contienen la misma lista, el segundo la omite.
   Restaurar repetidamente el mismo respaldo no duplica listas ni entradas.
5. No se renombra automáticamente a `Nombre (2)`: el usuario puede renombrar la
   existente o eliminar la lista y restaurar de nuevo si quiere el contenido del
   respaldo. Esto evita sobrescrituras silenciosas y nombres inesperados.

Consecuencia: restaurar un respaldo en una instalación que ya tiene listas del
mismo nombre no actualiza esas listas. El aviso lo indica de forma explícita.

## 3. Compatibilidad con respaldos antiguos (v1/v2)

- Sin `formatVersion` o con versión 1 o 2: se importa como antes; la versión 3
  solo rechaza versiones mayores que 3.
- Sin `isSmart`: la lista se trata como normal.
- Compatibilidad de listas inteligentes antiguas: los respaldos v1/v2
  exportaban la lista inteligente como normal, con la regla en `description` y
  `tracks` vacío (porque `trackPaths` no devuelve entradas para listas
  inteligentes). Al importar, si falta `isSmart`, hay `description` y coincide
  exactamente con una regla conocida (`favorites`, `mostPlayed`,
  `recentlyAdded`, `recentlyPlayed`, `longTracks`) y `tracks` está vacío o
  ausente, se restaura como lista inteligente con esa regla.
- Una lista normal con pistas y `description` igual a un nombre de regla sigue
  siendo normal; la detección solo se aplica cuando no hay pistas.
- Una lista normal con `description` libre (por ejemplo "Lista de antes") se
  restaura como normal con esa descripción.

## 4. Pruebas ejecutadas y resultados reales

Comando:

```
flutter test test/playlist_backup_restore_test.dart test/playlist_management_test.dart test/playlists_m3u_test.dart --no-pub -r compact --concurrency=2
```

Resultado: **24 pruebas aprobadas, salida 0** (8 de respaldo/restauración + 10 de
gestión de listas de PLAYLIST-02 + 6 de M3U/listas inteligentes).

Cobertura de las 7 pruebas pedidas:

| Requisito | Prueba |
|---|---|
| 1. Backup y restauración de lista normal | `ida y vuelta de una lista normal conserva entradas y orden` |
| 2. Backup y restauración de lista inteligente | `ida y vuelta de una lista inteligente conserva tipo y regla` |
| 3. Restauración repetida sin duplicados | `restaurar dos veces el mismo respaldo no duplica listas` |
| 4. Compatibilidad con backups antiguos | `compatibilidad con respaldos antiguos (v1/v2)` |
| 5. Pistas ausentes | `pistas ausentes se informan sin abortar el resto del respaldo` |
| 6. Conservación del orden | `ida y vuelta de una lista normal conserva entradas y orden` (incluye reordenado previo a la exportación) |
| 7. Datos inválidos o incompletos | `datos inválidos o incompletos no rompen la restauración`, `sección de listas inválida se omite con aviso`, `un archivo que no es JSON falla con FormatException` |

Formato y análisis:

```
dart format --output=none --set-exit-if-changed lib/core/services/backup_service.dart test/playlist_backup_restore_test.dart
flutter analyze lib/core/services/backup_service.dart test/playlist_backup_restore_test.dart
```

Resultado: formato correcto (salida 0) y análisis `No issues found!` (salida 0).

## 5. Limitaciones y bloqueos

- No se ejecutó la app real ni pruebas de interfaz con Ajustes en esta fase. Los
  avisos se muestran en el diálogo existente "Respaldo importado", pero no se
  verificó visualmente en Android/Windows.
- `lib/core/services/update_service.dart` sigue corrupto en UTF-16 (preexistente
  y prohibido tocar). No bloquea estas pruebas porque `BackupService` no importa
  `service_locator.dart`; sí sigue bloqueando los widget tests de playlists en
  el árbol real.
- El respaldo sigue resolviendo pistas por ruta absoluta exacta. Un respaldo
  creado en otro equipo con rutas distintas omitirá las pistas y lo avisará.
- La política "la existente gana" no fusiona ni actualiza listas con el mismo
  nombre; es una decisión deliberada y documentada en la sección 2.
- Las listas inteligentes con regla desconocida en el respaldo se omiten con
  aviso en lugar de convertirse en listas normales vacías.
- No se amplió el alcance a M3U avanzado, cola ni historial.
