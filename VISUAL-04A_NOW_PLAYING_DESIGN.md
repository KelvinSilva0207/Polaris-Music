# POLARIS MUSIC — VISUAL-04A
## Rediseño de Now Playing: propuesta de composición

Fecha: 2026-12-28  
Fase: diseño e investigación focalizada. No se modificó código de producción ni pruebas.  
Método: lectura directa de `now_playing_screen.dart`, `studio_preview.dart`, `studio_screen.dart`, resolver de Studio, tokens visuales y `test/now_playing_layout_test.dart`, más los informes `VISUAL-03C_COMPARATIVE_AUDIT.md` y `VISUAL_AUDIT_REVIEW.md`. No se ejecutó la app en dispositivo ni en ventana real.

**Leyenda de evidencia**
- **[C]** Confirmado en código (archivo, símbolo y comportamiento observables en el árbol actual).
- **[H]** Hipótesis que requiere ver la aplicación ejecutándose (contraste real, métricas de fuente, rendimiento percibido, sensación táctil).

---

## 0. Estado Git verificado

- Rama: `main`
- HEAD: `f4e59d9`
- Últimos commits: `f4e59d9`, `b79b832`, `6024f72`, `1593138`, `5b99b30`.
- Archivos modificados (`M`) al iniciar esta fase:
  - `lib/app/app_shell.dart`
  - `lib/features/library/presentation/library_layout.dart`
  - `lib/features/settings/presentation/settings_screen.dart`
  - `lib/features/stats_sync/presentation/stats_screen.dart`
  - `lib/features/studio/presentation/studio_preview.dart`
  - `lib/features/studio/presentation/studio_screen.dart`
  - `test/now_playing_layout_test.dart`
- Archivos sin seguimiento (`??`) al iniciar esta fase: `VISUAL-03C_COMPARATIVE_AUDIT.md`, `VISUAL_AUDIT_REVIEW.md`, `_temp_start.dart`, `lib/core/studio/_tmp_head.dart`, `test/player_controller_test.dart`, `test/studio_preview_fidelity_test.dart`, `test/studio_preview_geometry_test.dart`, `test/support/fake_platform_player.dart`, `test/visual_02b_navigation_layout_test.dart`, `test/visual_03a_studio_dropdowns_test.dart`, `update_service_original.dart`.
- Estado al terminar esta fase: igual, más `?? VISUAL-04A_NOW_PLAYING_DESIGN.md` (este informe).
- No se hizo commit, push, tag, reset, clean ni stash. No se introdujeron dependencias.

**Observación de árbol [C]:** en el árbol actual, `studio_preview.dart` contiene la rama clásica/personalizada (`hasLayoutOverrides`) descrita en VISUAL-03D. No hay archivos de las fases VISUAL-03E–03I en el repositorio. Si esas fases ya se aplicaron en otro árbol, este informe se apoya solo en el estado presente.

---

## 1. Diagnóstico visual actual (basado en código)

### 1.1 Estructura de la pantalla [C]

`NowPlayingScreen` (`lib/features/player/presentation/now_playing_screen.dart`) se monta dentro de `CompactThemeScope(surface: CompactSurface.player)` (`app_shell.dart`). En Windows hay `WindowTitleBar` de 38 px y en Android `SafeArea(top: true)` con el inset inferior del sistema.

Capas actuales, de atrás hacia delante:

1. `_DynamicBackdrop`: degradado `topLeft→bottomRight` derivado del acento de la carátula y del fondo del tema, dos halos radiales (`_Glow`), una onda inferior (`_SoftWave`) y una viñeta radial para contraste. Duración controlada por movimiento reducido.
2. Columna exterior: `_PlayerTopBar` (alto 58 = padding 10 + 48) + `Expanded`.
3. Sin letras: `Center` → `SingleChildScrollView` con padding horizontal 16/20/36 y vertical 8/12/20 → `ConstrainedBox(maxWidth: 560 o 720)`.
4. Rama de contenido:
   - **Clásica** (`!studio.hasLayoutOverrides`): `Column` centrada con `stage` → `_TrackInfo` → `_LyricsPeek` opcional → `_PlayerColumn` → `_MoreFromArtist`.
   - **Personalizada** (`studio.hasLayoutOverrides`): `_StudioLayout`, que arma los slots por componente y los coloca en los grupos resueltos por `NowPlayingLayoutResolver`.
5. Con letras: `Column` con `stage` (`flex: 3`, que contiene `ExpandedLyricsView`) y el `controls` con `flex: 2` en scroll. Las letras sustituyen a la carátula en su hueco; no son un overlay.

