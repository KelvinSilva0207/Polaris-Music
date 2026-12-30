# POLARIS MUSIC — GIT-01B

## Resolución de elementos pendientes antes de consolidar y publicar

**Fecha:** 30 de diciembre de 2026.  
**Modo:** Estrictamente solo lectura sobre el repositorio; único archivo creado es este informe. Sin `git add`, `git commit`, `git push`, `git clean`, `git reset`, `git checkout` ni `git stash`. No se ejecutaron ni eliminaron los archivos investigados; no se alteró ningún archivo protegido.

---

## 1. Estado Git

| Elemento | Valor observado |
|---|---|
| Rama / seguimiento | `## main...origin/main` |
| `HEAD` | `f4e59d968c64b0c853b691066c76919f154a9cd2` (`ci(studio): instalar headers nativos de Linux antes de ejecutar pruebas`, 2026-12-24) |
| Remoto `origin` | `https://github.com/KelvinSilva0207/Polaris-Music.git` (fetch y push) |
| Modificados (` M`) | **11** archivos: `lib/app/app_shell.dart`, `lib/core/studio/now_playing_studio_resolver.dart`, `lib/core/studio/studio_component_editor_service.dart`, `lib/features/library/presentation/library_layout.dart`, `lib/features/player/presentation/now_playing_screen.dart`, `lib/features/settings/presentation/settings_screen.dart`, `lib/features/stats_sync/presentation/stats_screen.dart`, `lib/features/studio/presentation/studio_component_editor.dart`, `lib/features/studio/presentation/studio_preview.dart`, `lib/features/studio/presentation/studio_screen.dart`, `test/now_playing_layout_test.dart` (`4357` inserciones / `611` eliminaciones en total) |
| No rastreados (`??`) | **18** entradas al inspeccionar (17 preexistentes + `VISUAL-04D-04_REPORT.md`), más este informe `GIT-01B_BLOCKERS_REPORT.md` tras generarlo |

Inventario completo de no rastreados, desglosado según `git status --short` al inicio de GIT-01B (**17 preexistentes**):
- Documentación preexistente (**8 `.md`**): `VISUAL-03C_COMPARATIVE_AUDIT.md`, `VISUAL-04A_NOW_PLAYING_DESIGN.md`, `VISUAL-04B_REPORT.md`, `VISUAL-04D-02.1_REPORT.md`, `VISUAL-04D-02.2_AUDIT.md`, `VISUAL-04D-02_REPORT.md`, `VISUAL-04D-03_VALIDATION.md`, `VISUAL_AUDIT_REVIEW.md`.
- Tests y soporte preexistentes (**6**): `test/player_controller_test.dart`, `test/studio_preview_fidelity_test.dart`, `test/studio_preview_geometry_test.dart`, `test/support/fake_platform_player.dart`, `test/visual_02b_navigation_layout_test.dart`, `test/visual_03a_studio_dropdowns_test.dart`.
- Elementos bloqueantes (**3**): `_temp_start.dart`, `lib/core/studio/_tmp_head.dart`, `update_service_original.dart`.

Suma: `8 + 6 + 3 = 17` preexistentes; con `VISUAL-04D-04_REPORT.md` (creado en la fase anterior) son **18**, y tras crear este `GIT-01B_BLOCKERS_REPORT.md` son **19** no rastreados en total.

**Nota metodológica sobre la consola:** la consola de PowerShell de este entorno decodifica la salida de Git con CP850/CP437, por lo que muestra `…` (U+2026) como `ÔÇª` (U+00D4 U+00C7 U+00AA) y otros acentos como `?`. Toda conclusión de este informe sobre caracteres no ASCII se obtuvo comparando **bytes UTF-8 crudos** redirigidos directamente desde Git a archivo (`cmd /c ... > %TEMP%\...`) y leyendo los archivos con `[System.IO.File]::ReadAllBytes` / `ReadAllText` explícito, sin pasar por la decodificación de consola.

---

## 2. Análisis del cambio en `settings_screen.dart`

### 2.1 Diff completo (4 bloques, líneas 461 / 758 / 793 / 1418)

