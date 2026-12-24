import 'package:flutter/material.dart';

import '../../../core/studio/now_playing_component_ids.dart';
import '../../../core/studio/now_playing_layout.dart';
import '../../../core/studio/now_playing_studio_resolver.dart';
import '../../../core/studio/studio_component_config.dart';
import '../../../core/studio/studio_platform.dart';
import '../../../core/theme/theme_tokens.dart';
import '../../../shared/widgets/polaris_surface.dart';

/// Vista previa aislada del editor: usa el mismo resolver que Now Playing,
/// pero no consulta ni escribe el estado del reproductor.
///
/// El parámetro [playing] solo afecta al icono de reproducción/pausa del
/// transporte para simular el estado visual sin tocar el motor real.
class StudioPreview extends StatelessWidget {
  const StudioPreview({
    super.key,
    required this.scope,
    required this.platform,
    this.playing = false,
  });

  final StudioComponentScopeConfig scope;
  final StudioPlatform platform;

  /// Estado simulado de reproducción (solo cambia el icono play/pausa).
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final NowPlayingStudioResolver studio = NowPlayingStudioResolver(scope);
    final double textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final double maxWidth = platform == StudioPlatform.windows ? 760 : 384;
    final double aspect = platform == StudioPlatform.windows ? 16 / 9 : 9 / 16;