### 1.2 Medidas de la composición clásica [C]

`_PlayerLayout.fromConstraints`:

- `narrow = width < 380`, `short = height < 640`, `wide = width >= 900`, `compact = narrow || short`.
- `contentWidth = min(wide ? 720 : 560, ancho − 2·padding)`.
- Carátula: `min(width·0.58, heightBudget)` con tope 180–420 y luego `min(..., contentWidth − 8)`. El presupuesto de altura reserva espacio a información y controles.
- Gaps: `stageGap` 12/18/24, `infoGap` 4/6/10, `lyricsGap` 10/14/18 según compacto/normal/ancho.
- Tipografía `_PlayerType`: título `titleLarge` (estrecho), `headlineSmall` (normal), `headlineMedium` (ancho); el resto de roles parte del `TextTheme` del tema activo.

### 1.3 Controles y panel [C]

- `_GlassControlSurface` envuelve progreso, transporte y fila inferior: radio `CompactStyleConfig.player.cornerRadius` (30 por defecto, tope 16–36), blur hasta 24, borde y sombra del tema, y `BackdropFilter` si el tema no es mate ni plano. Padding 10 compacto / 14 normal.
- `_ProgressSection` → `_CleanProgress`: riel de 5 px en un área de 24, pulgar 10→12 en hover/arrastre, degradado acento→tinta 22 %, tiempos con `Formatters.duration` (`00:12`, `--:--`) y estado de buffering.
- `_TransportControls`: `Row` `spaceEvenly` con aleatorio, anterior, play/pausa, siguiente y repetir. Diámetro de play dinámico sin overrides: `min(68, max(44, ancho_interior − 48·4 − 14))`.
- `_PlayerBottomRow`: `Row` `spaceBetween` con cola a la izquierda y favorito a la derecha, alto 40.
- `_MoreFromArtist`: cierre `TextButton.icon` centrado, debajo del panel. Abre `_MoreFromArtistSheet`, que contiene pistas del mismo artista, herramientas (`_PlayerTools`: velocidad, A-B, sueño) y el **volumen real**. El volumen no se muestra en la pantalla principal sin overrides.
- `_PlayerTopBar`: volver a la izquierda, álbum en el centro (ancho máximo 220 y acotado por los botones), propiedades y `⋮` a la derecha.

### 1.4 Qué funciona y conviene conservar [C]

- El lienzo oscuro derivado de la portada da identidad local-first y contraste estable; la viñeta está pensada para portadas claras.
- La carátula ya es el elemento de mayor peso y reserva altura para los controles.
- La superficie glass del panel de controles tiene parámetros del usuario y respeta temas mate/planos.
- El paralelismo clásico/personalizado está resuelto con `hasLayoutOverrides` y el resolver; los 16 componentes tienen IDs estables.
- El volumen y las herramientas viven en una hoja, lo que mantiene la pantalla principal limpia.
- Letras reemplazan la carátula sin recuadro y conservan los controles.

### 1.5 Limitaciones visuales observadas [C]

1. **Una sola columna en todos los tamaños.** En escritorio ancho, la composición sigue siendo la misma columna móvil; solo cambia el ancho máximo (720) y la tipografía. La ventana horizontal no se aprovecha.
2. **Jerarquía plana en la zona de información.** Título, artista, metadato técnico, insignia de origen y acceso a letras se apilan con gaps de 4–10 px, todos centrados. Con carátula grande, el bloque empuja los controles hacia abajo y obliga a scroll en ventanas bajas.
3. **Tres acciones compiten en la misma zona inferior:** fila cola/favorito, cierre «Más del artista» y, dentro de la hoja, volumen/herramientas. En pantallas altas funciona; en ventanas bajas de Windows el cierre puede quedar fuera del primer viewport.
4. **Densidad de la cabecera:** 58 px fijos para álbum + tres iconos. En Android 320 consume altura útil y duplica información que también está en la carátula/información.
5. **Barra superior de Windows:** el título de ventana (38) y la cabecera del reproductor (58) suman 96 px antes del contenido.
6. **Panel de controles como bloque único:** progreso, transporte y acciones comparten una tarjeta; en escritorio ancho la tarjeta se estira hasta 720 px aunque el transporte tenga aire de sobra.
7. **El preview y el real difieren en tokens y tamaño de resolución** (ver `VISUAL-03C_COMPARATIVE_AUDIT.md`): el preview no lee `CompactThemeScope` ni `CompactStyleConfig` completo y resuelve con un tamaño fijo. Cualquier rediseño debe actualizar ambos o aceptar diferencias.
8. **Estados no representados en Studio:** favorito activo, aleatorio activo, `repeat_one`, buffering, volumen mute, cola vacía. [H] El usuario podría configurar con muestras que no reflejan el estado real.

