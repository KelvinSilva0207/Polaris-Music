import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_navigation.dart';
import '../../../core/models/playback_state.dart';
import '../../../core/models/track.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/studio/now_playing_component_ids.dart';
import '../../../core/studio/now_playing_layout.dart';
import '../../../core/studio/now_playing_studio_resolver.dart';
import '../../../core/providers/compact_style_provider.dart';
import '../../../core/providers/motion_provider.dart';
import '../../../core/providers/theme_provider.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/services/window_service.dart';
import '../../../core/theme/app_theme_config.dart';
import '../../../core/theme/color_math.dart';
import '../../../core/theme/compact_style_config.dart';
import '../../../core/theme/motion_config.dart';
import '../../../core/theme/theme_tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/widgets/audio_progress_bar.dart';
import 'animated_favorite_button.dart';
import '../../../shared/widgets/light_motion.dart';
import '../../../shared/widgets/motion_scope.dart';
import '../../../shared/widgets/polaris_surface.dart';
import '../../../shared/widgets/tactile_icon_button.dart';
import '../../../shared/widgets/track_properties_modal.dart';
import '../../dynamic_island/presentation/island_providers.dart';
import '../../equalizer/presentation/equalizer_providers.dart';
import '../../equalizer/presentation/equalizer_screen.dart';
import '../../lyrics/presentation/expanded_lyrics_view.dart';
import '../domain/player_controller.dart';
import 'artwork_gestures.dart';
import 'audio_output_providers.dart';
import 'audio_output_sheet.dart';
import 'player_providers.dart';

/// Pista de marcador: alimenta solo la composición visual cuando no hay una
/// pista activa. Nunca se envía al motor ni se persiste.
const Track _idleTrack = Track(
  id: 0,
  path: '',
  title: '—',
  artist: '',
  album: '',
  durationMs: 0,
);

/// Métricas exclusivas de la composición de escritorio Windows Ambient Premium.
///
/// Separadas de [_PlayerComposition] y de los valores de Android: deciden
/// por geometría real (ancho y alto) cuándo caben dos zonas sin overflow y
/// calculan tamaños continuos para evitar saltos bruscos al redimensionar.
class _WindowsDesktopMetrics {
  const _WindowsDesktopMetrics({
    required this.twoZone,
    required this.full,
    required this.horizontalPadding,
    required this.verticalPadding,
    required this.innerWidth,
    required this.innerHeight,
    required this.zoneGap,
    required this.leftWidth,
    required this.rightWidth,
    required this.rowWidth,
    required this.artworkSize,
    required this.infoGap,
    required this.lyricsGap,
  });

  /// Dos zonas amplias (escritorio estándar y panorámico).
  static const double fullMinWidth = 1040;
  static const double fullMinHeight = 600;

  /// Dos zonas compactas (escritorio reducido o ventana ancha y baja).
  static const double twoZoneMinWidth = 860;
  static const double twoZoneMinHeight = 460;

  /// Ancho máximo del bloque centrado en pantallas panorámicas.
  static const double maxContentWidth = 1180;

  factory _WindowsDesktopMetrics.fromConstraints(BoxConstraints constraints) {
    final double width = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : 1280;
    final double height = constraints.maxHeight.isFinite
        ? constraints.maxHeight
        : 800;

    final bool full = width >= fullMinWidth && height >= fullMinHeight;
    final bool twoZone = width >= twoZoneMinWidth && height >= twoZoneMinHeight;

    final double horizontalPadding = (width * 0.036).clamp(24.0, 56.0);
    final double verticalPadding = (height * 0.03).clamp(10.0, 28.0);
    final double availableWidth = math.max(width - horizontalPadding * 2, 160);
    final double innerWidth = math.min(maxContentWidth, availableWidth);
    final double innerHeight = math.max(
      180.0,
      height - verticalPadding * 2 - 58,
    );

    final double zoneGap = (innerWidth * 0.045).clamp(24.0, 56.0);
    final double leftFraction = full ? 0.44 : 0.41;
    final double usableWidth = math.max(innerWidth - zoneGap, 240);
    final double leftWidth = (usableWidth * leftFraction).clamp(220.0, 480.0);
    final double rightWidth = math.min(
      560.0,
      math.max(240.0, usableWidth - leftWidth),
    );

    final double maxByWidth = math.max(160.0, leftWidth - 8);
    final double maxByHeight = innerHeight * (full ? 0.78 : 0.72);
    final double artworkSize = math
        .min(maxByWidth, maxByHeight)
        .clamp(190.0, 430.0)
        .toDouble();

    final double rowWidth = leftWidth + zoneGap + rightWidth;

    return _WindowsDesktopMetrics(
      twoZone: twoZone,
      full: full,
      horizontalPadding: horizontalPadding,
      verticalPadding: verticalPadding,
      innerWidth: innerWidth,
      innerHeight: innerHeight,
      zoneGap: zoneGap,
      leftWidth: leftWidth,
      rightWidth: rightWidth,
      rowWidth: rowWidth,
      artworkSize: artworkSize,
      infoGap: full ? 12 : 8,
      lyricsGap: full ? 18 : 10,
    );
  }

  final bool twoZone;
  final bool full;
  final double horizontalPadding;
  final double verticalPadding;
  final double innerWidth;
  final double innerHeight;
  final double zoneGap;
  final double leftWidth;
  final double rightWidth;
  final double rowWidth;
  final double artworkSize;
  final double infoGap;
  final double lyricsGap;

  double get headerWidth =>
      math.min(rowWidth, innerWidth + horizontalPadding * 2);
}

/// Composición responsive que usa el reproductor.
///
/// Separa las ramas de Android, Windows y espacio compacto. En VISUAL-04B las
/// tres comparten todavía la columna clásica; las fases de rediseño cambian
/// cada rama sin tocar el resolver de Studio, los tokens ni la reproducción.
enum _PlayerComposition { compact, android, windows }

/// Medidas de la composición calculadas una sola vez por constraints.
///
/// El reproductor mantiene una sola columna: carátula, información y controles
/// comparten eje. Lo que cambia con el espacio disponible es cuánto ancho ocupa
/// esa columna, cuánto protagonismo recibe la carátula y cuánto aire hay entre
/// bloques. Centralizar esas decisiones evita condiciones responsive repartidas
/// por los widgets y deja preparada la composición en columnas de una fase
/// posterior.
class _PlayerLayout {
  const _PlayerLayout({
    required this.compact,
    required this.narrow,
    required this.wide,
    required this.horizontalPadding,
    required this.verticalPadding,
    required this.contentWidth,
    required this.artworkSize,
    required this.stageGap,
    required this.infoGap,
    required this.lyricsGap,
  });

  factory _PlayerLayout.fromConstraints(
    BoxConstraints constraints, {
    bool isAndroid = false,
  }) {
    final double width = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : 560;
    final double height = constraints.maxHeight.isFinite
        ? constraints.maxHeight
        : 700;

    // Tres umbrales, cada uno con una consecuencia concreta:
    // - 380 dp: por debajo, la cabecera y los cinco controles necesitan
    //   densidad compacta (es el ancho donde el transporte dejó de desbordar).
    // - 640 dp de alto: las ventanas bajas comprimen los espacios entre
    //   bloques para que la carátula no aleje los controles.
    // - 900 dp: a partir de aquí la columna de 560 dp se ve perdida en una
    //   ventana de escritorio y se ensancha, sin llegar a un layout de columnas.
    final bool narrow = width < 380;
    final bool short = height < 640;
    final bool wide = width >= 900;
    final bool compact = narrow || short;
    final bool desktopWide = wide && !isAndroid;

    // Android Ambient Premium aísla sus medidas: carátula más protagonista
    // (62 % del ancho, tope 340 dp), márgenes laterales constantes y menos
    // aire vertical. Windows conserva intactos sus umbrales y su presupuesto.
    final double horizontalPadding = isAndroid
        ? (narrow ? 16 : 20)
        : (narrow ? 16 : (wide ? 36 : 20));
    final double verticalPadding = isAndroid
        ? (short ? 8 : 14)
        : (short ? 8 : (wide ? 20 : 12));
    final double availableWidth = math.max(width - horizontalPadding * 2, 120);
    final double contentWidth = math.min(
      isAndroid ? 560 : (wide ? 720 : 560),
      availableWidth,
    );

    // La carátula nunca se queda con el alto que necesitan la información y
    // el transporte. En escritorio reserva más espacio para que progreso y
    // controles queden a la vista; en ventanas bajas cede aún más altura.
    final double heightBudget;
    if (isAndroid) {
      heightBudget = short
          ? math.max(height - 380, height * 0.28)
          : math.min(height * 0.50, math.max(height * 0.34, height - 390));
    } else if (wide) {
      heightBudget = math.max(height - 440, height * 0.30);
    } else if (short) {
      heightBudget = math.max(height - 390, height * 0.30);
    } else {
      heightBudget = math.min(
        height * 0.52,
        math.max(height * 0.36, height - 360),
      );
    }
    double artworkSize = isAndroid
        ? math.min(width * 0.62, heightBudget)
        : math.min(width * 0.58, heightBudget);
    artworkSize = artworkSize
        .clamp(isAndroid ? 168.0 : 180.0, isAndroid ? 340.0 : 420.0)
        .toDouble();
    artworkSize = math.min(artworkSize, math.max(contentWidth - 8, 140));

    return _PlayerLayout(
      compact: compact,
      narrow: narrow,
      wide: wide,
      horizontalPadding: horizontalPadding,
      verticalPadding: verticalPadding,
      contentWidth: contentWidth,
      artworkSize: artworkSize,
      stageGap: compact ? 12 : (isAndroid ? 18 : (wide ? 24 : 18)),
      infoGap: compact ? 4 : (desktopWide ? 10 : 6),
      lyricsGap: compact ? 10 : (isAndroid ? 12 : (wide ? 18 : 14)),
    );
  }

  final bool compact;
  final bool narrow;
  final bool wide;
  final double horizontalPadding;
  final double verticalPadding;
  final double contentWidth;
  final double artworkSize;
  final double stageGap;
  final double infoGap;
  final double lyricsGap;

  /// La cabecera usa el ancho de la columna más sus márgenes para que el
  /// botón de volver y el menú queden alineados con el contenido en Windows.
  double get headerWidth => contentWidth + horizontalPadding * 2;

  /// Elige la rama responsive con las medidas ya calculadas y la plataforma.
  ///
  /// Windows solo usa su composición de escritorio cuando hay ancho de
  /// escritorio (`wide`); en ventanas estrechas comparte la columna de Android.
  _PlayerComposition compositionFor({required bool isDesktop}) {
    if (compact) return _PlayerComposition.compact;
    if (isDesktop && wide) return _PlayerComposition.windows;
    return _PlayerComposition.android;
  }
}

/// Escala tipográfica del reproductor derivada del tema activo.
///
/// No declara familias, tamaños ni colores propios: parte de los roles de
/// Material que `CompactThemeScope` ya construye con la fuente, la escala y los
/// pesos elegidos en Personalización. Aquí solo se ajustan la altura de línea,
/// el interletraje y el peso semántico para la composición de Polaris Glass.
/// El título cambia de rol con el ancho (compacto, normal, escritorio), nunca
/// con el tipo de dispositivo.
class _PlayerType {
  const _PlayerType({
    required this.title,
    required this.artist,
    required this.album,
    required this.heading,
    required this.body,
    required this.caption,
    required this.badge,
    required this.action,
    required this.meta,
    required this.songTitle,
    required this.songArtist,
    required this.numeric,
  });

  factory _PlayerType.of(
    BuildContext context, {
    bool narrow = false,
    bool wide = false,
  }) {
    final TextTheme text = Theme.of(context).textTheme;
    final FontWeight headline =
        context.tokens.typography?.headline ?? FontWeight.w700;
    final FontWeight metadata =
        context.tokens.typography?.metadata ?? FontWeight.w500;
    final FontWeight lyrics =
        context.tokens.typography?.lyrics ?? FontWeight.w600;

    TextStyle? role(
      TextStyle? base, {
      required FontWeight weight,
      required double height,
      required double letterSpacing,
    }) => base?.copyWith(
      fontWeight: weight,
      height: height,
      letterSpacing: letterSpacing,
    );

    // El título gana presencia en escritorio y cede un paso en ventanas
    // estrechas. Los tamaños siguen saliendo de los roles del tema, así que
    // la escala de texto del sistema continúa aplicándose.
    final TextStyle? titleBase = narrow
        ? text.titleLarge
        : wide
        ? text.headlineMedium
        : text.headlineSmall;

    return _PlayerType(
      title: role(
        titleBase,
        weight: headline,
        height: 1.12,
        letterSpacing: wide ? -0.5 : -0.3,
      ),
      artist: role(
        text.titleMedium,
        weight: metadata,
        height: 1.3,
        letterSpacing: 0.1,
      ),
      album: role(
        text.labelLarge,
        weight: metadata,
        height: 1.2,
        letterSpacing: 0.15,
      ),
      heading: role(
        text.titleMedium,
        weight: headline,
        height: 1.2,
        letterSpacing: 0,
      ),
      body: role(
        text.bodyMedium,
        weight: metadata,
        height: 1.3,
        letterSpacing: 0,
      ),
      caption: role(
        text.bodySmall,
        weight: metadata,
        height: 1.3,
        letterSpacing: 0,
      ),
      badge: role(
        text.labelSmall,
        weight: metadata,
        height: 1.15,
        letterSpacing: 0.1,
      ),
      action: role(
        text.labelLarge,
        weight: lyrics,
        height: 1.2,
        letterSpacing: 0.1,
      ),
      meta: role(
        text.labelMedium,
        weight: metadata,
        height: 1.2,
        letterSpacing: 0.15,
      ),
      songTitle: role(
        text.titleSmall,
        weight: headline,
        height: 1.2,
        letterSpacing: 0,
      ),
      songArtist: role(
        text.bodySmall,
        weight: metadata,
        height: 1.2,
        letterSpacing: 0,
      ),
      numeric: role(
        text.labelSmall,
        weight: metadata,
        height: 1.1,
        letterSpacing: 0.2,
      ),
    );
  }

  final TextStyle? title;
  final TextStyle? artist;
  final TextStyle? album;
  final TextStyle? heading;
  final TextStyle? body;
  final TextStyle? caption;
  final TextStyle? badge;
  final TextStyle? action;
  final TextStyle? meta;
  final TextStyle? songTitle;
  final TextStyle? songArtist;
  final TextStyle? numeric;
}

