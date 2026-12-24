import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/core/studio/now_playing_component_ids.dart';
import 'package:polaris_music/core/studio/now_playing_studio_resolver.dart';
import 'package:polaris_music/core/studio/studio_component_config.dart';

void main() {
  group('STUDIO 02D — Helpers de paridad y preservación de defaults', () {
    test('defaults de artwork conservan radio y sombras exactas', () {
      const double baseRadius = 24;
      expect(
        NowPlayingStudioResolver.resolveArtworkRadius(baseRadius, 1.0),
        baseRadius,
      );

      const List<BoxShadow> baseShadows = <BoxShadow>[
        BoxShadow(color: Color(0x477C4DFF), blurRadius: 40, spreadRadius: 2),
        BoxShadow(
          color: Color(0x73000000),
          blurRadius: 28,
          offset: Offset(0, 18),
        ),
      ];
      final List<BoxShadow>? resolved =
          NowPlayingStudioResolver.resolveArtworkShadows(
            baseShadows,
            enabled: true,
            intensity: 1.0,
          );
      expect(identical(resolved, baseShadows), isTrue);
    });

    test('artwork.cornerRadiusScale escala y acota dentro de [0.5, 1.5]', () {
      expect(NowPlayingStudioResolver.resolveArtworkRadius(20, 0.5), 10);
      expect(NowPlayingStudioResolver.resolveArtworkRadius(20, 1.5), 30);
      expect(NowPlayingStudioResolver.resolveArtworkRadius(20, 0.1), 10);
      expect(NowPlayingStudioResolver.resolveArtworkRadius(20, 9.0), 30);
      expect(NowPlayingStudioResolver.resolveArtworkRadius(20, double.nan), 20);
      expect(
        NowPlayingStudioResolver.resolveArtworkRadius(20, double.infinity),
        20,
      );
    });

    test(
      'artwork.shadowEnabled y shadowIntensity ajustan o eliminan sombras',
      () {
        const List<BoxShadow> baseShadows = <BoxShadow>[
          BoxShadow(
            color: Color.fromARGB(102, 255, 0, 0), // alpha ~ 0.4
            blurRadius: 20,
            spreadRadius: 2,
            offset: Offset(0, 10),
          ),
        ];

        expect(
          NowPlayingStudioResolver.resolveArtworkShadows(
            baseShadows,
            enabled: false,
            intensity: 1.5,
          ),
          isNull,
        );
        expect(
          NowPlayingStudioResolver.resolveArtworkShadows(
            baseShadows,
            enabled: true,
            intensity: 0.0,
          ),
          isNull,
        );
        expect(
          NowPlayingStudioResolver.resolveArtworkShadows(
            baseShadows,
            enabled: true,
            intensity: double.nan,
          ),
          isNull,
        );

        final List<BoxShadow>? scaled =
            NowPlayingStudioResolver.resolveArtworkShadows(
              baseShadows,
              enabled: true,
              intensity: 1.5,
            );
        expect(scaled, hasLength(1));
        expect(scaled!.first.blurRadius, closeTo(30.0, 0.001));
        expect(
          scaled.first.color.a,
          closeTo(baseShadows.first.color.a * 1.5, 0.001),
        );
        expect(scaled.first.offset, const Offset(0, 10));

        final List<BoxShadow>? clampedHigh =
            NowPlayingStudioResolver.resolveArtworkShadows(
              baseShadows,
              enabled: true,
              intensity: 10.0,
            );
        expect(clampedHigh!.first.blurRadius, closeTo(40.0, 0.001));
        expect(
          clampedHigh.first.color.a,
          closeTo(baseShadows.first.color.a * 2.0, 0.001),
        );
      },
    );

    test(
      'transportPlayPause.sizeScale respeta límites seguros en ambos layouts',
      () {
        expect(NowPlayingStudioResolver.resolvePlayPauseDiameter(68, 1.0), 68);
        expect(NowPlayingStudioResolver.resolvePlayPauseDiameter(48, 1.0), 48);
        expect(NowPlayingStudioResolver.resolvePlayPauseDiameter(68, 1.4), 76);
        expect(NowPlayingStudioResolver.resolvePlayPauseDiameter(48, 0.8), 44);
        expect(NowPlayingStudioResolver.resolvePlayPauseDiameter(48, 1.25), 60);
        expect(
          NowPlayingStudioResolver.resolvePlayPauseDiameter(68, double.nan),
          68,
        );
      },
    );

    test('artist.colorArgb y artist.opacity se combinan de forma independiente', () {
      const Color ink = Colors.white;
      const Color customOpaque = Color(0xFFFF3366);
      final Color customTranslucent = const Color(0xFF33AAFF)
          .withValues(alpha: 0.8);

      // Default: sin color personalizado + opacidad 0.72 -> tinta al 72 %.
      final Color defaultColor =
          NowPlayingStudioResolver.resolveColorWithOpacity(
            customColor: null,
            opacity: 0.72,
            fallbackColor: ink,
          );
      expect(defaultColor.r, closeTo(ink.r, 0.001));
      expect(defaultColor.g, closeTo(ink.g, 0.001));
      expect(defaultColor.b, closeTo(ink.b, 0.001));
      expect(defaultColor.a, closeTo(0.72, 0.001));

      // Color personalizado opaco + opacidad 0.5 -> conserva RGB y aplica 0.5.
      final Color tinted = NowPlayingStudioResolver.resolveColorWithOpacity(
        customColor: customOpaque,
        opacity: 0.5,
        fallbackColor: ink,
      );
      expect(tinted.r, closeTo(customOpaque.r, 0.001));
      expect(tinted.g, closeTo(customOpaque.g, 0.001));
      expect(tinted.b, closeTo(customOpaque.b, 0.001));
      expect(tinted.a, closeTo(0.5, 0.001));

      // Color personalizado translúcido + opacidad 0.5 -> multiplica alfa (0.4).
      final Color combined = NowPlayingStudioResolver.resolveColorWithOpacity(
        customColor: customTranslucent,
        opacity: 0.5,
        fallbackColor: ink,
      );
      expect(combined.a, closeTo(0.4, 0.001));

      // Color personalizado + opacidad 1.0 -> color opaco completo.
      final Color full = NowPlayingStudioResolver.resolveColorWithOpacity(
        customColor: customOpaque,
        opacity: 1.0,
        fallbackColor: ink,
      );
      expect(full.a, closeTo(1.0, 0.001));
    });
  });

  group('STUDIO 02D — NowPlayingStudioResolver propiedades auditadas', () {
    test('defaults coinciden con la interfaz actual', () {
      const NowPlayingStudioResolver resolver =
          NowPlayingStudioResolver.defaults;
      expect(resolver.artworkCornerRadiusScale, 1.0);
      expect(resolver.artworkShadowEnabled, isTrue);
      expect(resolver.artworkShadowIntensity, 1.0);
      expect(resolver.artworkAnimationEnabled, isTrue);
      expect(resolver.artworkOpacity, 1.0);
      expect(resolver.titleOpacity, 1.0);
      expect(resolver.artistOpacity, 0.72);
      expect(resolver.artistColor, isNull);
      expect(resolver.originBadgeScale, 1.0);
      expect(resolver.originBadgeOpacity, 1.0);
      expect(resolver.transportPlayPauseSizeScale, 1.0);
      expect(resolver.volumeVisible, isTrue);
      expect(resolver.volumeScale, 1.0);
      expect(resolver.volumeOpacity, 1.0);
    });

    test('resuelve valores personalizados y sanea valores fuera de rango', () {
      final StudioComponentScopeConfig scope =
          StudioComponentScopeConfig.fromJson(<String, Object?>{
            'components': <String, Object?>{
              NowPlayingComponentId.artwork: <String, Object?>{
                'properties': <String, Object?>{
                  'cornerRadiusScale': 1.4,
                  'shadowEnabled': false,
                  'shadowIntensity': 9.0,
                  'animationEnabled': false,
                  'opacity': 0.2,
                },
              },
              NowPlayingComponentId.title: <String, Object?>{
                'properties': <String, Object?>{'opacity': 0.75},
              },
              NowPlayingComponentId.artist: <String, Object?>{
                'properties': <String, Object?>{
                  'opacity': 0.5,
                  'colorArgb': 0xFFFF3366,
                },
              },
              NowPlayingComponentId.originBadge: <String, Object?>{
                'properties': <String, Object?>{'scale': 1.15, 'opacity': 0.6},
              },
              NowPlayingComponentId.transportPlayPause: <String, Object?>{
                'properties': <String, Object?>{'sizeScale': 1.3},
              },
              NowPlayingComponentId.volume: <String, Object?>{
                'properties': <String, Object?>{
                  'visible': false,
                  'scale': 1.1,
                  'opacity': 0.55,
                },
              },
            },
          });

      final NowPlayingStudioResolver resolver = NowPlayingStudioResolver(scope);
      expect(resolver.artworkCornerRadiusScale, 1.4);
      expect(resolver.artworkShadowEnabled, isFalse);
      expect(resolver.artworkShadowIntensity, 2.0); // clamped max
      expect(resolver.artworkAnimationEnabled, isFalse);
      expect(resolver.artworkOpacity, 0.5); // clamped min
      expect(resolver.titleOpacity, 0.75);
      expect(resolver.artistOpacity, 0.5);
      expect(resolver.artistColor, const Color(0xFFFF3366));
      expect(resolver.originBadgeScale, 1.15);
      expect(resolver.originBadgeOpacity, 0.6);
      expect(resolver.transportPlayPauseSizeScale, 1.3);
      expect(resolver.volumeVisible, isFalse);
      expect(resolver.volumeScale, 1.1);
      expect(resolver.volumeOpacity, 0.55);
    });
  });
}
