# Polaris Music — Auditoría visual y de UX (independiente)

**Tipo:** auditoría técnica de solo lectura.
**Fecha:** 24 de diciembre de 2026.
**Árbol inspeccionado:** `Polaris-Music` en el estado de trabajo actual (último commit visible: `b79b832`, *Polaris Music 1.4.0+21*).
**Restricciones respetadas:** no se modificó código, pruebas, configuración ni workflows; no se hicieron commits, push, builds ni ejecuciones de la app. Este informe es el único archivo creado.

## 1. Método y clasificación

Cada hallazgo se localizó leyendo el código real (widgets, constraints, `ListView`, `Row`/`Column`, diálogos, servicios de ventana y manifest Android) y la implementación de Flutter del SDK local (`form.dart`).

- **Confirmado:** el defecto se deduce de la estructura del código (dimensión fija, ausencia de `Flexible`/scroll, widget invisible por color, estado que no se sincroniza, ausencia de `Scaffold`/`AppBar`, destino de navegación incorrecto). No requiere ejecución para establecerse.
- **Hipótesis pendiente de ejecución:** la causa estructural está verificada en código, pero el desborde exacto depende de métricas reales de texto, `textScale` o tamaño de ventana. Se indica el umbral estimado y cómo comprobarlo.
- **Mejora estética, no defecto:** afinado visual sin impacto funcional.

Gravedad: **Crítica** (bloquea o atrapa al usuario), **Alta** (error visible frecuente o contenido inutilizable), **Media** (error condicional o accesibilidad), **Baja** (pulido o estado secundario).

## 2. Resumen ejecutivo

| Clasificación | Cantidad | Hallazgos destacados |
|---|---|---|
| Confirmado | 16 | Trampa de navegación en Windows (Ecualizador/Estadísticas), hueco muerto de 84 px, overflow del rail alfabético, spinner invisible del mini, vista previa de Studio recortada, selectores de Studio desincronizados |
| Hipótesis pendiente de ejecución | 11 | Overflow de tile online a 360 dp, diálogo de actualización, editor de letras con teclado, cabecera de Biblioteca en horizontal, tarjetas de Biblioteca al 200 %, ventana mini 430×152 |
| Mejora estética, no defecto | 4 | Tamaños fijos de diálogos, contraste de textos atenuados, sombras/animaciones |

**Problemas que no dependen de los vídeos y que afectan más a la experiencia:**
1. En Windows, abrir el Ecualizador desde el acceso rápido de Ajustes deja al usuario en una pantalla sin `Scaffold`, sin botón de volver y sin barra de título (no se puede cerrar ni arrastrar la ventana).
2. El rail A–Z de la biblioteca desborda siempre que la lista visible mida menos de 484 dp de alto (caso habitual en el escritorio y en Android con mini reproductor).
3. El indicador de carga del botón reproducir del mini reproductor es del mismo color que su fondo: invisible.
4. Los desplegables de Polaris Studio (perfil y alineación) no reflejan cambios externos (crear, duplicar, eliminar perfil o «Restaurar perfil»).
5. La vista previa de Polaris Studio recorta los componentes inferiores y no permite desplazarse.
6. El shell reserva 84 px inferiores para una barra de navegación que ya no existe; `LiquidNavBar` quedó sin uso.

---

## 3. Hallazgos confirmados

### C-01 — Ecualizador (acceso rápido) y Estadísticas sin salida visible en Windows

- **Archivo:** `lib/features/settings/presentation/settings_screen.dart`; `lib/features/settings/presentation/stats_screen.dart`; `lib/app/app_shell.dart`.
- **Símbolo:** `_QuickActions.onEqualizer` (L788–799) y botón «Estadísticas» (L461–467); `StatsScreen.build`; `AppShell` (L314).
- **Líneas:** L788–799 (`builder: (…) => const EqualizerScreen()`, sin `Scaffold`); L465 (`const Scaffold(body: StatsScreen())`, sin `AppBar`); `app_shell.dart` L314 (`if (Platform.isWindows) const WindowTitleBar()`).
- **Evidencia:** `EqualizerScreen.build` devuelve un `LayoutBuilder`/`ListView` sin `Scaffold` ni `AppBar`. Se inserta como ruta `MaterialPageRoute` que tapa toda la ruta del shell, incluida `WindowTitleBar`. En el acceso rápido de Ajustes se empuja `const EqualizerScreen()` directamente (L794), por lo que no hay botón de volver ni controles de ventana. `StatsScreen` sí tiene `Scaffold`, pero sin `AppBar` ni botón de regreso. En Android se puede volver con el gesto/atrás del sistema; en Windows no hay acción equivalente visible. (El acceso «Abrir ecualizador» de la sección Ecualizador, L498–503, sí envuelve la pantalla en `Scaffold` con `AppBar`: la inconsistencia está solo en `_QuickActions`.)
- **Gravedad:** Alta (Windows); Media (Android: sin barra ni título, solo atrás del sistema).
- **Impacto Android/Windows:** Windows: el usuario queda atrapado en la pantalla sin botón de volver ni de cerrar/arrastrar la ventana. Android: pantalla sin `Scaffold` (posible fondo sin superficie de tema) y sin `AppBar`.
- **Solución recomendada:** unificar un helper que empuje `Scaffold(appBar: AppBar(...), body: …)` para todas las rutas de pantalla (Ecualizador, Estadísticas, etc.) o que `EqualizerScreen`/`StatsScreen` incluyan su propio `Scaffold` con `AppBar`. No duplicar el wrapper en los llamadores.

### C-02 — Hueco inferior fijo de 84 px sin barra de navegación

- **Archivo:** `lib/app/app_shell.dart`; `lib/shared/widgets/liquid_nav_bar.dart`.
- **Símbolo:** `navClearanceFor`; `AppShell._buildNormal` (Padding inferior); `LiquidNavBar`.
- **Líneas:** `app_shell.dart` L39–40 (`section == AppSection.player ? bottomInset : bottomInset + 84`); uso en L309–310 (`padding: EdgeInsets.only(bottom: navClearance)`); comentario desactualizado L42–43 («barra flotante de cuatro secciones»); `liquid_nav_bar.dart` L22 y siguientes.
- **Evidencia:** `grep` sobre `lib` y `test` solo encuentra `LiquidNavBar` en su propio archivo y en `test/liquid_nav_bar_test.dart`; ninguna pantalla lo instancia. El commit `e86c34f` retiró el menú flotante `_NavOverflowMenu` y el comentario de L396–397 dice que la navegación «vive dentro de la barra inferior», pero la única barra inferior existente es el mini reproductor y su menú `NavigationOverflowMenu`; el shell sigue reservando 84 px + inset en todas las secciones menos el reproductor.
- **Gravedad:** Media.
- **Impacto Android/Windows:** ambos: banda vacía permanente bajo el mini reproductor; en Android reduce el área útil (p. ej. agrava C-03 y H-04). En Ajustes además se suman 120 px de padding de la lista.
- **Solución recomendada:** reservar solo la altura real del mini reproductor (y su inset), o eliminar el +84 si la intención es que el mini bar sea la única barra; actualizar el comentario y decidir el destino de `LiquidNavBar` (eliminar widget/prueba o reintegrarlo).

