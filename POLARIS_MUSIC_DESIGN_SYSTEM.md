# Polaris Music — Sistema de diseño

> Documento vivo. Última actualización: **2026-12-11**.
> Base: **v1.3.1+20**, commit `6024f72`.
> Fuente de verdad del código: `lib/core/theme/` y `lib/shared/`.
> El README describe tres temas; el catálogo real de la app es más amplio.

## 1. Principios

1. **Un tema no es solo color.** Combina paleta, acabado de superficie, lenguaje
   visual, forma de carátula, progreso, tipografía y movimiento.
2. **Tokens antes que valores locales.** Los widgets leen `context.tokens`; no
   deberían fijar colores, radios o sombras por pantalla.
3. **Legibilidad primero.** Los temas claros y oscuros derivan tinta y bordes del
   panel activo, no de un blanco/negro fijo.
4. **Movimiento configurable.** Cada categoría puede desactivarse sin borrar el
   perfil elegido.
5. **Superficies compactas coherentes.** Isla, mini, modo teléfono y reproductor
   principal comparten tokens, pero pueden personalizarse por separado.

## 2. Modelo de tema

`AppThemeConfig` es inmutable y serializable. Se persiste como JSON en
`settings` y sobrevive al reinicio.

| Campo | Valores / función |
|---|---|
| `preset` | 12 valores de `AppThemePreset`, incluido `custom` |
| `paletteMode` | `dynamicArtwork` o `fixedPreset` |
| `cardStyle` | `glassmorphic`, `neumorphic`, `flatMinimal` |
| `finish` | `glass`, `liquid`, `matte` |
| `designLanguage` | 11 lenguajes visuales |
| `artworkShape` | cuadrada, circular, vinilo, vinilo wave, tarjeta 3D |
| `progressBarType` | lineal, onda, circular |
| `brightness` | claro u oscuro |
| Colores | acento, secundario, fondo, superficie, degradado, progreso, volumen, karaoke, borde, sombra, relieve |
| Glass | opacidad y blur |
| RGB | tono, saturación, brillo y flujo cromático |
| Tipografía | configuración global y por superficie |

### Presets

`AppThemePreset` tiene 12 valores:

`dark`, `light`, `rgbDynamic`, `polarisVioletGlass`, `bronzeVinyl`,
`vinylWave`, `cyberNeon`, `nordicFrost`, `emeraldStudio`, `crimsonVelvet`,
`monolithMinimal`, `custom`.

Dos listas distintas:

| Lista | Contenido | Uso |
|---|---|---|
| `builtInPresets` | Violet Glass, Monolith Minimal, Bronze Vinyl | Accesos rápidos de tres temas |
| `catalog` | Dark, Light, RGB Dinámico, Violet Glass, Bronze Vinyl, Vinyl Wave, Cyber Neon, Nordic Frost, Emerald Studio, Crimson Velvet | Galería de Personalización |

> **Incoherencia registrada:** `monolithMinimal` está en `builtInPresets` pero no
> en `catalog`. Verificar si la galería debe mostrarlo o si es una decisión
> heredada.

### Lenguajes visuales

`DesignLanguage` define geometría, radios, bordes, relieve, tipografía técnica,
resaltado de letras y rejilla del ecualizador:

| Lenguaje | Rasgo principal |
|---|---|
| `violetGlass` | Cristal amplio, bordes luminosos y curvas suaves |
| `monolith` | Geometría casi cuadrada, sin bordes, tipografía técnica |
| `bronzeNeumorphic` | Relieve 3D, carátula circular y sombras envolventes |
| `vinylWave` | Vinilo asomante, onda continua y superficies líquidas |
| `cyberNeon` | Cantos vivos, rejilla técnica y acentos segmentados |
| `nordicFrost` | Papel frío, filetes finos y paneles ligeros |
| `rgbSpectrum` | Tarjeta 3D, flujo cromático y curva orgánica |
| `emeraldStudio` | Superficies planas, rejilla de estudio y etiquetas compactas |
| `crimsonVelvet` | Radios generosos, brillo ámbar y anillo envolvente |
| `lightEditorial` | Papel, reglas finas y letras con subrayado |
| `darkFlat` | Carbón sin relieve, separadores finos y barras delgadas |

Los tests exigen que los 10 presets del catálogo tengan lenguajes distintos y
que cada lenguaje cambie geometría, letras y ecualizador.

### Acabados y estilos

| `SurfaceFinish` | Efecto | `cardStyle` derivado |
|---|---|---|
| `glass` | Vidrio translúcido, borde fino, blur optimizado | `glassmorphic` |
| `liquid` | Gradientes orgánicos y superficies envolventes | `glassmorphic` |
| `matte` | Sólido, alto contraste, sin blur | `flatMinimal` |

`CardStyle` sigue siendo la capa de bajo nivel que consumen los widgets.
`neumorphic` se conserva como estilo explícito de relieve.

## 3. Tokens

`PolarisTokens` es un `ThemeExtension`. Campos principales:

- Identidad: `accent`, `secondary`, `brightness`, `paletteMode`.
- Superficie: `background`, `surface`, `backdrop`, `surfaceOpacity`,
  `borderColor`, `shadowColor`, `shadowOpacity`.
- Cristal: `glassEnabled`, `glassOpacity`, `glassBlur`.
- Forma: `panelRadius`, `artworkRadius`, `islandRadius`.
- Medios: `progressColor`, `volumeColor`, `karaokeColor`.
- Relieve: `neumorphicLight`, `neumorphicDark`.
- Composición: `finish`, `designLanguage`, `cardStyle`, `artworkShape`,
  `progressBarType`, `typography`.
