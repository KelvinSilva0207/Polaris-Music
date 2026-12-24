# Auditoría de almacenamiento — Polaris Music

Fecha de auditoría: 13 de diciembre de 2026.  
Ruta auditada: `C:\Users\Usuario\Documents\Proyecto Programacion\Polaris-Music`  
Modo: **solo lectura**. No se eliminó, movió, renombró ni regeneró ningún archivo. No se ejecutó `flutter clean`, compilaciones, descargas ni cambios en Git.

## 1. Verificación de la raíz del proyecto

- `pubspec.yaml` presente: paquete `polaris_music`, versión `1.3.1+20`.
- Repositorio Git presente: rama de trabajo con origen `https://github.com/KelvinSilva0207/Polaris-Music.git`.
- Archivos totales: **13.112**.
- Tamaño total verificado:
  - En disco (bloques): **6.173,53 MiB** = **6.473.413.632 bytes**.
  - Tamaño lógico (suma de archivos): **6.140,82 MiB** = **6.439.120.964 bytes**.
- El valor coincide con el ~6,10 GB indicado (la diferencia se explica por unidades MiB/GB y asignación por bloques del sistema de archivos).

## 2. Carpetas de primer nivel

| Elemento | Tamaño (MiB, disco) | Clasificación | Observación |
|---|---:|---|---|
| `build/` | 4.229,64 | Caché regenerable + artefactos de compilación | Salida de compilación de Flutter/Android/Windows. Ignorada por Git. |
| `.dart_tool/` | 1.506,75 | Caché regenerable | Compilaciones Flutter, hooks nativos y caché de Pub. Ignorada por Git. |
| `windows/` | 311,57 | Mixto | 311,40 MiB en `windows/flutter/ephemeral/` (generado). El resto es código fuente de Windows (~0,17 MiB). |
| `installer/` | 94,42 | Mixto | 94,23 MiB en `installer/Output/` (instaladores). Scripts y assets son necesarios. |
| `android/` | 20,94 | Mixto | 20,54 MiB en `android/.gradle/` (caché). Código y configuración son necesarios. |
| `.git/` | 5,02 | Historial Git (necesario) | 282 objetos, 3 packs. No eliminar sin respaldo. |
| `lib/` | 2,66 | Código fuente necesario | |
| `assets/` | 1,66 | Recursos necesarios | Fuentes e iconos de la aplicación. |
| `test/` | 0,62 | Código de prueba necesario | |
| `.idea/` | 0,02 | Configuración de IDE regenerable | Ignorada por Git. |
| `.github/` | 0,01 | Configuración de CI necesaria | |
| `tool/` | 0,00 | Vacío | |
| Archivos sueltos en raíz | 0,18 | Mixto / revisar | `pubspec.*` necesarios; logs y archivos temporales requieren revisión. |

## 3. Las 20 carpetas más grandes

Algunas rutas están anidadas y se solapan (por ejemplo `build/test_cache` dentro de `build/`). Los tamaños son de disco.

| # | Carpeta | Tamaño (MiB) |
|---:|---|---:|
| 1 | `build/test_cache/build` | 1.528,27 |
| 2 | `build/test_cache` | 1.528,27 |
| 3 | `.dart_tool` | 1.506,75 |
| 4 | `build/app` | 1.361,93 |
| 5 | `.dart_tool/flutter_build` | 1.065,69 |
| 6 | `build/windows/x64` | 995,49 |
| 7 | `build/windows` | 995,49 |
| 8 | `build/app/intermediates` | 931,49 |
| 9 | `build/windows/x64/plugins` | 618,35 |
| 10 | `build/app/intermediates/merged_native_libs/release` | 559,19 |
| 11 | `build/app/intermediates/merged_native_libs` | 559,19 |
| 12 | `build/windows/x64/plugins/smtc_windows` | 507,88 |
| 13 | `.dart_tool/hooks_runner` | 380,90 |
| 14 | `build/app/outputs` | 357,66 |
| 15 | `windows` | 311,57 |
| 16 | `windows/flutter` | 311,42 |
| 17 | `windows/flutter/ephemeral` | 311,40 |
| 18 | `build/windows/x64/runner` | 238,76 |
| 19 | `build/app/outputs/flutter-apk` | 205,57 |
| 20 | `build/app/intermediates/stripped_native_libs` | ~101 |