/// Pantalla de reproducción dinámica.
///
/// Toda la composición lee la [AppThemeConfig] activa: estilo de tarjeta,
/// forma de carátula, tipo de progreso y paleta. Cambiar de tema desde
/// Ajustes → Personalización se refleja aquí al instante.
class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  bool _showLyrics = false;

  /// Último acento extraído de una carátula. Evita que el fondo parpadee al
  /// violeta mientras la nueva portada termina de analizarse.
  Color? _lastCoverAccent;

  /// Deslizar abajo: en escritorio se transforma en isla o se minimiza; en
  /// móvil el reproductor pasa a la mini barra persistente de la Biblioteca.
  void _minimizePlayer() {
    if (Platform.isWindows) {
      final WindowService window = ref.read(windowServiceProvider);
      final bool island = ref.read(dynamicIslandControllerProvider).enabled;
      if (island) {
        unawaited(window.showIsland());
      } else {
        unawaited(window.minimize());
      }
      return;
    }
    ref.read(appSectionProvider.notifier).state = AppSection.library;
  }

  /// Alterna la carátula y las letras dentro del mismo hueco del reproductor.
  void _toggleLyrics() => setState(() => _showLyrics = !_showLyrics);

  /// En móvil la cola no ocupa espacio: se abre como hoja bajo demanda.
  void _openQueueSheet(Color accent) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => _QueueSheet(
        controller: ref.read(playerControllerProvider.notifier),
        accent: accent,
        onClose: () => Navigator.of(sheetContext).pop(),
      ),
    );
  }

  /// El cierre inferior abre contenido y acciones extra sin recargar la vista.
  void _openMoreSheet(Color accent, Track track) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => _MoreFromArtistSheet(
        controller: ref.read(playerControllerProvider.notifier),
        track: track,
        accent: accent,
        onClose: () => Navigator.of(sheetContext).pop(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Track? activeTrack = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.track),
    );
    final bool hasTrack = activeTrack != null;
    final Track track = activeTrack ?? _idleTrack;
    // Sin pista no se abre el panel de letras: el marcador no tiene letra.
    final bool showLyrics = hasTrack && _showLyrics;
    final bool playing = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.playing),
    );
    final AppThemeConfig config = ref.watch(themeConfigProvider);
    final CompactStyleConfig playerStyle = ref.watch(
      compactStyleProvider(CompactSurface.player),
    );
    final NowPlayingStudioResolver studio = ref.watch(
      nowPlayingStudioResolverProvider,
    );

    // El fondo del reproductor siempre toma el tono de la carátula; el acento
    // de controles sigue respetando el tema (y el modo dinámico si está activo).
    final AsyncValue<Color> paletteAsync = ref.watch(
      artworkAccentProvider(activeTrack?.artworkPath),
    );
    final Color? extractedAccent = paletteAsync.valueOrNull;
    if (extractedAccent != null) _lastCoverAccent = extractedAccent;
    final Color coverAccent =
        extractedAccent ??
        _lastCoverAccent ??
        playerStyle.accent ??
        config.accent;
    final Color accent =
        playerStyle.accent ??
        (config.usesDynamicPalette ? coverAccent : config.accent);
    final Color background = playerStyle.background ?? config.background;
    // Un fondo propio de "Diseños compactos" conserva su degradado; si no lo
    // hay, el reproductor genera uno a partir del color de la portada.
    final List<Color>? backdrop = playerStyle.background == null
        ? null
        : config.backdrop;
    // La forma de carátula es propia del reproductor: si el usuario la anuló en
    // "Diseños compactos → Principal", gana sobre la configuración global.
    final ArtworkShape shape = playerStyle.artworkShape ?? config.artworkShape;
    final AppThemeConfig effectiveConfig = shape == config.artworkShape
        ? config
        : config.copyWith(artworkShape: shape);

    final PlayerController controller = ref.read(
      playerControllerProvider.notifier,
    );
    // Con el marcador, las acciones de pista quedan inertes: la estructura y
    // los controles siguen visibles sin lanzar reproducción ni búsquedas.
    final ValueChanged<double> onSeekFraction = hasTrack
        ? controller.seekFraction
        : (_) {};
    final VoidCallback onPrevious = hasTrack ? controller.previous : () {};
    final VoidCallback onNext = hasTrack ? controller.next : () {};
    final VoidCallback onLyrics = hasTrack ? _toggleLyrics : () {};

    final bool isAndroid = defaultTargetPlatform == TargetPlatform.android;
    final bool isWindows = defaultTargetPlatform == TargetPlatform.windows;

    return LayoutBuilder(
      key: const ValueKey<String>('player'),
      builder: (BuildContext context, BoxConstraints constraints) {
        // Todas las medidas salen del mismo cálculo para que el layout no
        // dependa de condiciones dispersas. Android conserva 04C-R; Windows
        // decide por geometría real (ancho y alto) si usa dos zonas.
        final _PlayerLayout layout = _PlayerLayout.fromConstraints(
          constraints,
          isAndroid: isAndroid,
        );
        final _PlayerComposition composition = layout.compositionFor(
          isDesktop: isWindows,
        );
        final _WindowsDesktopMetrics? desktopMetrics = isWindows && !isAndroid
            ? _WindowsDesktopMetrics.fromConstraints(constraints)
            : null;
        final bool windowsTwoZone =
            desktopMetrics != null &&
            desktopMetrics.twoZone &&
            !studio.hasLayoutOverrides;
        final double textScale = MediaQuery.textScalerOf(context).scale(1);
        final ResolvedNowPlayingLayout resolvedStudioLayout = studio
            .resolveLayout(
              width: constraints.maxWidth.isFinite ? constraints.maxWidth : 420,
              height: constraints.maxHeight.isFinite
                  ? constraints.maxHeight
                  : 640,
              textScale: textScale,
            );
        final double studioArtworkScale = studio.artworkScale;
        final double baseArtworkSize = windowsTwoZone
            ? desktopMetrics.artworkSize
            : layout.artworkSize;
        // En dos zonas el escenario vive en una columna de ancho leftWidth:
        // Studio puede reducirlo o ampliarlo dentro de [120, 430], pero nunca
        // por encima de ese ancho (si no, Center recorta solo el ancho y la
        // carátula deja de ser cuadrada en escalas grandes como 1.2).
        final double maxStageSize = windowsTwoZone
            ? math.min(430.0, desktopMetrics.leftWidth)
            : 420.0;
        final double stageSize = (baseArtworkSize * studioArtworkScale)
            .clamp(120.0, maxStageSize)
            .toDouble();
        Widget stage = _PlayerStage(
          track: track,
          config: effectiveConfig,
          accent: accent,
          playing: playing,
          showLyrics: showLyrics,
          expanded: showLyrics,
          size: stageSize,
          studio: studio,
          onSeekFraction: onSeekFraction,
          onPrevious: onPrevious,
          onNext: onNext,
          onLyrics: onLyrics,
          onCloseLyrics: _toggleLyrics,
          onMinimize: _minimizePlayer,
        );
        // Halo ambiental de Android (04C-R) intacto. Windows usa su propio
        // halo sutil únicamente en la composición de dos zonas y sin letras.
        if (isAndroid && !showLyrics) {
          stage = _AmbientArtworkHalo(
            size: stageSize,
            accent: accent,
            child: stage,
          );
        } else if (windowsTwoZone && !showLyrics) {
          stage = _WindowsAmbientArtworkHalo(
            size: stageSize,
            accent: coverAccent,
            child: stage,
          );
        }
        final Widget controls = _PlayerColumn(
          config: effectiveConfig,
          accent: accent,
          controller: controller,
          track: track,
          onSeekFraction: onSeekFraction,
          hasTrack: hasTrack,
          playerStyle: playerStyle,
          compact: windowsTwoZone ? !desktopMetrics.full : layout.compact,
          android: isAndroid,
          studio: studio,
          onOpenQueue: () => _openQueueSheet(accent),
          onOpenMore: () => _openMoreSheet(accent, track),
        );
        final Widget topBar = Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: windowsTwoZone
                  ? desktopMetrics.headerWidth
                  : layout.headerWidth,
            ),
            child: _PlayerTopBar(
              track: track,
              accent: accent,
              hasTrack: hasTrack,
              android: isAndroid,
              onBack: _minimizePlayer,
              moreControls: _SectionMenu(
                key: const ValueKey<String>('player-more'),
                accent: accent,
                onNavigate: (AppSection section) =>
                    ref.read(appSectionProvider.notifier).state = section,
              ),
            ),
          ),
        );

        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            _DynamicBackdrop(
              accent: coverAccent,
              background: background,
              backdrop: backdrop,
              ambientPremium: isAndroid,
              windowsAmbient: windowsTwoZone,
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                topBar,
                Expanded(
                  child: _PlayerContent(
                    layout: layout,
                    composition: composition,
                    android: isAndroid,
                    desktopMetrics: desktopMetrics,
                    showLyrics: showLyrics,
                    hasLayoutOverrides: studio.hasLayoutOverrides,
                    resolvedStudioLayout: resolvedStudioLayout,
                    stage: stage,
                    controls: controls,
                    track: track,
                    accent: accent,
                    hasTrack: hasTrack,
                    studio: studio,
                    controller: controller,
                    onSeekFraction: onSeekFraction,
                    onLyrics: onLyrics,
                    onMinimize: _minimizePlayer,
                    onOpenQueue: () => _openQueueSheet(accent),
                    onOpenMore: () => _openMoreSheet(accent, track),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Contenido central del reproductor: letras, layout personalizado de Studio
/// o composición clásica. Mantiene fuera de [NowPlayingScreen] las ramas de
/// presentación para que las fases de rediseño trabajen sobre composiciones
/// privadas sin tocar el estado del reproductor ni los contratos de Studio.
class _PlayerContent extends StatelessWidget {
  const _PlayerContent({
    required this.layout,
    required this.composition,
    required this.android,
    required this.desktopMetrics,
    required this.showLyrics,
    required this.hasLayoutOverrides,
    required this.resolvedStudioLayout,
    required this.stage,
    required this.controls,
    required this.track,
    required this.accent,
    required this.hasTrack,
    required this.studio,
    required this.controller,
    required this.onSeekFraction,
    required this.onLyrics,
    required this.onMinimize,
    required this.onOpenQueue,
    required this.onOpenMore,
  });

  final _PlayerLayout layout;
  final _PlayerComposition composition;
  final bool android;
  final _WindowsDesktopMetrics? desktopMetrics;
  final bool showLyrics;
  final bool hasLayoutOverrides;
  final ResolvedNowPlayingLayout resolvedStudioLayout;
  final Widget stage;
  final Widget controls;
  final Track track;
  final Color accent;
  final bool hasTrack;
  final NowPlayingStudioResolver studio;
  final PlayerController controller;
  final ValueChanged<double> onSeekFraction;
  final VoidCallback onLyrics;
  final VoidCallback onMinimize;
  final VoidCallback onOpenQueue;
  final VoidCallback onOpenMore;

  @override
  Widget build(BuildContext context) {
    final bool windowsTwoZone =
        desktopMetrics != null &&
        desktopMetrics!.twoZone &&
        !hasLayoutOverrides;
    if (showLyrics) {
      if (windowsTwoZone) {
        return _WindowsTwoZoneComposition(
          metrics: desktopMetrics!,
          composition: composition,
          stage: stage,
          controls: controls,
          track: track,
          accent: accent,
          hasTrack: hasTrack,
          studio: studio,
          onLyrics: onLyrics,
          showingLyrics: true,
        );
      }
      return _LyricsComposition(
        layout: layout,
        stage: stage,
        controls: controls,
      );
    }
    if (windowsTwoZone) {
      return _WindowsTwoZoneComposition(
        metrics: desktopMetrics!,
        composition: composition,
        stage: stage,
        controls: controls,
        track: track,
        accent: accent,
        hasTrack: hasTrack,
        studio: studio,
        onLyrics: onLyrics,
        showingLyrics: false,
      );
    }
    final Widget content = hasLayoutOverrides
        ? _StudioLayout(
            resolved: resolvedStudioLayout,
            stage: stage,
            track: track,
            accent: accent,
            controller: controller,
            onSeekFraction: onSeekFraction,
            hasTrack: hasTrack,
            studio: studio,
            onOpenQueue: onOpenQueue,
            onOpenMore: onOpenMore,
            onLyrics: onLyrics,
            onMinimize: onMinimize,
          )
        : _ClassicComposition(
            layout: layout,
            composition: composition,
            android: android,
            stage: stage,
            controls: controls,
            track: track,
            accent: accent,
            hasTrack: hasTrack,
            studio: studio,
            onLyrics: onLyrics,
          );
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: layout.horizontalPadding,
          vertical: layout.verticalPadding,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: layout.contentWidth),
          child: content,
        ),
      ),
    );
  }
}

/// Composición Windows Ambient Premium de dos zonas (solo escritorio Windows).
///
/// Zona izquierda: escenario de carátula dominante (o letras expandidas al
/// activarlas). Zona derecha: jerarquía editorial alineada a la izquierda,
/// acceso a letras y bloque de control existente.
class _WindowsTwoZoneComposition extends StatelessWidget {
  const _WindowsTwoZoneComposition({
    required this.metrics,
    required this.composition,
    required this.stage,
    required this.controls,
    required this.track,
    required this.accent,
    required this.hasTrack,
    required this.studio,
    required this.onLyrics,
    required this.showingLyrics,
  });

  final _WindowsDesktopMetrics metrics;
  final _PlayerComposition composition;
  final Widget stage;
  final Widget controls;
  final Track track;
  final Color accent;
  final bool hasTrack;
  final NowPlayingStudioResolver studio;
  final VoidCallback onLyrics;
  final bool showingLyrics;

  @override
  Widget build(BuildContext context) {
    final Widget leftZone = SizedBox(
      key: const ValueKey<String>('player-windows-left-zone'),
      width: metrics.leftWidth,
      child: showingLyrics
          ? SizedBox(height: metrics.innerHeight, child: stage)
          : Center(child: stage),
    );

    final Widget rightColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _TrackInfo(
          track: track,
          accent: accent,
          hasTrack: hasTrack,
          narrow: false,
          wide: metrics.full,
          alignStart: true,
          showAlbum: true,
          studio: studio,
        ),
        if (!showingLyrics && studio.lyricsPeekVisible) ...<Widget>[
          SizedBox(height: metrics.infoGap),
          Opacity(
            opacity: studio.lyricsPeekOpacity,
            child: _LyricsPeek(enabled: hasTrack, onPressed: onLyrics),
          ),
        ],
        SizedBox(
          height: !showingLyrics && studio.lyricsPeekVisible
              ? metrics.lyricsGap
              : metrics.infoGap,
        ),
        controls,
      ],
    );

    final Widget rightZone = SizedBox(
      key: const ValueKey<String>('player-windows-right-zone'),
      width: metrics.rightWidth,
      child: SingleChildScrollView(child: rightColumn),
    );

    return KeyedSubtree(
      key: ValueKey<String>('player-composition-${composition.name}'),
      child: Center(
        key: const ValueKey<String>('player-windows-two-zone'),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: metrics.horizontalPadding,
            vertical: metrics.verticalPadding,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: metrics.innerWidth),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                leftZone,
                SizedBox(width: metrics.zoneGap),
                Flexible(child: rightZone),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Letras expandidas: sustituyen la carátula en el escenario y los controles
/// quedan debajo con scroll propio.
class _LyricsComposition extends StatelessWidget {
  const _LyricsComposition({
    required this.layout,
    required this.stage,
    required this.controls,
  });

  final _PlayerLayout layout;
  final Widget stage;
  final Widget controls;

  @override
  Widget build(BuildContext context) => Column(
    children: <Widget>[
      Expanded(flex: 3, child: stage),
      Flexible(
        flex: 2,
        fit: FlexFit.loose,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            layout.horizontalPadding,
            0,
            layout.horizontalPadding,
            layout.verticalPadding,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: layout.contentWidth),
            child: controls,
          ),
        ),
      ),
    ],
  );
}

/// Composición clásica (sin overrides de Studio).
///
/// [composition] separa las ramas responsive de Android, Windows y compacta.
/// En esta fase las tres comparten la columna vertical actual, con las mismas
/// claves, gaps y widgets, para no cambiar la apariencia. Las ramas de Android
/// y Windows se desarrollan en las fases siguientes sin duplicar el resto.
class _ClassicComposition extends StatelessWidget {
  const _ClassicComposition({
    required this.layout,
    required this.composition,
    required this.android,
    required this.stage,
    required this.controls,
    required this.track,
    required this.accent,
    required this.hasTrack,
    required this.studio,
    required this.onLyrics,
  });

  final _PlayerLayout layout;
  final _PlayerComposition composition;
  final bool android;
  final Widget stage;
  final Widget controls;
  final Track track;
  final Color accent;
  final bool hasTrack;
  final NowPlayingStudioResolver studio;
  final VoidCallback onLyrics;

  @override
  Widget build(BuildContext context) {
    final Widget column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        stage,
        SizedBox(height: layout.stageGap),
        _TrackInfo(
          track: track,
          accent: accent,
          hasTrack: hasTrack,
          narrow: layout.narrow,
          wide: layout.wide,
          android: android,
          studio: studio,
        ),
        SizedBox(height: layout.infoGap),
        if (studio.lyricsPeekVisible)
          Opacity(
            opacity: studio.lyricsPeekOpacity,
            child: _LyricsPeek(
              enabled: hasTrack,
              onPressed: onLyrics,
              pill: android,
            ),
          ),
        SizedBox(
          height: studio.lyricsPeekVisible ? layout.lyricsGap : layout.infoGap,
        ),
        controls,
      ],
    );
    final Widget body = switch (composition) {
      _PlayerComposition.compact => column,
      _PlayerComposition.android => column,
      _PlayerComposition.windows => column,
    };
    return KeyedSubtree(
      key: ValueKey<String>('player-composition-${composition.name}'),
      child: body,
    );
  }
}

/// Progreso y controles, sin tarjetas ni recuadros alrededor.
///
/// Cada bloque observa solo la porción del estado que necesita para que el
/// _tick_ de posición (5 veces por segundo) no reconstruya la pantalla entera.
class _PlayerColumn extends ConsumerWidget {
  const _PlayerColumn({
    required this.config,
    required this.accent,
    required this.controller,
    required this.track,
    required this.onSeekFraction,
    required this.hasTrack,
    required this.playerStyle,
    required this.compact,
    required this.android,
    required this.studio,
    required this.onOpenQueue,
    required this.onOpenMore,
  });