### C-03 — Overflow vertical del rail alfabético (A–Z)

- **Archivo:** `lib/features/library/presentation/alphabet_index.dart`.
- **Símbolo:** `_AlphabetRail.build`; `AlphabetizedTrackList.build`.
- **Líneas:** L245–248 (`itemHeight = (constraints.maxHeight / letters.length).clamp(13.0, 24.0)`); L187 (`showRail = tracks.length >= 12 && _positions.length > 1`); L213–226 (`Positioned(top: 8, bottom: libraryListBottomPadding - 8, child: _AlphabetRail(...))`); L271–284 (`SizedBox(width: 26)` con `Column` de 28 letras, `SizedBox(height: itemHeight)` por letra).
- **Evidencia:** `alphabetLetters` contiene 28 entradas (`#`, A–Z, Ñ). El alto del rail es `altoLista - 120` (8 arriba + `libraryListBottomPadding - 8` abajo = 112). Con un `itemHeight` mínimo de 13, la `Column` mide 28 × 13 = 364 px. Si el área de lista es menor que 484 px (364 + 120), `itemHeight` se queda en 13 y la `Column` desborda. Con el hueco de 84 px (C-02), cabecera fija y mini bar, el área de lista en el escritorio por defecto (1280×820) y en muchos Android queda por debajo de ese umbral.
- **Gravedad:** Alta.
- **Impacto Android/Windows:** ambos, siempre que haya ≥12 pistas y >1 inicial. Es un `RenderFlex overflowed` vertical en release pinta letras fuera del rail (la `Column` no recorta) y en debug muestra la franja de error.
- **Solución recomendada:** envolver la `Column`/contenido del rail en `FittedBox`/`SingleChildScrollView` vertical, o reducir el número de letras mostradas/`itemHeight` mínimo, o calcular el rail dentro de `LayoutBuilder` con `Flexible` por letra. Alternativa: limitar el rail a las iniciales presentes y hacerlo desplazable.

### C-04 — Indicador de buffering invisible en el mini reproductor

- **Archivo:** `lib/features/player/presentation/mini_player_bar.dart`.
- **Símbolo:** `_MiniPlayButton.build`.
- **Líneas:** L417–438: `Material(color: accent)` (L419), `CircularProgressIndicator(strokeWidth: 2.4, color: accent, backgroundColor: accent.withValues(alpha: 0.25))` (L432–435).
- **Evidencia:** el botón pinta su fondo con `accent` y el arco activo del spinner usa el mismo `accent`; solo es visible el anillo de fondo al 25 %. Durante la carga el botón parece un círculo plano sin animación perceptible. El resto de controles del reproductor sí usan `ColorMath.onColor(accent)` para el contenido sobre acento (`_PlayPauseButton`, `_TrayTransport`), así que además es una inconsistencia entre componentes compartidos.
- **Gravedad:** Media.
- **Impacto Android/Windows:** ambos; se percibe como botón congelado durante cada carga/streaming.
- **Solución recomendada:** usar `color: ColorMath.onColor(accent)` en el `CircularProgressIndicator` (y mantener el fondo con alfa) o un `backgroundColor: Colors.transparent`.

### C-05 — Vista previa de Polaris Studio recorta componentes y no permite scroll

- **Archivo:** `lib/features/studio/presentation/studio_preview.dart`.
- **Símbolo:** `StudioPreview.build`; `_PreviewFrame.build`.
- **Líneas:** L34–35 (`maxWidth` y `aspect` 16/9 Windows, 9/16 Android); L76–105 (`AspectRatio` + `LayoutBuilder` + `_PreviewFrame`); L131–150 (`ClipRRect` + `SingleChildScrollView(physics: const NeverScrollableScrollPhysics())`).
- **Evidencia:** el marco tiene una altura impuesta por `AspectRatio` (en Android 9:16 con ancho útil ~320 dp → ~519 px; en Windows ancho ~480 px → ~270 px) y su contenido se recorta por `ClipRRect`. El `SingleChildScrollView` desactiva el desplazamiento (`NeverScrollableScrollPhysics`), por lo que todo lo que supera la altura del marco es inalcanzable. La composición resuelta por defecto (arte + info + controles + acciones + secundaria, con `padding` y `spacing` por grupo en L157…) supera ampliamente esas alturas.
- **Gravedad:** Media (Alta dentro de Studio: la vista previa no representa el layout completo).
- **Impacto Android/Windows:** ambos. En Android se corta la parte inferior; en Windows, al ser 16:9 ancho y bajo, se cortan los controles de reproducción y los grupos inferiores.
- **Solución recomendada:** permitir scroll en la vista previa o escalar el contenido con `FittedBox`/`Transform.scale` para encajar en el marco; alternativamente mostrar un aviso de «vista parcial» y no recortar sin indicación. Lo ideal es reutilizar el mismo widget de layout con un factor de escala calculado.

### C-06 — Desplegables de Studio no sincronizan cambios de estado externos