## 4. Los 30 archivos individuales más grandes

Todos son archivos generados (caché, compilación o depuración). No hay archivos de código fuente ni recursos propios entre los más grandes.

| # | Archivo | Tamaño (MiB) | Tipo |
|---:|---|---:|---|
| 1 | `windows/flutter/ephemeral/flutter_windows.dll.pdb` | 265,76 | Símbolos de depuración (Windows) |
| 2 | `build/app/intermediates/.../x86_64/libflutter.so` | 158,31 | Binario nativo (Android) |
| 3 | `build/app/intermediates/.../arm64-v8a/libflutter.so` | 157,51 | Binario nativo (Android) |
| 4 | `build/app/intermediates/.../armeabi-v7a/libflutter.so` | 144,57 | Binario nativo (Android) |
| 5 | `build/app/outputs/flutter-apk/app-release.apk` | 98,67 | Artefacto de publicación |
| 6 | `build/windows/x64/runner/Debug/data/flutter_assets/kernel_blob.bin` | 95,72 | Caché de compilación |
| 7 | `build/flutter_assets/kernel_blob.bin` | 95,72 | Caché de compilación |
| 8 | `build/928be6f30ceaaaac12157d0832d635b1.cache.dill.track.dill` | 95,72 | Caché de compilación |
| 9 | `.dart_tool/flutter_build/44736c8c.../app.dill` | 95,72 | Caché de compilación |
| 10 | `.dart_tool/flutter_build/e2bbc6cf.../app.dill` | 92,68 | Caché de compilación |
| 11 | `build/test_cache/build/91265b97...cache.dill.track.dill` | 89,52 | Caché de pruebas |
| 12 | `build/test_cache/build/0181d7c8...cache.dill.track.dill` | 89,47 | Caché de pruebas |
| 13 | `build/test_cache/build/3b5f4824...cache.dill.track.dill` | 89,47 | Caché de pruebas |
| 14 | `build/test_cache/build/e24f9227...cache.dill.track.dill` | 89,39 | Caché de pruebas |
| 15 | `build/test_cache/build/85cc067d...cache.dill.track.dill` | 87,27 | Caché de pruebas |
| 16 | `build/test_cache/build/1383f6c2...cache.dill.track.dill` | 87,22 | Caché de pruebas |
| 17 | `build/test_cache/build/928be6f3...cache.dill.track.dill` | 87,21 | Caché de pruebas |
| 18 | `build/test_cache/build/4510e5e0...cache.dill.track.dill` | 87,12 | Caché de pruebas |
| 19 | `build/test_cache/build/40b738e7...cache.dill.track.dill` | 86,70 | Caché de pruebas |
| 20 | `build/test_cache/build/9a614f98...cache.dill.track.dill` | 86,47 | Caché de pruebas |
| 21 | `build/test_cache/build/4a3e6ac6...cache.dill.track.dill` | 86,46 | Caché de pruebas |
| 22 | `build/test_cache/build/6c4fb771...cache.dill.track.dill` | 86,45 | Caché de pruebas |
| 23 | `build/test_cache/build/7db5237a...cache.dill.track.dill` | 86,40 | Caché de pruebas |
| 24 | `build/test_cache/build/764bb255...cache.dill.track.dill` | 77,08 | Caché de pruebas |
| 25 | `build/test_cache/build/eb13d5e0...cache.dill.track.dill` | 77,06 | Caché de pruebas |
| 26 | `build/windows/x64/plugins/.../debug/smtc_windows.lib` | 67,88 | Artefacto de compilación (Rust) |
| 27 | `build/windows/x64/plugins/.../out/smtc_windows.lib` | 67,88 | Artefacto de compilación (Rust) |
| 28 | `.dart_tool/flutter_build/78e712f9.../app.dill` | 52,92 | Caché de compilación |
| 29 | `.dart_tool/flutter_build/3b738903.../app.dill` | 52,84 | Caché de compilación |
| 30 | `.dart_tool/flutter_build/4af98d46.../app.dill` | 51,57 | Caché de compilación |

## 5. Principales responsables del consumo