- Derivados: `panelColor`, `panelBorder`, `panelShadows`, `panelDecoration`,
  `foreground`, `muted`.

`panelDecoration` centraliza radio, borde y sombras. Cambiar el estilo de
tarjeta afecta a reproductor, cola, ajustes, biblioteca, ecualizador,
estadísticas, isla y mini reproductor.

## 4. Tipografía

`TypographyConfig`:

| Parámetro | Rango / valor |
|---|---|
| Familia | Polaris Sans, Polaris Display, sistema o fuente importada |
| Escala | 0.80–1.40 |
| Peso de titulares | 100–900, por defecto 700 |
| Peso de metadatos | 100–900, por defecto 500 |
| Peso de letras | 100–900, por defecto 600 |

- `FontService` importa fuentes y registra familias personalizadas.
- Si una fuente importada desaparece, se cae a Polaris Sans.
- La escala y los pesos se validan al leer JSON; valores fuera de rango se
  normalizan.
- La tipografía puede heredarse o sobrescribirse por superficie compacta.

## 5. Movimiento

`MotionConfig`:

| Perfil | Velocidad | Transiciones | Ambiente | Gestos | Isla |
|---|---:|---|---|---|---|
| Bajo | 1.35 | Sí | No | Sí | Sí |
| Medio (por defecto) | 1.0 | Sí | Sí | Sí | Sí |
| Alto | 0.82 | Sí | Sí | Sí | Sí |
| Mínimo (legado) | 0.6 | No | No | No | No |

- `speed` mayor acorta las duraciones; se limita a 0.4–1.6 al leer JSON.
- Categorías: `transitions`, `ambient`, `gestures`, `island`.
- Una categoría desactivada devuelve `Duration.zero`.
- `pure` (visual) desactiva todo el movimiento sin borrar el perfil. Es
  independiente del modo puro del ecualizador.
- La UI actual ofrece **Bajo / Medio / Alto**; `fluid`, `balanced` y `minimal`
  se conservan por compatibilidad con JSON.

No se encontró una integración explícita con la preferencia del sistema para
reducir animaciones. El control implementado es el de la app; verificar antes de
afirmar accesibilidad completa.

## 6. Superficies compactas

`CompactSurface` define cuatro ámbitos:

| Superficie | Uso | Radio por defecto | Blur | Opacidad |
|---|---|---:|---:|---:|
| `island` | Cápsula flotante de Windows | 38 | 16 | 0.94 |
| `mini` | Barra compacta y bandeja | 18 | 14 | 0.92 |
| `phone` | Panel vertical acoplado | 26 | 16 | 0.92 |
| `player` | Pantalla de reproducción | 30 | 20 | 0.94 |

`CompactThemeScope` resuelve los tokens locales contra el tema global. Los
colores nulos heredan; los definidos sobrescriben solo esa superficie.

Opciones específicas:

- `autoHide` y `autoHideSeconds` para la isla.
- `islandPeekEdge` (`top`, `left`, `right`, `bottom`).
- `artworkShape` propia.
- `fontFamilyId` y `fontScale` propios.
- `glow`, `cornerRadius`, `opacity`, `blur`.

## 7. Componentes y patrones

| Patrón | Implementación |
|---|---|
| Superficie | `PolarisSurface` con tokens (`panelColor`, borde, sombra) |
| Carátula | `TrackArtwork` con forma, radio y resplandor del tema |
| Progreso | `AudioProgressBar` con variantes lineal, onda y anillo |
| Navegación | Barra inferior/rail con cuatro secciones y menú de desbordamiento |
| Estados vacíos | `EmptyState` con acción y mensaje contextual |
| Cola y letras | Paneles con `panelOverlay`, tipografía y resaltado de letras |
| Isla / mini | Superficies compactas con tokens propios |
| Propiedades | Modal con carátula ampliable y datos técnicos |
| Ajustes | Secciones con `PolarisSurface` y controles del tema |

Secciones del shell: **Reproductor**, **Biblioteca**, **Online**, **Ajustes**.
El reproductor principal se envuelve en `CompactThemeScope(player)`.

## 8. Rendimiento visual

- La caché de imágenes está limitada a 500 entradas / 48 MiB.
- `matte` evita blur y transparencias; es la referencia de menor coste GPU.
- `glass` y `liquid` usan desenfoque; la isla y el mini tienen blur y opacidad
  configurables.
- No hay medición formal de frames o memoria por tema. Cualquier afirmación de
  rendimiento debe medirse.

## 9. Reglas para añadir o cambiar un tema

1. Añadir el preset a `AppThemePreset`.
2. Asignar un `DesignLanguage` distinto o justificar la reutilización.
3. Definir paleta, acabado, radios, bordes y sombras en `AppThemeConfig`.
4. Mantener `toJson`/`fromJson` y valores de respaldo seguros.
5. Añadir o actualizar pruebas en `theme_config_test.dart`.
6. Verificar legibilidad en superficies claras y oscuras.
7. No hardcodear colores en widgets: usar tokens.
8. Documentar si el preset entra en `builtInPresets`, `catalog` o ambos.

## 10. Límites y dudas

- El README dice “tres temas base”; la galería real tiene 10 y el enum 12.
- `monolithMinimal` no aparece en `catalog` pese a ser acceso rápido.
- No se ha auditado el contraste de los 10 temas con una herramienta formal.
- No se ha verificado la preferencia de “reducir movimiento” del sistema.
- La importación de fuentes depende del archivo y de la plataforma; una fuente
  ausente cae a Polaris Sans.
- El blur puede ser costoso en equipos modestos; no hay presupuesto de frame
  documentado.