- **Archivo:** `lib/features/studio/presentation/studio_screen.dart`; `studio_layout_editor.dart`; `studio_property_controls.dart`.
- **Símbolo:** `_StudioScreenState._buildHeader` (selector de perfil); `_AlignmentSelector`; `_EnumSelector`.
- **Líneas:** `studio_screen.dart` L395–397 (`DropdownButtonFormField<String>(key: ValueKey('studio-profile-select'), initialValue: activeId, …)`); `studio_layout_editor.dart` L358–365 (`key: ValueKey('studio-alignment-$compact-$vertical')`, `initialValue: options.contains(value) ? value : options.first`); `studio_property_controls.dart` L121–126 (`key: ValueKey('studio-enum-…')`, `initialValue: selected`).
- **Evidencia:** se usó `initialValue` con una `Key` estable. `FormFieldState.didUpdateWidget` en el SDK local (`packages/flutter/lib/src/widgets/form.dart`, L796–801) solo actualiza `forceErrorText`; no re-sincroniza `value` desde el nuevo `initialValue`. Después de crear, duplicar o eliminar perfiles, pulsar «Restaurar perfil» o cambiar la alineación/valor desde otro control, el `FormFieldState` conserva el valor anterior. Tras eliminar el perfil activo, el `value` retenido puede no existir entre los `items` (assert en debug; selector vacío o valor obsoleto en release).
- **Gravedad:** Alta (UI muestra un estado falso; riesgo de guardar/editar el perfil equivocado).
- **Impacto Android/Windows:** ambos.
- **Solución recomendada:** no confiar en `initialValue` para valores mutables. Usar `DropdownButton<String>` controlado con `value:` dentro de un contenedor con estilo de formulario, o recrear el `FormField` con una `ValueKey` que incluya el valor actual, o llamar a `key.currentState?.didChange(valor)` cuando cambie el estado externo.

### C-07 — Ventana «Modo teléfono» y mini reproductor de bandeja sin arrastre ni cierre

- **Archivo:** `lib/features/phone/presentation/phone_mode_shell.dart`; `lib/features/player/presentation/tray_mini_player.dart`; `lib/core/services/window_service.dart`; `lib/app/app_shell.dart`.
- **Símbolo:** `PhoneModeShell.build`, `_PhoneTopBar`; `TrayMiniPlayer.build`; `WindowService.initialize` / `_applyMode`.
- **Líneas:** `window_service.dart` L132–133 (`miniSize = Size(430, 152)`, `phoneSize = Size(412, 820)`), L163 (`titleBarStyle: TitleBarStyle.hidden`), L286–300 (`WindowMode.mini`/`phone`: `setResizable(false)` y `setSize(...)`); `phone_mode_shell.dart` L139 (`_PhoneTopBar`), L242–276 (solo `IconButton` «Minimizar a la bandeja» y «Abrir ventana principal»); `app_shell.dart` L314 (`WindowTitleBar` solo dentro del shell normal).
- **Evidencia:** en los modos de ventana mini y teléfono no se usa `WindowTitleBar` ni `DragToMoveArea` (no hay ninguna referencia en `phone_mode_shell.dart` ni en `tray_mini_player.dart`). La ventana es sin marco (`TitleBarStyle.hidden`), no redimensionable y sin zona de arrastre. En modo teléfono solo hay dos iconos: minimizar a bandeja y restaurar normal; no hay botón de cerrar. En el mini de bandeja tampoco hay arrastre.
- **Gravedad:** Media (Windows).
- **Impacto Android/Windows:** solo Windows; el usuario no puede mover la ventana flotante ni cerrarla desde su propia UI (debe restaurar el modo normal o usar la bandeja).
- **Solución recomendada:** envolver la raíz de `PhoneModeShell` y `TrayMiniPlayer` en `DragToMoveArea` (o `GestureDetector` con `startDragging`), añadir un botón de cerrar/ocultar y, si se desea anclar, documentarlo como comportamiento intencional. Alternativamente mostrar `WindowTitleBar` en modo teléfono.

### C-08 — Selector de presets del ecualizador con altura fija de 42 px

- **Archivo:** `lib/features/equalizer/presentation/equalizer_screen.dart`.
- **Símbolo:** `_PresetSelector.build`.
- **Líneas:** L947–949 (`return SizedBox(height: 42, child: ListView.separated(...))`); L957 y L984 (`ChoiceChip`); L977 (`AnimatedScale`).
- **Evidencia:** la altura del `ListView` horizontal es fija (42 px). Los chips M3 tienen objetivo táctil de 48 dp; el área táctil queda recortada a 42 y, con `textScale` alto, la etiqueta del chip supera la altura disponible y el viewport (`Clip.hardEdge` por defecto) la recorta. El `AnimatedScale` del chip seleccionado amplía el contenido dentro de la misma altura fija.
- **Gravedad:** Media (accesibilidad/escalado).
- **Impacto Android/Windows:** ambos; más visible en Android con fuente grande o el 48 dp táctil.
- **Solución recomendada:** eliminar la altura fija y usar un `SingleChildScrollView` horizontal con `Row` y `padding` vertical, o fijar una altura mínima calculada con `MediaQuery.textScalerOf(context)` y el objetivo táctil (`max(48, 32 * factor + 16)`).

### C-09 — Objetivos táctiles por debajo de 48 dp en ecualizador, isla dinámica y bandeja

- **Archivo:** `lib/features/equalizer/presentation/equalizer_screen.dart`; `precision_controls.dart`; `lib/features/dynamic_island/presentation/dynamic_island_overlay.dart`; `lib/features/player/presentation/tray_mini_player.dart`; `lib/features/player/presentation/mini_player_bar.dart`.
- **Símbolo:** `_BandSlider` (botón de quitar banda); `PrecisionStepButton`; `_Action`; `_MiniButton`; `_MiniPlayButton`.
- **Líneas:** `equalizer_screen.dart` L1097–1106 (`InkWell` con `Icon(Icons.close_rounded, size: 11)` sin padding); `precision_controls.dart` L53–118 (`size = 24` por defecto, `width/height: size`, icono `size * 0.62`), llamadas con `size: 22` en L493–502 y L521–530; `dynamic_island_overlay.dart` L705–711 (`Padding(all: 5)` + `Icon(size: 18)` ≈ 28 px); `tray_mini_player.dart` L389–409 (`width: 30, height: 30`); `mini_player_bar.dart` L425–427 (`SizedBox(width: 40, height: 40)`).
- **Evidencia:** todos son objetivos interactivos con dimensiones fijas menores que el mínimo recomendado de 48×48 dp (Material/Android y WCAG 2.5.8). El botón de quitar banda mide ~11 px de icono sin área ampliada; el paso fino ± mide 22–24 px.
- **Gravedad:** Media (accesibilidad).
- **Impacto Android/Windows:** ambos; crítico en Android táctil, molesto con ratón en Windows.
- **Solución recomendada:** ampliar el área interactiva con `IconButton`/`InkWell` + `Padding`/`SizedBox` de 48×48 (o `MaterialTapTargetSize.padded`), o al menos `ConstrainedBox(minWidth: 48, minHeight: 48)` en cada control, manteniendo el icono visual pequeño.