### 1.6 Restricciones que impone la personalización [C]

- Componentes esenciales que no se pueden ocultar: carátula, título, artista, progreso, play/pausa, anterior y siguiente (`NowPlayingComponentId.essentials`).
- Opcionales: metadatos, insignia, letras (peek), aleatorio, repetir, cola, favorito, volumen e información secundaria.
- El layout agrupa componentes con eje, alineación, espaciado y orden. Eje horizontal global solo se permite si `!compact && width >= 720 && height >= 480`.
- Si el perfil no tiene overrides de layout, manda la composición clásica; si los tiene, manda `_StudioLayout` (que además permite volumen inline).
- Los perfiles Android y Windows son independientes (`StudioPlatformProfile`).
- El estilo del reproductor (acento, fondo, radio, blur, forma de carátula) se superpone al tema global vía `CompactThemeScope` y `CompactStyleConfig`.
- Tokens disponibles: `PolarisTokens` (acento, superficies, bordes, sombras, acabado, tipografía), `AppThemeConfig` (forma de carátula, tipo de progreso, paleta dinámica) y `CompactStyleConfig.player`.

---

## 2. Propuesta concreta Android

Objetivo: un reproductor de una mano, con la carátula como protagonista, aire entre bloques y controles siempre alcanzables en el tercio inferior. Identidad violeta profundo + carbón + superficies glass moderadas.

### 2.1 Fondo y profundidad

- Mantener `_DynamicBackdrop` como base, pero bajar la saturación del degradado un 10–15 % y subir la viñeta inferior. [H] Ajustar visualmente con portadas reales claras y oscuras.
- Añadir detrás de la carátula un halo elíptico del acento de la portada (blur alto, opacidad 18–22 %) que integre la carátula en el fondo y dé profundidad sin recuadro.
- Sin tarjetas flotantes adicionales: solo el panel de controles conserva glass moderado.

### 2.2 Cabecera

- Reducir el alto útil de la cabecera a 44 px visuales: botón volver (40×40), álbum centrado `labelLarge` con opacidad 0.72 y a la derecha un único botón `⋮`.
- Mover «Propiedades de la pista» dentro del menú `⋮` o a la hoja inferior. [H] Verificar que el test de navegación actual (`Más controles del reproductor`) siga cubriendo el acceso.
- En 320×568, permitir que la cabecera se compacte a 40 px y el álbum desaparezca si no cabe completo.

### 2.3 Carátula y proporciones

- Tamaño objetivo: `min(width × 0.62, altura disponible para carátula)` con rango 168–340 px en teléfono.
- Presupuesto de altura: reservar siempre carátula + información + progreso + transporte + fila inferior sin scroll en alturas ≥ 640 dp; en alturas menores (568) la carátula cede hasta 168 dp antes de permitir scroll.
- Radio: del tema (`config.artworkRadius`, por defecto 32) escalado por `artworkCornerRadiusScale`; marco interior de 4–5 px si el tema lo admite, como ya hace `_SquareArtwork`.
- Profundidad: sombra principal del tema + halo de acento suave (blur 36–44, opacidad 0.22–0.28). Evitar sombras duras.
- Gestos intactos: izquierda/derecha cambia pista, arriba letras, abajo minimiza, anillo de búsqueda en el borde.

### 2.4 Información bajo la carátula

Orden y jerarquía:

1. **Título** — máximo 2 líneas, `headlineSmall`/`titleLarge` según ancho, peso headline, centrado.
2. **Artista** — 1 línea, `titleMedium`, tinta al 100 %, separación 4 px del título.
3. **Línea de metadatos** — una sola fila centrada que combine: metadato técnico (`FLAC · 24-bit · 96 kHz`) + insignia de origen (`Local` / `Descargada` / `Streaming`). Si no hay metadato, solo la insignia. Esto ahorra 10–16 px verticales y ordena la lectura.
4. **Acceso a letras** — pastilla discreta con icono + «Letras», separada 8 px; misma acción que el gesto sobre la carátula.

Todos los elementos siguen siendo componentes de Studio con sus opacidades, escalas, alineaciones y colores. La fila de metadatos + origen se compone con los mismos dos slots; solo cambia su agrupación por defecto.

### 2.5 Progreso

- Riel de 5 px sobre área táctil de 28–32 px; pulgar 10 px (12 en arrastre) con borde acento.
- Tiempos debajo, `02:34` a la izquierda en acento y `04:12` a la derecha al 54 %. `--:--` sin duración. Tabular figures.
- Estado buffering: segmento translúcido del acento sobre el riel, como ahora.
- Apariencia: dentro del panel glass, a ancho completo del panel, con 12–14 px de padding lateral.