  final AppThemeConfig config;
  final Color accent;
  final PlayerController controller;
  final Track track;
  final ValueChanged<double> onSeekFraction;
  final bool hasTrack;
  final CompactStyleConfig playerStyle;
  final bool compact;
  final bool android;
  final NowPlayingStudioResolver studio;
  final VoidCallback onOpenQueue;
  final VoidCallback onOpenMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool sleepActive = ref.watch(
      playerControllerProvider.select(
        (PlayerUiState s) => s.sleepRemaining != null || s.sleepEndsAtTrack,
      ),
    );
    final String? error = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.playback.error),
    );
    final _PlayerType type = _PlayerType.of(context);

    return Column(
      key: const ValueKey<String>('player-controls'),
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _GlassControlSurface(
          playerStyle: playerStyle,
          accent: accent,
          compact: compact,
          android: android,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _ProgressSection(
                accent: config.usesDynamicPalette
                    ? accent
                    : config.progressColor,
                onSeekFraction: onSeekFraction,
                studio: studio,
                android: android,
              ),
              SizedBox(
                key: const ValueKey<String>('player-progress-gap'),
                height: android ? (compact ? 4 : 6) : (compact ? 6 : 8),
              ),
              _TransportControls(
                controller: controller,
                accent: accent,
                hasTrack: hasTrack,
                studio: studio,
                android: android,
              ),
              SizedBox(height: compact ? 2 : 4),
              _PlayerBottomRow(
                track: track,
                accent: accent,
                hasTrack: hasTrack,
                studio: studio,
                android: android,
                onOpenQueue: onOpenQueue,
              ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        if (studio.secondaryInfoVisible)
          Opacity(
            opacity: studio.secondaryInfoOpacity,
            child: _MoreFromArtist(
              artist: track.artist,
              accent: accent,
              onTap: onOpenMore,
            ),
          ),
        if (sleepActive) _SleepBadge(controller: controller),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xB3260F12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFF6B6B), width: 1),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.error_outline_rounded,
                    color: Color(0xFFFFB4AB),
                    size: 18,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      error,
                      style: type.caption?.copyWith(color: context.ink),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Superficie glass que agrupa progreso, transporte y fila inferior.
///
/// No usa `PolarisSurface` porque este bloque necesita adaptar padding,
/// densidad y transparencia al espacio real del reproductor, y
/// `PolarisSurface` no expone esas variantes. Conserva los tokens y el
/// acabado del tema activo.
/// Aplica el layout Studio 05 con widgets reales de Now Playing.
///
/// Solo se usa cuando el perfil tiene overrides: sin ellos la pantalla conserva
/// la composición anterior y el orden por defecto del catálogo.
class _StudioLayout extends ConsumerWidget {
  const _StudioLayout({
    required this.resolved,
    required this.stage,
    required this.track,
    required this.accent,
    required this.controller,
    required this.onSeekFraction,
    required this.hasTrack,
    required this.studio,
    required this.onOpenQueue,
    required this.onOpenMore,
    required this.onLyrics,
    required this.onMinimize,
  });

  final ResolvedNowPlayingLayout resolved;
  final Widget stage;
  final Track track;
  final Color accent;
  final PlayerController controller;
  final ValueChanged<double> onSeekFraction;
  final bool hasTrack;
  final NowPlayingStudioResolver studio;
  final VoidCallback onOpenQueue;
  final VoidCallback onOpenMore;
  final VoidCallback onLyrics;
  final VoidCallback onMinimize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool playing = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.playing),
    );
    final bool buffering = ref.watch(
      playerControllerProvider.select(
        (PlayerUiState s) => s.playback.buffering,
      ),
    );
    final bool shuffle = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.playback.shuffle),
    );
    final RepeatMode repeat = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.playback.repeat),
    );
    final _PlayerType type = _PlayerType.of(context, narrow: resolved.compact);
    final String technical = hasTrack ? _technicalLabelFor(track) : '';
    final double maxTextWidth = resolved.compact ? 280 : 520;

    final Map<String, Widget> slots = <String, Widget>{};
    void put(String id, Widget child) => slots[id] = KeyedSubtree(
      key: ValueKey<String>('studio-slot-$id'),
      child: child,
    );

    put(NowPlayingComponentId.artwork, stage);
    put(
      NowPlayingComponentId.title,
      _StudioTextSlot(
        text: track.title,
        style: type.title,
        align: studio.titleAlign,
        opacity: studio.titleOpacity,
        scale: studio.titleScale,
        maxLines: studio.titleMaxLines,
        color: studio.titleColor ?? (hasTrack ? null : context.inkAlpha(0.45)),
        maxWidth: maxTextWidth,
      ),
    );
    if (track.artist.isNotEmpty) {
      put(
        NowPlayingComponentId.artist,
        _StudioTextSlot(
          text: track.artist,
          style: type.artist,
          align: studio.artistAlign,
          opacity: 1,
          scale: studio.artistScale,
          maxLines: studio.artistMaxLines,
          color: NowPlayingStudioResolver.resolveColorWithOpacity(
            customColor: studio.artistColor,
            opacity: studio.artistOpacity,
            fallbackColor: context.ink,
          ),
          maxWidth: maxTextWidth,
        ),
      );
    }
    if (technical.isNotEmpty) {
      put(
        NowPlayingComponentId.metadata,
        _StudioTextSlot(
          text: technical,
          style: type.meta,
          align: studio.metadataAlign,
          opacity: 1,
          scale: studio.metadataScale,
          maxLines: 1,
          color: context.inkAlpha(studio.metadataOpacity),
          maxWidth: maxTextWidth,
        ),
      );
    }
    if (hasTrack) {
      put(
        NowPlayingComponentId.originBadge,
        _buildStudioOriginBadge(track: track, accent: accent, studio: studio),
      );
    }
    if (studio.lyricsPeekVisible) {
      put(
        NowPlayingComponentId.lyricsPeek,
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Opacity(
            opacity: studio.lyricsPeekOpacity,
            child: _LyricsPeek(enabled: hasTrack, onPressed: onLyrics),
          ),
        ),
      );
    }
    put(
      NowPlayingComponentId.progress,
      _ProgressSection(
        accent: accent,
        onSeekFraction: onSeekFraction,
        studio: studio,
      ),
    );

    Widget transport({
      required String tooltip,
      required IconData icon,
      required Color? color,
      required double iconSize,
      required double opacity,
      required VoidCallback onPressed,
      bool haptic = false,
    }) => Opacity(
      opacity: opacity,
      child: TactileIconButton(
        tooltip: tooltip,
        icon: icon,
        iconSize: iconSize,
        color: color,
        echoColor: accent,
        haptic: haptic,
        enabled: hasTrack,
        onPressed: onPressed,
      ),
    );

    put(
      NowPlayingComponentId.transportPrevious,
      transport(
        tooltip: 'Anterior',
        icon: Icons.skip_previous_rounded,
        color: null,
        iconSize: (32 * studio.transportPreviousSizeScale).clamp(24, 40),
        opacity: studio.transportPreviousOpacity,
        onPressed: hasTrack ? controller.previous : () {},
        haptic: true,
      ),
    );
    put(
      NowPlayingComponentId.transportPlayPause,
      _PlayPauseButton(
        playing: playing,
        buffering: buffering,
        accent: accent,
        enabled: hasTrack,
        onPressed: controller.togglePlay,
        diameter: NowPlayingStudioResolver.resolvePlayPauseDiameter(
          resolved.compact ? 48.0 : 68.0,
          studio.transportPlayPauseSizeScale,
        ),
        emphasis: studio.transportPlayPauseEmphasis,
      ),
    );
    put(
      NowPlayingComponentId.transportNext,
      transport(
        tooltip: 'Siguiente',
        icon: Icons.skip_next_rounded,
        color: null,
        iconSize: (32 * studio.transportNextSizeScale).clamp(24, 40),
        opacity: studio.transportNextOpacity,
        onPressed: hasTrack ? controller.next : () {},
        haptic: true,
      ),
    );
    if (studio.shuffleVisible) {
      put(
        NowPlayingComponentId.transportShuffle,
        transport(
          tooltip: 'Aleatorio',
          icon: Icons.shuffle_rounded,
          color: shuffle ? accent : context.inkAlpha(0.54),
          iconSize: (24 * studio.shuffleSizeScale).clamp(18, 32),
          opacity: studio.shuffleOpacity,
          onPressed: controller.toggleShuffle,
        ),
      );
    }
    if (studio.repeatVisible) {
      put(
        NowPlayingComponentId.transportRepeat,
        transport(
          tooltip: switch (repeat) {
            RepeatMode.off => 'Repetir: desactivado',
            RepeatMode.all => 'Repetir: toda la cola',
            RepeatMode.one => 'Repetir: una canción',
          },
          icon: repeat == RepeatMode.one
              ? Icons.repeat_one_rounded
              : Icons.repeat_rounded,
          color: repeat == RepeatMode.off ? context.inkAlpha(0.54) : accent,
          iconSize: (24 * studio.repeatSizeScale).clamp(18, 32),
          opacity: studio.repeatOpacity,
          onPressed: controller.cycleRepeat,
        ),
      );
    }
    if (studio.queueButtonVisible) {
      put(
        NowPlayingComponentId.queueButton,
        Opacity(
          opacity: studio.queueButtonOpacity,
          child: IconButton(
            tooltip: 'Cola',
            icon: const Icon(Icons.queue_music_rounded, size: 20),
            color: context.inkAlpha(0.68),
            onPressed: onOpenQueue,
            style: IconButton.styleFrom(minimumSize: const Size(40, 40)),
          ),
        ),
      );
    }
    if (studio.favoriteButtonVisible) {
      put(
        NowPlayingComponentId.favoriteButton,
        Opacity(
          opacity: studio.favoriteButtonOpacity,
          child: _PlayerFavorite(
            track: track,
            accent: accent,
            hasTrack: hasTrack,
          ),
        ),
      );
    }
    final Widget? volumeSlot = _buildStudioVolumeSlot(
      controller: controller,
      accent: accent,
      studio: studio,
    );
    if (volumeSlot != null) {
      put(NowPlayingComponentId.volume, volumeSlot);
    }
    if (studio.secondaryInfoVisible) {
      put(
        NowPlayingComponentId.secondaryInfo,
        Opacity(
          opacity: studio.secondaryInfoOpacity,
          child: _MoreFromArtist(
            artist: track.artist,
            accent: accent,
            onTap: onOpenMore,
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double minHeight = constraints.maxHeight.isFinite
            ? math.max(0, constraints.maxHeight - 96)
            : (resolved.compact ? 280 : 460);
        final List<Widget> groups = <Widget>[];
        for (final ResolvedNowPlayingLayoutGroup group in resolved.groups) {
          final List<Widget> children = <Widget>[
            for (final String id in group.componentIds)
              if (slots.containsKey(id)) slots[id]!,
          ];
          if (children.isEmpty) continue;
          groups.add(
            _StudioGroup(
              key: ValueKey<String>('studio-layout-group-${group.id}'),
              group: group,
              children: children,
            ),
          );
        }
        if (groups.isEmpty) return const SizedBox.shrink();
        return _StudioFlex(
          axis: resolved.axis,
          horizontalAlignment: resolved.horizontalAlignment,
          verticalAlignment: resolved.verticalAlignment,
          spacing: resolved.spacing,
          minHeight: minHeight,
          children: groups,
        );
      },
    );
  }
}

class _StudioGroup extends StatelessWidget {
  const _StudioGroup({super.key, required this.group, required this.children});

  final ResolvedNowPlayingLayoutGroup group;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => _StudioFlex(
    axis: group.axis,
    horizontalAlignment: group.horizontalAlignment,
    verticalAlignment: group.verticalAlignment,
    spacing: group.spacing,
    minHeight: 0,
    children: children,
  );
}

/// Flex seguro: nunca usa posiciones absolutas y degrada alineaciones no
/// válidas para el eje elegido.
class _StudioFlex extends StatelessWidget {
  const _StudioFlex({
    required this.axis,
    required this.horizontalAlignment,
    required this.verticalAlignment,
    required this.spacing,
    required this.minHeight,
    required this.children,
  });

  final StudioLayoutAxis axis;
  final StudioLayoutAlignment horizontalAlignment;
  final StudioLayoutAlignment verticalAlignment;
  final double spacing;
  final double minHeight;
  final List<Widget> children;

  static MainAxisAlignment _main(StudioLayoutAlignment value) =>
      switch (value) {
        StudioLayoutAlignment.center => MainAxisAlignment.center,
        StudioLayoutAlignment.end => MainAxisAlignment.end,
        StudioLayoutAlignment.spaceBetween => MainAxisAlignment.spaceBetween,
        StudioLayoutAlignment.spaceEvenly => MainAxisAlignment.spaceEvenly,
        StudioLayoutAlignment.start => MainAxisAlignment.start,
        StudioLayoutAlignment.stretch => MainAxisAlignment.start,
      };

  static CrossAxisAlignment _cross(StudioLayoutAlignment value) =>
      switch (value) {
        StudioLayoutAlignment.end => CrossAxisAlignment.end,
        StudioLayoutAlignment.stretch => CrossAxisAlignment.stretch,
        StudioLayoutAlignment.start => CrossAxisAlignment.start,
        StudioLayoutAlignment.center => CrossAxisAlignment.center,
        StudioLayoutAlignment.spaceBetween => CrossAxisAlignment.center,
        StudioLayoutAlignment.spaceEvenly => CrossAxisAlignment.center,
      };

  static WrapAlignment _wrapMain(StudioLayoutAlignment value) =>
      switch (value) {
        StudioLayoutAlignment.center => WrapAlignment.center,
        StudioLayoutAlignment.end => WrapAlignment.end,
        StudioLayoutAlignment.spaceBetween => WrapAlignment.spaceBetween,
        StudioLayoutAlignment.spaceEvenly => WrapAlignment.spaceEvenly,
        StudioLayoutAlignment.start => WrapAlignment.start,
        StudioLayoutAlignment.stretch => WrapAlignment.start,
      };

  static WrapCrossAlignment _wrapCross(StudioLayoutAlignment value) =>
      switch (value) {
        StudioLayoutAlignment.end => WrapCrossAlignment.end,
        StudioLayoutAlignment.start => WrapCrossAlignment.start,
        StudioLayoutAlignment.center => WrapCrossAlignment.center,
        StudioLayoutAlignment.stretch => WrapCrossAlignment.center,
        StudioLayoutAlignment.spaceBetween => WrapCrossAlignment.center,
        StudioLayoutAlignment.spaceEvenly => WrapCrossAlignment.center,
      };

  @override
  Widget build(BuildContext context) {
    final double gap = spacing.isFinite && spacing > 0 ? spacing : 0;
    if (axis == StudioLayoutAxis.horizontal) {
      return Wrap(
        direction: Axis.horizontal,
        alignment: _wrapMain(horizontalAlignment),
        crossAxisAlignment: _wrapCross(verticalAlignment),
        spacing: gap,
        runSpacing: gap,
        children: children,
      );
    }
    final List<Widget> spaced = <Widget>[];
    for (int i = 0; i < children.length; i++) {
      if (i > 0) spaced.add(SizedBox(height: gap));
      spaced.add(children[i]);
    }
    return Column(
      mainAxisSize: minHeight > 0 ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: _main(verticalAlignment),
      crossAxisAlignment: _cross(horizontalAlignment),
      children: spaced,
    );
  }
}

class _StudioTextSlot extends StatelessWidget {
  const _StudioTextSlot({
    required this.text,
    required this.style,
    required this.align,
    required this.opacity,
    required this.scale,
    required this.maxLines,
    required this.color,
    required this.maxWidth,
  });

  final String text;
  final TextStyle? style;
  final TextAlign align;
  final double opacity;
  final double scale;
  final int maxLines;
  final Color? color;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    if (text.trim().isEmpty) return const SizedBox.shrink();
    return Opacity(
      opacity: opacity.isFinite ? opacity.clamp(0, 1).toDouble() : 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Text(
          text,
          textAlign: align,
          maxLines: maxLines < 1 ? 1 : maxLines,
          overflow: TextOverflow.ellipsis,
          style: _studioTextStyle(style, scale, color: color),
        ),
      ),
    );
  }
}

class _GlassControlSurface extends StatelessWidget {
  const _GlassControlSurface({
    required this.child,
    required this.playerStyle,
    required this.accent,
    required this.compact,
    this.android = false,
  });

  final Widget child;
  final CompactStyleConfig playerStyle;
  final Color accent;
  final bool compact;
  final bool android;

  @override
  Widget build(BuildContext context) {
    final PolarisTokens tokens = context.tokens;
    final double radius = playerStyle.cornerRadius.clamp(16, 36).toDouble();
    // Glassmorphism moderado en Android: el desenfoque no pasa de 18.
    final double blur = math.min(playerStyle.blur, android ? 18 : 24);
    final bool flat = playerStyle.cardStyle == CardStyle.flatMinimal;
    final Color panelColor = flat
        ? tokens.surface.withValues(
            alpha: playerStyle.opacity.clamp(0.72, 0.96),
          )
        : tokens.panelColor;
    final EdgeInsetsGeometry padding = android
        ? EdgeInsets.fromLTRB(
            compact ? 10 : 14,
            compact ? 10 : 12,
            compact ? 10 : 14,
            compact ? 8 : 8,
          )
        : EdgeInsets.fromLTRB(
            compact ? 10 : 14,
            compact ? 10 : 14,
            compact ? 10 : 14,
            compact ? 6 : 8,
          );
    final BoxDecoration inner = tokens.panelDecoration(
      radius: radius,
      color: panelColor,
      elevated: false,
    );
    final Widget panel = Container(
      padding: padding,
      decoration: inner,
      child: child,
    );
    final List<BoxShadow> shadows = tokens.panelShadows(
      glow: playerStyle.glow ? accent : null,
      radius: 26,
    );
    final bool useBlur = !tokens.isMatte && !flat && blur > 0.5;

    if (!useBlur) {
      return Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: shadows,
        ),
        child: panel,
      );
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: shadows,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: panel,
        ),
      ),
    );
  }
}

/// Corazón del reproductor. Se reutiliza en la fila inferior para que el
/// favorito no compita con el ⋮ de navegación en la cabecera.
class _PlayerFavorite extends ConsumerWidget {
  const _PlayerFavorite({
    required this.track,
    required this.accent,
    required this.hasTrack,
  });

  final Track track;
  final Color accent;
  final bool hasTrack;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AnimatedFavoriteButton(
    key: ValueKey<int>(track.id),
    isFavorite: track.isFavorite,
    enabled: hasTrack && track.isPersisted,
    accent: accent,
    tooltip: !hasTrack
        ? 'Favorito'
        : !track.isPersisted
        ? 'Descarga la pista para guardarla'
        : track.isFavorite
        ? 'Quitar de favoritos'
        : 'Añadir a favoritos',
    onPressed: hasTrack
        ? () => ref
              .read(playerControllerProvider.notifier)
              .setFavorite(!track.isFavorite)
        : null,
  );
}

/// Fila inferior limpia: cola a la izquierda y favorito a la derecha. Sin
/// franjas, recuadros ni botones fuera del cuerpo del reproductor.
class _PlayerBottomRow extends ConsumerWidget {
  const _PlayerBottomRow({
    required this.track,
    required this.accent,
    required this.hasTrack,
    required this.studio,
    this.android = false,
    required this.onOpenQueue,
  });

  final Track track;
  final Color accent;
  final bool hasTrack;
  final NowPlayingStudioResolver studio;
  final bool android;
  final VoidCallback onOpenQueue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int count = ref.watch(
      playerControllerProvider.select(
        (PlayerUiState s) => s.playback.activeQueue.length,
      ),
    );
    final bool showQueue = studio.queueButtonVisible;
    final bool showFavorite = studio.favoriteButtonVisible;