### C-10 — Destinos de navegación engañosos en Inicio

- **Archivo:** `lib/features/home/presentation/home_screen.dart`.
- **Símbolo:** estado vacío (`_EmptyHome`/acción «Añadir música») y `_Greeting` (icono de búsqueda).
- **Líneas:** L51–53 (`onPressed: () => onNavigate(AppSection.online)`, etiqueta «Añadir música»); L132–137 (`tooltip: 'Buscar en la biblioteca'`, `onPressed: () => onNavigate(AppSection.online)`).
- **Evidencia:** ambos controles prometen biblioteca o alta de música local, pero navegan a `AppSection.online` (Música online). El usuario que quiere buscar en su biblioteca o añadir archivos locales termina en la pantalla de fuentes online.
- **Gravedad:** Baja.
- **Impacto Android/Windows:** ambos.
- **Solución recomendada:** navegar a `AppSection.library` (y para «Añadir música» abrir el flujo de carpetas/importación de la biblioteca) o cambiar textos e iconos si el destino buscado es online.

### C-11 — Estados de carga sin retroalimentación visible en Música online y Propiedades

- **Archivo:** `lib/features/online_music/presentation/online_music_screen.dart`; `lib/shared/widgets/track_properties_modal.dart`.
- **Símbolo:** `_SearchField.build`; `OnlineMusicScreen` estado de carga (`statusWidget`/cabecera); `_TrackPropertiesDialogState.build`.
- **Líneas:** `online_music_screen.dart` L488 (`loading && tracks.isEmpty`), L745–760 (el spinner del `suffixIcon` solo aparece si `controller.text.isEmpty`; si hay texto, se muestra el botón de borrar); `track_properties_modal.dart` L130–150 (`FutureBuilder` usa `snapshot.data ?? const _TrackDetails(null, TrackInfo())` y pinta «No disponible»/campos vacíos mientras espera).
- **Evidencia:** al buscar con texto, el spinner del campo nunca se muestra (el `suffixIcon` es el botón de limpiar) y, si ya había resultados, la cabecera sigue mostrando los resultados anteriores sin indicador de nueva carga. En Propiedades, mientras el `Future` no resuelve, la UI muestra «No disponible» y datos vacíos en lugar de un estado de carga o esqueleto; cuando resuelve, los valores aparecen de golpe.
- **Gravedad:** Media (online) / Baja (propiedades).
- **Impacto Android/Windows:** ambos.
- **Solución recomendada:** mostrar un indicador de progreso (lineal bajo la cabecera o `LinearProgressIndicator` en la lista) cuando `state.loading` sea verdadero, independientemente de que el campo tenga texto; en propiedades, distinguir `ConnectionState.waiting` con spinner/esqueleto y reservar «No disponible» solo para cuando el dato falte de verdad.

### C-12 — Tarjeta de dispositivo del ecualizador sin texto flexible

- **Archivo:** `lib/features/equalizer/presentation/equalizer_screen.dart`.
- **Símbolo:** `_DeviceProfileCardState.build`.
- **Líneas:** L885–898 (`Row(children: [Icon(check_circle, size: 14), SizedBox(width: 6), Text('Perfil activo: $deviceName', …)])`).
- **Evidencia:** el `Text` no está dentro de `Expanded`/`Flexible` ni tiene `overflow`/`maxLines`. Con un `deviceName` largo (nombres Bluetooth) o `textScale` alto, la fila supera el ancho de la tarjeta y produce overflow horizontal.
- **Gravedad:** Media/Baja.
- **Impacto Android/Windows:** ambos; más probable con nombres Bluetooth largos y en Android con fuente grande.
- **Solución recomendada:** envolver el `Text` en `Expanded` con `overflow: TextOverflow.ellipsis` y `maxLines: 1` (o 2), o usar `Wrap`.

### C-13 — `PlaylistsDialog` desborda en ventanas bajas

- **Archivo:** `lib/features/library/presentation/playlists_dialog.dart`.
- **Símbolo:** `PlaylistsDialog.build` (rama `data`).
- **Líneas:** L53–93: `Column(mainAxisSize: MainAxisSize.min)` con `ConstrainedBox(maxHeight: 380)` + `ListView(shrinkWrap: true)` (L66–74) y a continuación `SizedBox(height: 12)` + `Wrap` de botones «Nueva»/«Inteligente» (L75–91), sin `Flexible`/`Expanded`.
- **Evidencia:** el `AlertDialog` entrega al contenido una altura máxima acotada dentro de su `Flexible`, pero los hijos no flexibles de la `Column` se miden con altura no acotada en el eje principal: la lista puede ocupar hasta 380 px y el `Wrap` otros ~40 px (+12). Con ~10 listas o más la `Column` huye de la altura disponible en pantallas bajas (Android horizontal, pantalla dividida o ventana Windows cerca de su altura mínima) y produce overflow del diálogo.
- **Gravedad:** Media.
- **Impacto Android/Windows:** ambos; Android horizontal y ventanas bajas en Windows.
- **Solución recomendada:** hacer el `ListView` flexible (`Flexible(child: ListView(shrinkWrap: true, …))`) dentro de la `Column` o envolver todo el contenido del diálogo en un `SingleChildScrollView` con `ConstrainedBox(maxHeight: …)`.

### C-14 — Editor de letras sin scroll y fila de «Marcar tiempo actual» rígida

- **Archivo:** `lib/features/lyrics/presentation/lyrics_editor_dialog.dart`.
- **Símbolo:** `LyricsEditorDialog.build`.
- **Líneas:** L92–95 (`AlertDialog` con `content: SizedBox(width: 620, …)`); L105–117 (`TextField` multilínea `minLines: 8, maxLines: 12`); L118–139 (`Row` con `Expanded(TextField)` + `SizedBox(width: 10)` + `FilledButton.icon('Marcar tiempo actual')`); la `Column` contenedora no tiene scroll.
- **Evidencia:** el `SizedBox(width: 620)` se limita al ancho del diálogo; en un teléfono de 360 dp el contenido interior queda en ~232 px. El botón «Marcar tiempo actual» (icono 18 + etiqueta de ~20 caracteres + padding) no es flexible y consume casi todo el ancho: el `Expanded(TextField)` queda reducido a una franja mínima o la fila desborda con `textScale` alto o en 320 dp. Además la columna completa (descripción + campo de 8–12 líneas + fila) no es desplazable: con `windowSoftInputMode="adjustResize"` y el teclado abierto en Android, la altura disponible del `AlertDialog` se reduce y la `Column` desborda.
- **Gravedad:** Media/Alta (editar letras en el móvil con teclado).
- **Impacto Android/Windows:** Android grave con teclado y en pantallas estrechas; Windows en ventanas bajas o con texto grande.
- **Solución recomendada:** hacer el contenido desplazable (`SingleChildScrollView`), quitar el ancho fijo `620` (usar `ConstrainedBox(maxWidth: 620)`), y en la fila usar un layout que colapse en vertical (`Wrap` o `Column` cuando el ancho sea menor que ~420 dp) o un `FilledButton` solo con icono y tooltip. Aumentar la altura útil del campo dentro del scroll.