### 2.6 Transporte

- Fila única `spaceEvenly`: aleatorio (24) · anterior (34–36) · play/pausa (64–68) · siguiente (34–36) · repetir (24).
- Play: disco degradado acento + halo suave, icono `onColor(accent)` al 56 % del diámetro. Mantener el estado buffering y el deshabilitado.
- En 320 dp: bajar el diámetro base de play a 56 y los laterales a 22/30 para que los cinco controles conserven 44 dp de área táctil sin desbordar.
- Aleatorio/repetir: acento cuando están activos; `repeat_one` en modo una pista.
- No añadir controles nuevos al transporte (velocidad, A-B, sueño siguen en la hoja).

### 2.7 Fila inferior y acciones secundarias

- Fila de 40 px dentro del panel: cola a la izquierda (con contador en tooltip), favorito a la derecha (corazón lleno con acento y animación al activar).
- «Más del artista» deja de ser un botón de texto debajo del panel: pasa a ser un **asa de hoja** centrada sobre el borde inferior del panel o un botón compacto de 32 px. Al tocarla o deslizarla hacia arriba se abre `_MoreFromArtistSheet` con pistas del artista, herramientas y **volumen real**.
- El volumen sigue fuera de la pantalla principal en el modo clásico. En modo personalizado con volumen visible, se muestra inline como hoy.

### 2.8 Distribución vertical y espacios (referencia orientativa)

Para 393×852 (sin insets):

| Bloque | Alto aprox. |
|---|---|
| Cabecera | 44 |
| Carátula | 228–250 |
| Gap carátula→info | 20 |
| Título (1 línea) | 32 |
| Artista | 22 |
| Fila meta + origen | 22 |
| Letras (pastilla) | 36 |
| Gap → panel | 14 |
| Panel (progreso 45 + gap 8 + transporte 76 + gap 4 + fila 40 + paddings 24) | ~197 |
| Asa «Más del artista» | 28 |
| Márgenes verticales | 24 |

Total aproximado: ~670–690 px de 852, con holgura para 2 líneas de título y barras del sistema.

Para 320×568: carátula 168, gaps 12, título 1–2 líneas, sin fila de letras si no cabe (o pastilla de 32), panel compacto (padding 10, play 56). Si el total supera el alto, scroll vertical como hoy.

### 2.9 Letras visibles y ocultas

- **Ocultas:** composición descrita arriba; `_LyricsPeek` como acceso.
- **Visibles:** la carátula se sustituye por `ExpandedLyricsView` en el mismo hueco (`flex: 3`), con su barra discreta (karaoke, opciones, cerrar) y la letra ocupando el resto. Los controles se quedan abajo (`flex: 2` o alto fijo si el texto escala) para no perder transporte ni progreso.
- Mejora propuesta: en pantallas altas (≥ 780), dar a letras `flex: 4` y a controles alto fijo de su contenido; en pantallas bajas, mantener 3:2 con scroll interno de letras.
- El cierre de letras devuelve la carátula con un fundido corto (respetando movimiento reducido). Hoy el cambio es directo; [H] valorar si el fundido aporta sin coste.

### 2.10 Jerarquía y orden visual (de mayor a menor peso)

1. Carátula (color, tamaño, halo).
2. Botón play/pausa (acento y tamaño).
3. Título.
4. Progreso y tiempos.
5. Transporte secundario (anterior/siguiente).
6. Artista.
7. Aleatorio/repetir.
8. Cola/favorito.
9. Metadatos, origen, letras.

---

## 3. Propuesta concreta Windows

Objetivo: composición de escritorio propia, no un móvil estirado. Aprovechar el ancho con dos zonas, mantener la carátula como ancla visual y los controles siempre visibles sin scroll en tamaños normales.

### 3.1 Estructura general

- Mantener `WindowTitleBar` (38) + cabecera del reproductor (44–48) con volver, álbum y `⋮`.
- Fondo: mismo `_DynamicBackdrop`, con el halo de la carátula reforzado hacia la zona izquierda.
- Dos zonas centradas con ancho máximo ~1180 y padding horizontal 36–48:
  - **Zona izquierda (escenario):** carátula grande (320–420) con halo, sombra y, si el usuario lo configura, forma de carátula del tema. Debajo, una línea discreta de estado (formato/pista) o el acceso a letras.
  - **Zona derecha (información + control):** título, artista, fila meta/origen, letras (pastilla), panel glass con progreso + transporte + fila inferior, y asa «Más del artista». Alineación izquierda dentro de la columna derecha; el panel ocupa el ancho de esa columna (máx. ~560) y queda anclado abajo.