    return Padding(
      key: const ValueKey<String>('player-bottom-row'),
      padding: EdgeInsets.symmetric(horizontal: android ? 2 : 4),
      child: SizedBox(
        height: android ? 44 : 40,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            if (showQueue)
              Opacity(
                opacity: studio.queueButtonOpacity,
                child: IconButton(
                  tooltip: 'Cola ($count)',
                  onPressed: onOpenQueue,
                  color: context.inkAlpha(0.68),
                  icon: const Icon(Icons.queue_music_rounded, size: 20),
                  style: IconButton.styleFrom(
                    minimumSize: Size.square(android ? 44 : 40),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ),
            if (showFavorite)
              Opacity(
                opacity: studio.favoriteButtonOpacity,
                child: _PlayerFavorite(
                  track: track,
                  accent: accent,
                  hasTrack: hasTrack,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Cierre centrado del reproductor. Tocar o deslizar hacia abajo abre una hoja
/// con más contenido del artista y las acciones secundarias.
class _MoreFromArtist extends StatelessWidget {
  const _MoreFromArtist({
    required this.artist,
    required this.accent,
    required this.onTap,
  });

  final String artist;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final _PlayerType type = _PlayerType.of(context);
    final String label = artist.trim().isEmpty
        ? 'Más del reproductor'
        : 'Más del artista';

    return GestureDetector(
      key: const ValueKey<String>('player-more-from-artist'),
      onTap: onTap,
      onVerticalDragEnd: (DragEndDetails details) {
        final double? velocity = details.primaryVelocity;
        if (velocity != null && velocity > 120) onTap();
      },
      child: Center(
        child: TextButton.icon(
          onPressed: onTap,
          icon: Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 18,
            color: accent.withValues(alpha: 0.72),
          ),
          label: Text(
            label,
            style: type.meta?.copyWith(color: context.inkAlpha(0.62)),
          ),
          style: TextButton.styleFrom(
            minimumSize: const Size(160, 36),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ),
    );
  }
}

/// Hoja deslizante con la cola completa: abre desde el icono de la fila baja
/// en cualquier tamaño de ventana, sin panel lateral permanente.
class _QueueSheet extends ConsumerWidget {
  const _QueueSheet({
    required this.controller,
    required this.accent,
    required this.onClose,
  });

  final PlayerController controller;
  final Color accent;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<Track> queue = ref.watch(
      playerControllerProvider.select(
        (PlayerUiState s) => s.playback.activeQueue,
      ),
    );
    final int index = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.playback.index),
    );
    final bool playing = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.playing),
    );
    final Color ink = context.onPanel;
    final _PlayerType type = _PlayerType.of(context);

    return Padding(
      padding: EdgeInsets.only(
        bottom:
            MediaQuery.viewInsetsOf(context).bottom +
            MediaQuery.paddingOf(context).bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: PolarisSurface(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          borderRadius: context.tokens.tileRadius + 8,
          glowColor: accent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: ink.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Icon(Icons.queue_music_rounded, color: accent, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Cola / Lista de reproducción',
                      style: type.heading?.copyWith(color: ink),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Vaciar cola',
                    color: ink.withValues(alpha: 0.70),
                    onPressed: queue.isEmpty ? null : controller.clearQueue,
                    icon: const Icon(Icons.delete_sweep_outlined, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    color: ink.withValues(alpha: 0.70),
                    onPressed: onClose,
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Flexible(
                child: _QueueList(
                  queue: queue,
                  index: index,
                  playing: playing,
                  controller: controller,
                  accent: accent,
                  padBottom: 4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hoja del cierre inferior: muestra otras pistas del artista ya presentes en
/// la cola y agrupa las acciones secundarias que antes saturaban la vista.
class _MoreFromArtistSheet extends ConsumerWidget {
  const _MoreFromArtistSheet({
    required this.controller,
    required this.track,
    required this.accent,
    required this.onClose,
  });

  final PlayerController controller;
  final Track track;
  final Color accent;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<Track> queue = ref.watch(
      playerControllerProvider.select(
        (PlayerUiState s) => s.playback.activeQueue,
      ),
    );
    final bool playing = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.playing),
    );
    final AppThemeConfig config = ref.watch(themeConfigProvider);
    final NowPlayingStudioResolver studio = ref.watch(
      nowPlayingStudioResolverProvider,
    );
    final Widget? volumeSlot = _buildStudioVolumeSlot(
      controller: controller,
      accent: config.usesDynamicPalette ? accent : config.volumeColor,
      studio: studio,
    );
    final Color ink = context.onPanel;
    final _PlayerType type = _PlayerType.of(context);
    final String artist = track.artist.trim();
    final List<MapEntry<int, Track>> sameArtist = queue
        .asMap()
        .entries
        .where(
          (MapEntry<int, Track> entry) =>
              artist.isNotEmpty &&
              entry.value.id != track.id &&
              entry.value.artist.trim().toLowerCase() == artist.toLowerCase(),
        )
        .take(4)
        .toList();

    return Padding(
      padding: EdgeInsets.only(
        bottom:
            MediaQuery.viewInsetsOf(context).bottom +
            MediaQuery.paddingOf(context).bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: PolarisSurface(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          borderRadius: context.tokens.tileRadius + 8,
          glowColor: accent,
          child: SingleChildScrollView(
            child: Column(
              key: const ValueKey<String>('player-more-sheet'),
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: ink.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Icon(Icons.person_outline_rounded, color: accent, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            'Más del artista',
                            style: type.heading?.copyWith(color: ink),
                          ),
                          if (artist.isNotEmpty)
                            Text(
                              artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: type.caption?.copyWith(
                                color: ink.withValues(alpha: 0.68),
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cerrar',
                      color: ink.withValues(alpha: 0.70),
                      onPressed: onClose,
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (sameArtist.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      'No hay más pistas de este artista en la cola.',
                      textAlign: TextAlign.center,
                      style: type.caption?.copyWith(
                        color: ink.withValues(alpha: 0.62),
                      ),
                    ),
                  )
                else
                  ...sameArtist.map(
                    (MapEntry<int, Track> entry) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.music_note_rounded,
                        color: accent,
                        size: 20,
                      ),
                      title: Text(
                        entry.value.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.body?.copyWith(
                          color: ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        entry.value.album,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.caption?.copyWith(
                          color: ink.withValues(alpha: 0.62),
                        ),
                      ),
                      onTap: () {
                        Navigator.of(context).pop();
                        controller.playAt(entry.key);
                      },
                    ),
                  ),
                const SizedBox(height: 6),
                _PlayerTools(accent: accent, playing: playing),
                if (volumeSlot != null) ...<Widget>[
                  const SizedBox(height: 6),
                  volumeSlot,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Barra superior limpia: `<` a la izquierda, álbum en el centro y ⋮ a la
/// derecha. Las acciones de la pista se agrupan en el mismo renglón para no
/// repartir botones por la pantalla.
class _PlayerTopBar extends ConsumerWidget {
  const _PlayerTopBar({
    required this.track,
    required this.accent,
    required this.hasTrack,
    this.android = false,
    required this.onBack,
    required this.moreControls,
  });

  final Track track;
  final Color accent;
  final bool hasTrack;
  final bool android;
  final VoidCallback onBack;
  final Widget moreControls;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final _PlayerType type = _PlayerType.of(context);
    final String album =
        !hasTrack || track.album.isEmpty || track.album == 'Desconocido'
        ? 'Álbum'
        : track.album;

    return Padding(
      key: const ValueKey<String>('player-top-bar'),
      padding: android
          ? const EdgeInsets.fromLTRB(6, 2, 6, 0)
          : const EdgeInsets.fromLTRB(8, 10, 8, 0),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          // El álbum ocupa solo el hueco entre los botones laterales. Sin este
          // límite, un título largo podía deslizarse por debajo del ⋮ en
          // ventanas estrechas aunque el texto siguiera centrado.
          final double albumWidth = math.min(
            220,
            math.max(72, constraints.maxWidth - (android ? 160 : 192)),
          );
          return SizedBox(
            height: android ? 44 : 48,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: albumWidth),
                  child: Text(
                    album,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.album?.copyWith(color: context.inkAlpha(0.72)),
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    tooltip: 'Volver',
                    iconSize: 22,
                    padding: android ? EdgeInsets.zero : null,
                    constraints: android
                        ? const BoxConstraints.tightFor(width: 44, height: 44)
                        : null,
                    onPressed: onBack,
                    icon: Icon(
                      Icons.arrow_back_ios_new_rounded,
                      color: context.inkAlpha(0.82),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      IconButton(
                        tooltip: 'Propiedades de la pista',
                        iconSize: 20,
                        padding: android ? EdgeInsets.zero : null,
                        constraints: android
                            ? const BoxConstraints.tightFor(
                                width: 44,
                                height: 44,
                              )
                            : null,
                        onPressed: hasTrack
                            ? () => TrackPropertiesModal.show(
                                context: context,
                                track: track,
                                accent: accent,
                                technicalInfo: ref
                                    .read(audioEngineProvider)
                                    .readTechnicalInfo(),
                              )
                            : null,
                        icon: Icon(
                          Icons.info_outline_rounded,
                          size: 19,
                          color: hasTrack ? accent : context.inkAlpha(0.35),
                        ),
                      ),
                      moreControls,
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

String _technicalLabelFor(Track track) {
  if (track.isOnline) return '';
  final List<String> parts = <String>[];
  final String format = track.format.trim();
  if (format.isNotEmpty) parts.add(format.toUpperCase());
  final int bitrate = track.bitrate ?? 0;
  if (bitrate > 0) {
    final double kbps = bitrate > 10000 ? bitrate / 1000 : bitrate.toDouble();
    parts.add('${kbps.toStringAsFixed(kbps >= 100 ? 0 : 1)} kbps');
  }
  final int sampleRate = track.sampleRate ?? 0;
  if (sampleRate > 0) {
    final double khz = sampleRate / 1000;
    parts.add('${khz.toStringAsFixed(khz == khz.roundToDouble() ? 0 : 1)} kHz');
  }
  return parts.join(' · ');
}

Widget _maybeOpacity(double opacity, Widget child) {
  final double safe = NowPlayingStudioResolver.clampOpacity(opacity);
  return safe >= 1.0 ? child : Opacity(opacity: safe, child: child);
}

Widget _buildStudioOriginBadge({
  required Track track,
  required Color accent,
  required NowPlayingStudioResolver studio,
}) {
  Widget badge = _TrackOriginBadge(track: track, accent: accent);
  badge = _maybeOpacity(studio.originBadgeOpacity, badge);
  if (studio.originBadgeScale != 1.0) {
    badge = Transform.scale(scale: studio.originBadgeScale, child: badge);
  }
  return badge;
}

Widget? _buildStudioVolumeSlot({
  required PlayerController controller,
  required Color accent,
  required NowPlayingStudioResolver studio,
}) {
  if (!studio.volumeVisible) return null;
  Widget row = _VolumeRow(controller: controller, accent: accent);
  if (studio.volumeScale != 1.0) {
    row = Transform.scale(
      scale: studio.volumeScale.clamp(0.8, 1.2).toDouble(),
      child: row,
    );
  }
  return ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 40),
    child: _maybeOpacity(studio.volumeOpacity, row),
  );
}

TextStyle? _studioTextStyle(TextStyle? base, double scale, {Color? color}) {
  if (base == null) return null;
  final double? size = base.fontSize;
  return base.copyWith(
    color: color ?? base.color,
    fontSize: size == null ? null : (size * scale).clamp(8.0, 72.0).toDouble(),
  );
}

/// Título y artista centrados bajo la carátula.
class _TrackInfo extends StatelessWidget {
  const _TrackInfo({
    required this.track,
    required this.accent,
    required this.hasTrack,
    required this.narrow,
    required this.wide,
    this.android = false,
    this.alignStart = false,
    this.showAlbum = false,
    required this.studio,
  });

  final Track track;
  final Color accent;
  final bool hasTrack;
  final bool narrow;
  final bool wide;
  final bool android;

  /// Escritorio Windows: alinea el bloque a la izquierda en la zona derecha.
  final bool alignStart;

  /// Escritorio Windows: muestra el álbum como metadato secundario.
  final bool showAlbum;
  final NowPlayingStudioResolver studio;

  /// Solo muestra datos técnicos reales de la pista. Un archivo local con
  /// formato, bitrate o frecuencia los aporta; una pista en streaming no.
  String _technicalLabel() => _technicalLabelFor(track);

  @override
  Widget build(BuildContext context) {
    final _PlayerType type = _PlayerType.of(
      context,
      narrow: narrow,
      wide: wide,
    );
    final String technical = hasTrack && studio.metadataVisible
        ? _technicalLabel()
        : '';
    final String album = hasTrack && showAlbum ? track.album.trim() : '';
    final bool titleExplicit = studio.hasExplicitProperty(
      NowPlayingComponentId.title,
      'alignment',
    );
    final bool artistExplicit = studio.hasExplicitProperty(
      NowPlayingComponentId.artist,
      'alignment',
    );
    final bool metadataExplicit = studio.hasExplicitProperty(
      NowPlayingComponentId.metadata,
      'alignment',
    );
    final TextAlign titleAlign = alignStart && !titleExplicit
        ? TextAlign.left
        : studio.titleAlign;
    final TextAlign artistAlign = alignStart && !artistExplicit
        ? TextAlign.left
        : studio.artistAlign;
    final TextAlign metaAlign = alignStart && !metadataExplicit
        ? TextAlign.left
        : studio.metadataAlign;
    // Windows two-zone defaults to left alignment; only an explicit Studio
    // alignment adapts the cross axis and gives text full width so TextAlign
    // takes effect inside the right zone.
    final CrossAxisAlignment columnCross = !alignStart
        ? CrossAxisAlignment.center
        : switch (titleAlign) {
            TextAlign.right => CrossAxisAlignment.end,
            TextAlign.center => CrossAxisAlignment.center,
            _ => CrossAxisAlignment.start,
          };
    Widget studioText(Widget child, bool explicit) =>
        explicit ? SizedBox(width: double.infinity, child: child) : child;
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: columnCross,
        children: <Widget>[
          _maybeOpacity(
            studio.titleOpacity,
            studioText(
              Text(
                track.title,
                textAlign: titleAlign,
                maxLines: studio.titleMaxLines,
                overflow: TextOverflow.ellipsis,
                style: _studioTextStyle(
                  type.title,
                  studio.titleScale,
                  color:
                      studio.titleColor ??
                      (hasTrack ? null : context.inkAlpha(0.45)),
                ),
              ),
              titleExplicit,
            ),
          ),
          if (track.artist.isNotEmpty) ...<Widget>[
            SizedBox(height: android ? 4 : (wide ? 8 : 6)),
            studioText(
              Text(
                track.artist,
                textAlign: artistAlign,
                maxLines: studio.artistMaxLines,
                overflow: TextOverflow.ellipsis,
                style: _studioTextStyle(
                  type.artist,
                  studio.artistScale,
                  color: NowPlayingStudioResolver.resolveColorWithOpacity(
                    customColor: studio.artistColor,
                    opacity: studio.artistOpacity,
                    fallbackColor: context.ink,
                  ),
                ),
              ),
              artistExplicit,
            ),
          ],
          if (album.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            studioText(
              Text(
                album,
                key: const ValueKey<String>('player-windows-album'),
                textAlign: metaAlign,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _studioTextStyle(
                  type.meta,
                  studio.metadataScale,
                  color: context.inkAlpha(0.56),
                ),
              ),
              metadataExplicit,
            ),
          ],
          if (android) ...<Widget>[
            // Android agrupa metadatos y procedencia en una sola fila
            // centrada; si no caben, la insignia baja sin saturar.
            if (technical.isNotEmpty ||
                (hasTrack && studio.originBadgeVisible)) ...<Widget>[
              const SizedBox(height: 6),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: <Widget>[
                  if (technical.isNotEmpty)
                    Text(
                      technical,
                      textAlign: metaAlign,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _studioTextStyle(
                        type.meta,
                        studio.metadataScale,
                        color: context.inkAlpha(studio.metadataOpacity),
                      ),
                    ),
                  if (hasTrack && studio.originBadgeVisible)
                    _buildStudioOriginBadge(
                      track: track,
                      accent: accent,
                      studio: studio,
                    ),
                ],
              ),
            ],
          ] else if (alignStart) ...<Widget>[
            if (technical.isNotEmpty ||
                (hasTrack && studio.originBadgeVisible)) ...<Widget>[
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.start,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 6,
                children: <Widget>[
                  if (technical.isNotEmpty)
                    Text(
                      technical,
                      textAlign: metaAlign,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _studioTextStyle(
                        type.meta,
                        studio.metadataScale,
                        color: context.inkAlpha(studio.metadataOpacity),
                      ),
                    ),
                  if (hasTrack && studio.originBadgeVisible)
                    _buildStudioOriginBadge(
                      track: track,
                      accent: accent,
                      studio: studio,
                    ),
                ],
              ),
            ],
          ] else ...<Widget>[
            if (technical.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                technical,
                textAlign: metaAlign,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _studioTextStyle(
                  type.meta,
                  studio.metadataScale,
                  color: context.inkAlpha(studio.metadataOpacity),
                ),
              ),
            ],
            if (hasTrack && studio.originBadgeVisible) ...<Widget>[
              const SizedBox(height: 8),
              _buildStudioOriginBadge(
                track: track,
                accent: accent,
                studio: studio,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Acceso discreto a las letras, justo debajo del artista. No altera el
/// visor de letras: solo abre el mismo panel que el gesto sobre la carátula.
class _LyricsPeek extends StatelessWidget {
  const _LyricsPeek({
    required this.enabled,
    required this.onPressed,
    this.pill = false,
  });

  final bool enabled;
  final VoidCallback onPressed;
  final bool pill;

  @override
  Widget build(BuildContext context) {
    final _PlayerType type = _PlayerType.of(context);
    return TextButton.icon(
      onPressed: enabled ? onPressed : null,
      icon: Icon(Icons.lyrics_outlined, size: 17),
      label: Text('Letras', style: type.action),
      style: TextButton.styleFrom(
        foregroundColor: context.inkAlpha(pill ? 0.82 : 0.72),
        backgroundColor: pill
            ? context.ink.withValues(alpha: 0.07)
            : Colors.transparent,
        shape: pill ? const StadiumBorder() : null,
        side: pill
            ? BorderSide(color: context.ink.withValues(alpha: 0.10))
            : null,
        padding: EdgeInsets.symmetric(horizontal: pill ? 16 : 12, vertical: 4),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}

/// Badge discreto que distingue streaming, descarga y archivo local.
class _TrackOriginBadge extends StatelessWidget {
  const _TrackOriginBadge({required this.track, required this.accent});

  final Track track;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final _PlayerType type = _PlayerType.of(context);
    final (IconData icon, String label) = switch (track.origin) {
      TrackOrigin.local => (Icons.offline_pin_rounded, 'Local'),
      TrackOrigin.downloaded => (Icons.cloud_done_rounded, 'Descargada'),
      TrackOrigin.online => (Icons.cloud_queue_rounded, 'Streaming'),
    };
    final bool online = track.isOnline;
    final Color color = online ? accent : context.inkAlpha(0.64);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: (online ? accent : context.ink).withValues(
          alpha: online ? 0.14 : 0.06,
        ),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 5),
          Text(label, style: type.badge?.copyWith(color: color)),
        ],
      ),
    );
  }
}

/// Progreso del reproductor. Es el mismo en todos los temas: el tipo elegido
/// en Personalización solo decora la carátula, nunca mueve esta barra ni sus
/// tiempos. Así los controles no cambian de sitio al cambiar de tema.
class _ProgressSection extends ConsumerWidget {
  const _ProgressSection({
    required this.accent,
    required this.onSeekFraction,
    required this.studio,
    this.android = false,
  });

  final Color accent;
  final ValueChanged<double> onSeekFraction;
  final NowPlayingStudioResolver studio;
  final bool android;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Color effectiveAccent = studio.progressAccentColor ?? accent;
    return Transform.scale(
      scale: studio.progressScale,
      child: Opacity(
        opacity: studio.progressOpacity,
        child: _CleanProgress(
          accent: effectiveAccent,
          onSeekFraction: onSeekFraction,
          showTimes: studio.progressShowTimes,
          refined: android,
        ),
      ),
    );
  }
}

/// Riel limpio de altura fija con el tiempo actual a la izquierda y la
/// duración total a la derecha. Sin pulgar ni tooltip flotante: solo responde
/// al toque/arrastre y mantiene una geometría idéntica en cualquier tema.
/// Riel de progreso: responde al toque/arrastre con un pulgar visible y muestra
/// tiempos escalables. No controla reproducción; solo emite fracciones de seek.
class _CleanProgress extends ConsumerStatefulWidget {
  const _CleanProgress({
    required this.accent,
    required this.onSeekFraction,
    this.showTimes = true,
    this.refined = false,
  });

  /// Alto reservado al riel y su separación antes de los tiempos. El bloque
  /// completo añade la altura de las etiquetas, que crece con el escalado de
  /// texto del sistema en lugar de recortarlas. Android amplía el área táctil
  /// a 30 dp y engrosa el riel a 6 dp, sin cambiar la apariencia de Windows.
  static const double railArea = 24;
  static const double railHeight = 5;
  static const double labelSlot = 18;
  static const double gap = 8;

  final Color accent;
  final ValueChanged<double> onSeekFraction;
  final bool showTimes;
  final bool refined;

  double get effectiveRailArea => refined ? 30 : railArea;
  double get effectiveRailHeight => refined ? 6 : railHeight;

  /// Altura estable a escala 1 y suficiente para textos ampliados.
  static double heightFor(
    BuildContext context,
    TextStyle? labelStyle, {
    double railArea = railArea,
  }) {
    final double fontSize = labelStyle?.fontSize ?? 11;
    final double scaled = MediaQuery.textScalerOf(context).scale(fontSize);
    return railArea +
        gap +
        math.max(labelSlot, scaled * ((labelStyle?.height ?? 1.2) + 0.3));
  }

  @override
  ConsumerState<_CleanProgress> createState() => _CleanProgressState();
}

class _CleanProgressState extends ConsumerState<_CleanProgress> {
  double? _dragFraction;
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final Duration position = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.playback.position),
    );
    final Duration duration = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.playback.duration),
    );
    final bool buffering = ref.watch(
      playerControllerProvider.select(
        (PlayerUiState s) => s.playback.buffering,
      ),
    );
    final double totalMs = duration.inMilliseconds.toDouble();
    final bool canSeek = totalMs > 0;
    final double played = !canSeek
        ? 0
        : (position.inMilliseconds / totalMs).clamp(0.0, 1.0);
    final double shown = _dragFraction ?? played;
    final Duration shownPosition = !canSeek || _dragFraction == null
        ? position
        : Duration(milliseconds: (totalMs * _dragFraction!).round());
    final _PlayerType type = _PlayerType.of(context);
    final TextStyle? timeStyle = type.numeric?.copyWith(
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    final String semanticsValue = !canSeek
        ? 'Duración desconocida'
        : '${Formatters.duration(shownPosition)} de ${Formatters.duration(duration)}';

    return SizedBox(
      height: _CleanProgress.heightFor(
        context,
        timeStyle,
        railArea: widget.effectiveRailArea,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            height: widget.effectiveRailArea,
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double width = constraints.maxWidth;

                void seek(double localDx) {
                  if (width <= 0 || !canSeek) return;
                  final double fraction = (localDx / width).clamp(0.0, 1.0);
                  setState(() => _dragFraction = fraction);
                  widget.onSeekFraction(fraction);
                }

                void endSeek() {
                  if (_dragFraction != null) {
                    setState(() => _dragFraction = null);
                  }
                }

                final bool activeThumb = _dragFraction != null || _hovering;
                final double thumbDiameter = widget.refined
                    ? (activeThumb ? 14 : 11)
                    : (activeThumb ? 12 : 10);
                final double thumbLeft = width <= 0
                    ? 0
                    : (shown * width - thumbDiameter / 2).clamp(
                        0.0,
                        math.max(0.0, width - thumbDiameter),
                      );

                return Semantics(
                  slider: true,
                  enabled: canSeek,
                  label: 'Posición de reproducción',
                  value: semanticsValue,
                  child: MouseRegion(
                    cursor: canSeek
                        ? SystemMouseCursors.click
                        : SystemMouseCursors.basic,
                    onEnter: (_) => setState(() => _hovering = true),
                    onExit: (_) => setState(() {
                      _hovering = false;
                    }),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: canSeek
                          ? (TapDownDetails details) =>
                                seek(details.localPosition.dx)
                          : null,
                      onHorizontalDragStart: canSeek
                          ? (DragStartDetails details) =>
                                seek(details.localPosition.dx)
                          : null,
                      onHorizontalDragUpdate: canSeek
                          ? (DragUpdateDetails details) =>
                                seek(details.localPosition.dx)
                          : null,
                      onHorizontalDragEnd: canSeek ? (_) => endSeek() : null,
                      onHorizontalDragCancel: canSeek ? endSeek : null,
                      onTapUp: canSeek ? (_) => endSeek() : null,
                      onTapCancel: canSeek ? endSeek : null,
                      child: Center(
                        child: SizedBox(
                          height: widget.effectiveRailArea,
                          width: double.infinity,
                          child: Stack(
                            clipBehavior: Clip.none,
                            alignment: Alignment.centerLeft,
                            children: <Widget>[
                              Positioned(
                                left: 0,
                                right: 0,
                                top:
                                    (widget.effectiveRailArea -
                                        widget.effectiveRailHeight) /
                                    2,
                                height: widget.effectiveRailHeight,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: context.inkAlpha(0.12),
                                    borderRadius: BorderRadius.circular(
                                      widget.effectiveRailHeight / 2,
                                    ),
                                  ),
                                ),
                              ),
                              if (buffering && canSeek)
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  top:
                                      (widget.effectiveRailArea -
                                          widget.effectiveRailHeight) /
                                      2,
                                  height: widget.effectiveRailHeight,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(
                                      widget.effectiveRailHeight / 2,
                                    ),
                                    child: LinearProgressIndicator(
                                      minHeight: widget.effectiveRailHeight,
                                      backgroundColor: Colors.transparent,
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        widget.accent.withValues(alpha: 0.18),
                                      ),
                                    ),
                                  ),
                                ),
                              Positioned(
                                left: 0,
                                top:
                                    (widget.effectiveRailArea -
                                        widget.effectiveRailHeight) /
                                    2,
                                height: widget.effectiveRailHeight,
                                width: math.max(
                                  canSeek ? widget.effectiveRailHeight : 0,
                                  shown * width,
                                ),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: <Color>[
                                        widget.accent,
                                        Color.lerp(
                                              widget.accent,
                                              context.ink,
                                              0.22,
                                            ) ??
                                            widget.accent,
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(
                                      widget.effectiveRailHeight / 2,
                                    ),
                                  ),
                                ),
                              ),
                              if (canSeek)
                                Positioned(
                                  left: thumbLeft,
                                  top:
                                      (widget.effectiveRailArea -
                                          thumbDiameter) /
                                      2,
                                  width: thumbDiameter,
                                  height: thumbDiameter,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: context.tokens.panelOverlay,
                                      border: Border.all(
                                        color: widget.accent,
                                        width: 2,
                                      ),
                                      boxShadow: <BoxShadow>[
                                        BoxShadow(
                                          color: widget.accent.withValues(
                                            alpha: _dragFraction != null
                                                ? 0.28
                                                : 0.16,
                                          ),
                                          blurRadius: 6,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: _CleanProgress.gap),
          if (widget.showTimes)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                // En ventanas muy estrechas con texto muy ampliado los tiempos
                // se reducen lo justo para seguir completos antes que desbordar.
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      Formatters.duration(shownPosition),
                      maxLines: 1,
                      style: timeStyle?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: widget.accent,
                      ),
                    ),
                  ),
                ),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      canSeek ? Formatters.duration(duration) : '--:--',
                      maxLines: 1,
                      style: timeStyle?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: context.inkAlpha(0.54),
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _TransportControls extends ConsumerWidget {
  const _TransportControls({
    required this.controller,
    required this.accent,
    required this.hasTrack,
    required this.studio,
    this.android = false,
  });

  final PlayerController controller;
  final Color accent;
  final bool hasTrack;
  final NowPlayingStudioResolver studio;
  final bool android;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool playing = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.playing),
    );
    final bool buffering = ref.watch(
      playerControllerProvider.select(
        (PlayerUiState s) => s.playback.buffering,
      ),
    );
    final bool shuffle = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.playback.shuffle),
    );
    final RepeatMode repeat = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.playback.repeat),
    );

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // Los cuatro botones laterales ocupan 48 dp cada uno y el halo del
        // botón central añade 10 dp al disco. En ventanas estrechas (320 dp)
        // el disco cede tamaño para que los cinco controles sigan en una sola
        // fila sin desbordar.
        final double available = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 360;
        // Android Ambient Premium: play/pausa protagonista (64 dp) y
        // secundarios más ligeros; los cinco controles conservan su área
        // táctil de 48 dp. Windows mantiene sus tamaños originales.
        final double playBase = android ? 64 : 68;
        final double playDiameter =
            NowPlayingStudioResolver.resolvePlayPauseDiameter(
              math
                  .min(playBase, math.max(44, available - 48 * 4 - 14))
                  .toDouble(),
              studio.transportPlayPauseSizeScale,
            );
        final double secondaryIcon = android ? 22 : 24;
        final double skipIcon = android ? 34 : 32;
        return Row(
          key: const ValueKey<String>('player-transport'),
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            if (studio.shuffleVisible)
              Opacity(
                opacity: studio.shuffleOpacity,
                child: TactileIconButton(
                  tooltip: 'Aleatorio',
                  iconSize: (secondaryIcon * studio.shuffleSizeScale).clamp(
                    18,
                    32,
                  ),
                  onPressed: controller.toggleShuffle,
                  icon: Icons.shuffle_rounded,
                  color: shuffle ? accent : context.inkAlpha(0.54),
                  echoColor: accent,
                  enabled: hasTrack,
                ),
              ),
            Opacity(
              opacity: studio.transportPreviousOpacity,
              child: TactileIconButton(
                tooltip: 'Anterior',
                iconSize: (skipIcon * studio.transportPreviousSizeScale).clamp(
                  24,
                  40,
                ),
                echoColor: accent,
                haptic: true,
                onPressed: controller.previous,
                icon: Icons.skip_previous_rounded,
                enabled: hasTrack,
              ),
            ),
            _PlayPauseButton(
              playing: playing,
              buffering: buffering,
              accent: accent,
              onPressed: controller.togglePlay,
              enabled: hasTrack,
              diameter: playDiameter,
              emphasis: studio.transportPlayPauseEmphasis,
            ),
            Opacity(
              opacity: studio.transportNextOpacity,
              child: TactileIconButton(
                tooltip: 'Siguiente',
                iconSize: (skipIcon * studio.transportNextSizeScale).clamp(
                  24,
                  40,
                ),
                echoColor: accent,
                haptic: true,
                onPressed: controller.next,
                icon: Icons.skip_next_rounded,
                enabled: hasTrack,
              ),
            ),
            if (studio.repeatVisible)
              Opacity(
                opacity: studio.repeatOpacity,
                child: TactileIconButton(
                  tooltip: _repeatLabel(repeat),
                  iconSize: (secondaryIcon * studio.repeatSizeScale).clamp(
                    18,
                    32,
                  ),
                  onPressed: controller.cycleRepeat,
                  icon: repeat == RepeatMode.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  color: repeat == RepeatMode.off
                      ? context.inkAlpha(0.54)
                      : accent,
                  echoColor: accent,
                  enabled: hasTrack,
                ),
              ),
          ],
        );
      },
    );
  }

  String _repeatLabel(RepeatMode mode) => switch (mode) {
    RepeatMode.off => 'Repetir: desactivado',
    RepeatMode.all => 'Repetir: toda la cola',
    RepeatMode.one => 'Repetir: una canción',
  };
}

class _PlayPauseButton extends StatefulWidget {
  const _PlayPauseButton({
    required this.playing,
    required this.buffering,
    required this.accent,
    required this.onPressed,
    this.enabled = true,
    this.diameter = 68,
    this.emphasis = 1.0,
  });

  final bool playing;
  final bool buffering;
  final Color accent;
  final VoidCallback onPressed;
  final bool enabled;

  /// Peso visual del disco principal (1.0 = aspecto actual).
  final double emphasis;

  /// Diámetro del disco central. Se reduce en ventanas muy estrechas para
  /// mantener los cinco controles en la misma fila.
  final double diameter;

  @override
  State<_PlayPauseButton> createState() => _PlayPauseButtonState();
}

class _PlayPauseButtonState extends State<_PlayPauseButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: widget.playing ? 'Pausar' : 'Reproducir',
      child: MotionScale(
        scale: _pressed ? 1 - (0.03 + 0.07 * context.motion.intensity) : 1,
        category: MotionCategory.gestures,
        duration: const Duration(milliseconds: 130),
        child: GestureDetector(
          onTapDown: (_) => _setPressed(true),
          onTapUp: (_) => _setPressed(false),
          onTapCancel: () => _setPressed(false),
          onTap: widget.enabled
              ? () {
                  unawaited(HapticFeedback.lightImpact());
                  widget.onPressed();
                }
              : null,
          // La sombra ya no se interpola: un halo con Opacity y la escala del
          // botón bastan para la respuesta táctil sin repintar el blur.
          child: Opacity(
            opacity: widget.enabled
                ? widget.emphasis.clamp(0.5, 1.0).toDouble()
                : 0.45,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                IgnorePointer(
                  child: MotionFade(
                    opacity: _pressed ? 0.55 : 1,
                    category: MotionCategory.gestures,
                    duration: const Duration(milliseconds: 240),
                    child: Container(
                      width: widget.diameter + 10,
                      height: widget.diameter + 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.accent.withValues(alpha: 0.20),
                      ),
                    ),
                  ),
                ),
                Container(
                  width: widget.diameter,
                  height: widget.diameter,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[
                        Color.lerp(widget.accent, context.ink, 0.22) ??
                            widget.accent,
                        widget.accent,
                      ],
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: widget.accent.withValues(alpha: 0.40),
                        blurRadius: 22,
                        spreadRadius: 2,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: context.motion.duration(
                        const Duration(milliseconds: 200),
                      ),
                      transitionBuilder:
                          (Widget child, Animation<double> animation) =>
                              ScaleTransition(
                                scale: Tween<double>(
                                  begin: 0.6,
                                  end: 1,
                                ).animate(animation),
                                child: FadeTransition(
                                  opacity: animation,
                                  child: child,
                                ),
                              ),
                      child: widget.buffering
                          ? SizedBox(
                              key: ValueKey<String>('buffering'),
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: ColorMath.onColor(widget.accent),
                              ),
                            )
                          : Icon(
                              widget.playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              key: ValueKey<bool>(widget.playing),
                              size: widget.diameter * 0.56,
                              color: ColorMath.onColor(widget.accent),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VolumeRow extends ConsumerWidget {
  const _VolumeRow({required this.controller, required this.accent});

  final PlayerController controller;
  final Color accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final double speed = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.playback.speed),
    );

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        // Con ventana ancha se mantiene la composición original. Al reducirla
        // se compactan los huecos y, si apenas queda sitio, los controles
        // secundarios bajan a una segunda línea en lugar de asfixiar el riel.
        const double comfortableWidth = 560;
        const double compactWidth = 300;
        final bool stacked = width.isFinite && width < compactWidth;
        final bool compact =
            width.isFinite && width < comfortableWidth && !stacked;
        final double outerGap = compact ? 8 : 12;
        final double innerGap = compact || stacked ? 5 : 8;

        List<Widget> trailing() => <Widget>[
          if (!stacked) SizedBox(width: outerGap),
          _SpeedMenu(speed: speed, onChanged: controller.setSpeed),
          SizedBox(width: innerGap),
          _ABLoopButton(controller: controller, accent: accent),
          SizedBox(width: innerGap),
          _SleepMenu(controller: controller),
        ];

        Widget slider() => VolumeSlider(
          controller: controller,
          accent: accent,
          compact: compact || stacked,
        );

        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              slider(),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: trailing(),
              ),
            ],
          );
        }

        return Row(
          children: <Widget>[
            Expanded(child: slider()),
            ...trailing(),
          ],
        );
      },
    );
  }
}