```diff
@@ -461,8 +461,10 @@
               OutlinedButton.icon(
                 onPressed: () => Navigator.of(context).push(
                   MaterialPageRoute<void>(
-                    builder: (BuildContext context) =>
-                        const Scaffold(body: StatsScreen()),
+                    builder: (BuildContext context) => Scaffold(
+                      appBar: AppBar(title: Text('Estadísticas')),
+                      body: const StatsScreen(),
+                    ),
                   ),
                 ),
                 icon: Icon(Icons.insights_rounded, size: 18),
@@ -756,7 +758,7 @@
               onChanged: (String value) =>
                   setState(() => _searchTerm = value.trim()),
               decoration: InputDecoration(
-                hintText: 'Buscar ajustes…',
+                hintText: 'Buscar ajustesÔÇª',
                 prefixIcon: const Icon(Icons.search_rounded, size: 20),
                 suffixIcon: _searchTerm.isEmpty
                     ? null
@@ -791,7 +793,10 @@
               ),
               onEqualizer: () => Navigator.of(context).push(
                 MaterialPageRoute<void>(
-                  builder: (BuildContext context) => const EqualizerScreen(),
+                  builder: (BuildContext context) => Scaffold(
+                    appBar: AppBar(title: const Text('Ecualizador')),
+                    body: const EqualizerScreen(),
+                  ),
                 ),
               ),
               onLibrary: () => widget.onNavigate(AppSection.library),
@@ -1418,10 +1423,12 @@
             children: <Widget>[
               Icon(icon, size: 20, color: tokens.accent),
               const SizedBox(width: 8),
-              Text(
-                title,
-                style: Theme.of(context).textTheme.titleMedium
-                    ?.copyWith(fontWeight: FontWeight.w700),
+              Expanded(
+                child: Text(
+                  title,
+                  style: Theme.of(context).textTheme.titleMedium
+                      ?.copyWith(fontWeight: FontWeight.w700),
+                ),
               ),
             ],
           ),
```

### 2.2 Evidencia byte-level del `hintText` (línea 761 del archivo de trabajo)

| Origen | Bytes UTF-8 del literal | Puntos de código | Interpretación |
|---|---|---|---|
| `HEAD` (`git show HEAD:...` en crudo) | `42 75 73 63 61 72 20 61 6A 75 73 74 65 73 E2 80 A6` | `…` = **U+2026** (HORIZONTAL ELLIPSIS) | Texto original correcto: `'Buscar ajustes…'` |
| Árbol de trabajo | `42 75 73 63 61 72 20 61 6A 75 73 74 65 73 C3 94 C3 87 C2 AA` | `ÔÇª` = **U+00D4 U+00C7 U+00AA** | Mojibake: los 3 bytes `E2 80 A6` de U+2026 se interpretaron como **CP437/CP850** (`E2→Ô`, `80→Ç`, `A6→ª`) y se re Codificaron como UTF-8 (`C3 94 C3 87 C2 AA`) |

Por tanto **sí hay una diferencia real y no es un artefacto de visualización**: una corrupción de codificación de **un solo carácter** en la línea 761.

- Un escaneo de los **11 archivos modificados** buscando la secuencia `U+00D4 U+00C7 U+00AA` da exactamente **1 coincidencia**, en `settings_screen.dart`; `0` caracteres U+FFFD. Es un incidente aislado, no corrupción generalizada.
- El repositorio ya tiene antecedentes documentados de este tipo de problema (commit `80e4e09`, 2026-11-28: *«fix(metadata): repara el euro y comillas en mojibake CP1252»*), lo que refuerza el diagnóstico de error de codificación accidental.

### 2.3 Respuestas a las preguntas de la Fase 2