### C-15 — Insets laterales ignorados en Android con corte de pantalla/landscape

- **Archivo:** `lib/app/app_shell.dart`; `android/app/src/main/AndroidManifest.xml`.
- **Símbolo:** `AppShell` (`SafeArea`); `AndroidManifest.xml` (`<activity>`).
- **Líneas:** `app_shell.dart` L303–308 (`SafeArea(top: android, bottom: false, left: false, right: false, …)`); `AndroidManifest.xml` L27–44 (sin `android:screenOrientation`, con `windowSoftInputMode="adjustResize"`).
- **Evidencia:** el shell solo aplica el inset superior de Android y deja `left/right` en `false`; las pantallas de Biblioteca, Ajustes, Ecualizador y Studio no añaden `SafeArea` lateral. Como la app permite rotación (no hay bloqueo en el manifest), en horizontal con cámara perforada/notch el contenido puede quedar bajo el recorte lateral del sistema. Música online sí añade su propio `SafeArea`, por lo que la app es inconsistente entre pantallas.
- **Gravedad:** Baja/Media.
- **Impacto Android/Windows:** Android (horizontal con cutout); Windows no aplica.
- **Solución recomendada:** aplicar los insets horizontales en el shell (`left: android, right: android`) o envolver cada pantalla en un `SafeArea` coherente; valorar bloquear orientación si el diseño móvil no soporta horizontal.

### C-16 — Código y documentación de navegación inconsistentes

- **Archivo:** `lib/app/app_shell.dart`; `lib/shared/widgets/liquid_nav_bar.dart`; `lib/app/app_navigation.dart`.
- **Símbolo:** comentario de `AppShell` (L42–43); `LiquidNavBar`; `NavigationOverflowMenu`.
- **Líneas:** `app_shell.dart` L42–43 y L396–397; `app_navigation.dart` L69 (`offset: const Offset(0, -208)`); `liquid_nav_bar.dart` L22+ (sin uso en `lib`; solo test).
- **Evidencia:** la documentación del shell describe una «barra flotante de cuatro secciones» que ya no existe; el widget `LiquidNavBar` y su prueba permanecen sin uso; la navegación real solo existe como `NavigationOverflowMenu` dentro del mini reproductor (y en el reproductor dentro de `_SectionMenu`). Esto mantiene el residuo de 84 px de C-02 y duplica mantenimiento.
- **Gravedad:** Baja (mantenibilidad/coherencia; impacto visual ligado a C-02).
- **Impacto Android/Windows:** ambos.
- **Solución recomendada:** decidir la navegación definitiva, eliminar el código muerto (`LiquidNavBar` y su test) o reintegrarlo, y actualizar comentarios y el cálculo de `navClearanceFor`. Evitar offsets negativos fijos como `-208` (ver H-11).

---

## 4. Hipótesis pendientes de ejecución

> En todos estos casos la causa estructural está confirmada en código; falta medir el render real (fuente, `textScale`, tamaño de ventana) para confirmar el `RenderFlex overflowed` exacto.

### H-01 — Tile de pista online desborda en pantallas de 360–393 dp

- **Archivo:** `lib/features/online_music/presentation/online_music_screen.dart`.
- **Símbolo:** `_OnlineTrackTile.build`; `_SourceBadge.build`.
- **Líneas:** L1315–1425 (`Row` principal: artwork de 52 en L1317, `SizedBox(width: 12)`, `Expanded` L1319, `SizedBox(width: 8)`, duración L1355, `SizedBox(width: 4)`, `IconButton` L1369, `PopupMenuButton` L1387, `_DownloadAction` L1415); L1333–1350 (`Row` del subtítulo con `Flexible` + `SizedBox(8)` + `_SourceBadge(label: track.sourceLabel)` sin `Flexible`); `_SourceBadge` L1583+.
- **Evidencia:** el bloque derecho fijo (3 botones de ~48 dp = 144, artwork 52+12, duración ~24, separadores ~16) ronda los 248 px; en 360 dp, descontando padding de lista y del tile, al `Expanded` le quedan ~50–70 px. El `_SourceBadge` («YouTube Music», icono + texto + padding) necesita ~80–100 px y está en un `Row` sin `Flexible`, por lo que su `Row` de subtítulo desborda horizontalmente. El título queda además reducido a ~50 px.
- **Gravedad:** Alta (música online en la mayoría de Android de 360–393 dp).
- **Impacto Android/Windows:** Android muy probable (360 dp común; 393 dp en Pixel también queda justo); Windows con ventana estrecha o zoom alto.
- **Cómo verificar:** ejecutar/widgt-test con `MediaQuery` de 360×800 y `textScaler: 1.0/1.3`, abrir Música online con resultados de YouTube Music.
- **Solución recomendada:** hacer flexible el subtítulo (`Flexible`/`Expanded` en `_SourceBadge` con `overflow: ellipsis`), reducir acciones visibles en el tile (mover descarga/menú a un solo `PopupMenuButton`), o usar un layout en dos filas para pantallas <420 dp.

### H-02 — Banner de incidencias de fuentes sin botón flexible

- **Archivo:** `lib/features/online_music/presentation/online_music_screen.dart`.
- **Símbolo:** `_SourceIssueBanner.build`.
- **Líneas:** L1121–1136 (`Row` con `Expanded(Text)` + `TextButton('Configurar fuentes')` L1131 + `IconButton` L1132).
- **Evidencia:** `Expanded` absorbe el texto, pero el `TextButton` y el `IconButton` no son flexibles ni se envuelven; con `textScale` ≥ ~1.2 en 360 dp (o 320 dp a escala 1.0) la etiqueta «Configurar fuentes» + icono excede el ancho restante y el `Row` desborda.
- **Gravedad:** Media.
- **Impacto Android/Windows:** ambos, con fuente grande o ventana estrecha.
- **Cómo verificar:** mostrar el banner con `textScale` 1.3 en 360 dp.
- **Solución recomendada:** acortar el texto o convertir el botón en `IconButton` con tooltip / `TextButton` con `Flexible` y `overflow`, o apilar el botón debajo del texto con `Wrap`.