1. **`build/` (4.229,64 MiB; ~68,5% del total).**
   - `build/test_cache/` (1.528,27 MiB): 20 archivos `.cache.dill.track.dill` (80–94 MiB cada uno). Caché de compilación de pruebas.
   - `build/app/` (1.361,93 MiB): intermediates de Android (`libflutter.so`, `libapp.so`, `libmpv.so` por ABI), dex, recursos, más salidas (APKs, símbolos nativos, mapping).
   - `build/windows/` (995,49 MiB): compilación Rust de `smtc_windows` (507,88 MiB), runner Debug/Release (238,76 MiB), cabeceras y libmpv.
   - `build/flutter_assets/` (100 MiB) y `build/media_kit_libs_android_audio/` (~88 MiB).
2. **`.dart_tool/` (1.506,75 MiB; ~24,4%).**
   - `flutter_build/` (1.065,69 MiB): 14 compilaciones anteriores de Flutter.
   - `hooks_runner/` (380,90 MiB): compilaciones nativas duplicadas de `sqlite3`, `cnativeapi` y `objective_c` para varios hashes.
   - `pub/` (32 MiB) y `build/` (22 MiB) internos.
3. **`windows/flutter/ephemeral/` (311,40 MiB; ~5,0%).** Incluye `flutter_windows.dll` (44,45 MiB) y su PDB (265,76 MiB).
4. **`installer/Output/` (94,23 MiB; ~1,5%).** 5 instaladores de versiones 1.0.0 a 1.1.0.
5. **`android/.gradle/` (20,54 MiB; ~0,3%).** Caché de Gradle 9.3.1.

El código fuente (`lib/`, `test/`, `assets/`, `windows/runner/`, configuración de Android) suma menos de 5 MiB.

## 6. Duplicados y múltiples versiones

Se detectaron **24 grupos de archivos mayores de 5 MiB con hash MD5 idéntico**. El desperdicio estimado por copias es **1.166.320.377 bytes (~1.086 GiB)**. Ejemplos:

- `app.dill` / `kernel_blob.bin`: 4 copias idénticas (`.dart_tool/flutter_build`, `build/`, `build/flutter_assets`, `build/windows/.../Debug/data/flutter_assets`).
- `app.so` / `libapp.so`: 5 copias por ABI (`.dart_tool/flutter_build` y varios intermediates de `build/app`).
- `libcnativeapi.so`: 5 copias por ABI.
- `hook.dill` de `sqlite3` y `objective_c`: 7 copias idénticas en `.dart_tool/hooks_runner`.
- APKs duplicados: cada variante aparece en `build/app/outputs/apk/release/` y `build/app/outputs/flutter-apk/`.
- `libmpv-2.dll`: 3 copias idénticas.
- `nuget.exe`: 2 copias.
- `smtc_windows.lib` y `smtc_windows.pdb`: 2–3 copias.

Estas copias forman parte del flujo normal de compilación y se eliminan al limpiar `build/` y `.dart_tool/`. No se encontraron copias manuales de fuentes ni recursos duplicados en `assets/`.

## 7. Clasificación de elementos

| Elemento | Clasificación | Detalle |
|---|---|---|
| `lib/` | Necesario | Código fuente de la aplicación. |
| `test/` | Necesario | Pruebas automatizadas. |
| `assets/` | Necesario | Fuentes e iconos. |
| `windows/runner/` | Necesario | Código fuente y recursos de la app de Windows. |
| `android/app/src/`, `android/*.gradle.kts`, `settings.gradle.kts`, `gradle/` | Necesario | Código y configuración de Android. |
| `pubspec.yaml`, `pubspec.lock` | Necesario | Dependencias del proyecto. |
| `.github/` | Necesario | Flujos de CI. |
| `installer/polaris_music.iss`, `installer/*.ps1`, `installer/assets/` | Necesario | Definición y scripts del instalador. |
| `android/key.properties`, keystore referenciado | Necesario (sensible) | Firma de release. No versionar ni eliminar. |
| `build/` | Caché regenerable + artefactos de compilación | Todo su contenido es generado. |
| `.dart_tool/` | Caché regenerable | Generado por Flutter/Dart. |
| `windows/flutter/ephemeral/` | Caché regenerable | Generado por la toolchain de Windows. |
| `android/.gradle/` | Caché regenerable | Caché de Gradle. |
| `android/.kotlin/` | Caché regenerable | Vacío en esta auditoría. |
| `.idea/` | Caché/config IDE regenerable | Generado por IntelliJ/Android Studio. |
| `.flutter-plugins-dependencies` | Caché regenerable | Generado. |
| `build/app/outputs/` (`*.apk`, símbolos, mapping) | Artefacto de compilación | Publicables, pero regenerables. |
| `build/windows/x64/runner/Release/` (`.exe`, `.dll`) | Artefacto de compilación | Publicable, pero regenerable. |
| `installer/Output/*.exe` | Artefacto de compilación | Instaladores publicables, pero regenerables. |
| `*.pdb`, `*.so`, `*.dll`, `*.lib` en `build/` | Artefacto de compilación | Binarios intermedios. |
| `.git/` | Historial (necesario) | No eliminar sin respaldo. |
| `_temp_start.dart`, `update_service_original.dart` | Desconocido / revisar | Posibles archivos temporales o de respaldo. Pequeños (el segundo ~34 KiB). |
| `flutter_01.log`, `flutter_02.log`, `flutter_03.log` | Desconocido / revisar | Logs de ejecución. Pequeños. |
| `POLARIS_*.md`, `README*.md` | Documentación (necesaria si se desea mantener) | No generados por la toolchain. |
| `android/local.properties` | Configuración local (regenerable) | Apunta a SDKs fuera del proyecto (`C:\Users\Usuario\flutter` y un SDK temporal en `%TEMP%`). |

