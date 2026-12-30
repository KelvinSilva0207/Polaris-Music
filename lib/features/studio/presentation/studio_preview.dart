import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/studio/now_playing_component_ids.dart';
import '../../../core/studio/now_playing_layout.dart';
import '../../../core/studio/now_playing_studio_resolver.dart';
import '../../../core/studio/studio_component_config.dart';
import '../../../core/studio/studio_platform.dart';
import '../../../core/theme/color_math.dart';
import '../../../core/theme/compact_style_config.dart';
import '../../../core/theme/theme_tokens.dart';
import '../../../shared/widgets/polaris_surface.dart';

/// Vista previa aislada del editor: usa el mismo resolver que Now Playing,
/// pero no consulta ni escribe el estado del reproductor.
///
/// El parámetro [playing] solo afecta al icono de reproducción/pausa del
/// transporte para simular el estado visual sin tocar el motor real.
///
/// [sampleTitle] y [sampleArtist] solo cambian el texto de muestra de esta
/// vista previa; no se guardan ni forman parte de la personalización.
class StudioPreview extends StatelessWidget {
  const StudioPreview({
    super.key,
    required this.scope,
    required this.platform,
    this.playing = false,
    this.sampleTitle = 'Ecos del Polaris',
    this.sampleArtist = 'Luna Estelar',
  });

  final StudioComponentScopeConfig scope;
  final StudioPlatform platform;

  /// Estado simulado de reproducción (solo cambia el icono play/pausa).
  final bool playing;

  /// Título de muestra (solo vista previa).
  final String sampleTitle;

  /// Artista de muestra (solo vista previa).
  final String sampleArtist;

  /// Tamaño lógico de referencia por plataforma para resolver el layout.
  ///
  /// El marco del preview es una miniatura; resolver con su tamaño real
  /// dejaría el layout siempre en modo compacto y ocultaría el eje
  /// horizontal. Now Playing resuelve con el tamaño de la ventana/pantalla,
  /// así que aquí se usa una pantalla de referencia. No se persiste.
  static Size designSizeFor(StudioPlatform platform) =>
      platform == StudioPlatform.windows
      ? const Size(1280, 720)
      : const Size(393, 852);