### H-03 — Diálogo de actualización con botones que no caben en 360 dp

- **Archivo:** `lib/features/settings/presentation/update_dialog.dart`.
- **Símbolo:** `_UpdateDialogState.build`.
- **Líneas:** L223–250 (`Row(mainAxisAlignment: MainAxisAlignment.end, children: [TextButton('Más tarde'), SizedBox(width: 8), FilledButton.icon('Descargar e instalar')])`); el contenedor del diálogo usa padding 24 en L102 y siguientes.
- **Evidencia:** con el `Dialog` por defecto (inset 40 px por lado), el ancho interior en 360 dp es ~232 px. «Más tarde» + «Descargar e instalar» con icono suman ~280–300 px a escala 1.0; el `Row` final no tiene `Flexible`/`Wrap`, por lo que desborda en 360 dp y también con `textScale` ≥1.2 en 412 dp. El diálogo aparece automáticamente al iniciar si hay actualización.
- **Gravedad:** Media/Alta.
- **Impacto Android/Windows:** ambos; muy frecuente en Android de 360 dp.
- **Cómo verificar:** widget-test del diálogo en 360×640 con `textScale: 1.0` y `1.3`.
- **Solución recomendada:** usar `OverflowBar`/`Wrap`, botones `Expanded` a ancho completo en pantallas estrechas, o acortar etiquetas.

### H-04 — Cabecera fija de Biblioteca desborda en Android horizontal o ventana baja

- **Archivo:** `lib/features/library/presentation/library_screen.dart`.
- **Símbolo:** `LibraryScreen.build`.
- **Líneas:** L97–308 (`Column` con cabecera no desplazable: búsqueda L99–135, recientes L136–164, `LibraryViewChips` L165–173, barra de herramientas L174–281, progreso/errores L282–307) y `Expanded` de la lista en L308.
- **Evidencia:** la cabecera agrupa búsqueda (~56), recientes (0–2 filas), chips (~40), barra de herramientas (~40) y paddings (~40) en una `Column` fija. En Android horizontal (360 dp de alto, permitido porque el manifest no bloquea orientación) el área útil se reduce además por el inset superior, los 84 px de C-02 y el mini reproductor (~95), dejando ~150–160 px para toda la pantalla; la cabecera necesita ~180–230 px a escala 1.0, por lo que desborda antes de la lista. Con recientes o progreso de escaneo empeora.
- **Gravedad:** Alta en Android horizontal (si se rota la pantalla en Biblioteca).
- **Impacto Android/Windows:** Android horizontal/ventana dividida; Windows en ventanas muy bajas.
- **Cómo verificar:** ejecutar en 720×360 dp con biblioteca con pistas y recientes, o en modo split-screen.
- **Solución recomendada:** convertir la biblioteca en un `CustomScrollView`/`NestedScrollView` con cabecera `SliverToBoxAdapter`, o hacer la cabecera desplazable/colapsable; como mínimo envolver la cabecera en `SingleChildScrollView` o `Flexible` con `ConstrainedBox`.

### H-05 — Rejilla de grupos de Biblioteca con proporción fija 0.82

- **Archivo:** `lib/features/library/presentation/library_views.dart`.
- **Símbolo:** `LibraryGroupsView.build`; `_GroupCard.build`.
- **Líneas:** L123–140 (`SliverGrid`/`GridView` con `maxCrossAxisExtent: (190 * scale).clamp(120.0, 340.0)` y `childAspectRatio: 0.82`); `_GroupCard` L150–210 (carátula `Expanded` + textos con `maxLines: 2` y contador).
- **Evidencia:** la celda tiene altura fija derivada del ancho (`ancho / 0.82`); el contenido de texto no es flexible en altura (la carátula es `Expanded`, los textos ocupan su alto). A `textScale` ≈ 2.0–2.5 (Android accesibilidad) el título de 2 líneas + contador puede superar la altura restante y desbordar la celda. A `textScale` moderado el truncado a 2 líneas es correcto, no un defecto.
- **Gravedad:** Media.
- **Impacto Android/Windows:** ambos con escalado de texto alto.
- **Cómo verificar:** vista de grupos con `textScaler` 2.0 y ancho 360 dp.
- **Solución recomendada:** usar `SliverGridDelegateWithMaxCrossAxisExtent` con `mainAxisExtent` calculado a partir de `textScaler` (altura carátula + líneas reales + contador), o cambiar a `mainAxisSize: min` con carátula de altura fija y texto flexible.

### H-06 — `itemExtent` fijo en la lista alfabética y truncamiento de `TrackTile` con zoom máximo

- **Archivo:** `lib/features/library/presentation/alphabet_index.dart`; `lib/shared/widgets/track_tile.dart`.
- **Símbolo:** `alphabetTileExtent`; `AlphabetizedTrackList`; `TrackTile.build`.
- **Líneas:** `alphabet_index.dart` L101–104 (`extent = max(72, 46 * artworkScale + 26)`, sin `MediaQuery.textScalerOf`), L186–205 (`ListView.builder(itemExtent: extent, …)`); `track_tile.dart` L75–230 (leading con índice + carátula, trailing con duración/favorito/menú).
- **Evidencia:** la altura de fila solo depende de la carátula, no del escalado del texto. `TrackTile` es un `ListTile` de dos líneas; con `textScale` ≥ ~1.6 la altura real del título (posible 2 líneas) + subtítulo puede superar los 72–106 px fijos y solaparse o recortarse. Además, con `artworkScale` 1.75 en 320–360 dp, el `leading` (índice ~28 + carátula 80) y el `trailing` (duración + favorito + menú ≈ 130) dejan al título muy poco ancho (~40–60 px), truncándolo casi por completo.
- **Gravedad:** Media.
- **Impacto Android/Windows:** ambos; más probable en Android táctil con zoom de accesibilidad.
- **Cómo verificar:** lista alfabética con `textScaler` 1.5–2.0 y `artworkScale` máximo en 360 dp.
- **Solución recomendada:** calcular `extent` con `MediaQuery.textScalerOf(context).scale(14)` o dejar de usar `itemExtent` y saltar por `ScrollablePositionedList`/`ensureVisible`; limitar el número de acciones del `trailing` en pantallas estrechas o moverlas al menú.