No se encontraron SDK, JDK ni NDK completos dentro del proyecto. Las herramientas descargadas durante la compilación (`nuget.exe`, dependencias Rust de `smtc_windows`) están dentro de `build/` y son regenerables.

## 8. Qué se podría limpiar con seguridad y bajo qué condiciones

Estimación sin ejecutar ninguna limpieza:

1. **Limpieza completa de generados** (`flutter clean` equivalente + borrar `installer/Output/`, `android/.gradle/`, `.idea/`):  
   **~6.018 GiB recuperables (6.461.930.496 bytes)**, dejando ~11,5 MiB de código/configuración/documentación.  
   Condiciones: no tener Flutter, Gradle, el IDE ni procesos de build en ejecución; respaldar antes los APK/EXE/installers que se quieran conservar.
2. **Solo cachés de compilación** (`build/`, `.dart_tool/`, `windows/flutter/ephemeral/`):  
   ~5.90 GiB recuperables. Flutter los regenera en el próximo build (requiere red la primera vez).
3. **Solo `build/test_cache/`**:  
   ~1.49 GiB recuperables. Afecta la compilación incremental de pruebas, pero no el código.
4. **Solo `installer/Output/`**:  
   ~94 MiB recuperables si los instaladores ya están respaldados o publicados.
5. **Solo `android/.gradle/`**:  
   ~20,5 MiB recuperables. Gradle vuelve a descargar dependencias en el próximo build.
6. **Solo `.idea/`**:  
   ~0,02 MiB recuperables; el IDE lo regenera.

## 9. Qué NO debe eliminarse

- `lib/`, `test/`, `assets/`, `windows/runner/`, `android/app/src/` y la configuración de Gradle.
- `pubspec.yaml` y `pubspec.lock`.
- `.git/` (salvo respaldo previo completo).
- `.github/`.
- Scripts y assets de `installer/` (solo `installer/Output/` es regenerable).
- Keystore y `key.properties` (necesarios para firmar releases; son sensibles).
- Artefactos de release finales si no están respaldados en otro lugar.

## 10. Estimación final de espacio recuperable

| Escenario | Espacio recuperable (aprox.) |
|---|---:|
| Eliminar todo lo generado y cachés (sin tocar código) | ~6,02 GiB |
| Eliminar solo `build/` + `.dart_tool/` + `windows/flutter/ephemeral/` | ~5,90 GiB |
| Eliminar solo `build/test_cache/` | ~1,49 GiB |
| Eliminar solo `installer/Output/` | ~94 MiB |
| Eliminar solo `android/.gradle/` | ~20,5 MiB |

Conclusión: el tamaño de ~6,1 GB se debe casi por completo a archivos generados por Flutter, Android y Windows (`build/`, `.dart_tool/`, `windows/flutter/ephemeral/`), más 5 instaladores anteriores. El código fuente y los recursos propios ocupan menos de 5 MiB. No se realizó ninguna limpieza.