/// Repetidor A-B: marca el inicio y el final del fragmento a repetir.
class _ABLoopButton extends ConsumerWidget {
  const _ABLoopButton({required this.controller, required this.accent});

  final PlayerController controller;
  final Color accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Duration? a = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.loopA),
    );
    final Duration? b = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.loopB),
    );
    final bool active = a != null && b != null && b > a;
    // El botón tiene el volumen a la izquierda y el ecualizador justo debajo.
    // 'over' + desplazamiento negativo abre el menú por encima de la fila.
    final int itemCount = 2 + ((a != null || b != null) ? 1 : 0);

    return PopupMenuButton<String>(
      tooltip: 'Repetidor A-B',
      position: PopupMenuPosition.over,
      offset: Offset(0, -(itemCount * kMinInteractiveDimension + 24)),
      icon: Icon(
        Icons.repeat_on_rounded,
        size: 20,
        color: active ? accent : context.inkAlpha(0.54),
      ),
      onSelected: (String action) {
        switch (action) {
          case 'a':
            controller.markLoopA();
            break;
          case 'b':
            controller.markLoopB();
            break;
          case 'clear':
            controller.clearLoop();
            break;
        }
      },
      itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'a',
          child: Text(a == null ? 'Marcar A' : 'A: ${_format(a)}'),
        ),
        PopupMenuItem<String>(
          value: 'b',
          child: Text(b == null ? 'Marcar B' : 'B: ${_format(b)}'),
        ),
        if (a != null || b != null)
          const PopupMenuItem<String>(
            value: 'clear',
            child: Text('Desactivar'),
          ),
      ],
    );
  }

  static String _format(Duration value) {
    final int minutes = value.inMinutes;
    final int seconds = value.inSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }
}

class _SpeedMenu extends StatelessWidget {
  const _SpeedMenu({required this.speed, required this.onChanged});