- El panel deja de estirarse a 720: en escritorio se separa en «bloque de información» (sin tarjeta) y «bloque de control» (tarjeta glass). Así la carátula manda y los controles pesan menos.

### 3.2 Aprovechamiento horizontal

- El bloque de información puede alinear el título a la izquierda y mostrar artista en la misma línea o debajo con separación corta.
- La fila meta/origen se alinea a la izquierda.
- En anchos ≥ 1100, la zona izquierda ocupa ~42 % y la derecha ~58 %; el panel derecho no supera 560 px para que la mirada no recorra toda la ventana.
- En anchos 860–1100, reducir carátula a 280–320 y padding a 28.
- En ventanas muy anchas (≥ 1440), centrar el conjunto con tope 1180 y usar el aire sobrante para el fondo; no escalar tipografía sin límite.

### 3.3 Ventanas bajas, estrechas y amplias

| Caso | Condición propuesta | Composición |
|---|---|---|
| Amplia | ancho ≥ 1000 y alto ≥ 640 | Dos zonas, carátula 360–420, panel derecho anclado abajo, sin scroll |
| Media | ancho ≥ 860 y alto ≥ 560 | Dos zonas, carátula 300–340, gaps reducidos |
| Ancha y baja | ancho ≥ 900 y alto < 560 | Dos zonas compactas: carátula 220–260, transporte más pequeño (play 52–56), panel derecho sin letras peek; scroll solo si el contenido no cabe |
| Estrecha | ancho < 860 | Una columna centrada (herencia de Android: carátula, info, panel), ancho máximo 560, sin intentar dos zonas |
| Muy baja (p. ej. 800×420 con title bar) | alto útil < 380 | Columna compacta con carátula limitada a 140–170 y panel compacto; scroll vertical permitido |

Umbrales a validar con la app ejecutándose [H], porque el alto real descuenta title bar, cabecera y, en Android, barras del sistema.

### 3.4 Letras en Windows

- Propuesta principal: al activar letras, la **zona izquierda** cambia la carátula por las letras (misma semántica que Android: la letra ocupa el escenario) y la derecha conserva título/artista y controles. Ventaja: se puede leer y controlar sin scroll y la carátula no desaparece del contexto visual del fondo.
- Alternativa: si el usuario elige un layout personalizado con el componente de letras dentro de su flujo, `_StudioLayout` decide; la composición clásica de dos zonas solo aplica sin overrides.
- En ventanas estrechas (< 860), letras sustituyen la carátula en la columna como en Android.

### 3.5 Personalización en Windows

- Sin overrides de layout: dos zonas propuestas.
- Con overrides: `_StudioLayout` sigue mandando, con los grupos y ejes del usuario; el escenario de dos zonas no se impone. El usuario avanzado puede reproducir la composición de dos zonas creando grupos horizontales.
- El perfil Windows es independiente del perfil Android.

### 3.6 Continuidad de identidad con Android

- Mismos tokens, mismos colores de progreso/volumen, mismas formas de botón, misma tipografía y mismos componentes de Studio.
- Mismo orden de transporte y mismas reglas de estado (activo/inactivo, `repeat_one`, buffering, favorito).
- Mismo panel glass con radio/blur/opacidad del reproductor.
- La diferencia es de composición (dos zonas vs columna), no de lenguaje visual.

---

## 4. Esquemas textuales de ambas composiciones

### 4.1 Android — columna clásica (sin overrides)

```
┌──────────────────────────────────────────┐
│ ‹            Álbum              ⓘ  ⋮     │  cabecera 44
│                                          │
│           ╭──────────────────╮           │
│           │                  │           │
│           │    CARÁTULA      │  halo     │  ~0.62 ancho
│           │   (radio tema)   │  sombra   │
│           │                  │           │
│           ╰──────────────────╯           │
│                                          │  gap 20
│        Título de la canción              │  1–2 líneas
│             Artista                      │
│      FLAC · 24-bit · 96 kHz  [Local]     │  fila meta+origen
│            ♪ Letras                      │  pastilla
│                                          │  gap 14
│  ┌────────────────────────────────────┐  │
│  │ ─────────●──────────────  02:34 04:12│ │  progreso
│  │      ⤨   ⏮   ▶   ⏭   ⟳            │  │  transporte (play 64–68)
│  │      ☰                        ♥     │  │  cola / favorito
│  └────────────────────────────────────┘  │  panel glass
│                 ˄ Más del artista        │  asa de hoja
└──────────────────────────────────────────┘
```

