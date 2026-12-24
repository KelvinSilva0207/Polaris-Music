import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/core/studio/now_playing_component_catalog.dart';
import 'package:polaris_music/core/studio/now_playing_component_ids.dart';
import 'package:polaris_music/core/studio/now_playing_layout.dart';
import 'package:polaris_music/core/studio/now_playing_studio_resolver.dart';
import 'package:polaris_music/core/studio/studio_component_config.dart';
import 'package:polaris_music/core/studio/studio_personalization.dart';
import 'package:polaris_music/core/studio/studio_platform.dart';
import 'package:polaris_music/core/studio/studio_property.dart';

ResolvedNowPlayingLayout _resolve(
  NowPlayingLayoutConfig config, {
  required double width,
  required double height,
  double textScale = 1.0,
  Set<String> hidden = const <String>{},
}) {
  return NowPlayingLayoutResolver.resolve(
    config,
    width: width,
    height: height,
    textScale: textScale,
    hiddenIds: hidden,
  );
}

void main() {
  const List<(double, double)> sizes = <(double, double)>[
    (320, 480),
    (360, 640),
    (420, 360),
    (800, 600),
    (1280, 800),
  ];

  group('Studio 05 — defaults y catálogo', () {
    test('los defaults son el orden actual y son estables', () {
      expect(NowPlayingLayoutConfig.schemaVersion, 1);
      expect(NowPlayingLayoutConfig.defaults.order, NowPlayingComponentId.all);
      expect(NowPlayingLayoutConfig.defaults.isDefault, isTrue);
      expect(NowPlayingLayoutConfig.defaults.groups.length, 5);
      expect(StudioComponentScopeConfig.schemaVersion, greaterThanOrEqualTo(2));
      expect(
        StudioComponentScopeConfig().layout,
        NowPlayingLayoutConfig.defaults,
      );
    });

    test(
      'todos los tamaños resuelven esenciales, sin solapes ni negativos',
      () {
        for (final (double width, double height) in sizes) {
          for (final double scale in <double>[1.0, 2.0]) {
            final ResolvedNowPlayingLayout resolved = _resolve(
              NowPlayingLayoutConfig.defaults,
              width: width,
              height: height,
              textScale: scale,
            );
            expect(resolved.groups, isNotEmpty, reason: '$width x $height');
            expect(resolved.spacing, greaterThanOrEqualTo(0));
            for (final ResolvedNowPlayingLayoutGroup group in resolved.groups) {
              expect(group.spacing, greaterThanOrEqualTo(0));
              expect(group.componentIds, isNotEmpty);
            }
            for (final String id in NowPlayingComponentId.essentials) {
              expect(resolved.visibleComponentIds, contains(id));
            }
            if (scale >= 1.8 || width < 720) {
              expect(resolved.axis, StudioLayoutAxis.vertical);
            }
          }
        }
      },
    );
  });

  group('Studio 05 — orden, grupos y visibilidad', () {
    test('respeta un orden personalizado y reubicación entre grupos', () {
      final List<String> order = <String>[
        NowPlayingComponentId.artist,
        NowPlayingComponentId.title,
        NowPlayingComponentId.metadata,
        ...NowPlayingComponentId.all.where(
          (String id) =>
              id != NowPlayingComponentId.artist &&
              id != NowPlayingComponentId.title &&
              id != NowPlayingComponentId.metadata,
        ),
      ];
      final NowPlayingLayoutConfig config = NowPlayingLayoutConfig(
        order: order,
        groups: <NowPlayingLayoutGroupConfig>[
          NowPlayingLayoutGroupConfig(
            id: NowPlayingLayoutGroupId.info,
            componentIds: <String>[
              NowPlayingComponentId.title,
              NowPlayingComponentId.artist,
              NowPlayingComponentId.metadata,
            ],
          ),
        ],
      ).sanitized;
      final ResolvedNowPlayingLayout resolved = _resolve(
        config,
        width: 1280,
        height: 800,
      );
      final ResolvedNowPlayingLayoutGroup info = resolved.groups.firstWhere(
        (ResolvedNowPlayingLayoutGroup g) =>
            g.id == NowPlayingLayoutGroupId.info,
      );
      expect(info.componentIds.take(3).toList(), <String>[
        NowPlayingComponentId.artist,
        NowPlayingComponentId.title,
        NowPlayingComponentId.metadata,
      ]);
      expect(
        resolved.groups
            .firstWhere(
              (ResolvedNowPlayingLayoutGroup g) =>
                  g.id == NowPlayingLayoutGroupId.artwork,
            )
            .componentIds,
        contains(NowPlayingComponentId.artwork),
      );
    });

    test('oculta opcionales pero nunca esenciales', () {
      final Set<String> hidden = <String>{
        NowPlayingComponentId.lyricsPeek,
        NowPlayingComponentId.metadata,
        NowPlayingComponentId.originBadge,
        NowPlayingComponentId.transportShuffle,
        NowPlayingComponentId.transportRepeat,
        NowPlayingComponentId.progress,
      };
      final ResolvedNowPlayingLayout resolved = _resolve(
        NowPlayingLayoutConfig.defaults,
        width: 420,
        height: 360,
        hidden: hidden,
      );
      expect(
        resolved.visibleComponentIds,
        isNot(contains(NowPlayingComponentId.lyricsPeek)),
      );
      expect(
        resolved.visibleComponentIds,
        isNot(contains(NowPlayingComponentId.transportShuffle)),
      );
      for (final String id in NowPlayingComponentId.essentials) {
        expect(resolved.visibleComponentIds, contains(id));
      }
    });
  });

  group('Studio 05 — alineación, espaciado y recuperación', () {
    test('aplica alineación y escala de espaciado no negativas', () {
      final NowPlayingLayoutConfig config = NowPlayingLayoutConfig(
        axis: StudioLayoutAxis.horizontal,
        horizontalAlignment: StudioLayoutAlignment.end,
        verticalAlignment: StudioLayoutAlignment.spaceBetween,
        spacingScale: 1.8,
      ).sanitized;
      final ResolvedNowPlayingLayout wide = _resolve(
        config,
        width: 1280,
        height: 800,
      );
      final ResolvedNowPlayingLayout compact = _resolve(
        config,
        width: 360,
        height: 640,
      );
      expect(wide.axis, StudioLayoutAxis.horizontal);
      expect(wide.horizontalAlignment, StudioLayoutAlignment.end);
      expect(wide.verticalAlignment, StudioLayoutAlignment.spaceBetween);
      expect(wide.spacing, greaterThan(0));
      expect(compact.axis, StudioLayoutAxis.vertical);
      expect(compact.spacing, lessThanOrEqualTo(wide.spacing));
    });

    test('configuración inválida vuelve a defaults', () {
      final NowPlayingLayoutConfig invalid = NowPlayingLayoutConfig(
        axis: StudioLayoutAxis.horizontal,
        spacingScale: -5,
        order: const <String>['bogus', 'bogus', 'artwork'],
        groups: const <NowPlayingLayoutGroupConfig>[],
      ).sanitized;
      expect(invalid.spacingScale, 0);
      // Un payload con grupos inválidos recupera su estructura a defaults.
      expect(invalid.order, NowPlayingLayoutConfig.defaults.order);
      expect(invalid.groups, NowPlayingLayoutGroupConfig.defaultGroups);
      expect(invalid.spacingScale, 0);

      final ResolvedNowPlayingLayout resolved = _resolve(
        invalid,
        width: 320,
        height: 480,
      );
      expect(resolved.spacing, greaterThanOrEqualTo(0));
      for (final String id in NowPlayingComponentId.essentials) {
        expect(resolved.visibleComponentIds, contains(id));
      }

      final NowPlayingLayoutConfig decoded = NowPlayingLayoutConfig.fromJson(
        <String, Object?>{
          'spacingScale': 'not-a-number',
          'order': <Object?>['nope', 42],
          'groups': <Object?>['broken'],
        },
      );
      for (final String id in NowPlayingComponentId.essentials) {
        expect(decoded.order, contains(id));
      }
      expect(decoded.spacingScale, greaterThanOrEqualTo(0));
    });

    test('serialización conserva campos desconocidos', () {
      final NowPlayingLayoutConfig config = NowPlayingLayoutConfig(
        spacingScale: 1.25,
        extra: const <String, Object?>{'futureField': 'keep-me'},
      ).sanitized;
      final Map<String, Object?> json = config.toJson();
      expect(json['schemaVersion'], NowPlayingLayoutConfig.schemaVersion);
      final NowPlayingLayoutConfig decoded = NowPlayingLayoutConfig.fromJson(
        json,
      );
      expect(decoded.spacingScale, 1.25);
      expect(decoded.extra['futureField'], 'keep-me');
    });
  });

  group('Studio 05 — migración y aislamiento', () {
    test('perfil v2 sin layout conserva la UI actual', () {
      final Map<String, Object?> legacyScope = <String, Object?>{
        'components': <String, Object?>{},
      };
      final StudioComponentScopeConfig scope =
          StudioComponentScopeConfig.fromJson(legacyScope);
      expect(scope.layout.isDefault, isTrue);
      final NowPlayingStudioResolver resolver = NowPlayingStudioResolver(scope);
      expect(resolver.hasLayoutOverrides, isFalse);
      expect(
        resolver
            .resolveLayout(width: 800, height: 600, textScale: 1.0)
            .isDefault,
        isTrue,
      );
    });

    test('perfil v3 Persiste layout por plataforma sin mezclarlo', () {
      final NowPlayingLayoutConfig androidLayout = NowPlayingLayoutConfig(
        axis: StudioLayoutAxis.horizontal,
        spacingScale: 1.6,
      ).sanitized;
      final StudioComponentScopeConfig androidScope =
          StudioComponentScopeConfig().copyWith(layout: androidLayout);

      final StudioPlatformProfile android = StudioPlatformProfile.defaults()
          .copyWith(
            componentScopes: <String, StudioComponentScopeConfig>{
              NowPlayingComponentCatalog.scopeId: androidScope,
            },
          );
      final StudioPlatformProfile windows = StudioPlatformProfile.defaults();
      final StudioPersonalization personalization = StudioPersonalization(
        profiles: <StudioPlatform, StudioPlatformProfile>{
          StudioPlatform.android: android,
          StudioPlatform.windows: windows,
        },
      );

      final Map<String, Object?> json = personalization.toJson();
      expect(json['schemaVersion'], StudioPersonalization.schemaVersion);
      expect(json['schemaVersion'], 4);
      final StudioPersonalization decoded = StudioPersonalization.fromJson(
        json,
      );
      expect(
        decoded.profileFor(StudioPlatform.android).nowPlayingComponents.layout,
        androidLayout,
      );
      expect(
        decoded.profileFor(StudioPlatform.windows).nowPlayingComponents.layout,
        NowPlayingLayoutConfig.defaults,
      );
      expect(
        NowPlayingStudioResolver.fromProfile(
          decoded.profileFor(StudioPlatform.android),
        ).hasLayoutOverrides,
        isTrue,
      );
      expect(
        NowPlayingStudioResolver.fromProfile(
          decoded.profileFor(StudioPlatform.windows),
        ).hasLayoutOverrides,
        isFalse,
      );
    });

    test(
      'migración v3 → v4 conserva layout por plataforma y añade perfiles base',
      () {
        final NowPlayingLayoutConfig androidLayout = NowPlayingLayoutConfig(
          axis: StudioLayoutAxis.horizontal,
          spacingScale: 1.5,
        ).sanitized;
        final Map<String, Object?> v3Payload = <String, Object?>{
          'schemaVersion': 3,
          'platforms': <String, Object?>{
            'android': <String, Object?>{
              'schemaVersion': 3,
              'componentScopes': <String, Object?>{
                NowPlayingComponentCatalog.scopeId: <String, Object?>{
                  'schemaVersion': 2,
                  'layout': androidLayout.toJson(),
                  'components': <String, Object?>{
                    NowPlayingComponentId.volume: <String, Object?>{
                      'properties': <String, Object?>{'visible': false},
                    },
                  },
                },
              },
              'extraMarker': 'keep-v3',
            },
            'windows': <String, Object?>{
              'schemaVersion': 3,
              'componentScopes': <String, Object?>{
                NowPlayingComponentCatalog.scopeId: <String, Object?>{
                  'schemaVersion': 2,
                  'layout': NowPlayingLayoutConfig.defaults.toJson(),
                  'components': <String, Object?>{},
                },
              },
            },
          },
        };

        final StudioPersonalization migrated = StudioPersonalization.fromJson(
          v3Payload,
        );
        final StudioPlatformProfile android = migrated.profileFor(
          StudioPlatform.android,
        );
        final StudioPlatformProfile windows = migrated.profileFor(
          StudioPlatform.windows,
        );

        expect(android.activeProfileId, StudioNamedProfile.defaultId);
        expect(android.namedProfiles, isEmpty);
        expect(android.defaultProfileName, StudioNamedProfile.defaultName);
        expect(android.nowPlayingComponents.layout, androidLayout);
        expect(android.activeNowPlayingComponents.layout, androidLayout);
        expect(
          android.nowPlayingComponents.configFor(
            NowPlayingComponentId.volume,
          )['visible'],
          isFalse,
        );
        expect(android.extra['extraMarker'], 'keep-v3');
        expect(
          windows.nowPlayingComponents.layout,
          NowPlayingLayoutConfig.defaults,
        );

        final Map<String, Object?> reencoded = migrated.toJson();
        expect(reencoded['schemaVersion'], 4);
        final Map<String, Object?> platforms =
            reencoded['platforms']! as Map<String, Object?>;
        final Map<String, Object?> androidJson =
            platforms['android']! as Map<String, Object?>;
        expect(androidJson['schemaVersion'], 4);
        expect(androidJson['activeProfile'], StudioNamedProfile.defaultId);
        expect(androidJson['extraMarker'], 'keep-v3');
      },
    );

    test('resolver toma defaults del catálogo para opacidades', () {
      final NowPlayingStudioResolver resolver = NowPlayingStudioResolver(
        StudioComponentScopeConfig(),
      );
      final StudioPropertyDefinition<Object?>? artistOpacity =
          NowPlayingComponentCatalog.byId(NowPlayingComponentId.artist)
              ?.property('opacity');
      expect(resolver.artistOpacity, artistOpacity?.defaultValue);
      expect(resolver.shuffleVisible, isTrue);
      expect(resolver.repeatVisible, isTrue);
      expect(resolver.volumeVisible, isTrue);
    });
  });
}