  final double speed;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    const List<double> values = <double>[0.5, 0.75, 1, 1.25, 1.5, 1.75, 2];
    final _PlayerType type = _PlayerType.of(context);
    return PopupMenuButton<double>(
      tooltip: 'Velocidad de reproducción',
      onSelected: onChanged,
      itemBuilder: (BuildContext context) => values
          .map(
            (double value) => PopupMenuItem<double>(
              value: value,
              child: Text(
                value == 1 ? 'Normal (1.0Ã—)' : '${value.toString()}Ã—',
              ),
            ),
          )
          .toList(growable: false),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Text(
          '${speed.toStringAsFixed(speed == speed.roundToDouble() ? 1 : 2)}Ã—',
          style: type.numeric?.copyWith(
            color: context.inkAlpha(0.72),
            fontWeight: FontWeight.w600,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

class _SleepPreference {
  const _SleepPreference(this.minutes, this.fadeSeconds);

  final int minutes;
  final int fadeSeconds;
}

class _SleepMenu extends ConsumerWidget {
  const _SleepMenu({required this.controller});

  final PlayerController controller;

  Future<_SleepPreference?> _askCustomSleep(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final SettingsService settings = ref.read(settingsServiceProvider);
    final TextEditingController minutes = TextEditingController(
      text: '${settings.sleepTimerDefaultMinutes}',
    );
    final TextEditingController fade = TextEditingController(
      text: '${settings.sleepFadeSeconds}',
    );
    try {
      return await showDialog<_SleepPreference>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: Text('Temporizador personalizado'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                controller: minutes,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                decoration: InputDecoration(
                  labelText: 'Minutos',
                  helperText: 'Entre 1 y 480',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: fade,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                decoration: InputDecoration(
                  labelText: 'Fundido final (segundos)',
                  helperText: 'Entre 1 y 30',
                ),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                final int value = int.tryParse(minutes.text.trim()) ?? 0;
                final int seconds = int.tryParse(fade.text.trim()) ?? 0;
                if (value < 1 || seconds < 1) return;
                Navigator.of(context).pop(
                  _SleepPreference(value.clamp(1, 480), seconds.clamp(1, 30)),
                );
              },
              child: Text('Aplicar'),
            ),
          ],
        ),
      );
    } finally {
      minutes.dispose();
      fade.dispose();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool active = ref.watch(
      playerControllerProvider.select(
        (PlayerUiState s) => s.sleepRemaining != null || s.sleepEndsAtTrack,
      ),
    );
    return PopupMenuButton<String>(
      tooltip: 'Temporizador de sueño',
      onSelected: (String value) {
        switch (value) {
          case '15':
            controller.startSleepTimer(const Duration(minutes: 15));
          case '30':
            controller.startSleepTimer(const Duration(minutes: 30));
          case '45':
            controller.startSleepTimer(const Duration(minutes: 45));
          case '60':
            controller.startSleepTimer(const Duration(minutes: 60));
          case 'custom':
            unawaited(() async {
              final _SleepPreference? pref = await _askCustomSleep(
                context,
                ref,
              );
              if (pref == null || !context.mounted) return;
              await controller.setSleepPreferences(
                minutes: pref.minutes,
                fadeSeconds: pref.fadeSeconds,
              );
              controller.startSleepTimer(
                Duration(minutes: pref.minutes),
                fade: Duration(seconds: pref.fadeSeconds),
              );
            }());
          case 'track':
            controller.sleepAtEndOfTrack();
          case 'cancel':
            controller.cancelSleepTimer();
        }
      },
      itemBuilder: (BuildContext context) => const <PopupMenuEntry<String>>[
        PopupMenuItem<String>(value: '15', child: Text('15 minutos')),
        PopupMenuItem<String>(value: '30', child: Text('30 minutos')),
        PopupMenuItem<String>(value: '45', child: Text('45 minutos')),
        PopupMenuItem<String>(value: '60', child: Text('60 minutos')),
        PopupMenuItem<String>(value: 'custom', child: Text('Personalizado…')),
        PopupMenuDivider(),
        PopupMenuItem<String>(
          value: 'track',
          child: Text('Al terminar la pista'),
        ),
        PopupMenuItem<String>(value: 'cancel', child: Text('Cancelar')),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Icon(
          active ? Icons.bedtime_rounded : Icons.bedtime_outlined,
          size: 20,
          color: active ? context.accent : context.inkAlpha(0.54),
        ),
      ),
    );
  }
}

class _SleepBadge extends ConsumerWidget {
  const _SleepBadge({required this.controller});

  final PlayerController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Duration? remaining = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.sleepRemaining),
    );
    final bool endsAtTrack = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.sleepEndsAtTrack),
    );

    if (remaining == null && !endsAtTrack) return const SizedBox.shrink();
    final _PlayerType type = _PlayerType.of(context);

    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(Icons.bedtime_rounded, size: 14, color: context.inkAlpha(0.54)),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              endsAtTrack || remaining == null
                  ? 'Se pausará al terminar la pista'
                  : 'Se pausará en ${Formatters.duration(remaining)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.caption?.copyWith(color: context.inkAlpha(0.60)),
            ),
          ),
          TextButton(
            onPressed: controller.cancelSleepTimer,
            child: Text('Cancelar'),
          ),
        ],
      ),
    );
  }
}

/// Fila de herramientas de la hoja inferior: ecualizador, salida y modo puro.
/// La cola vive en la fila baja del reproductor. Todas comparten tamaño, color
/// y separación; las barras del ecualizador solo se mueven mientras reproduce
/// y el perfil de movimiento lo permite.
class _PlayerTools extends ConsumerStatefulWidget {
  const _PlayerTools({required this.accent, required this.playing});

  final Color accent;
  final bool playing;

  @override
  ConsumerState<_PlayerTools> createState() => _PlayerToolsState();
}

class _PlayerToolsState extends ConsumerState<_PlayerTools>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bars = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  /// Se cachea fuera del builder: `context.motion` es barato, pero crear la
  /// dependencia 60 veces/s es innecesario.
  double _intensity = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _intensity = context.motion.intensity;
    final Duration duration = context.motion.duration(
      const Duration(milliseconds: 900),
      category: MotionCategory.ambient,
    );
    _bars.duration = duration == Duration.zero
        ? const Duration(milliseconds: 1)
        : duration;
    _sync();
  }

  @override
  void didUpdateWidget(covariant _PlayerTools oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing) _sync();
  }

  void _sync() {
    final bool animate = context.ambientMotionAllowed(playing: widget.playing);
    if (animate && !_bars.isAnimating) {
      _bars.repeat();
    } else if (!animate && _bars.isAnimating) {
      _bars.stop();
    }
  }

  @override
  void dispose() {
    _bars.dispose();
    super.dispose();
  }

  Widget _tool({
    required String tooltip,
    required Widget icon,
    required VoidCallback onPressed,
    Color? color,
  }) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      color: color ?? context.inkAlpha(0.68),
      icon: SizedBox(width: 20, height: 20, child: icon),
      style: IconButton.styleFrom(
        minimumSize: const Size(40, 40),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Color accent = widget.accent;
    final bool pure = ref.watch(
      equalizerControllerProvider.select((s) => s.pure),
    );
    final output = ref.watch(
      audioOutputSelectionProvider.select((s) => s.state),
    );
    final Widget equalizerIcon = AnimatedBuilder(
      animation: _bars,
      child: const Icon(Icons.graphic_eq_rounded, size: 20),
      builder: (BuildContext context, Widget? child) {
        if (!_bars.isAnimating) return child ?? const SizedBox.shrink();
        return CustomPaint(
          painter: _EqualizerBarsPainter(
            phase: _bars.value,
            color: accent,
            intensity: _intensity,
          ),
        );
      },
    );

    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 10,
      runSpacing: 2,
      children: <Widget>[
        _tool(
          tooltip: 'Ecualizador',
          icon: equalizerIcon,
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (BuildContext context) => Scaffold(
                appBar: AppBar(title: const Text('Ecualizador')),
                body: const EqualizerScreen(),
              ),
            ),
          ),
        ),
        _tool(
          tooltip: 'Salida de audio: ${output.selected.label}',
          icon: const Icon(Icons.speaker_outlined, size: 20),
          onPressed: () => unawaited(AudioOutputSheet.show(context)),
        ),
        _tool(
          tooltip: pure ? 'Puro activo' : 'Modo puro',
          icon: Icon(
            pure ? Icons.filter_alt_off : Icons.filter_alt_outlined,
            size: 20,
          ),
          color: pure ? accent : null,
          onPressed: () =>
              ref.read(equalizerControllerProvider.notifier).togglePure(),
        ),
      ],
    );
  }
}

/// Menú ⋮ de la cabecera: solo navegación entre secciones. Los controles de
/// audio viven en la hoja que abre el cierre inferior del reproductor.
class _SectionMenu extends ConsumerWidget {
  const _SectionMenu({
    super.key,
    required this.accent,
    required this.onNavigate,
  });

  final Color accent;
  final ValueChanged<AppSection> onNavigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppSection selected = ref.watch(appSectionProvider);
    final DesignLanguage language = context.tokens.designLanguage;

    return PopupMenuButton<String>(
      tooltip: 'Más controles del reproductor',
      color: context.tokens.panelOverlay,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: context.tokens.panelBorder),
      ),
      icon: Icon(
        Icons.more_vert_rounded,
        size: 22,
        color: context.inkAlpha(0.62),
      ),
      onSelected: (String action) {
        final String name = action.substring('section:'.length);
        onNavigate(
          AppSection.values.firstWhere(
            (AppSection section) => section.name == name,
          ),
        );
      },
      itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
        ...AppSection.values.map(
          (AppSection section) => _sectionItem(
            context: context,
            value: 'section:${section.name}',
            icon: Icon(
              section == selected ? section.activeIcon : section.icon,
              size: 20,
            ),
            label: language.uppercaseLabels
                ? section.label.toUpperCase()
                : section.label,
            subtitle: section == selected
                ? 'Sección actual'
                : 'Ir a ${section.label}',
            accent: accent,
            selected: section == selected,
          ),
        ),
      ],
    );
  }

  PopupMenuItem<String> _sectionItem({
    required BuildContext context,
    required String value,
    required Widget icon,
    required String label,
    required String subtitle,
    required Color accent,
    bool selected = false,
  }) {
    final _PlayerType type = _PlayerType.of(context);
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: <Widget>[
          IconTheme(
            data: IconThemeData(
              color: selected ? accent : context.inkAlpha(0.72),
              size: 20,
            ),
            child: SizedBox(width: 24, child: icon),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  label,
                  style: type.body?.copyWith(
                    color: context.onSurface,
                    fontWeight: selected
                        ? FontWeight.w600
                        : type.body?.fontWeight,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.caption?.copyWith(
                    color: context.onSurface.withValues(alpha: 0.62),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EqualizerBarsPainter extends CustomPainter {
  const _EqualizerBarsPainter({
    required this.phase,
    required this.color,
    required this.intensity,
  });

  final double phase;
  final Color color;
  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    const int count = 3;
    final double width = size.width / (count * 2 - 1);
    final Paint paint = Paint()..color = color;
    for (int i = 0; i < count; i++) {
      final double wave = 0.5 + 0.5 * math.sin((phase * 2 * math.pi) + i * 1.7);
      final double height = size.height * (0.25 + 0.65 * wave * intensity);
      final double x = i * width * 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, size.height - height, width, height),
          Radius.circular(width / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _EqualizerBarsPainter old) =>
      old.phase != phase || old.color != color || old.intensity != intensity;
}

class _QueueList extends StatelessWidget {
  const _QueueList({
    required this.queue,
    required this.index,
    required this.playing,
    required this.controller,
    required this.accent,
    this.padBottom = 8,
  });

  final List<Track> queue;
  final int index;
  final bool playing;
  final PlayerController controller;
  final Color accent;
  final double padBottom;

  @override
  Widget build(BuildContext context) {
    final Color ink = context.onPanel;
    final _PlayerType type = _PlayerType.of(context);
    if (queue.isEmpty) {
      return Center(
        child: Text(
          'La cola está vacía',
          style: type.body?.copyWith(color: ink.withValues(alpha: 0.78)),
        ),
      );
    }

    return ReorderableListView.builder(
      padding: EdgeInsets.only(bottom: padBottom),
      itemCount: queue.length,
      buildDefaultDragHandles: false,
      onReorderItem: (int from, int to) {
        unawaited(HapticFeedback.selectionClick());
        controller.moveInQueue(from, to);
      },
      scrollCacheExtent: const ScrollCacheExtent.pixels(300),
      proxyDecorator: (Widget child, int index, Animation<double> animation) {
        return AnimatedBuilder(
          animation: animation,
          builder: (BuildContext context, Widget? widget) => Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(12),
            color: context.tokens.panelOverlay.withValues(alpha: 0.96),
            child: widget,
          ),
          child: child,
        );
      },
      itemBuilder: (BuildContext context, int i) {
        final Track track = queue[i];
        final bool current = i == index;
        final Widget tile = ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          tileColor: current
              ? accent.withValues(alpha: playing ? 0.16 : 0.10)
              : null,
          leading: Stack(
            alignment: Alignment.bottomRight,
            clipBehavior: Clip.none,
            children: <Widget>[
              _ArtworkImage(
                path: track.artworkPath,
                size: 38,
                shape: BoxShape.rectangle,
                radius: BorderRadius.circular(8),
                accent: accent,
              ),
              if (current)
                Positioned(
                  right: -3,
                  bottom: -3,
                  child: _NowPlayingWaves(color: accent, playing: playing),
                ),
            ],
          ),
          title: Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: type.body?.copyWith(
              fontWeight: current ? FontWeight.w600 : type.body?.fontWeight,
              color: ink,
            ),
          ),
          subtitle: Text(
            track.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: type.caption?.copyWith(color: ink.withValues(alpha: 0.74)),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Semantics(
                label: 'Arrastrar para reordenar ${track.title}',
                child: ReorderableDragStartListener(
                  index: i,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      size: 18,
                      color: ink.withValues(alpha: 0.45),
                    ),
                  ),
                ),
              ),
              Text(
                Formatters.duration(track.duration),
                style: type.numeric?.copyWith(
                  color: ink.withValues(alpha: 0.72),
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Quitar de la cola',
                color: ink.withValues(alpha: 0.88),
                icon: Icon(Icons.close_rounded, size: 16),
                onPressed: () => controller.removeFromQueue(i),
              ),
            ],
          ),
          onTap: () => controller.playAt(i),
        );

        return RepaintBoundary(
          key: ValueKey<int>(track.id),
          child: AnimatedContainer(
            duration: context.motion.duration(
              const Duration(milliseconds: 260),
            ),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              boxShadow: current && playing
                  ? <BoxShadow>[
                      BoxShadow(
                        color: accent.withValues(alpha: 0.25),
                        blurRadius: 16,
                        spreadRadius: 1,
                      ),
                    ]
                  : const <BoxShadow>[],
            ),
            child: tile,
          ),
        );
      },
    );
  }
}

/// Ondas compactas que marcan la pista activa de la cola.
///
/// El controlador solo se ejecuta mientras hay reproducción; al pausar se
/// conservan tres barras quietas para no perder la referencia visual.
class _NowPlayingWaves extends ConsumerStatefulWidget {
  const _NowPlayingWaves({required this.color, required this.playing});

  final Color color;
  final bool playing;

  @override
  ConsumerState<_NowPlayingWaves> createState() => _NowPlayingWavesState();
}