  @override
  Widget build(BuildContext context) {
    final NowPlayingStudioResolver studio = NowPlayingStudioResolver(scope);
    final double textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final Size viewport = MediaQuery.sizeOf(context);
    final bool isWindows = platform == StudioPlatform.windows;
    final double maxWidth = isWindows ? 760 : 384;
    final double aspect = isWindows ? 16 / 9 : 9 / 16;
    final Size designSize = designSizeFor(platform);

    return PolarisSurface(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: context.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'VISTA PREVIA',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: context.accent,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                'Muestra el diseño; no controla la reproducción real.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: context.inkAlpha(0.58)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Center(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double availableWidth = constraints.maxWidth.isFinite
                    ? constraints.maxWidth
                    : maxWidth;
                double frameWidth = math.min(availableWidth, maxWidth);
                if (isWindows && viewport.width < 1180) {
                  // Aproxima el ancho de la columna de vista previa del
                  // diseño de dos columnas para evitar un salto al cruzar
                  // el umbral de 1180 px.
                  const double breakpoint = 1180;
                  const double rampStart = 800;
                  final double breakpointWidth = math.max(
                    0.0,
                    (breakpoint - 56) * 5 / 12 - 28,
                  );
                  final double t =
                      ((viewport.width - rampStart) /
                              (breakpoint - 1 - rampStart))
                          .clamp(0.0, 1.0);
                  final double smoothCap =
                      maxWidth + (breakpointWidth - maxWidth) * t;
                  frameWidth = math.min(frameWidth, smoothCap);
                }
                frameWidth = math.max(0.0, frameWidth);

                // La altura del marco nunca supera el alto útil de la
                // ventana; el exceso de contenido queda en scroll interno.
                final double maxFrameHeight = math.max(
                  120.0,
                  viewport.height - kToolbarHeight - 24.0,
                );
                // Mantener la proporción del diseño también cuando el alto
                // disponible es el límite: se reduce el ancho en vez de
                // deformar el marco.
                final double widthByHeight = maxFrameHeight * aspect;
                if (frameWidth / aspect > maxFrameHeight) {
                  frameWidth = math.min(frameWidth, widthByHeight);
                }
                final double frameHeight = frameWidth / aspect;
                final ResolvedNowPlayingLayout layout = studio.resolveLayout(
                  width: designSize.width,
                  height: designSize.height,
                  textScale: textScale,
                );
                return SizedBox(
                  key: const ValueKey<String>('studio-preview-frame'),
                  width: frameWidth,
                  height: frameHeight,
                  child: _PreviewFrame(
                    studio: studio,
                    layout: layout,
                    wide: isWindows,
                    playing: playing,
                    sampleTitle: sampleTitle,
                    sampleArtist: sampleArtist,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Permite arrastrar con ratón, touchpad y pantalla táctil, además de la
/// rueda de desplazamiento.
class _PreviewScrollBehavior extends MaterialScrollBehavior {
  const _PreviewScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
  };
}

class _PreviewFrame extends StatefulWidget {
  const _PreviewFrame({
    required this.studio,
    required this.layout,
    required this.wide,
    this.playing = false,
    required this.sampleTitle,
    required this.sampleArtist,
  });

  final NowPlayingStudioResolver studio;
  final ResolvedNowPlayingLayout layout;
  final bool wide;

  /// Estado simulado de reproducción (solo cambia el icono play/pausa).
  final bool playing;
  final String sampleTitle;
  final String sampleArtist;

  @override
  State<_PreviewFrame> createState() => _PreviewFrameState();
}

class _PreviewFrameState extends State<_PreviewFrame> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final PolarisTokens tokens = context.tokens;
    final ResolvedNowPlayingLayout layout = widget.layout;
    final double pad = widget.wide ? 20 : 16;
    return Semantics(
      label: 'Vista previa de Now Playing. No controla la reproducción.',
      container: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(tokens.panelRadius),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: <Color>[
                Color.lerp(tokens.accent, const Color(0xFF1A1028), 0.35) ??
                    tokens.accent.withValues(alpha: 0.20),
                const Color(0xFF0B0B12),
                Color.lerp(tokens.secondary, const Color(0xFF0A1018), 0.45) ??
                    tokens.secondary.withValues(alpha: 0.12),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border.all(
              color: tokens.panelBorder.withValues(alpha: 0.9),
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Positioned(
                top: -60,
                right: -40,
                child: IgnorePointer(
                  child: Container(
                    width: widget.wide ? 220 : 170,
                    height: widget.wide ? 220 : 170,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: <Color>[
                          tokens.accent.withValues(alpha: 0.16),
                          tokens.accent.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: -50,
                left: -30,
                child: IgnorePointer(
                  child: Container(
                    width: widget.wide ? 200 : 150,
                    height: widget.wide ? 200 : 150,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: <Color>[
                          tokens.secondary.withValues(alpha: 0.10),
                          tokens.secondary.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints frameConstraints) {
                  final double contentWidth = frameConstraints.maxWidth.isFinite
                      ? math.max(0.0, frameConstraints.maxWidth - pad * 2)
                      : 0.0;
                  // El contenido ocupa al menos el alto visible del marco para
                  // que la alineación vertical tenga el mismo sentido que en
                  // Now Playing. Si crece más, el scroll interno da acceso a todo.
                  final double minFrameHeight =
                      frameConstraints.maxHeight.isFinite
                      ? frameConstraints.maxHeight
                      : 0.0;
                  return ScrollConfiguration(
                    behavior: const _PreviewScrollBehavior(),
                    child: Scrollbar(
                      controller: _scroll,
                      interactive: true,
                      child: SingleChildScrollView(
                        key: const ValueKey<String>('studio-preview-scroll'),
                        controller: _scroll,
                        physics: const ClampingScrollPhysics(),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: minFrameHeight,
                          ),
                          child: Padding(
                            padding: EdgeInsets.all(pad),
                            child: widget.studio.hasLayoutOverrides
                                ? KeyedSubtree(
                                    key: const ValueKey<String>(
                                      'studio-preview-custom',
                                    ),
                                    child: _layoutContent(
                                      context,
                                      layout: layout,
                                      contentWidth: contentWidth,
                                    ),
                                  )
                                : KeyedSubtree(
                                    key: const ValueKey<String>(
                                      'studio-preview-classic',
                                    ),
                                    child: _classicContent(
                                      context,
                                      contentWidth: contentWidth,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Composición clásica de Now Playing cuando no hay overrides de layout.
  ///
  /// Replica la rama real de `NowPlayingScreen`: carátula, información,
  /// letras, panel de controles con transporte en fila y fila inferior, y
  /// cierre «Más del artista». El volumen no se pinta aquí porque en Now
  /// Playing real vive en la hoja que abre ese cierre.
  Widget _classicContent(BuildContext context, {required double contentWidth}) {
    final NowPlayingStudioResolver studio = widget.studio;
    final ResolvedNowPlayingLayout layout = widget.layout;
    final bool compact = layout.compact;
    final bool wide = widget.wide;
    final double stageGap = compact ? 12.0 : (wide ? 24.0 : 18.0);
    final double infoGap = compact ? 4.0 : (wide ? 10.0 : 6.0);
    final double lyricsGap = compact ? 10.0 : (wide ? 18.0 : 14.0);

    final List<Widget> info = <Widget>[
      _keyed(NowPlayingComponentId.title, _title(context)),
    ];
    if (widget.sampleArtist.isNotEmpty) {
      info.add(SizedBox(height: wide ? 8 : 6));
      info.add(_keyed(NowPlayingComponentId.artist, _artist(context)));
    }
    if (studio.metadataVisible) {
      info.add(const SizedBox(height: 6));
      info.add(_keyed(NowPlayingComponentId.metadata, _metadata(context)));
    }
    if (studio.originBadgeVisible) {
      info.add(const SizedBox(height: 8));
      info.add(_keyed(NowPlayingComponentId.originBadge, _origin(context)));
    }

    final List<Widget> controls = <Widget>[
      _keyed(NowPlayingComponentId.progress, _progress(context)),
      SizedBox(height: compact ? 6 : 8),
      _classicTransport(context),
      SizedBox(height: compact ? 2 : 4),
      _classicBottomRow(context),
    ];

    return Column(
      key: const ValueKey<String>('studio-preview-layout'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        _keyed(NowPlayingComponentId.artwork, _artwork(context, contentWidth)),
        SizedBox(height: stageGap),
        SizedBox(
          width: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: info,
          ),
        ),
        SizedBox(height: infoGap),
        if (studio.lyricsPeekVisible) ...<Widget>[
          _keyed(NowPlayingComponentId.lyricsPeek, _lyrics(context)),
          SizedBox(height: lyricsGap),
        ] else
          SizedBox(height: compact ? 2 : 4),
        _PreviewGlassSurface(
          compact: compact,
          child: Column(mainAxisSize: MainAxisSize.min, children: controls),
        ),
        const SizedBox(height: 2),
        if (studio.secondaryInfoVisible)
          _keyed(NowPlayingComponentId.secondaryInfo, _secondaryInfo(context)),
      ],
    );
  }

  /// Transporte clásico: los cinco controles en una fila `spaceEvenly`, en el
  /// orden real (aleatorio, anterior, play/pausa, siguiente, repetir).
  Widget _classicTransport(BuildContext context) {
    final NowPlayingStudioResolver studio = widget.studio;
    final Widget row = Row(
      key: const ValueKey<String>('studio-preview-transport-row'),
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        if (studio.shuffleVisible)
          _keyed(
            NowPlayingComponentId.transportShuffle,
            _transport(
              context,
              NowPlayingComponentId.transportShuffle,
              widget.playing,
            ),
          ),
        _keyed(
          NowPlayingComponentId.transportPrevious,
          _transport(
            context,
            NowPlayingComponentId.transportPrevious,
            widget.playing,
          ),
        ),
        _keyed(
          NowPlayingComponentId.transportPlayPause,
          _transport(
            context,
            NowPlayingComponentId.transportPlayPause,
            widget.playing,
          ),
        ),
        _keyed(
          NowPlayingComponentId.transportNext,
          _transport(
            context,
            NowPlayingComponentId.transportNext,
            widget.playing,
          ),
        ),
        if (studio.repeatVisible)
          _keyed(
            NowPlayingComponentId.transportRepeat,
            _transport(
              context,
              NowPlayingComponentId.transportRepeat,
              widget.playing,
            ),
          ),
      ],
    );
    final double playWidth =
        NowPlayingStudioResolver.resolvePlayPauseDiameter(
          widget.layout.compact ? 48.0 : 68.0,
          studio.transportPlayPauseSizeScale,
        ) +
        10;
    final double naturalWidth =
        (studio.shuffleVisible
            ? (24 * studio.shuffleSizeScale).clamp(18, 32).toDouble()
            : 0) +
        (32 * studio.transportPreviousSizeScale).clamp(24, 40).toDouble() +
        playWidth +
        (32 * studio.transportNextSizeScale).clamp(24, 40).toDouble() +
        (studio.repeatVisible
            ? (24 * studio.repeatSizeScale).clamp(18, 32).toDouble()
            : 0);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 0.0;
        if (width <= 0) return row;
        // En el marco estrecho del editor la fila puede ser más ancha que
        // el panel. El reproductor real reduce el disco; aquí se escala la
        // fila completa solo cuando no cabe, sin cambiar su distribución.
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.center,
          child: SizedBox(width: math.max(width, naturalWidth), child: row),
        );
      },
    );
  }

  /// Fila inferior clásica: cola a la izquierda y favorito a la derecha.
  Widget _classicBottomRow(BuildContext context) {
    final NowPlayingStudioResolver studio = widget.studio;
    return Padding(
      key: const ValueKey<String>('studio-preview-bottom-row'),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: SizedBox(
        height: 40,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            if (studio.queueButtonVisible)
              _keyed(
                NowPlayingComponentId.queueButton,
                _secondaryAction(context, NowPlayingComponentId.queueButton),
              ),
            if (studio.favoriteButtonVisible)
              _keyed(
                NowPlayingComponentId.favoriteButton,
                _secondaryAction(context, NowPlayingComponentId.favoriteButton),
              ),
          ],
        ),
      ),
    );
  }

  Widget _keyed(String id, Widget child) =>
      KeyedSubtree(key: ValueKey<String>('studio-preview-$id'), child: child);

  /// Construye la raíz del layout con la misma semántica que el
  /// `_StudioFlex` real de Now Playing.
  Widget _layoutContent(
    BuildContext context, {
    required ResolvedNowPlayingLayout layout,
    required double contentWidth,
  }) {
    final List<Widget> groups = <Widget>[
      for (final ResolvedNowPlayingLayoutGroup group in layout.groups)
        _buildGroup(context, group, contentWidth),
    ];
    if (layout.axis == StudioLayoutAxis.horizontal) {
      return Wrap(
        key: const ValueKey<String>('studio-preview-layout'),
        direction: Axis.horizontal,
        alignment: _wrapMain(layout.horizontalAlignment),
        crossAxisAlignment: _wrapCross(layout.verticalAlignment),
        spacing: _gap(layout.spacing),
        runSpacing: _gap(layout.spacing),
        children: groups,
      );
    }
    return Column(
      key: const ValueKey<String>('studio-preview-layout'),
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: _main(layout.verticalAlignment),
      crossAxisAlignment: _cross(layout.horizontalAlignment),
      children: _spaced(groups, layout.spacing, vertical: true),
    );
  }

  Widget _buildGroup(
    BuildContext context,
    ResolvedNowPlayingLayoutGroup group,
    double contentWidth,
  ) {
    final List<Widget> children = <Widget>[
      for (final String id in group.componentIds)
        _component(context, id, contentWidth),
    ];
    final ValueKey<String> key = ValueKey<String>(
      'studio-preview-group-${group.id}',
    );
    if (group.axis == StudioLayoutAxis.horizontal) {
      return Wrap(
        key: key,
        direction: Axis.horizontal,
        alignment: _wrapMain(group.horizontalAlignment),
        crossAxisAlignment: _wrapCross(group.verticalAlignment),
        spacing: _gap(group.spacing),
        runSpacing: _gap(group.spacing),
        children: children,
      );
    }
    return Column(
      key: key,
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: _main(group.verticalAlignment),
      crossAxisAlignment: _cross(group.horizontalAlignment),
      children: _spaced(children, group.spacing, vertical: true),
    );
  }

  double _gap(double value) => value.isFinite && value > 0 ? value : 0.0;

  List<Widget> _spaced(
    List<Widget> children,
    double gap, {
    required bool vertical,
  }) {
    final double safeGap = _gap(gap);
    final List<Widget> result = <Widget>[];
    for (int i = 0; i < children.length; i++) {
      if (i > 0) {
        result.add(
          vertical ? SizedBox(height: safeGap) : SizedBox(width: safeGap),
        );
      }
      result.add(children[i]);
    }
    return result;
  }

  MainAxisAlignment _main(StudioLayoutAlignment value) => switch (value) {
    StudioLayoutAlignment.center => MainAxisAlignment.center,
    StudioLayoutAlignment.end => MainAxisAlignment.end,
    StudioLayoutAlignment.spaceBetween => MainAxisAlignment.spaceBetween,
    StudioLayoutAlignment.spaceEvenly => MainAxisAlignment.spaceEvenly,
    StudioLayoutAlignment.start ||
    StudioLayoutAlignment.stretch => MainAxisAlignment.start,
  };

  CrossAxisAlignment _cross(StudioLayoutAlignment value) => switch (value) {
    StudioLayoutAlignment.end => CrossAxisAlignment.end,
    StudioLayoutAlignment.stretch => CrossAxisAlignment.stretch,
    StudioLayoutAlignment.start => CrossAxisAlignment.start,
    StudioLayoutAlignment.center ||
    StudioLayoutAlignment.spaceBetween ||
    StudioLayoutAlignment.spaceEvenly => CrossAxisAlignment.center,
  };

  WrapAlignment _wrapMain(StudioLayoutAlignment value) => switch (value) {
    StudioLayoutAlignment.center => WrapAlignment.center,
    StudioLayoutAlignment.end => WrapAlignment.end,
    StudioLayoutAlignment.spaceBetween => WrapAlignment.spaceBetween,
    StudioLayoutAlignment.spaceEvenly => WrapAlignment.spaceEvenly,
    StudioLayoutAlignment.start ||
    StudioLayoutAlignment.stretch => WrapAlignment.start,
  };

  WrapCrossAlignment _wrapCross(StudioLayoutAlignment value) => switch (value) {
    StudioLayoutAlignment.end => WrapCrossAlignment.end,
    StudioLayoutAlignment.start => WrapCrossAlignment.start,
    StudioLayoutAlignment.center ||
    StudioLayoutAlignment.stretch ||
    StudioLayoutAlignment.spaceBetween ||
    StudioLayoutAlignment.spaceEvenly => WrapCrossAlignment.center,
  };

  Widget _component(BuildContext context, String id, double contentWidth) {
    final Widget child = switch (id) {
      NowPlayingComponentId.artwork => _artwork(context, contentWidth),
      NowPlayingComponentId.title => _title(context),
      NowPlayingComponentId.artist => _artist(context),
      NowPlayingComponentId.metadata => _metadata(context),
      NowPlayingComponentId.originBadge => _origin(context),
      NowPlayingComponentId.lyricsPeek => _lyrics(context),
      NowPlayingComponentId.progress => _progress(context),
      NowPlayingComponentId.transportPrevious ||
      NowPlayingComponentId.transportPlayPause ||
      NowPlayingComponentId.transportNext ||
      NowPlayingComponentId.transportShuffle ||
      NowPlayingComponentId.transportRepeat => _transport(
        context,
        id,
        widget.playing,
      ),
      NowPlayingComponentId.queueButton ||
      NowPlayingComponentId.favoriteButton => _secondaryAction(context, id),
      NowPlayingComponentId.volume => _volume(context),
      NowPlayingComponentId.secondaryInfo => _secondaryInfo(context),
      _ => const SizedBox.shrink(),
    };
    return _keyed(id, child);
  }

  Widget _artwork(BuildContext context, double contentWidth) {
    final NowPlayingStudioResolver studio = widget.studio;
    final double scale = studio.artworkScale.clamp(0.7, 1.2).toDouble();
    final double configuredSide = (widget.wide ? 132.0 : 188.0) * scale;
    final double side = contentWidth > 0
        ? math.min(configuredSide, contentWidth)
        : configuredSide;
    final double cornerRadius = NowPlayingStudioResolver.resolveArtworkRadius(
      18,
      studio.artworkCornerRadiusScale,
    );
    final List<BoxShadow>? shadows =
        NowPlayingStudioResolver.resolveArtworkShadows(
          <BoxShadow>[
            BoxShadow(
              color: context.accent.withValues(alpha: 0.22),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
          enabled: studio.artworkShadowEnabled,
          intensity: studio.artworkShadowIntensity,
        );
    return Opacity(
      opacity: studio.artworkOpacity.clamp(0.5, 1.0).toDouble(),
      child: Center(
        child: SizedBox.square(
          key: const ValueKey<String>('studio-preview-artwork-square'),
          dimension: side,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(cornerRadius),
              gradient: LinearGradient(
                colors: <Color>[
                  context.accent.withValues(alpha: 0.35),
                  const Color(0xFF12121E),
                  context.tokens.secondary.withValues(alpha: 0.10),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.08),
                width: 1,
              ),
              boxShadow: shadows,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(cornerRadius),
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  // Patrón símil-carátula: círculos + nota musical.
                  Center(
                    child: Icon(
                      Icons.music_note_rounded,
                      size: side * 0.20,
                      color: Colors.white.withValues(alpha: 0.30),
                    ),
                  ),
                  for (int i = 1; i <= 3; i++)
                    Center(
                      child: Container(
                        width: side * (0.42 - (i * 0.10)),
                        height: side * (0.42 - (i * 0.10)),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(
                            cornerRadius * (0.42 - (i * 0.10)),
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(
                              alpha: 0.08 + (i * 0.04),
                            ),
                            width: 1,
                          ),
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
  }

  TextStyle? _roleStyle(
    BuildContext context,
    TextStyle? base, {
    required double scale,
    required FontWeight fallbackWeight,
    Color? color,
    double? height,
    double? letterSpacing,
  }) {
    final PolarisTokens tokens = context.tokens;
    final double baseSize = base?.fontSize ?? 14;
    return base?.copyWith(
      fontSize: (baseSize * scale).clamp(8.0, 72.0).toDouble(),
      fontWeight: tokens.typography?.headline ?? fallbackWeight,
      height: height,
      letterSpacing: letterSpacing,
      color: color ?? base.color,
    );
  }

  TextStyle? _metaStyle(
    BuildContext context,
    TextStyle? base, {
    Color? color,
    FontWeight? weight,
  }) {
    final PolarisTokens tokens = context.tokens;
    return base?.copyWith(
      fontWeight: weight ?? tokens.typography?.metadata ?? FontWeight.w500,
      height: 1.2,
      letterSpacing: 0.15,
      color: color ?? base.color,
    );
  }

  Widget _title(BuildContext context) {
    final NowPlayingStudioResolver studio = widget.studio;
    final TextStyle? base = Theme.of(context).textTheme.headlineSmall;
    return Opacity(
      opacity: NowPlayingStudioResolver.clampOpacity(studio.titleOpacity),
      child: Text(
        widget.sampleTitle,
        key: const ValueKey<String>('studio-preview-title'),
        textAlign: studio.titleAlign,
        maxLines: studio.titleMaxLines.clamp(1, 3),
        overflow: TextOverflow.ellipsis,
        style: _roleStyle(
          context,
          base,
          scale: studio.titleScale,
          fallbackWeight: FontWeight.w700,
          color: studio.titleColor ?? context.onSurface,
          height: 1.12,
          letterSpacing: -0.3,
        ),
      ),
    );
  }

  Widget _artist(BuildContext context) {
    final NowPlayingStudioResolver studio = widget.studio;
    final TextStyle? base = Theme.of(context).textTheme.titleMedium;
    final Color color = NowPlayingStudioResolver.resolveColorWithOpacity(
      customColor: studio.artistColor,
      opacity: studio.artistOpacity,
      fallbackColor: context.ink,
    );
    final double scale = studio.artistScale;
    final double baseSize = base?.fontSize ?? 16;
    return Text(
      widget.sampleArtist,
      key: const ValueKey<String>('studio-preview-artist'),
      textAlign: studio.artistAlign,
      maxLines: studio.artistMaxLines.clamp(1, 2),
      overflow: TextOverflow.ellipsis,
      style: base?.copyWith(
        fontSize: (baseSize * scale).clamp(8.0, 72.0).toDouble(),
        fontWeight: context.tokens.typography?.metadata ?? FontWeight.w500,
        height: 1.3,
        letterSpacing: 0.1,
        color: color,
      ),
    );
  }

  Widget _metadata(BuildContext context) {
    final NowPlayingStudioResolver studio = widget.studio;
    final TextStyle? base = Theme.of(context).textTheme.labelMedium;
    final double scale = studio.metadataScale;
    final double baseSize = base?.fontSize ?? 12;
    return Text(
      'FLAC · 24-bit · 96 kHz',
      textAlign: studio.metadataAlign,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: base?.copyWith(
        fontSize: (baseSize * scale).clamp(8.0, 72.0).toDouble(),
        fontWeight: context.tokens.typography?.metadata ?? FontWeight.w500,
        height: 1.2,
        letterSpacing: 0.15,
        color: context.inkAlpha(
          studio.metadataOpacity.clamp(0.3, 1.0).toDouble(),
        ),
      ),
    );
  }

  Widget _origin(BuildContext context) {
    final NowPlayingStudioResolver studio = widget.studio;
    final TextStyle? base = Theme.of(context).textTheme.labelSmall;
    final Color color = context.inkAlpha(0.64);
    final Widget badge = Container(
      key: const ValueKey<String>('studio-preview-origin-badge'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: context.ink.withValues(alpha: 0.06),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.cloud_done_rounded, size: 12, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              'Descargada',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _metaStyle(
                context,
                base,
                color: color,
                weight: context.tokens.typography?.metadata ?? FontWeight.w500,
              )?.copyWith(height: 1.15, letterSpacing: 0.1),
            ),
          ),
        ],
      ),
    );
    return Opacity(
      key: const ValueKey<String>('studio-preview-origin-opacity'),
      opacity: studio.originBadgeOpacity.clamp(0.4, 1.0).toDouble(),
      child: Transform.scale(
        key: const ValueKey<String>('studio-preview-origin-scale'),
        scale: studio.originBadgeScale.clamp(0.8, 1.2).toDouble(),
        child: badge,
      ),
    );
  }

  Widget _lyrics(BuildContext context) {
    final NowPlayingStudioResolver studio = widget.studio;
    final Color color = context.inkAlpha(0.72);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40),
      child: Opacity(
        opacity: studio.lyricsPeekOpacity.clamp(0.3, 1.0).toDouble(),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.lyrics_outlined, size: 17, color: color),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Letras',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight:
                        context.tokens.typography?.lyrics ?? FontWeight.w600,
                    height: 1.2,
                    letterSpacing: 0.1,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _progress(BuildContext context) {
    final NowPlayingStudioResolver studio = widget.studio;
    final Color accent = studio.progressAccentColor ?? context.accent;
    final PolarisTokens tokens = context.tokens;
    final TextStyle? timeStyle = Theme.of(context).textTheme.labelSmall
        ?.copyWith(
          fontWeight: tokens.typography?.metadata ?? FontWeight.w500,
          height: 1.1,
          letterSpacing: 0.2,
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        );
    final double scaledLabel = MediaQuery.textScalerOf(context)
        .scale(timeStyle?.fontSize ?? 11);
    final double labelHeight = math.max(
      18.0,
      scaledLabel * ((timeStyle?.height ?? 1.2) + 0.3),
    );
    const double railArea = 24;
    const double railHeight = 5;
    const double thumbDiameter = 10;
    const double gap = 8;
    const double fraction = 0.36;

    final Widget rail = SizedBox(
      height: railArea,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double width = constraints.maxWidth;
          final double thumbLeft = width <= 0
              ? 0
              : (fraction * width - thumbDiameter / 2).clamp(
                  0.0,
                  math.max(0.0, width - thumbDiameter),
                );
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.centerLeft,
            children: <Widget>[
              Positioned(
                left: 0,
                right: 0,
                top: (railArea - railHeight) / 2,
                height: railHeight,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.inkAlpha(0.12),
                    borderRadius: BorderRadius.circular(railHeight / 2),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                top: (railArea - railHeight) / 2,
                height: railHeight,
                width: math.max(railHeight, fraction * width),
                child: DecoratedBox(
                  key: const ValueKey<String>('studio-preview-progress-fill'),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: <Color>[
                        accent,
                        Color.lerp(accent, context.ink, 0.22) ?? accent,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(railHeight / 2),
                  ),
                ),
              ),
              Positioned(
                left: thumbLeft,
                top: (railArea - thumbDiameter) / 2,
                width: thumbDiameter,
                height: thumbDiameter,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: tokens.panelOverlay,
                    border: Border.all(color: accent, width: 2),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: accent.withValues(alpha: 0.16),
                        blurRadius: 6,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );

    return Transform.scale(
      key: const ValueKey<String>('studio-preview-progress-scale'),
      scale: studio.progressScale.clamp(0.8, 1.3).toDouble(),
      child: Opacity(
        opacity: studio.progressOpacity.clamp(0.5, 1.0).toDouble(),
        child: SizedBox(
          height: railArea + gap + labelHeight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              rail,
              const SizedBox(height: gap),
              if (studio.progressShowTimes)
                Row(
                  key: const ValueKey<String>('studio-preview-progress-times'),
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '2:34',
                          maxLines: 1,
                          style: timeStyle?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: accent,
                          ),
                        ),
                      ),
                    ),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          '7:12',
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
        ),
      ),
    );
  }

  Widget _transport(BuildContext context, String id, bool playing) {
    if (id == NowPlayingComponentId.transportPlayPause) {
      return _playPause(context, playing);
    }
    final NowPlayingStudioResolver studio = widget.studio;
    final IconData icon;
    final double size;
    final double opacity;
    final Color color;
    switch (id) {
      case NowPlayingComponentId.transportPrevious:
        icon = Icons.skip_previous_rounded;
        size = (32 * studio.transportPreviousSizeScale).clamp(24, 40);
        opacity = studio.transportPreviousOpacity;
        color = context.ink;
      case NowPlayingComponentId.transportNext:
        icon = Icons.skip_next_rounded;
        size = (32 * studio.transportNextSizeScale).clamp(24, 40);
        opacity = studio.transportNextOpacity;
        color = context.ink;
      case NowPlayingComponentId.transportShuffle:
        icon = Icons.shuffle_rounded;
        size = (24 * studio.shuffleSizeScale).clamp(18, 32);
        opacity = studio.shuffleOpacity;
        color = context.inkAlpha(0.54);
      case NowPlayingComponentId.transportRepeat:
        icon = Icons.repeat_rounded;
        size = (24 * studio.repeatSizeScale).clamp(18, 32);
        opacity = studio.repeatOpacity;
        color = context.inkAlpha(0.54);
      default:
        icon = Icons.play_arrow_rounded;
        size = 24;
        opacity = 1.0;
        color = context.accent;
    }
    return Opacity(
      opacity: NowPlayingStudioResolver.clampOpacity(opacity),
      child: Icon(icon, size: size, color: color),
    );
  }

  Widget _playPause(BuildContext context, bool playing) {
    final NowPlayingStudioResolver studio = widget.studio;
    final double baseDiameter = widget.layout.compact ? 48.0 : 68.0;
    final double diameter = NowPlayingStudioResolver.resolvePlayPauseDiameter(
      baseDiameter,
      studio.transportPlayPauseSizeScale,
    );
    final Color accent = context.accent;
    final double emphasis = studio.transportPlayPauseEmphasis
        .clamp(0.5, 1.0)
        .toDouble();
    return Opacity(
      key: const ValueKey<String>('studio-preview-play-opacity'),
      opacity: emphasis,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Container(
            key: const ValueKey<String>('studio-preview-play-halo'),
            width: diameter + 10,
            height: diameter + 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accent.withValues(alpha: 0.20),
            ),
          ),
          Container(
            key: const ValueKey<String>('studio-preview-play-disc'),
            width: diameter,
            height: diameter,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  Color.lerp(accent, context.ink, 0.22) ?? accent,
                  accent,
                ],
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: accent.withValues(alpha: 0.40),
                  blurRadius: 22,
                  spreadRadius: 2,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Center(
              child: Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                key: const ValueKey<String>('studio-preview-play-icon'),
                size: diameter * 0.56,
                color: ColorMath.onColor(accent),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _secondaryAction(BuildContext context, String id) {
    final NowPlayingStudioResolver studio = widget.studio;
    if (id == NowPlayingComponentId.queueButton) {
      return Opacity(
        opacity: NowPlayingStudioResolver.clampOpacity(
          studio.queueButtonOpacity,
        ),
        child: SizedBox(
          key: const ValueKey<String>('studio-preview-queue'),
          width: 40,
          height: 40,
          child: Center(
            child: Icon(
              Icons.queue_music_rounded,
              size: 20,
              color: context.inkAlpha(0.68),
            ),
          ),
        ),
      );
    }
    return Opacity(
      opacity: NowPlayingStudioResolver.clampOpacity(
        studio.favoriteButtonOpacity,
      ),
      child: SizedBox(
        key: const ValueKey<String>('studio-preview-favorite'),
        width: 40,
        height: 40,
        child: Center(
          child: Icon(
            Icons.favorite_border_rounded,
            size: 26,
            color: context.inkAlpha(0.54),
          ),
        ),
      ),
    );
  }

  Widget _volume(BuildContext context) {
    final NowPlayingStudioResolver studio = widget.studio;
    final Color accent = context.accent;
    final double scale = studio.volumeScale.clamp(0.8, 1.2).toDouble();
    final double opacity = studio.volumeOpacity.clamp(0.4, 1.0).toDouble();
    final TextStyle? percentStyle = Theme.of(context).textTheme.labelSmall
        ?.copyWith(
          fontWeight: FontWeight.w500,
          color: context.inkAlpha(0.54),
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        );
    final Widget row = Row(
      children: <Widget>[
        Container(
          width: 31,
          height: 31,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: accent.withValues(alpha: 0.12),
            border: Border.all(color: accent.withValues(alpha: 0.35)),
          ),
          child: Center(
            child: Icon(Icons.volume_up_rounded, size: 17, color: accent),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SizedBox(
            key: const ValueKey<String>('studio-preview-volume-rail'),
            height: 26,
            child: CustomPaint(
              painter: _PreviewVolumePainter(
                lit: 0.65 * 28,
                accent: accent,
                offColor: context.inkAlpha(0.12),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 36,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text('65%', maxLines: 1, style: percentStyle),
          ),
        ),
      ],
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40),
      child: Opacity(
        key: const ValueKey<String>('studio-preview-volume-opacity'),
        opacity: opacity,
        child: Transform.scale(
          key: const ValueKey<String>('studio-preview-volume-scale'),
          scale: scale,
          child: row,
        ),
      ),
    );
  }

  Widget _secondaryInfo(BuildContext context) {
    final NowPlayingStudioResolver studio = widget.studio;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 36),
      child: Opacity(
        opacity: NowPlayingStudioResolver.clampOpacity(
          studio.secondaryInfoOpacity,
        ),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: context.accent.withValues(alpha: 0.72),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Más del artista',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _metaStyle(
                    context,
                    Theme.of(context).textTheme.labelMedium,
                    color: context.inkAlpha(0.62),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Panel de controles de la composición clásica.
///
/// Replica `_GlassControlSurface` de Now Playing con el estilo por defecto del
/// reproductor. La vista previa todavía no lee «Diseños compactos» (fase
/// posterior), así que usa los mismos valores iniciales que el reproductor.
class _PreviewGlassSurface extends StatelessWidget {
  const _PreviewGlassSurface({required this.child, required this.compact});

  final Widget child;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final PolarisTokens tokens = context.tokens;
    final CompactStyleConfig playerStyle = CompactStyleConfig.defaultsFor(
      CompactSurface.player,
    );
    final double radius = playerStyle.cornerRadius.clamp(16, 36).toDouble();
    final double blur = math.min(playerStyle.blur, 24);
    final bool flat = playerStyle.cardStyle == CardStyle.flatMinimal;
    final Color panelColor = flat
        ? tokens.surface.withValues(
            alpha: playerStyle.opacity.clamp(0.72, 0.96),
          )
        : tokens.panelColor;
    final EdgeInsetsGeometry padding = EdgeInsets.fromLTRB(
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
      key: const ValueKey<String>('studio-preview-controls-panel'),
      padding: padding,
      decoration: inner,
      child: child,
    );
    final List<BoxShadow> shadows = tokens.panelShadows(
      glow: playerStyle.glow ? context.accent : null,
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

/// Riel segmentado de volumen: misma lectura visual que el control real
/// (28 segmentos, los encendidos con el acento). Solo representa, no ajusta.
class _PreviewVolumePainter extends CustomPainter {
  const _PreviewVolumePainter({
    required this.lit,
    required this.accent,
    required this.offColor,
  });

  final double lit;
  final Color accent;
  final Color offColor;

  static const int segments = 28;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    final double step = size.width / segments;
    for (int index = 0; index < segments; index++) {
      final double fill = (lit - index).clamp(0.0, 1.0).toDouble();
      final double height = 3 + 4 * fill;
      final Rect rect = Rect.fromLTWH(
        index * step + 1,
        (size.height - height) / 2,
        math.max(0, step - 2),
        height,
      );
      final RRect rounded = RRect.fromRectXY(rect, 3, 3);
      if (fill > 0) {
        canvas.drawRRect(
          RRect.fromRectXY(rect.inflate(1), 4, 4),
          Paint()..color = accent.withValues(alpha: 0.16 * fill),
        );
      }
      canvas.drawRRect(
        rounded,
        Paint()..color = fill > 0 ? accent.withValues(alpha: 0.85) : offColor,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PreviewVolumePainter old) =>
      old.lit != lit || old.accent != accent || old.offColor != offColor;
}