### 4.2 Android — letras visibles

```
┌──────────────────────────────────────────┐
│ ‹            Álbum              ⓘ  ⋮     │
│  ┌────────────────────────────────────┐  │
│  │ ♪  ⋮  ✕             (barra letra)  │  │
│  │                                    │  │
│  │   LETRA / KARAOKE  (flex 3)        │  │
│  │   línea activa resaltada           │  │
│  │                                    │  │
│  └────────────────────────────────────┘  │
│  ┌────────────────────────────────────┐  │
│  │ ─────────●──────────────  02:34 04:12│ │
│  │      ⤨   ⏮   ▶   ⏭   ⟳            │  │  controles visibles
│  │      ☰                        ♥     │  │  (flex 2 / alto fijo)
│  └────────────────────────────────────┘  │
└──────────────────────────────────────────┘
```

### 4.3 Windows — dos zonas (sin overrides)

```
┌──────────────────────────────────────────────────────────────────────┐
│  ventana (38)                                                         │
│  ‹                 Álbum                               ⓘ   ⋮          │
│                                                                       │
│   ╭──────────────────────╮      Título de la canción                  │
│   │                      │            Artista                          │
│   │      CARÁTULA        │      FLAC · 24-bit · 96 kHz  [Local]      │
│   │     320–420 + halo   │            ♪ Letras                         │
│   │                      │                                            │
│   ╰──────────────────────╯      ┌────────────────────────────────┐    │
│                                 │ ─────────●────────────  02:34 04:12│   │
│                                 │    ⤨   ⏮   ▶   ⏭   ⟳          │    │
│                                 │    ☰                        ♥   │    │
│                                 └────────────────────────────────┘    │
│                                          ˄ Más del artista             │
└──────────────────────────────────────────────────────────────────────┘
    escenario (~42 %)                    información + control (~58 %)
```

### 4.4 Windows — letras visibles (dos zonas)

```
┌──────────────────────────────────────────────────────────────────────┐
│  ‹                 Álbum                               ⓘ   ⋮          │
│   ┌──────────────────────┐      Título / Artista / meta               │
│   │  LETRA / KARAOKE     │      FLAC · 24-bit · 96 kHz  [Local]       │
│   │  barra discreta      │                                            │
│   │                      │      ┌────────────────────────────────┐    │
│   │                      │      │ ─────────●────────────  02:34 04:12│   │
│   │                      │      │    ⤨   ⏮   ▶   ⏭   ⟳          │    │
│   │                      │      │    ☰                        ♥   │    │
│   └──────────────────────┘      └────────────────────────────────┘    │
└──────────────────────────────────────────────────────────────────────┘
```

### 4.5 Windows — ventana estrecha (< 860)

```
┌──────────────────────────────┐
│ ‹      Álbum          ⓘ  ⋮   │
│        ╭──────────╮          │
│        │ CARÁTULA │          │
│        ╰──────────╯          │
│      Título / Artista        │
│      meta + origen           │
│      ♪ Letras                │
│  ┌────────────────────────┐  │
│  │ progreso               │  │
│  │ ⤨ ⏮ ▶ ⏭ ⟳             │  │
│  │ ☰                  ♥   │  │
│  └────────────────────────┘  │
│        ˄ Más del artista     │
└──────────────────────────────┘
```

---

## 5. Elementos que se conservan y elementos que se rediseñan

### 5.1 Se conservan [C]

- `NowPlayingStudioResolver`, catálogo de 16 componentes y sus límites; IDs estables.
- Ramificación `studio.hasLayoutOverrides`: clásico vs personalizado.
- `_StudioLayout`, `_StudioFlex`, `_StudioGroup` y el motor de layout de Studio.
- `_DynamicBackdrop` como base (con ajuste de intensidad).
- `_CleanProgress` (riel, pulgar, buffering, `Formatters.duration`, semántica slider).
- `_PlayPauseButton` (degrado, halo, buffering, estado deshabilitado).
- `_TransportControls` y el orden aleatorio/anterior/play/siguiente/repetir.
- `_PlayerBottomRow` (cola/favorito) y `_PlayerFavorite` con animación.
- `_LyricsPeek`, `ExpandedLyricsView` y `LyricsPanel`.
- `_MoreFromArtist` como acceso a la hoja; `_MoreFromArtistSheet` con herramientas y volumen real.
- `_ArtworkStage` y sus gestos (swipe, minimizar, anillo de búsqueda).
- `CompactThemeScope(surface: player)` y `CompactStyleConfig.player`.
- Perfiles Android/Windows independientes.
- `_PlayerTopBar` en sus funciones esenciales (volver, álbum, propiedades, `⋮`).