class _NowPlayingWavesState extends ConsumerState<_NowPlayingWaves>
    with SingleTickerProviderStateMixin {
  static const Duration _period = Duration(milliseconds: 900);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _period,
  );
  ValueNotifier<WindowUiState>? _window;
  bool _backgrounded = false;
  bool _ambient = true;
  Duration _scaledPeriod = _period;

  @override
  void initState() {
    super.initState();
    _window = ref.read(windowStateProvider);
    _backgrounded = _window!.value.backgrounded;
    final MotionConfig initial = ref.read(motionConfigProvider);
    _ambient = initial.ambient;
    _scaledPeriod = initial.duration(_period, category: MotionCategory.ambient);
    _window!.addListener(_onWindowChanged);
    ref.listen(motionConfigProvider, (_, MotionConfig next) {
      _scaledPeriod = next.duration(_period, category: MotionCategory.ambient);
      if (next.ambient != _ambient) {
        setState(() => _ambient = next.ambient);
      }
      _sync();
    });
    _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scaledPeriod = context.motion.duration(
      _period,
      category: MotionCategory.ambient,
    );
    _sync();
  }

  @override
  void didUpdateWidget(covariant _NowPlayingWaves oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _onWindowChanged() {
    final bool value = _window!.value.backgrounded;
    if (value == _backgrounded) return;
    setState(() => _backgrounded = value);
    _sync();
  }

  /// El ticker solo corre si hay sonido, ambiente activo y ventana visible.
  void _sync() {
    if (widget.playing &&
        _ambient &&
        !_backgrounded &&
        _scaledPeriod > Duration.zero) {
      // AnimationController exige una duración estrictamente positiva.
      final Duration period = _scaledPeriod == Duration.zero
          ? const Duration(microseconds: 1)
          : _scaledPeriod;
      if (_controller.duration != period) _controller.duration = period;
      if (!_controller.isAnimating) _controller.repeat();
    } else if (_controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _window?.removeListener(_onWindowChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: context.tokens.panelOverlay.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: widget.color.withValues(alpha: 0.35)),
            ),
          ),
          builder: (BuildContext context, Widget? child) => CustomPaint(
            foregroundPainter: _QueueWavePainter(
              phase: _controller.value,
              color: widget.color,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _QueueWavePainter extends CustomPainter {
  const _QueueWavePainter({required this.phase, required this.color});

  final double phase;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 3; i++) {
      final double wave = math.sin(phase * math.pi * 2 + i * 0.9);
      final double height = size.height * (0.42 + 0.36 * wave);
      final double x = size.width * (i + 1) / 4;
      canvas.drawLine(
        Offset(x, (size.height - height) / 2),
        Offset(x, (size.height + height) / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _QueueWavePainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.color != color;
}

// ---------------------------------------------------------------------------
// Carátula adaptativa
// ---------------------------------------------------------------------------

class _ArtworkStage extends ConsumerWidget {
  const _ArtworkStage({
    required this.track,
    required this.config,
    required this.accent,
    required this.playing,
    required this.size,
    required this.studio,
    required this.onSeekFraction,
    required this.onPrevious,
    required this.onNext,
    required this.onLyrics,
    required this.onMinimize,
    this.nextTrack,
    this.previousTrack,
  });

  final Track track;
  final AppThemeConfig config;
  final Color accent;
  final bool playing;
  final double size;
  final NowPlayingStudioResolver studio;
  final ValueChanged<double> onSeekFraction;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onLyrics;
  final VoidCallback onMinimize;

  /// Vecinos reales de la cola activa, para el preview del gesto horizontal.
  final Track? nextTrack;
  final Track? previousTrack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool ring =
        config.progressBarType == ProgressBarType.circularAroundArtwork;
    // El progreso se suscribe dentro del anillo: si se observara aquí, el tick
    // de posición (~5 Hz) reconstruiría la carátula, los gestos y el vinilo.

    // El anillo ocupa el 84 % interior: la carátula se ajusta para no
    // desbordar el círculo (el antiguo desajuste del estilo Vinilo).
    final double artSize = ring ? size * 0.84 : size;

    final ValueNotifier<WindowUiState> windowNotifier = ref.watch(
      windowStateProvider,
    );
    final bool paused = windowNotifier.value.backgrounded;
    final PlayerController controller = ref.read(
      playerControllerProvider.notifier,
    );
    final double artworkRadius = NowPlayingStudioResolver.resolveArtworkRadius(
      config.artworkRadius,
      studio.artworkCornerRadiusScale,
    );
    final Widget artwork = ValueListenableBuilder<WindowUiState>(
      valueListenable: windowNotifier,
      builder: (BuildContext context, WindowUiState state, Widget? _) {
        return switch (config.artworkShape) {
          ArtworkShape.squareRounded => _SquareArtwork(
            path: track.artworkPath,
            size: artSize,
            accent: accent,
            radius: artworkRadius,
            shadowEnabled: studio.artworkShadowEnabled,
            shadowIntensity: studio.artworkShadowIntensity,
          ),
          ArtworkShape.circle => _SquareArtwork(
            path: track.artworkPath,
            size: artSize,
            accent: accent,
            radius: artSize / 2,
            shadowEnabled: studio.artworkShadowEnabled,
            shadowIntensity: studio.artworkShadowIntensity,
          ),
          ArtworkShape.circleVinyl => _VinylArtwork(
            path: track.artworkPath,
            size: artSize,
            accent: accent,
            playing: playing,
            paused: state.backgrounded,
            animationEnabled: studio.artworkAnimationEnabled,
            shadowEnabled: studio.artworkShadowEnabled,
            shadowIntensity: studio.artworkShadowIntensity,
          ),
          ArtworkShape.vinylWave => _VinylWaveArtwork(
            path: track.artworkPath,
            size: artSize,
            accent: accent,
            radius: artworkRadius,
            shadowEnabled: studio.artworkShadowEnabled,
            shadowIntensity: studio.artworkShadowIntensity,
          ),
          ArtworkShape.card3D => _Card3DArtwork(
            path: track.artworkPath,
            size: artSize,
            accent: accent,
            radius: artworkRadius,
            shadowEnabled: studio.artworkShadowEnabled,
            shadowIntensity: studio.artworkShadowIntensity,
          ),
        };
      },
    );

    final Widget body = ring
        ? _CircularProgressRing(size: size, accent: accent, child: artwork)
        : artwork;

    // Preview plano (incluso si la carátula usa card3D): al arrastrar se ve
    // un adelanto limpio de la pista vecina sin perspectivas ni giros.
    final _PlayerType type = _PlayerType.of(context);
    Widget swipePreview(Track neighbor) => KeyedSubtree(
      key: ValueKey<String>('swipe-preview-${neighbor.id}'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _ArtworkImage(
            path: neighbor.artworkPath,
            size: artSize * 0.72,
            shape:
                config.artworkShape == ArtworkShape.circleVinyl ||
                    config.artworkShape == ArtworkShape.circle
                ? BoxShape.circle
                : BoxShape.rectangle,
            radius: BorderRadius.circular(artworkRadius),
            accent: accent,
          ),
          SizedBox(height: size * 0.035),
          Text(
            neighbor.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: type.songTitle?.copyWith(color: context.inkAlpha(0.92)),
          ),
          Text(
            neighbor.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: type.songArtist?.copyWith(color: context.inkAlpha(0.62)),
          ),
        ],
      ),
    );

    return SizedBox(
      width: size,
      height: size,
      child: ArtworkGestures(
        size: size,
        onSeekFraction: onSeekFraction,
        onPrevious: onPrevious,
        onNext: onNext,
        onLyrics: onLyrics,
        onMinimize: onMinimize,
        onVolumeDelta: (double fraction) {
          final double next = (controller.volumePercent + fraction * 100)
              .clamp(0, 100)
              .toDouble();
          unawaited(controller.setVolume(next));
        },
        accent: accent,
        seekEnabled: ring,
        playing: playing,
        paused: paused,
        nextPreview: nextTrack == null ? null : swipePreview(nextTrack!),
        previousPreview: previousTrack == null
            ? null
            : swipePreview(previousTrack!),
        child: RepaintBoundary(child: body),
      ),
    );
  }
}

/// Halo ambiental Android detrás de la carátula.
///
/// No ocupa espacio de layout: se pinta en los márgenes con `Positioned` y
/// deriva del acento de la portada. Solo se usa en la composición Android y
/// con la carátula visible; Windows y la vista de letras no lo reciben.
class _AmbientArtworkHalo extends StatelessWidget {
  const _AmbientArtworkHalo({
    required this.size,
    required this.accent,
    required this.child,
  });

  final double size;
  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final double inset = size * 0.14;
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: <Widget>[
        Positioned(
          left: -inset,
          top: -inset,
          width: size + inset * 2,
          height: size + inset * 2,
          child: IgnorePointer(
            child: KeyedSubtree(
              key: const ValueKey<String>('player-ambient-halo'),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: <Color>[
                      accent.withValues(alpha: 0.24),
                      accent.withValues(alpha: 0.08),
                      accent.withValues(alpha: 0.0),
                    ],
                    stops: const <double>[0, 0.58, 1],
                  ),
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// Halo ambiental exclusivo de Windows Ambient Premium.
///
/// Usa clave propia para mantenerse aislado del halo de Android (04C-R).
/// El gradiente se atenúa con la luminancia de la portada para evitar brillos
/// excesivos en carátulas muy claras.
class _WindowsAmbientArtworkHalo extends StatelessWidget {
  const _WindowsAmbientArtworkHalo({
    required this.size,
    required this.accent,
    required this.child,
  });

  final double size;
  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final Color tint =
        Color.lerp(accent, const Color(0xFF8B5CF6), 0.16) ?? accent;
    final double strength = (1 - tint.computeLuminance()).clamp(0.45, 1.0);
    final double inset = size * 0.22;
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: <Widget>[
        Positioned(
          left: -inset,
          top: -inset,
          width: size + inset * 2,
          height: size + inset * 2,
          child: IgnorePointer(
            child: KeyedSubtree(
              key: const ValueKey<String>('player-windows-ambient-halo'),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: <Color>[
                      tint.withValues(alpha: 0.22 * strength),
                      tint.withValues(alpha: 0.08 * strength),
                      tint.withValues(alpha: 0.0),
                    ],
                    stops: const <double>[0, 0.56, 1],
                  ),
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// Etapa de contenido del reproductor: carátula o letras expandidas.
///
/// Las letras ya no viven dentro del cuadro cuadrado de la carátula; cuando se
/// activan sustituyen a esta etapa completa. La barra de progreso y los controles
/// están fuera de este widget, por lo que nunca se cubren ni se reconstruyen.
class _PlayerStage extends ConsumerWidget {
  const _PlayerStage({
    required this.track,
    required this.config,
    required this.accent,
    required this.playing,
    required this.showLyrics,
    required this.size,
    required this.studio,
    required this.onSeekFraction,
    required this.onPrevious,
    required this.onNext,
    required this.onLyrics,
    required this.onCloseLyrics,
    required this.onMinimize,
    this.expanded = false,
  });

  final Track track;
  final AppThemeConfig config;
  final Color accent;
  final bool playing;
  final bool showLyrics;

  /// Tamaño de la carátula cuando las letras están cerradas.
  final double size;
  final NowPlayingStudioResolver studio;
  final ValueChanged<double> onSeekFraction;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onLyrics;
  final VoidCallback onCloseLyrics;
  final VoidCallback onMinimize;

  /// Las letras ocupan todo el hueco que reciben del layout superior.
  final bool expanded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Posición en el orden activo: elige las carátulas vecinas del preview de
    // gestos, también con la cola barajada.
    final int position = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.playback.index),
    );
    final List<Track> queue = ref.watch(
      playerControllerProvider.select(
        (PlayerUiState s) => s.playback.activeQueue,
      ),
    );
    final RepeatMode repeat = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.playback.repeat),
    );

    // La vista previa usa la cola en su orden real (ya barajado si toca) y
    // respeta "repetir toda". El motor puede saltar pistas no reproducibles,
    // pero para un adelanto visual basta con el vecino inmediato.
    Track? nextTrack;
    Track? previousTrack;
    if (queue.isNotEmpty) {
      final int at = position.clamp(0, queue.length - 1);
      if (repeat == RepeatMode.all) {
        nextTrack = queue[(at + 1) % queue.length];
        previousTrack = queue[(at - 1 + queue.length) % queue.length];
      } else {
        if (at + 1 < queue.length) nextTrack = queue[at + 1];
        if (at - 1 >= 0) previousTrack = queue[at - 1];
      }
    }

    final Widget child = showLyrics
        ? KeyedSubtree(
            // La clave incluye la pista: sin ella el State de LyricsPanel se
            // reutiliza al cambiar de canción y conserva scroll/índice viejo.
            key: ValueKey<String>('artwork-lyrics-${track.id}'),
            child: ExpandedLyricsView(
              track: track,
              accent: accent,
              onClose: onCloseLyrics,
            ),
          )
        : KeyedSubtree(
            key: ValueKey<String>(
              'artwork-${track.id}-${config.artworkShape.name}',
            ),
            child: _maybeOpacity(
              studio.artworkOpacity,
              _ArtworkStage(
                track: track,
                config: config,
                accent: accent,
                playing: playing,
                size: size,
                studio: studio,
                onSeekFraction: onSeekFraction,
                onPrevious: onPrevious,
                onNext: onNext,
                onLyrics: onLyrics,
                onMinimize: onMinimize,
                nextTrack: nextTrack,
                previousTrack: previousTrack,
              ),
            ),
          );

    // Cambio de pista y de carátula/letras sin transición: las claves de los
    // KeyedSubtree siguen garantizando que el Estado se reinicie, pero el
    // contenido aparece directamente. Los gestos (preview y aura) viven en
    // _ArtworkStage y no se tocan.
    return expanded ? SizedBox.expand(child: child) : child;
  }
}

/// Imagen de carátula con recorte y degradado de respaldo.
class _ArtworkImage extends StatelessWidget {
  const _ArtworkImage({
    required this.path,
    required this.size,
    required this.shape,
    required this.accent,
    this.radius,
  });

  final String? path;
  final double size;
  final BoxShape shape;
  final BorderRadius? radius;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final String? artwork = path;
    Widget content;
    // No se llama a `existsSync()`: es E/S síncrona en el hilo de UI y se
    // ejecutaba por cada fila de la cola. `errorBuilder` cubre archivos
    // movidos, borrados o corruptos sin bloquear el scroll.
    if (artwork == null || artwork.isEmpty) {
      content = _ArtworkPlaceholder(accent: accent, size: size);
    } else {
      final double ratio = MediaQuery.devicePixelRatioOf(context);
      // La carátula principal se ve grande, pero 600 px son suficientes para
      // un tile de ~300 dp incluso a 2x; decodizar 2048 px multiplicaba la RAM
      // por cuatro sin diferencias apreciables en pantalla.
      final int decodeWidth = (size * ratio).round().clamp(48, 600);
      content = Image.file(
        File(artwork),
        key: ValueKey<String>(artwork),
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: decodeWidth,
        filterQuality: FilterQuality.medium,
        errorBuilder:
            (BuildContext context, Object error, StackTrace? stackTrace) {
              return _ArtworkPlaceholder(accent: accent, size: size);
            },
      );
    }

    return SizedBox(
      width: size,
      height: size,
      child: shape == BoxShape.circle
          ? ClipOval(child: content)
          : ClipRRect(
              borderRadius: radius ?? BorderRadius.circular(24),
              child: content,
            ),
    );
  }
}

/// Portada ausente o ilegible: degradado derivado del acento y nota musical.
///
/// Unifica el estado sin carátula y el `errorBuilder` para que una ruta rota
/// no cambie el aspecto de la portada. El icono elige tinta clara u oscura
/// según el color resultante, igual que el resto de la interfaz.
class _ArtworkPlaceholder extends StatelessWidget {
  const _ArtworkPlaceholder({required this.accent, required this.size});

  final Color accent;
  final double size;

  @override
  Widget build(BuildContext context) {
    final Color deep =
        Color.lerp(accent, const Color(0xFF050308), 0.62) ?? accent;
    final Color highlight =
        Color.lerp(accent, const Color(0xFFFFFFFF), 0.18) ?? accent;
    final Color iconColor = ColorMath.onColor(
      Color.lerp(accent, const Color(0xFF050308), 0.25) ?? accent,
    ).withValues(alpha: 0.9);

    return Semantics(
      image: true,
      label: 'Sin carátula',
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.35, -0.40),
            radius: 1.25,
            colors: <Color>[
              highlight.withValues(alpha: 0.78),
              accent.withValues(alpha: 0.42),
              deep.withValues(alpha: 0.92),
            ],
          ),
        ),
        child: Center(
          child: Icon(
            Icons.music_note_rounded,
            color: iconColor,
            size: size * 0.34,
          ),
        ),
      ),
    );
  }
}

class _SquareArtwork extends StatelessWidget {
  const _SquareArtwork({
    required this.path,
    required this.size,
    required this.accent,
    required this.radius,
    this.shadowEnabled = true,
    this.shadowIntensity = 1.0,
  });

  final String? path;
  final double size;
  final Color accent;
  final double radius;
  final bool shadowEnabled;
  final double shadowIntensity;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              accent.withValues(alpha: 0.55),
              context.inkAlpha(0.05),
            ],
          ),
          boxShadow: NowPlayingStudioResolver.resolveArtworkShadows(
            <BoxShadow>[
              BoxShadow(
                color: accent.withValues(alpha: 0.28),
                blurRadius: 40,
                spreadRadius: 2,
              ),
              BoxShadow(
                color: context.tokens.shadowColor.withValues(alpha: 0.45),
                blurRadius: 28,
                offset: const Offset(0, 18),
              ),
            ],
            enabled: shadowEnabled,
            intensity: shadowIntensity,
          ),
        ),
        child: _ArtworkImage(
          path: path,
          size: size - 10,
          shape: BoxShape.rectangle,
          radius: BorderRadius.circular(math.max(radius - 5, 4)),
          accent: accent,
        ),
      ),
    );
  }
}

/// Vinyl Wave: tapa redondeada al frente y disco asomando por la derecha.
/// El detalle es estático (sin `AnimationController`): no añade trabajo por
/// fotograma y, por tanto, no interfiere con los perfiles de movimiento.
class _VinylWaveArtwork extends StatelessWidget {
  const _VinylWaveArtwork({
    required this.path,
    required this.size,
    required this.accent,
    required this.radius,
    this.shadowEnabled = true,
    this.shadowIntensity = 1.0,
  });

  final String? path;
  final double size;
  final Color accent;
  final double radius;
  final bool shadowEnabled;
  final double shadowIntensity;

  @override
  Widget build(BuildContext context) {
    final double cover = size * 0.86;
    final double disc = size * 0.66;
    final BorderRadius coverRadius = BorderRadius.circular(radius);

    return Center(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned(
              left: size * 0.66 - disc / 2,
              top: (size - disc) / 2,
              child: Container(
                width: disc,
                height: disc,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: NowPlayingStudioResolver.resolveArtworkShadows(
                    <BoxShadow>[
                      BoxShadow(
                        color: accent.withValues(alpha: 0.24),
                        blurRadius: 26,
                      ),
                      BoxShadow(
                        color: context.tokens.shadowColor.withValues(
                          alpha: 0.50,
                        ),
                        blurRadius: 20,
                        offset: const Offset(8, 12),
                      ),
                    ],
                    enabled: shadowEnabled,
                    intensity: shadowIntensity,
                  ),
                ),
                child: ClipOval(
                  child: SizedBox(
                    width: disc,
                    height: disc,
                    child: CustomPaint(
                      painter: _VinylPeekPainter(
                        accent: accent,
                        ink: context.inkAlpha(0.85),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              top: (size - cover) / 2,
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  borderRadius: coverRadius,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: <Color>[
                      accent.withValues(alpha: 0.50),
                      context.inkAlpha(0.05),
                    ],
                  ),
                  boxShadow: NowPlayingStudioResolver.resolveArtworkShadows(
                    <BoxShadow>[
                      BoxShadow(
                        color: accent.withValues(alpha: 0.26),
                        blurRadius: 32,
                        spreadRadius: 1,
                      ),
                      BoxShadow(
                        color: context.tokens.shadowColor.withValues(
                          alpha: 0.45,
                        ),
                        blurRadius: 24,
                        offset: const Offset(0, 16),
                      ),
                    ],
                    enabled: shadowEnabled,
                    intensity: shadowIntensity,
                  ),
                ),
                child: _ArtworkImage(
                  path: path,
                  size: cover - 10,
                  shape: BoxShape.rectangle,
                  radius: BorderRadius.circular(math.max(radius - 5, 4)),
                  accent: accent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Surcos y etiqueta del disco que asoma. Reutiliza dos `Paint` por repintado.
class _VinylPeekPainter extends CustomPainter {
  _VinylPeekPainter({required this.accent, required this.ink}) {
    _discPaint = Paint()..color = const Color(0xFF0B0B10);
    _groovePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = ink.withValues(alpha: 0.16);
    _labelPaint = Paint()..color = accent;
    _holePaint = Paint()..color = const Color(0xFF0B0B10);
  }

  final Color accent;
  final Color ink;
  late final Paint _discPaint;
  late final Paint _groovePaint;
  late final Paint _labelPaint;
  late final Paint _holePaint;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double r = math.min(size.width, size.height) / 2;
    canvas.drawCircle(center, r, _discPaint);
    for (int i = 0; i < 6; i++) {
      canvas.drawCircle(center, r * (0.44 + i * 0.085), _groovePaint);
    }
    canvas.drawCircle(center, r * 0.31, _labelPaint);
    canvas.drawCircle(center, r * 0.055, _holePaint);
  }

  @override
  bool shouldRepaint(covariant _VinylPeekPainter oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.ink != ink;
}

class _Card3DArtwork extends StatelessWidget {
  const _Card3DArtwork({
    required this.path,
    required this.size,
    required this.accent,
    required this.radius,
    this.shadowEnabled = true,
    this.shadowIntensity = 1.0,
  });

  final String? path;
  final double size;
  final Color accent;
  final double radius;
  final bool shadowEnabled;
  final double shadowIntensity;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0014)
          ..rotateX(0.06)
          ..rotateY(-0.09),
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            color: context.inkAlpha(0.05),
            border: Border.all(color: context.inkAlpha(0.10)),
            boxShadow: NowPlayingStudioResolver.resolveArtworkShadows(
              <BoxShadow>[
                BoxShadow(
                  color: accent.withValues(alpha: 0.24),
                  blurRadius: 46,
                  spreadRadius: 2,
                ),
                BoxShadow(
                  color: context.tokens.shadowColor.withValues(alpha: 0.55),
                  blurRadius: 34,
                  offset: const Offset(14, 20),
                ),
              ],
              enabled: shadowEnabled,
              intensity: shadowIntensity,
            ),
          ),
          child: _ArtworkImage(
            path: path,
            size: size - 12,
            shape: BoxShape.rectangle,
            radius: BorderRadius.circular(math.max(radius - 5, 4)),
            accent: accent,
          ),
        ),
      ),
    );
  }
}

/// Geometría derivada de un único centro: disco, surcos, etiqueta y brazo
/// comparten proporciones acotadas para no recortarse a ninguna resolución.
class _VinylLayout {
  const _VinylLayout({
    required this.box,
    required this.disc,
    required this.radius,
    required this.border,
    required this.label,
    required this.grooveInner,
    required this.grooveOuter,
    required this.highlightRadius,
    required this.highlightStroke,
    required this.highlightBlur,
    required this.pivot,
    required this.elbow,
    required this.stylus,
    required this.pivotRadius,
    required this.armWidth,
    required this.headLength,
    required this.headWidth,
  });