1. **Qué cambia en `hintText`:** el carácter final de la sugerencia del buscador de ajustes pasa de `…` (U+2026) a `ÔÇª` (tres caracteres latinos), de modo que en la UI se lee `Buscar ajustesÔÇª`. No cambia ninguna otra palabra ni comportamiento del campo de búsqueda (`onChanged`, `_searchTerm`, iconos y limpieza intactos).
2. **Propósito del cambio:** ninguno funcional ni de diseño; es una **corrupción accidental de encoding** (UTF-8 leído como CP437/CP850 y reescrito), no una edición deliberada del texto.
3. **Relación con las fases:** el bloque del `hintText` **no pertenece a VISUAL-04D**. `VISUAL-04D-02.2_AUDIT.md:43` y `VISUAL-04D-02.1_REPORT.md:33` documentan explícitamente que `settings_screen.dart` era un modificado **preexistente**, no tocado por 04D-02.1 ni por 04D-04. Los otros 3 bloques del archivo sí corresponden a correcciones de fases anteriores de rediseño/navegación posteriores a `b79b832` (2026-12-24): en concreto `VISUAL_AUDIT_REVIEW.md:38-46` (hallazgo **C-01**, «Ecualizador (acceso rápido) y Estadísticas sin salida visible en Windows») describe exactamente el defecto que corrigen los `AppBar` añadidos; el `Expanded` en `_Section` evita overflow de títulos largos en el rail de áreas.
4. **Afectación:** **solo presentación** (texto visible del placeholder corrupto). Los bloques intencionales sí afectan navegación/UX (botón de regreso visible en Windows para Estadísticas y Ecualizador, y wrap/truncado de títulos).
5. **Pruebas relacionadas:** **ninguna prueba afirma el valor exacto de `hintText`** (`rg -n "Buscar ajustes|hintText"` en `test/` no produce coincidencias; solo hay imports de `settings_screen.dart` en `test/visual_02b_navigation_layout_test.dart` y `test/studio_navigation_test.dart`). En cambio, los bloques intencionales **sí están cubiertos** por `test/visual_02b_navigation_layout_test.dart:359-449` (`Estadísticas tiene regreso visible y vuelve a Ajustes…`, `el acceso rápido al Ecualizador abre con AppBar y regresa`, `Abrir ecualizador conserva su AppBar y regreso a Ajustes`), que pasó en la validación 22/22 adicional de VISUAL-04D-04. Normalizar el `hintText` a U+2026 no rompe ninguna prueba.
6. **Intencional o accidental:** **accidental** (evidencia byte-level de triple mojibake CP437/CP850, aislado a 1 carácter, sin ningún propósito textual ni de UX).

---

## 3. Análisis de los tres archivos sin seguimiento

Ninguno aparece en `git ls-files` ni en `git log --all -- <ruta>`: **no existen en ningún commit del repositorio**.

### 3.1 `_temp_start.dart`

| Atributo | Valor |
|---|---|
| Ruta / tamaño | Raíz del repo / **0 bytes** (archivo vacío) |
| SHA-256 | `E3B0C44298FC1C149AFBF4C8996FB92427AE41E4649B934CA495991B7852B855` (hash del vacío) |
| Creado / modificado | `2026-12-12 12:31:19` / `2026-12-12 12:31:19` |
| Contenido | Ninguno (sin código, sin BOM, sin marcas de encoding) |
| Información sensible | **No** (0 coincidencias en escaneo de claves/tokens/URLs/emails) |
| Relación con protegidos | **Ninguna**; ya figuraba como preexistente en informes `VISUAL-04A_NOW_PLAYING_DESIGN.md`, `VISUAL-04B_REPORT.md` y `VISUAL-04D-02_REPORT.md` |
| Duplicado en otro archivo/commit | No aplica (vacío) |

**Conclusión:** artefacto vacío de arranque/prueba de redirección; sin valor para publicar.

### 3.2 `lib/core/studio/_tmp_head.dart`