    return PolarisSurface(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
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
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: context.accent,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Muestra el diseño; no controla la reproducción real.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: context.inkAlpha(0.58)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: AspectRatio(
                aspectRatio: aspect,
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    final double width = constraints.maxWidth.isFinite
                        ? constraints.maxWidth
                        : maxWidth;
                    final double height = constraints.maxHeight.isFinite
                        ? constraints.maxHeight
                        : (platform == StudioPlatform.windows ? 428 : 682);
                    final ResolvedNowPlayingLayout layout = studio
                        .resolveLayout(
                          width: width,
                          height: height,
                          textScale: textScale,
                        );
                    return _PreviewFrame(
                      studio: studio,
                      layout: layout,
                      wide: platform == StudioPlatform.windows,
                      playing: playing,
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewFrame extends StatelessWidget {
  const _PreviewFrame({
    required this.studio,
    required this.layout,
    required this.wide,
    this.playing = false,
  });

  final NowPlayingStudioResolver studio;
  final ResolvedNowPlayingLayout layout;
  final bool wide;

  /// Estado simulado de reproducción (solo cambia el icono play/pausa).
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final PolarisTokens tokens = context.tokens;
    return IgnorePointer(
      child: Semantics(
        label: 'Vista previa de Now Playing. No controla la reproducción.',
        container: true,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(tokens.panelRadius),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: <Color>[
                  tokens.accent.withValues(alpha: 0.20),
                  const Color(0xFF0B0B12),
                  tokens.secondary.withValues(alpha: 0.12),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border: Border.all(color: tokens.panelBorder),
            ),
            child: SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              child: Padding(
                padding: EdgeInsets.all(wide ? 20 : 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: _cross(layout.horizontalAlignment),
                  children: <Widget>[
                    for (final ResolvedNowPlayingLayoutGroup group
                        in layout.groups)
                      Padding(
                        padding: EdgeInsets.only(bottom: group.spacing + 8),
                        child: group.axis == StudioLayoutAxis.horizontal
                            ? Wrap(
                                spacing: group.spacing,
                                runSpacing: group.spacing,
                                alignment: _wrapAlignment(
                                  group.horizontalAlignment,
                                ),
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: <Widget>[
                                  for (final String id in group.componentIds)
                                    _component(context, id),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: _cross(
                                  group.horizontalAlignment,
                                ),
                                children: <Widget>[
                                  for (final String id in group.componentIds)
                                    Padding(
                                      padding: EdgeInsets.only(
                                        bottom: group.spacing,
                                      ),
                                      child: _component(context, id),
                                    ),
                                ],
                              ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  CrossAxisAlignment _cross(StudioLayoutAlignment alignment) =>
      switch (alignment) {
        StudioLayoutAlignment.start => CrossAxisAlignment.start,
        StudioLayoutAlignment.end => CrossAxisAlignment.end,
        StudioLayoutAlignment.stretch => CrossAxisAlignment.stretch,
        StudioLayoutAlignment.spaceBetween ||
        StudioLayoutAlignment.spaceEvenly => CrossAxisAlignment.center,
        StudioLayoutAlignment.center => CrossAxisAlignment.center,
      };

  WrapAlignment _wrapAlignment(StudioLayoutAlignment alignment) =>
      switch (alignment) {
        StudioLayoutAlignment.start => WrapAlignment.start,
        StudioLayoutAlignment.end => WrapAlignment.end,
        StudioLayoutAlignment.spaceBetween => WrapAlignment.spaceBetween,
        StudioLayoutAlignment.spaceEvenly => WrapAlignment.spaceEvenly,
        StudioLayoutAlignment.stretch ||
        StudioLayoutAlignment.center => WrapAlignment.center,
      };

  Widget _component(BuildContext context, String id) {
    final Widget child = switch (id) {
      NowPlayingComponentId.artwork => _artwork(context),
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
      NowPlayingComponentId.transportRepeat => _transport(context, id, playing),
      NowPlayingComponentId.queueButton ||
      NowPlayingComponentId.favoriteButton ||
      NowPlayingComponentId.volume ||
      NowPlayingComponentId.secondaryInfo => _secondary(context, id),
      _ => const SizedBox.shrink(),
    };
    return KeyedSubtree(
      key: ValueKey<String>('studio-preview-$id'),
      child: child,
    );
  }

  Widget _artwork(BuildContext context) {
    final double scale = studio.artworkScale.clamp(0.7, 1.2).toDouble();
    final double size = (wide ? 132.0 : 188.0) * scale;
    final double cornerRadius =
        18 * studio.artworkCornerRadiusScale.clamp(0.5, 1.5);
    return Opacity(
      opacity: studio.artworkOpacity.clamp(0.5, 1.0).toDouble(),
      child: Center(
        child: FractionallySizedBox(
          widthFactor: (0.72 * scale).clamp(0.5, 0.94),
          child: Container(
            height: size,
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
              boxShadow: studio.artworkShadowEnabled
                  ? <BoxShadow>[
                      BoxShadow(
                        color: context.accent.withValues(
                          alpha: 0.22 * studio.artworkShadowIntensity,
                        ),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ]
                  : null,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(cornerRadius),
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  // Patrón símil-caratula: círculos concisos + nota musical
                  Center(
                    child: Icon(
                      Icons.music_note_rounded,
                      size: size * 0.20,
                      color: Colors.white.withValues(alpha: 0.30),
                    ),
                  ),
                  for (int i = 1; i <= 3; i++)
                    Center(
                      child: Container(
                        width: size * (0.42 - (i * 0.10)),
                        height: size * (0.42 - (i * 0.10)),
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

  Widget _title(BuildContext context) => Opacity(
    opacity: studio.titleOpacity.clamp(0.5, 1.0).toDouble(),
    child: Text(
      'Ecos del Polaris',
      key: const ValueKey<String>('studio-preview-title'),
      textAlign: studio.titleAlign,
      maxLines: studio.titleMaxLines.clamp(1, 3),
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
        fontSize: (wide ? 20 : 22) * studio.titleScale,
        fontWeight: FontWeight.w800,
        color: studio.titleColor ?? context.onSurface,
      ),
    ),
  );

  Widget _artist(BuildContext context) => Opacity(
    opacity: studio.artistOpacity.clamp(0.35, 1.0).toDouble(),
    child: Text(
      'Luna Estelar',
      textAlign: studio.artistAlign,
      maxLines: studio.artistMaxLines.clamp(1, 2),
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        fontSize: 15 * studio.artistScale,
        color: studio.artistColor ?? context.inkAlpha(0.78),
      ),
    ),
  );

  Widget _metadata(BuildContext context) => Opacity(
    opacity: studio.metadataOpacity.clamp(0.3, 1.0).toDouble(),
    child: Text(
      'FLAC · 24-bit · 96 kHz',
      textAlign: studio.metadataAlign,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        fontSize: 11 * studio.metadataScale,
        color: context.inkAlpha(0.52),
      ),
    ),
  );

  Widget _origin(BuildContext context) => Opacity(
    opacity: studio.originBadgeOpacity.clamp(0.4, 1.0).toDouble(),
    child: Text(
      'DESCARGADA',
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: context.accent, letterSpacing: 1.1),
    ),
  );

  Widget _lyrics(BuildContext context) => Opacity(
    opacity: studio.lyricsPeekOpacity.clamp(0.3, 1.0).toDouble(),
    child: Text(
      'Ver letras',
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: context.accent),
    ),
  );

  Widget _progress(BuildContext context) => Opacity(
    opacity: studio.progressOpacity.clamp(0.5, 1.0).toDouble(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: 0.36,
            minHeight: 4 * studio.progressScale.clamp(0.8, 1.3),
            backgroundColor: context.inkAlpha(0.16),
            color: studio.progressAccentColor ?? context.accent,
          ),
        ),
        if (studio.progressShowTimes)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text('2:34', style: Theme.of(context).textTheme.bodySmall),
                Text('7:12', style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
      ],
    ),
  );

  Widget _transport(BuildContext context, String id, bool playing) {
    final IconData icon = switch (id) {
      NowPlayingComponentId.transportPrevious => Icons.skip_previous_rounded,
      NowPlayingComponentId.transportPlayPause =>
        playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
      NowPlayingComponentId.transportNext => Icons.skip_next_rounded,
      NowPlayingComponentId.transportShuffle => Icons.shuffle_rounded,
      NowPlayingComponentId.transportRepeat => Icons.repeat_rounded,
      _ => Icons.play_arrow_rounded,
    };
    double scale = 1.0;
    double opacity = 1.0;
    if (id == NowPlayingComponentId.transportPrevious) {
      scale = studio.transportPreviousSizeScale;
      opacity = studio.transportPreviousOpacity;
    } else if (id == NowPlayingComponentId.transportPlayPause) {
      scale = studio.transportPlayPauseSizeScale;
    } else if (id == NowPlayingComponentId.transportNext) {
      scale = studio.transportNextSizeScale;
      opacity = studio.transportNextOpacity;
    } else if (id == NowPlayingComponentId.transportShuffle) {
      scale = studio.shuffleSizeScale;
      opacity = studio.shuffleOpacity;
    } else if (id == NowPlayingComponentId.transportRepeat) {
      scale = studio.repeatSizeScale;
      opacity = studio.repeatOpacity;
    }
    return Opacity(
      opacity: opacity.clamp(0.4, 1.0).toDouble(),
      child: Icon(
        icon,
        size: (wide ? 26 : 30) * scale.clamp(0.8, 1.4),
        color: context.accent,
      ),
    );
  }

  Widget _secondary(BuildContext context, String id) {
    final IconData icon = switch (id) {
      NowPlayingComponentId.queueButton => Icons.queue_music_rounded,
      NowPlayingComponentId.favoriteButton => Icons.favorite_border_rounded,
      NowPlayingComponentId.volume => Icons.volume_up_rounded,
      _ => Icons.keyboard_arrow_down_rounded,
    };
    double opacity = 1.0;
    if (id == NowPlayingComponentId.queueButton) {
      opacity = studio.queueButtonOpacity;
    } else if (id == NowPlayingComponentId.favoriteButton) {
      opacity = studio.favoriteButtonOpacity;
    } else if (id == NowPlayingComponentId.volume) {
      opacity = studio.volumeOpacity;
    } else {
      opacity = studio.secondaryInfoOpacity;
    }
    return Opacity(
      opacity: opacity.clamp(0.4, 1.0).toDouble(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 18, color: context.inkAlpha(0.72)),
          const SizedBox(width: 6),
          Text(switch (id) {
            NowPlayingComponentId.queueButton => 'Cola',
            NowPlayingComponentId.favoriteButton => 'Favorito',
            NowPlayingComponentId.volume => 'Volumen',
            _ => 'Más del artista',
          }, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}