### H-07 — Cabecera de `_SourceCard` en Configurar fuentes

- **Archivo:** `lib/features/online_music/presentation/source_settings_dialog.dart`.
- **Símbolo:** `_SourceCard.build`.
- **Líneas:** L289–306 (`Row` con punto de estado 8 + `SizedBox(8)` + `Text(provider.id.label)` + `SizedBox(8)` + `Text(SourceStatusUi.shortLabel(status))`).
- **Evidencia:** el ancho interior del diálogo en 360 dp ronda 208 px. «YouTube Music» + «Sin configurar» ya ocupan ~185 px a escala 1.0; con `textScale` 1.2–1.3 o en 320 dp la fila desborda (ningún `Text` es flexible).
- **Gravedad:** Media.
- **Impacto Android/Windows:** ambos.
- **Cómo verificar:** diálogo de fuentes en 360 dp con `textScaler` 1.3.
- **Solución recomendada:** envolver la etiqueta en `Expanded` con `ellipsis` y la etiqueta corta en `Flexible`, o usar `Wrap`.

### H-08 — Fila de carátula del modal de propiedades

- **Archivo:** `lib/shared/widgets/track_properties_modal.dart`.
- **Símbolo:** `_ArtworkRow.build`.
- **Líneas:** L879–936: `Row` con icono 14 + `SizedBox(8)` + etiqueta `SizedBox(width: 104)` + `Expanded` (detalle) + `TextButton.icon('Inspeccionar')` (L930).
- **Evidencia:** ancho interior del diálogo ~280 px en 360 dp (y ~240 en 320 dp). Fijos: icono 14 + 8 + 104 + botón «Inspeccionar» (~110–130) ≈ 240–260 px. En 320 dp el detalle queda casi sin espacio y la fila puede desbordar; en 360 dp desborda a partir de `textScale` ≈ 1.8–2.0. El detalle de la ruta queda aplastado (truncado o inútil) incluso antes.
- **Gravedad:** Media/Baja.
- **Impacto Android/Windows:** ambos; 320 dp y texto grande.
- **Cómo verificar:** abrir propiedades de pista en 320×640 con `textScaler` 1.0 y 2.0.
- **Solución recomendada:** quitar el ancho fijo 104 (usar `Expanded` proporcional o `Wrap`), convertir «Inspeccionar» en `IconButton` con tooltip, o apilar el botón debajo de la ruta.

### H-09 — AppBar de Studio y fila `SegmentedButton` en pantallas estrechas

- **Archivo:** `lib/features/studio/presentation/studio_screen.dart`.
- **Símbolo:** `StudioScreen` (acciones del `AppBar`) y `_buildEditor`.
- **Líneas:** L294–322 (`actions`: «Sin guardar» L304, `TextButton('Cancelar')` L310, `FilledButton.icon('Guardar')` L316); L453–476 (`Row` con `Expanded(Text)` + `SegmentedButton<bool>` «Componentes»/«Layout» L463–474).
- **Evidencia:** en 360 dp con cambios sin guardar, las acciones del `AppBar` (texto + 2 botones + `leading` de 56) consumen casi todo el ancho y dejan el título sin espacio o desbordan con `textScale` ≥1.5; en 320 dp el título queda directamente fuera. En el editor, los dos segmentos con etiqueta e icono suman ~230 px a escala 1.0; el `Row` no envuelve el `SegmentedButton`, por lo que con `textScale` ≥1.4–1.5 en 360 dp desborda o comprime el texto izquierdo a una columna ilegible.
- **Gravedad:** Media.
- **Impacto Android/Windows:** ambos; Android 320–360 dp y texto grande.
- **Cómo verificar:** Studio con cambios pendientes en 360 dp y `textScaler` 1.5.
- **Solución recomendada:** en el `AppBar` mover «Guardar»/«Cancelar» a iconos con tooltip o a la parte inferior en pantallas estrechas; en `_buildEditor` usar `Wrap` o `LayoutBuilder` que apile el `SegmentedButton` bajo el texto cuando el ancho sea insuficiente.

### H-10 — Ventana mini fija 430×152 con columna sin scroll

- **Archivo:** `lib/features/player/presentation/tray_mini_player.dart`; `lib/core/services/window_service.dart`.
- **Símbolo:** `_TrayBody.build`; `WindowService.miniSize` / `_applyMode(WindowMode.mini)`.
- **Líneas:** `window_service.dart` L132 (`miniSize = Size(430, 152)`), L286–290 (modo mini: `setResizable(false)`, `setSize(miniSize)`); `tray_mini_player.dart` L228–271 (`Padding` + `Column` con títulos, `_TrayTransport` de 38 px, `_TrayVolume` con `Slider` de ~48 px; sin `SingleChildScrollView`).
- **Evidencia:** con padding vertical de 18 px quedan ~122 px útiles para títulos (~31 px a escala 1.0) + transporte (38) + separadores (2) + slider (48) ≈ 119 px. Con el escalado de texto de Windows al 125 % o superior (o fuentes del sistema mayores), la suma supera el alto fijo y, al ser una ventana no redimensionable y sin scroll, la `Column` desborda.
- **Gravedad:** Media (Windows).
- **Impacto Android/Windows:** solo Windows; afecta al mini reproductor acoplado a la bandeja.
- **Cómo verificar:** Windows con escala de texto 125 %/150 %, activar modo mini de bandeja.
- **Solución recomendada:** calcular el tamaño de la ventana mini a partir del `textScaler` (o permitir redimensionar) y envolver el cuerpo en `SingleChildScrollView`/`FittedBox`; reducir el slider o el padding vertical si es necesario.

### H-11 — Popups con desplazamiento negativo fijo