### 5.2 Se rediseña [C]/[H]

- **Composición responsive:** añadir la variante de dos zonas en Windows y una columna más priorizada en Android; separar explícitamente el bloque de información del panel de control en escritorio.
- **Jerarquía vertical Android:** carátula con presupuesto de altura y rango nuevos; gaps más claros; título/artista más juntos; meta + origen en una fila.
- **Cabecera:** reducir altura y duplicidad (álbum + propiedades). [H] validar que no rompa la navegación y accesibilidad.
- **Panel glass:** en Android conservar el panel único; en Windows el panel solo agrupa control, no información.
- **Acceso a letras:** pastilla/acción más discreta y consistente; en Windows vive en la zona derecha.
- **«Más del artista»:** de botón bajo el panel a asa o botón compacto integrado.
- **Volumen:** se mantiene en la hoja en modo clásico; en personalizado sigue inline con sus herramientas.
- **Tamaños de botón en 320 dp:** base de play dinámica más explícita (56) y laterales ajustados.
- **Sombra/halo de carátula:** adaptar al tamaño y al acento sin sombras duras.
- **Tipografía:** reutilizar roles del tema; afinar interletraje y alturas solo por composición.

---

## 6. Archivos que sería necesario modificar en implementación

Solo planificación; nada de esto se tocó en VISUAL-04A.

| Archivo | Cambio previsto |
|---|---|
| `lib/features/player/presentation/now_playing_screen.dart` | Composición Android/Windows, umbrales `_PlayerLayout`, bloque de información, fila meta+origen, asa de la hoja, cabecera, letras por plataforma, reubicación de acceso a letras. Es el archivo principal. |
| `lib/features/studio/presentation/studio_preview.dart` | Sincronizar la rama clásica (y, si aplica, las muestras de estado) con la nueva composición para mantener fidelidad. |
| `test/now_playing_layout_test.dart` | Actualizar expectativas de posición/estructura cuando cambie la composición; añadir casos Windows/Android si se implementan umbrales nuevos. |
| `test/studio_preview_fidelity_test.dart` | Ajustar pruebas de fidelidad clásica/custom a la nueva composición. |
| `test/studio_preview_geometry_test.dart` | Revisar medidas si cambian carátula, panel o cabecera en el preview. |
| `VISUAL-04A_NOW_PLAYING_DESIGN.md` | Este informe; sin cambios en implementación. |

**No se prevé modificar:** `PlayerController`, `AudioEngineService`, DSP, base de datos, migraciones, `update_service.dart`, workflows, `now_playing_studio_resolver.dart` ni el catálogo, salvo que en una fase posterior se decida añadir un componente o propiedad nueva (no es necesario para esta propuesta). Tampoco `studio_screen.dart` salvo que se añada un control de simulación de estado al preview (fuera de alcance).

**Dependencia nueva:** ninguna.

---

## 7. Riesgos de fidelidad y adaptación

1. **Doble rama clásico/custom.** Cualquier cambio visual en la rama clásica debe replicarse en `studio_preview.dart` o declararse como diferencia aceptada. Riesgo alto de nueva desviación como la P0-1 de VISUAL-03C.
2. **Dos plataformas en el mismo archivo.** Añadir una variante Windows dentro de `now_playing_screen.dart` puede volver el widget difícil de mantener. Mitigación: extraer subwidgets privados de composición (`_AndroidComposition`, `_DesktopComposition`) sin tocar contratos ni crear dependencias.
3. **Umbrales responsive.** El alto útil real incluye `WindowTitleBar`, cabecera y barras del sistema; los umbrales calculados aquí son orientativos. [H] Medir con ventanas reales (800×420, 1024×768, 1280×720, 1600×900, 320×568, 360×640, 393×852, 432×960).
4. **Desbordes en 320 dp y escalado de texto.** Títulos largos, metadatos y dos líneas de artista pueden desbordar. Mitigación: `FittedBox` en tiempos, `maxLines` + elipsis, y pruebas con `textScale` 1.3–1.4.
5. **Áreas táctiles.** Botones de 24 px con caja táctil de 44–48; no reducir la caja al reducir el icono. En Windows, hover y foco visibles.
6. **Legibilidad sobre letras reales.** La letra karaoke usa el acento del tema; sobre portadas claras o fondos con glow puede bajar el contraste. [H] Revisar con portadas reales y con los temas claros.
7. **Temas alternativos.** El sistema soporta glass, neumórfico, plano, mate y temas claros. Cualquier sombra/halo nuevo debe derivar de tokens y respetar `isMatte`/`isLight`. Riesgo de romper el contraste en tema claro. [H] Validar.
8. **Personalización.** El rediseño clásico no debe alterar el comportamiento de `_StudioLayout`. Si la fila meta+origen se agrupa por defecto, los slots individuales deben seguir pudiendo separarse en layouts con overrides.
9. **Pruebas existentes.** Las pruebas de `now_playing_layout_test.dart` verifican posiciones relativas y claves (`player-transport`, `player-bottom-row`, `player-controls`, `player-more-from-artist`, tooltips). Conservar esas claves y jerarquía semántica; actualizar solo las expectativas que cambien de forma deliberada.
10. **Rendimiento.** Dos zonas añade poca carga, pero `BackdropFilter` + halos + onda en Android pueden costar en equipos modestos. [H] Medir fluidez con blur alto (24) y varios halos.
11. **Letras y layouts personalizados.** En modo custom, la composición la decide el usuario; la regla «letras sustituyen el escenario» solo aplica a la clásica. Definir claramente esa frontera para no romper perfiles.
12. **Preview con tamaño de diseño fijo.** Si la nueva composición depende de umbrales más finos, el preview con `designSizeFor` (1280×720 / 393×852) puede seguir sin reflejar ventanas bajas. Riesgo de fidelidad conocido; mitigación futura: resolver el preview con el tamaño real en una fase de fidelidad.