| Atributo | Valor |
|---|---|
| Ruta / tamaño | `lib/core/studio/_tmp_head.dart` / **443 bytes**, **14 líneas** (más salto de línea final) |
| SHA-256 | `797779E023F40041171110F9BD04C76E879C569D4EDFE1A0A8BD7343051F7804` |
| Creado / modificado | `2026-12-14 22:55:52` / `2026-12-14 22:55:52` |
| Encoding | UTF-8 **con BOM** (`EF BB BF`), `0` U+FFFD |
| Contenido | **Solo un bloque de 14 líneas `import`**, sin declaraciones de clase ni cuerpo: `dart:convert`, `dart:io`, `flutter/foundation.dart`, `flutter/material.dart`, `../constants/app_constants.dart`, `../services/settings_service.dart`, `../theme/app_theme_config.dart`, `../theme/compact_style_config.dart`, `../theme/typography_config.dart`, `../utils/logger.dart`, `studio_personalization.dart`, `studio_platform.dart` |
| Información sensible | **No** (0 coincidencias; solo imports del proyecto) |
| Relación con protegidos | Fragmento/cabecera **parcial y desactualizada** de `lib/core/studio/studio_personalization_service.dart`: sus **12 primeras líneas son idénticas** a las de ese archivo; en las líneas 13–14 el servicio rastreado tiene `import 'studio_component_editor_service.dart';` e `import 'studio_component_config.dart';` antes de `studio_personalization.dart` y `studio_platform.dart`, que en el fragmento aparecen desplazadas a las líneas 13–14. No es copia exacta de ningún archivo ni commit. |
| Contexto | Preexistente desde antes de 04A/04B; sugiere un fragmento temporal guardado mientras se reconstruía el encabezado de importaciones de `studio_personalization_service.dart` (fase de Studio). |

**Conclusión:** fragmento temporal de imports, sin funcionalidad; si se publicara dentro de `lib/`, `dart analyze` sobre el proyecto marcaría imports sin usar y añadiría ruido al paquete.

### 3.3 `update_service_original.dart`

| Atributo | Valor |
|---|---|
| Ruta / tamaño | Raíz del repo / **34 494 bytes**, **486 líneas** |
| SHA-256 | `5B71B5B6F2CACD2E1F47B803BB4BB3B3936D98662FDC9080D1DBF206444A02FB` |
| Creado / modificado | `2026-12-12 12:38:29` / `2026-12-12 12:38:30` (**7 minutos después** de `_temp_start.dart`, mismo día) |
| Encoding | **UTF-16 LE con BOM** (`FF FE`), `0` U+FFFD; CRLF en las 486 líneas |
| Contenido | **Copia completa de la clase `UpdateService`** (comprobación de releases de GitHub, descarga de binarios, `CancelToken` de Dio, apertura de página de release e instalador Inno Setup en Windows). Referencia `AppConstants.githubReleasesUrl` / `AppConstants.githubReleasesPage` de forma indirecta. |
| Información sensible | Escaneo amplio (`Bearer`, `Authorization`, `PRIVATE KEY`, `api_key`, `client_secret`, `ghp_`, `sk-`, emails, URLs literales `http(s)://`, `password`): **0 coincidencias reales**. Las 4 coincidencias del primer filtro fueron simplemente el identificador `CancelToken` de Dio (líneas 195 y 218). **No contiene credenciales, tokens, claves privadas ni URLs internas.** |
| Relación con archivo protegido | **Versión anterior de `lib/core/services/update_service.dart`**, que es un archivo protegido. `HEAD` y el árbol de trabajo del protegido tienen el mismo blob `bd7a9ddde4f6272a15d543cc3b051013011a6c86` (**635 líneas**), sin cambios pendientes; el respaldo tiene 486 líneas y blob `2b62a02ee0962b0dfdb5e71485e355eb74cd7c46` (distinto entre otras cosas por UTF-16 LE y por ser **149 líneas más corto**). El archivo actual añade `import 'package:crypto/crypto.dart';` (verificación criptográfica) y lógica más reciente de actualización; por tanto `update_service_original.dart` es un **respaldo previo al endurecimiento** del updater, no una copia idéntica. |
| Duplicado en otro archivo/commit | Su lógica base proviene del historial de `lib/core/services/update_service.dart` (`b79b832`, `5ed0dc0`, `8b911fa`, `e670615`, `395a6d6`), pero **esa versión exacta no existe como blob en ningún commit** (no está en `git log --all`). |
| Contexto | Preexistente en informes `VISUAL-04A_NOW_PLAYING_DESIGN.md`, `VISUAL-04B_REPORT.md`, `VISUAL-04D-02_REPORT.md`; creado durante una sesión manual de edición/endurecimiento del updater el 12-12-2026. |