- **Archivo:** `lib/app/app_navigation.dart`; `lib/features/player/presentation/now_playing_screen.dart`.
- **Símbolo:** `NavigationOverflowMenu.build`; `PlayerScreen` (`_ABLoopButton`/menú de secciones).
- **Líneas:** `app_navigation.dart` L69 (`offset: const Offset(0, -208)`); `now_playing_screen.dart` L2706 (`offset: Offset(0, -(itemCount * kMinInteractiveDimension + 24))`).
- **Evidencia:** el menú se coloca asumiendo una altura fija de la barra/botón y un número de ítems. Si el `textScale` aumenta la altura de los `PopupMenuItem`, cambia la altura del mini reproductor o el botón se desplaza (por C-02/C-03/H-10), el menú puede quedar desalineado respecto al botón. `PopupMenuButton` reajusta su posición para no salir de pantalla, por lo que el efecto esperado es desalineación/desplazamiento, no necesariamente overflow.
- **Gravedad:** Baja (hipótesis de posicionamiento).
- **Impacto Android/Windows:** ambos.
- **Cómo verificar:** abrir el menú de navegación del mini y el menú A–B con `textScale` 1.5 y barra de distintos altos.
- **Solución recomendada:** dejar que `PopupMenuButton` calcule la posición (`position: PopupMenuPosition.over`/`under` según el ancla) o usar `PopupMenuPosition.over` sin offset negativo fijo; para el menú A–B, anclar con `RelativeRect` calculado a partir del `RenderBox` del botón.

---

## 5. Mejoras estéticas, no defectos

- **E-01 — Tamaños fijos de `_DuplicatesDialog`:** `library_screen.dart` L629–700 fija `SizedBox(width: 560, height: 420)`. Funciona (el contenido se ajusta a las constraints del `AlertDialog`), pero en ventanas pequeñas el diálogo se ve desproporcionado; adaptarlo con `ConstrainedBox` proporcional es mejora de robustez, no defecto confirmado.
- **E-02 — Contraste de textos atenuados:** múltiples estados usan `context.inkAlpha(0.54)` o `0.58` sobre paneles y fondos variables (p. ej. `equalizer_screen.dart` L941, `playlists_dialog.dart` L61, `studio_preview.dart` L45). Conviene validar el contraste real por tema, pero no se confirma incumplimiento sin medirlo.
- **E-03 — Microanimaciones y sombras:** el mini reproductor mezcla `PolarisSurface`, `BackdropFilter` y fondos dinámicos; armonizar radios/sombras entre mini bar, isla dinámica y barra de título es afinamiento visual.
- **E-04 — Jerarquía tipográfica:** etiquetas en mayúsculas y espaciados de `SectionHeader` (p. ej. en Studio y Ajustes) son coherentes; homogeneizar el tamaño de metadatos entre propiedades y ecualizador es estética.

---

## 6. Cobertura por área

| Área | Revisado | Hallazgos propios |
|---|---|---|
| **Now Playing** (`now_playing_screen.dart`, `expanded_lyrics_view.dart`, `lyrics_panel.dart`) | Top bar, escena/arte, letras expandidas, controles, volumen, cola (`_QueueSheet`), «Más del artista», A–B, menús de pista, `_StudioLayout` | Sin overflow estructural propio adicional; comparte C-02 (hueco), C-04 (mini), H-11 (offset de popup). La altura fija de 48 del `_PlayerTopBar` y el arte adaptable usan `LayoutBuilder` correctamente. |
| **Biblioteca** (`library_screen.dart`, `library_views.dart`, `library_layout.dart`, `alphabet_index.dart`, `track_tile.dart`, `playlist_detail_screen.dart`, `playlists_dialog.dart`) | Cabecera, vistas, letras, rail, tiles, duplicados, carpetas, detalle de lista, diálogos de lista | C-03, C-13, H-04, H-05, H-06 |
| **Mini reproductor** (`mini_player_bar.dart`, `tray_mini_player.dart`, `animated_favorite_button.dart`) | Botón play, barra de progreso, título, navegación, cola, favorito, ventana mini | C-04, C-07 (mini), C-09, H-10 |
| **Música online** (`online_music_screen.dart`, `source_settings_dialog.dart`, `source_status_ui.dart`) | Búsqueda, filtros, cabecera de resultados, tiles, descargas, banner de incidencias, estados vacío/error/carga, fuentes | C-11, H-01, H-02, H-07 |
| **Ecualizador** (`equalizer_screen.dart`, `parametric_eq_view.dart`, `precision_controls.dart`, `subharmonic_control.dart`) | Presets, gráfico de bandas, controles de precisión, perfiles de dispositivo, sub/bass, gestión de perfiles | C-01 (acceso), C-08, C-09, C-12 |
| **Menús y hojas modales** (`update_dialog.dart`, `lyrics_editor_dialog.dart`, `track_properties_modal.dart`, `color_picker_dialog.dart`, `audio_output_sheet.dart`, `playlist_name_dialog.dart`, `_AddToPlaylistDialog`, `_AddTracksDialog`, `_FoldersDialog`, `_DuplicatesDialog`) | Layout, scroll, anchos fijos, estados de carga | C-11 (propiedades), C-13, C-14, H-03, H-07, H-08. Revisados sin defecto estructural relevante: `AudioOutputSheet`, `ColorPickerDialog`, `_AddToPlaylistDialog`, `_AddTracksDialog`, `_FoldersDialog` (usan scroll o `Flexible`). |
| **Polaris Studio** (`studio_screen.dart`, `studio_preview.dart`, `studio_layout_editor.dart`, `studio_component_editor.dart`, `studio_property_controls.dart`) | Cabecera, perfiles, editor de componentes, layout, alineaciones, vista previa, restauración | C-05, C-06, H-09. Observación añadida: la lista de componentes no tiene scroll propio y puede ser muy larga en vertical; el detalle queda lejos (mejora de UX, no error de layout). |
| **Adaptación Android / Windows** (`app_shell.dart`, `phone_mode_shell.dart`, `window_service.dart`, `window_title_bar.dart`, `AndroidManifest.xml`) | SafeArea, tamaños de ventana, modos mini/teléfono, barra de título, orientación, teclado, insets | C-01, C-02, C-07, C-15, C-16, H-03, H-04, H-10 |

---

## 7. Verificación y limitaciones

- Toda afirmación «Confirmado» se basa en el código del árbol de trabajo indicado y, para C-06, en `packages/flutter/lib/src/widgets/form.dart` L796–801 del SDK local.
- Las cifras de píxeles de H-01…H-10 son estimaciones geométricas para fijar el umbral; no se ejecutó la app, ni `flutter test`, ni `flutter build`, ni `flutter analyze` por la restricción de solo lectura y la ausencia de builds permitidos.
- Los archivos `VISUAL_AUDIT_REVIEW.md` (este informe) y el resto del repositorio no se han modificado salvo la creación de este documento.