---

## 8. Plan breve de implementación por fases

| Fase | Objetivo | Alcance | Criterio de salida |
|---|---|---|---|
| **04B — Extracción y red de seguridad** | Separar la composición clásica en subwidgets privados sin cambiar la apariencia; añadir pruebas de estructura/posiciones base | `now_playing_screen.dart`, pruebas | `flutter analyze` limpio y pruebas actuales verdes sin cambios visuales |
| **04C — Android** | Aplicar nueva jerarquía: cabecera 44, carátula con presupuesto, fila meta+origen, pastilla de letras, asa de hoja, play dinámico en 320 | `now_playing_screen.dart`, `test/now_playing_layout_test.dart` | 320×568, 360×640, 393×852 y texto 1.4 sin desbordes ni scroll innecesario |
| **04D — Windows** | Variante de dos zonas con umbrales amplia/media/ancha-baja/estrecha y letras en escenario | `now_playing_screen.dart`, pruebas | 800×420, 1024×768, 1280×720, 1600×900 sin desbordes; columna clásica bajo 860 |
| **04E — Fidelidad de Studio** | Sincronizar `studio_preview.dart` y sus pruebas con la composición clásica final; decidir si el preview expone estados simulados | `studio_preview.dart`, pruebas de fidelidad/geometría | Pruebas de fidelidad y geometría verdes; diferencias aceptadas documentadas |
| **04F — Validación visual y cierre** | Revisión en dispositivo/ventana real, contraste con portadas y temas, accesibilidad táctil, medición de fluidez | Sin cambios estructurales salvo ajustes | Informe de validación visual con evidencia real |

No se inicia ninguna fase de implementación dentro de VISUAL-04A. Este documento queda para revisión.

---

## 9. Resumen de decisiones propuestas

- **Android:** columna única, carátula protagonista, cabecera más baja, información compacta (meta+origen en una fila), letras como pastilla, panel glass con progreso/transporte/cola+favorito, y acción «Más del artista» integrada como asa.
- **Windows:** dos zonas (escenario a la izquierda con carátula o letras; información y control a la derecha con panel acotado), con degradación a columna bajo 860 px y variante compacta para ventanas bajas.
- **Se conserva** todo el sistema de tokens, resolver, catálogo, ramas clásico/custom, gestos, hoja de herramientas con volumen y perfiles independientes.
- **Se rediseña** la composición responsive, la jerarquía vertical, la cabecera y la ubicación del acceso a letras y a la hoja del artista.
- **Riesgo principal:** mantener paridad entre Now Playing real, Studio Preview y los tests de fidelidad; se cubre con las fases 04E–04F.

---

### Pendiente de comprobar ejecutando la aplicación [H]

- Contraste real de texto y karaoke sobre portadas claras/oscuras y en temas claros.
- Métricas reales de título/artista en 320 dp y con escalado de texto 1.3–1.4.
- Sensación de gestos sobre carátula con la nueva proporción y halo.
- Fluidez de halos + blur en Android de gama media.
- Comportamiento de ventanas Windows muy bajas (800×420) y redimensionado en vivo.
- Que los umbrales propuestos coincidan con el espacio útil real tras barras de sistema y cabeceras.