**Conclusión:** copia de seguridad local de una versión antigua de un **archivo protegido**. No filtra secretos, pero publicarla en la raíz del repo supondría distribuir código de actualización obsoleto y sin el endurecimiento posterior, además de tener codecs/encoding incompatible con el resto del proyecto (UTF-16 LE) y generar problemas de análisis/compilación si se incluye por rutas globales.

---

## 4. Clasificación recomendada

| Elemento | Categoría propuesta | Justificación de evidencia |
|---|---|---|
| `lib/features/settings/presentation/settings_screen.dart` | **Incluir en la consolidación**, condicionado a autorizar la **normalización de 1 carácter** (`hintText` -> `'Buscar ajustes…'`, U+2026) | 3 de los 4 bloques son correcciones intencionales y verificadas de C-01 (`AppBar` de Estadísticas y Ecualizador con regreso visible en Windows; `Expanded` en `_Section`), cubiertas por `test/visual_02b_navigation_layout_test.dart` y verificadas en 22/22 + 123/123. El 4.º bloque es un mojibake accidental aislado de U+2026; ningún test depende del literal. Excluir todo el archivo perdería las correcciones C-01; incluirlo sin normalizar publicaría `Buscar ajustesÔÇª`. **Hasta que el usuario autorice la normalización, queda «Mantener pendiente de decisión»** (GIT-01B no modifica el archivo). |
| `_temp_start.dart` | **Excluir del commit, conservándolo localmente** | 0 bytes, sin contenido ni secreto, nunca rastreado ni en historia; no aporta valor y solo añadiría ruido. No se elimina (restricción de solo lectura / no borrar archivos del usuario). |
| `lib/core/studio/_tmp_head.dart` | **Excluir del commit, conservándolo localmente** | Fragmento de 14 líneas de imports, duplicado parcial desactualizado de `studio_personalization_service.dart`, con BOM UTF-8; sin secreto, sin declaraciones, causaría warnings de imports sin uso dentro de `lib/`. No se elimina. |
| `update_service_original.dart` | **Posible archivo sensible o copia de seguridad que requiere protección especial** → **Excluir del commit, conservándolo localmente** | Copia UTF-16 LE de una versión **anterior** (486 líneas) del archivo protegido `lib/core/services/update_service.dart` (635 líneas actuales, con `crypto` y endurecimiento posterior). Sin credenciales ni secretos, pero es respaldo de código protegido y obsoleto; publicarlo en raíz es un riesgo de seguridad/mantenimiento y de inclusión accidental. Requiere decisión explícita del usuario sobre si retirarlo del árbol de trabajo en otra tarea autorizada (no en GIT-01B). |

**Nota sobre el `.gitignore`:** no contiene patrones para `_temp*`, `_tmp*` ni `*original*`, por lo que los tres elementos aparecen como `??` y **serían añadidos por un `git add .` o `git add -A`**. La consolidación debe hacerse **exclusivamente por rutas explícitas**.

**Nota sobre el resto de no rastreados (contexto para GIT-01, fuera de los 4 bloqueos):** los 6 ficheros de test/soporte (`test/player_controller_test.dart`, `test/studio_preview_fidelity_test.dart`, `test/studio_preview_geometry_test.dart`, `test/support/fake_platform_player.dart`, `test/visual_02b_navigation_layout_test.dart`, `test/visual_03a_studio_dropdowns_test.dart`) forman parte de la validación 123/123 + 22/22 y requieren decisión explícita de inclusión; los informes `.md` (10 en total: 8 preexistentes + `VISUAL-04D-04_REPORT.md` + este `GIT-01B_BLOCKERS_REPORT.md`) son documentación a incluir o conservar localmente según criterio del usuario. Ninguno de ellos es bloqueante de seguridad.

---

## 5. Riesgos