  final double box;
  final double disc;
  final double radius;
  final double border;
  final double label;
  final double grooveInner;
  final double grooveOuter;
  final double highlightRadius;
  final double highlightStroke;
  final double highlightBlur;
  final Offset pivot;
  final Offset elbow;
  final Offset stylus;
  final double pivotRadius;
  final double armWidth;
  final double headLength;
  final double headWidth;

  static _VinylLayout compute(double box) {
    final double size = box.isFinite && box > 0 ? box : 1;
    final double pad = (size * 0.02).clamp(3.0, 8.0);
    final double disc = size - 2 * pad;
    final double radius = disc / 2;
    final Offset center = Offset(size / 2, size / 2);

    final double border = (disc * 0.004).clamp(1.0, 2.0);
    final double label = disc * 0.44;
    final double labelRadius = label / 2;
    final double grooveInner = labelRadius + math.max(1.5, disc * 0.012);
    final double grooveOuter = radius - border - math.max(3, disc * 0.035);

    final double stroke = (disc * 0.02).clamp(2, 8);
    final double blur = (disc * 0.015).clamp(1.5, 6);
    final double highlight = math.min(
      disc * 0.43,
      radius - border - stroke / 2 - 2 * blur,
    );

    return _VinylLayout(
      box: size,
      disc: disc,
      radius: radius,
      border: border,
      label: label,
      grooveInner: grooveInner,
      grooveOuter: grooveOuter,
      highlightRadius: math.max(1, highlight),
      highlightStroke: stroke,
      highlightBlur: blur,
      pivot: center + Offset(0.58 * radius, -0.58 * radius),
      elbow: center + Offset(0.72 * radius, -0.18 * radius),
      stylus: center + Offset(grooveInner + disc * 0.02, 0),
      pivotRadius: (radius * 0.09).clamp(3, 10),
      armWidth: math.max(2, radius * 0.045),
      headLength: radius * 0.18,
      headWidth: radius * 0.08,
    );
  }
}

/// Vinilo con surcos, etiqueta central y brazo, centrado y sin recortes.
class _VinylArtwork extends StatefulWidget {
  const _VinylArtwork({
    required this.path,
    required this.size,
    required this.accent,
    required this.playing,
    this.paused = false,
    this.animationEnabled = true,
    this.shadowEnabled = true,
    this.shadowIntensity = 1.0,
  });

  final String? path;
  final double size;
  final Color accent;
  final bool playing;
  final bool paused;
  final bool animationEnabled;
  final bool shadowEnabled;
  final double shadowIntensity;

  @override
  State<_VinylArtwork> createState() => _VinylArtworkState();
}

class _VinylArtworkState extends State<_VinylArtwork>
    with SingleTickerProviderStateMixin {
  static const Duration _period = Duration(seconds: 14);

  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: _period,
  );

  /// La geometría solo depende del tamaño. Reutilizar la misma instancia evita
  /// que `shouldRepaint` compare por identidad y repinte los surcos con blur
  /// en cada reconstrucción del padre.
  _VinylLayout? _layout;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Duration duration = context.motion.duration(
      _period,
      category: MotionCategory.ambient,
    );
    _spin.duration = duration == Duration.zero
        ? const Duration(milliseconds: 1)
        : duration;
    _syncPlayback();
  }

  @override
  void didUpdateWidget(covariant _VinylArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing ||
        oldWidget.paused != widget.paused ||
        oldWidget.animationEnabled != widget.animationEnabled) {
      _syncPlayback();
    }
  }

  void _syncPlayback() {
    final bool animate =
        widget.animationEnabled &&
        context.ambientMotionAllowed(playing: widget.playing) &&
        !widget.paused;
    if (animate && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!animate && _spin.isAnimating) {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_layout == null || _layout!.box != widget.size) {
      _layout = _VinylLayout.compute(widget.size);
    }
    final _VinylLayout v = _layout!;
    final Color ink = context.inkAlpha(0.78);

    return Center(
      child: SizedBox(
        width: v.box,
        height: v.box,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            Container(
              width: v.disc,
              height: v.disc,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const RadialGradient(
                  colors: <Color>[
                    Color(0xFF232323),
                    Color(0xFF101010),
                    Color(0xFF040404),
                  ],
                  stops: <double>[0, 0.72, 1],
                ),
                border: Border.all(
                  color: ink.withValues(alpha: 0.35),
                  width: v.border,
                ),
                boxShadow: NowPlayingStudioResolver.resolveArtworkShadows(
                  <BoxShadow>[
                    BoxShadow(
                      color: widget.accent.withValues(alpha: 0.28),
                      blurRadius: (v.disc * 0.26).clamp(18.0, 48.0),
                      spreadRadius: (v.disc * 0.01).clamp(1.0, 4.0),
                    ),
                    BoxShadow(
                      color: context.tokens.shadowColor.withValues(alpha: 0.55),
                      blurRadius: (v.disc * 0.14).clamp(12.0, 30.0),
                      offset: Offset(0, v.disc * 0.045),
                    ),
                  ],
                  enabled: widget.shadowEnabled,
                  intensity: widget.shadowIntensity,
                ),
              ),
            ),
            IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size.square(v.box),
                  painter: _VinylGroovesPainter(layout: v, ink: ink),
                ),
              ),
            ),
            IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size.square(v.box),
                  painter: _VinylTonearmPainter(
                    layout: v,
                    ink: ink,
                    accent: widget.accent,
                  ),
                ),
              ),
            ),
            RepaintBoundary(
              child: RotationTransition(
                turns: _spin,
                child: SizedBox(
                  width: v.label,
                  height: v.label,
                  child: Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      ClipOval(
                        clipBehavior: Clip.antiAlias,
                        child: SizedBox(
                          width: v.label,
                          height: v.label,
                          child: _ArtworkImage(
                            path: widget.path,
                            size: v.label,
                            shape: BoxShape.circle,
                            accent: widget.accent,
                          ),
                        ),
                      ),
                      Container(
                        width: v.label * 0.10,
                        height: v.label * 0.10,
                        decoration: const BoxDecoration(
                          color: Color(0xFF0B0B0B),
                          shape: BoxShape.circle,
                        ),
                      ),
                      Container(
                        width: v.label * 0.035,
                        height: v.label * 0.035,
                        decoration: const BoxDecoration(
                          color: Color(0xFF3A3A3A),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VinylGroovesPainter extends CustomPainter {
  const _VinylGroovesPainter({required this.layout, required this.ink});

  final _VinylLayout layout;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = size.center(Offset.zero);
    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (layout.disc * 0.0025).clamp(0.6, 1.2);

    const int count = 18;
    final double step = (layout.grooveOuter - layout.grooveInner) / (count - 1);
    for (int i = 0; i < count; i++) {
      paint.color = ink.withValues(alpha: i.isEven ? 0.12 : 0.07);
      canvas.drawCircle(center, layout.grooveInner + step * i, paint);
    }

    final Paint highlight = Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(size.width, size.height),
        <Color>[
          ink.withValues(alpha: 0.18),
          Colors.transparent,
          ink.withValues(alpha: 0.08),
        ],
      )
      ..style = PaintingStyle.stroke
      ..strokeWidth = layout.highlightStroke
      ..maskFilter = ui.MaskFilter.blur(
        ui.BlurStyle.normal,
        layout.highlightBlur,
      );
    canvas.drawCircle(center, layout.highlightRadius, highlight);
  }

  @override
  bool shouldRepaint(covariant _VinylGroovesPainter old) =>
      old.layout != layout || old.ink != ink;
}

class _VinylTonearmPainter extends CustomPainter {
  const _VinylTonearmPainter({
    required this.layout,
    required this.ink,
    required this.accent,
  });

  final _VinylLayout layout;
  final Color ink;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint arm = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = layout.armWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawCircle(
      layout.pivot,
      layout.pivotRadius,
      Paint()
        ..color = accent.withValues(alpha: 0.85)
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      layout.pivot,
      layout.pivotRadius * 0.42,
      Paint()..color = const Color(0xFF101014),
    );
    canvas.drawLine(layout.pivot, layout.elbow, arm);
    canvas.drawLine(layout.elbow, layout.stylus, arm);

    final Offset back = layout.stylus - const Offset(1, 0) * layout.headLength;
    final Paint head = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = layout.headWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(back, layout.stylus, head);
    canvas.drawCircle(
      layout.stylus,
      layout.headWidth * 0.55,
      Paint()..color = accent,
    );
  }

  @override
  bool shouldRepaint(covariant _VinylTonearmPainter old) =>
      old.layout != layout || old.ink != ink || old.accent != accent;
}

/// Anillo de progreso que envuelve la carátula. La búsqueda y los deslizamientos
/// los gestiona [ArtworkGestures] por encima de todo el conjunto.
/// Anillo aislado: solo este widget se reconstruye con el tick de posición.
class _CircularProgressRing extends ConsumerWidget {
  const _CircularProgressRing({
    required this.size,
    required this.accent,
    required this.child,
  });

  final double size;
  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final double progress = ref.watch(
      playerControllerProvider.select((PlayerUiState s) => s.playback.progress),
    );
    return Center(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            RepaintBoundary(
              child: CustomPaint(
                size: Size.square(size),
                painter: _RingPainter(
                  progress: progress,
                  accent: accent,
                  ink: context.ink,
                ),
              ),
            ),
            // La carátula ya llega reducida desde _ArtworkStage (84 %):
            // volver a encogerla aquí producía el desajuste del vinilo.
            child,
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.accent,
    required this.ink,
  });

  final double progress;
  final Color accent;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = size.center(Offset.zero);
    final double radius = size.shortestSide / 2 - 7;
    final Rect rect = Rect.fromCircle(center: center, radius: radius);
    const double start = -math.pi / 2;

    final Paint base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..color = ink.withValues(alpha: 0.18);
    canvas.drawCircle(center, radius, base);

    final double sweep = 2 * math.pi * progress.clamp(0.0, 1.0);
    // Resplandor sin MaskFilter: un trazo ancho translúcido da la misma
    // sensación luminosa sin pagar un filtro de desenfoque en cada tick.
    final Paint glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..color = accent.withValues(alpha: 0.20);
    canvas.drawArc(rect, start, sweep, false, glow);

    final Paint active = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..color = accent;
    canvas.drawArc(rect, start, sweep, false, active);
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.accent != accent ||
      oldDelegate.ink != ink;
}

/// Fondo degradado con orbes de color; responde a la paleta dinámica.
class _DynamicBackdrop extends StatelessWidget {
  const _DynamicBackdrop({
    required this.accent,
    required this.background,
    this.backdrop,
    this.ambientPremium = false,
    this.windowsAmbient = false,
  });

  final Color accent;
  final Color background;
  final List<Color>? backdrop;

  /// Android Ambient Premium: fondo más profundo, luz ambiental algo más
  /// presente y viñeta más marcada. Windows conserva los valores originales.
  final bool ambientPremium;

  /// Windows Ambient Premium: añade un resplandor suave hacia la zona
  /// izquierda sin alterar ninguno de los parámetros de Android.
  final bool windowsAmbient;

  @override
  Widget build(BuildContext context) {
    final Color deepBase =
        Color.lerp(
          background,
          const Color(0xFF050308),
          ambientPremium ? 0.58 : 0.48,
        ) ??
        background;
    // El halo conserva más identidad de la portada que un violeta fijo; el
    // violeta solo lo asienta en la familia cromática de Polaris.
    final Color ambient =
        Color.lerp(
          accent,
          const Color(0xFF8B5CF6),
          ambientPremium ? 0.14 : 0.22,
        ) ??
        accent;
    final Color ambientLight =
        Color.lerp(ambient, const Color(0xFFFFFFFF), 0.12) ?? ambient;
    final Color ambientDeep = Color.lerp(ambient, deepBase, 0.42) ?? ambient;
    // Las portadas muy claras no deben convertir el fondo en una superficie
    // luminosa: la intensidad baja con la luminancia del acento.
    final double strength = (1 - ambient.computeLuminance()).clamp(0.35, 0.9);
    final List<Color> colors =
        backdrop ??
        (ambientPremium
            ? <Color>[
                Color.lerp(deepBase, ambient, 0.24) ?? deepBase,
                deepBase,
                Color.lerp(deepBase, ambientDeep, 0.16) ?? deepBase,
              ]
            : <Color>[
                Color.lerp(deepBase, ambient, 0.18) ?? deepBase,
                deepBase,
                Color.lerp(deepBase, ambientDeep, 0.10) ?? deepBase,
              ]);
    final Duration duration = context.motion.duration(
      const Duration(milliseconds: 800),
    );

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        AnimatedContainer(
          duration: duration,
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors,
            ),
          ),
        ),
        Positioned(
          top: -130,
          right: -90,
          child: _Glow(
            color: ambientLight.withValues(
              alpha: (ambientPremium ? 0.26 : 0.20) * strength,
            ),
            size: 420,
            duration: duration,
          ),
        ),
        Positioned(
          bottom: -170,
          left: -130,
          child: _Glow(
            color: ambientDeep.withValues(
              alpha: (ambientPremium ? 0.17 : 0.13) * strength,
            ),
            size: 460,
            duration: duration,
          ),
        ),
        if (windowsAmbient && !ambientPremium)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.52, -0.04),
                    radius: 0.78,
                    colors: <Color>[
                      ambient.withValues(alpha: 0.14 * strength),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
        // Onda suave integrada en el fondo: acompaña a la paleta de la portada
        // sin añadir recuadros ni competir con los controles.
        Positioned.fill(
          child: IgnorePointer(
            child: _SoftWave(color: ambientDeep, duration: duration),
          ),
        ),
        // Viñeta para asegurar contraste del texto sobre cualquier paleta.
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                radius: 1.1,
                colors: <Color>[
                  Colors.transparent,
                  deepBase.withValues(alpha: ambientPremium ? 0.72 : 0.62),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({
    required this.color,
    required this.size,
    required this.duration,
  });

  final Color color;
  final double size;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedContainer(
        duration: duration,
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: <Color>[color, color.withValues(alpha: 0.0)],
          ),
        ),
      ),
    );
  }
}

/// Onda del fondo que interpola su tinte cuando cambia la carátula.
///
/// El degradado y los orbes ya usaban `AnimatedContainer`; la onda era el
/// único elemento que cambiaba de color de golpe. Respeta movimiento reducido
/// (duración cero) y solo repinta mientras dura la transición.
class _SoftWave extends StatelessWidget {
  const _SoftWave({required this.color, required this.duration});

  final Color color;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    if (duration == Duration.zero) {
      return CustomPaint(painter: _SoftWavePainter(color: color));
    }
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: color),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (BuildContext context, Color? value, Widget? child) {
        return CustomPaint(painter: _SoftWavePainter(color: value ?? color));
      },
    );
  }
}

/// Capa de onda discreta que tiñe la mitad inferior del fondo con el acento
/// de la carátula. No se anima por sí sola: solo repinta cuando el color
/// cambia, así que no añade trabajo mientras la pista permanece estable.
class _SoftWavePainter extends CustomPainter {
  const _SoftWavePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect area = Rect.fromLTWH(
      0,
      size.height * 0.45,
      size.width,
      size.height * 0.55,
    );
    final Paint paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          color.withValues(alpha: 0.0),
          color.withValues(alpha: 0.14),
        ],
      ).createShader(area);

    final Path wave = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, size.height * 0.66)
      ..cubicTo(
        size.width * 0.22,
        size.height * 0.54,
        size.width * 0.38,
        size.height * 0.76,
        size.width * 0.58,
        size.height * 0.64,
      )
      ..cubicTo(
        size.width * 0.78,
        size.height * 0.53,
        size.width * 0.90,
        size.height * 0.72,
        size.width,
        size.height * 0.62,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(wave, paint);
  }

  @override
  bool shouldRepaint(covariant _SoftWavePainter oldDelegate) =>
      oldDelegate.color != color;
}