1. **Riesgo de publicar `ÔÇª` en `hintText`:** regresión visual/UX menor pero real en la búsqueda de Ajustes (placeholder ilegible), agravada porque se mezcla en el mismo diff con correcciones legítimas de navegación. Riesgo de no detectarse en revisiones rápidas por la coincidencia de la consola CP850 que muestra `…` como `ÔÇª`. **Mitigación:** verificar bytes (`E2 80 A6`) antes del commit; normalizar solo esa línea previa autorización.
2. **Riesgo de excluir `settings_screen.dart` por completo:** se dejarían sin publicar las correcciones C-01 (sin salida visible en Windows desde los accesos rápidos de Estadísticas y Ecualizador) y el `Expanded` de `_Section`, aunque los tests locales sigan verdes.
3. **Riesgo de inclusión accidental por `git add .` / `git add -A`:** metería `_temp_start.dart`, `lib/core/studio/_tmp_head.dart` y `update_service_original.dart` (además de todos los `.md` y tests no revisados), violando la exclusión de temporales/copias de seguridad y pudiendo introducir una versión antigua del updater protegido.
4. **Riesgo de `update_service_original.dart`:** no contiene secretos, pero es código de actualización **pre-endurecimiento** (149 líneas menos, sin `package:crypto/crypto.dart` del actual). Publicarlo puede confundir auditorías, introducir un archivo UTF-16 LE extraño en la raíz y reabrir viejas superficies de actualización si alguien lo referencia.
5. **Riesgo de `_tmp_head.dart` dentro de `lib/`:** `dart analyze` sobre el proyecto alertaría de imports sin usar (no es una biblioteca funcional).
6. **Riesgo de corrupción sistemática de encoding:** descartado en los 11 modificados (solo 1 ocurrencia de la secuencia mojibake, 0 U+FFFD), pero conviene revisar los 6 tests no rastreados si se decide incluirlos en GIT-01.

---

## 6. Lista exacta de decisiones que necesita el usuario

1. **`settings_screen.dart` — `hintText` (línea 761):** ¿Autoriza una **corrección mínima de 1 carácter** para dejar `hintText: 'Buscar ajustes…'` (U+2026, `E2 80 A6`, idéntico a `HEAD`) e **incluir** el archivo en la consolidación con sus 3 bloques intencionales?
   - **Recomendado:** Sí (incluir tras normalizar esa única línea).
   - Alternativas: (b) excluir todo `settings_screen.dart` y conservarlo localmente (deja sin publicar C-01); (c) incluirlo tal cual con `ÔÇª` (no recomendado).
2. **`_temp_start.dart`:** ¿Confirma **excluirlo del commit y conservarlo localmente** (sin borrarlo)?
   - **Recomendado:** Sí.
3. **`lib/core/studio/_tmp_head.dart`:** ¿Confirma **excluirlo del commit y conservarlo localmente** (sin borrarlo)?
   - **Recomendado:** Sí.
4. **`update_service_original.dart`:** ¿Confirma **excluirlo del commit y conservarlo localmente** como respaldo de `lib/core/services/update_service.dart`, o prefiere además retirarlo del árbol de trabajo (a una ubicación externa, en una operación separada y autorizada)?
   - **Recomendado:** Excluir del commit y conservar localmente; decidir en otra tarea si se mueve fuera del repo. En ningún caso publicarlo.
5. **Ámbito del commit de GIT-01 (una vez resueltos 1–4):** ¿Qué entradas no rastreadas se incluyen explícitamente además de los 11 modificados? Verificar por rutas:
   - `6` ficheros de test/soporte de la validación (recomendado incluir si se quiere publicar la cobertura 123/123 + 22/22).
   - `9` informes `.md` (incluido `VISUAL-04D-04_REPORT.md` y este `GIT-01B_BLOCKERS_REPORT.md`): ¿publicar todos, solo algunos o conservarlos locales?
   - Confirmar exclusión de `_temp_start.dart`, `lib/core/studio/_tmp_head.dart`, `update_service_original.dart` y de archivos protegidos (`lib/core/services/update_service.dart` ya está sin cambios; `PlayerController`, `AudioEngineService`, DB/migraciones, workflows, `pubspec.*`, `windows/`).
6. **Autorización de consolidación:** toda `git add` / `git commit` / `git push` a `origin/main` requiere **autorización explícita posterior**; GIT-01B no ejecutó ninguna de esas operaciones.

---

**Fin de GIT-01B.** El árbol Git permanece exactamente como se encontró, salvo la creación de este informe `GIT-01B_BLOCKERS_REPORT.md`. Se detiene aquí a la espera de las decisiones del usuario.
