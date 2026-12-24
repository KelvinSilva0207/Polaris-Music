import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/core/studio/now_playing_component_catalog.dart';
import 'package:polaris_music/core/studio/now_playing_component_ids.dart';
import 'package:polaris_music/core/studio/studio_component_config.dart';
import 'package:polaris_music/core/studio/studio_component_editor_service.dart';
import 'package:polaris_music/core/studio/studio_personalization.dart';
import 'package:polaris_music/core/studio/studio_platform.dart';
import 'package:polaris_music/core/theme/app_theme_config.dart';
import 'package:polaris_music/core/theme/typography_config.dart';

void main() {
  group('NowPlayingComponentCatalog', () {
    test('registra componentes reales de Now Playing con IDs estables', () {
      final components = NowPlayingComponentCatalog.all();
      final ids = components.map((c) => c.id).toList();

      expect(
        ids,
        containsAll(<String>[
          NowPlayingComponentId.artwork,
          NowPlayingComponentId.title,
          NowPlayingComponentId.artist,
          NowPlayingComponentId.metadata,
          NowPlayingComponentId.progress,
          NowPlayingComponentId.transportPrevious,
          NowPlayingComponentId.transportPlayPause,
          NowPlayingComponentId.transportNext,
          NowPlayingComponentId.transportShuffle,
          NowPlayingComponentId.transportRepeat,
          NowPlayingComponentId.queueButton,
          NowPlayingComponentId.favoriteButton,
          NowPlayingComponentId.volume,
          NowPlayingComponentId.secondaryInfo,
        ]),
      );

      // IDs estables (contrato literal) para no depender de nombres de clases Dart.
      expect(NowPlayingComponentId.artwork, 'now_playing.artwork');
      expect(
        NowPlayingComponentId.transportPlayPause,
        'now_playing.transport.play_pause',
      );
      expect(NowPlayingComponentId.progress, 'now_playing.progress');
    });

    test('IDs son únicos y consultables', () {
      final components = NowPlayingComponentCatalog.all();
      final ids = components.map((c) => c.id).toSet();
      expect(ids.length, components.length);

      for (final id in NowPlayingComponentId.all) {
        final def = NowPlayingComponentCatalog.byId(id);
        expect(def, isNotNull, reason: id);
        expect(def!.id, id);
      }
      expect(NowPlayingComponentCatalog.byId('now_playing.unknown'), isNull);
    });

    test('define componentes esenciales que no se pueden ocultar', () {
      final essentials = NowPlayingComponentCatalog.essentials()
          .map((c) => c.id)
          .toSet();
      expect(essentials, NowPlayingComponentId.essentials);
      expect(
        essentials,
        containsAll(<String>[
          NowPlayingComponentId.artwork,
          NowPlayingComponentId.title,
          NowPlayingComponentId.artist,
          NowPlayingComponentId.progress,
          NowPlayingComponentId.transportPlayPause,
          NowPlayingComponentId.transportPrevious,
          NowPlayingComponentId.transportNext,
        ]),
      );

      for (final def in NowPlayingComponentCatalog.essentials()) {
        expect(def.essential, isTrue, reason: def.id);
        expect(def.canHide, isFalse, reason: def.id);
      }
    });
  });

  group('Contrato de propiedades / validación', () {
    test('cada componente expone defaults tipados y válidos', () {
      for (final def in NowPlayingComponentCatalog.all()) {
        final defaults = def.defaultValues();
        for (final prop in def.properties) {
          expect(
            defaults.containsKey(prop.key),
            isTrue,
            reason: '${def.id}.${prop.key}',
          );
          final value = defaults[prop.key];
          // default can be null only when nullable.
          if (value == null) {
            expect(prop.nullable, isTrue, reason: '${def.id}.${prop.key}');
          } else {
            expect(
              prop.isValid(value),
              isTrue,
              reason: '${def.id}.${prop.key} default',
            );
          }
        }
      }
    });

    test('sanea valores fuera de límite y tipos inválidos', () {
      const service = StudioComponentEditorService();
      final def = NowPlayingComponentCatalog.byId(
        NowPlayingComponentId.artwork,
      )!;
      final scale = def.property('scale')!;

      expect(scale.sanitize(9.0), 1.2); // clamp max
      expect(scale.sanitize(0.1), 0.7); // clamp min
      expect(scale.sanitize('bad'), 1.0); // default
      expect(scale.sanitize(double.nan), 1.0);

      final opacity = def.property('opacity')!;
      expect(opacity.sanitize(-1), 0.5);
      expect(opacity.sanitize(2), 1.0);

      final visible = NowPlayingComponentCatalog.byId(
        NowPlayingComponentId.metadata,
      )!.property('visible')!;
      expect(visible.sanitize('true'), true); // invalid type -> default
      expect(visible.sanitize(false), false);

      final config = service.applyProperty(
        StudioComponentConfig.defaultsFor(NowPlayingComponentId.metadata),
        'visible',
        false,
      );
      expect(config['visible'], false);

      // Essential cannot be hidden.
      final titleCfg = service.applyProperty(
        StudioComponentConfig.defaultsFor(NowPlayingComponentId.title),
        'visible',
        false,
      );
      // title has no visible property; should remain no-op safe.
      expect(titleCfg.properties.containsKey('visible'), isFalse);
    });

    test('rechaza/corrige enum inválido y valida color ARGB', () {
      final align = NowPlayingComponentCatalog.byId(
        NowPlayingComponentId.title,
      )!.property('alignment')!;
      expect(align.isValid('center'), isTrue);
      expect(align.isValid('justify'), isFalse);
      expect(align.sanitize('justify'), 'center');

      final color = NowPlayingComponentCatalog.byId(
        NowPlayingComponentId.title,
      )!.property('colorArgb')!;
      expect(color.isValid(null), isTrue); // nullable
      expect(color.sanitize(null), isNull);
      expect(color.sanitize(0xFF112233), 0xFF112233);
      expect(color.sanitize('red'), isNull);
    });
  });

  group('StudioComponentConfig serialización/migración', () {
    test('round-trip preserva propiedades conocidas y desconocidas', () {
      final raw = <String, Object?>{
        'properties': <String, Object?>{
          'scale': 1.1,
          'opacity': 0.8,
          'unknownFutureProp': 'keep-me',
        },
        'editorMeta': <String, Object?>{'draft': true},
      };
      final decoded = StudioComponentConfig.fromJson(
        NowPlayingComponentId.artwork,
        raw,
      );
      expect(decoded['scale'], 1.1);
      expect(decoded['opacity'], 0.8);
      expect(decoded.properties['unknownFutureProp'], 'keep-me');
      expect(decoded.extra['editorMeta'], <String, Object?>{'draft': true});

      final encoded = decoded.toJson();
      final decoded2 = StudioComponentConfig.fromJson(
        NowPlayingComponentId.artwork,
        encoded,
      );
      expect(decoded2, decoded);
      expect(decoded2.properties['unknownFutureProp'], 'keep-me');
    });

    test(
      'config predeterminada equivale a interfaz actual (sin overrides)',
      () {
        final scope = const StudioComponentScopeConfig();
        final artwork = scope.configFor(NowPlayingComponentId.artwork);
        expect(artwork['scale'], 1.0);
        expect(artwork['opacity'], 1.0);
        expect(artwork['shadowEnabled'], true);
        final progress = scope.configFor(NowPlayingComponentId.progress);
        expect(progress['showTimes'], true);
        expect(progress['accentColorArgb'], isNull);
        final secondary = scope.configFor(NowPlayingComponentId.secondaryInfo);
        expect(secondary['visible'], true);
      },
    );

    test('componente esencial no puede ocultarse al deserializar', () {
      final decoded = StudioComponentConfig.fromJson(
        NowPlayingComponentId.transportPlayPause,
        <String, Object?>{
          'properties': <String, Object?>{'visible': false, 'sizeScale': 9.0},
        },
      );
      expect(decoded['sizeScale'], 1.4); // clamped
      // Essential/non-hideable component must not be hidden by unknown/legacy field.
      expect(decoded.properties['visible'] == false, isFalse);
    });
  });

  group('Integración StudioPlatformProfile / StudioPersonalization', () {
    test('round-trip v2 con componentScopes y aislamiento por plataforma', () {
      const service = StudioComponentEditorService();
      final baseScope = const StudioComponentScopeConfig();
      final updated = service.updateScopeProperty(
        scope: baseScope,
        componentId: NowPlayingComponentId.metadata,
        propertyKey: 'visible',
        value: false,
      );

      final android = StudioPlatformProfile.defaults().copyWith(
        typography: TypographyConfig.defaults.copyWith(scale: 1.1),
        componentScopes: <String, StudioComponentScopeConfig>{
          NowPlayingComponentCatalog.scopeId: updated,
        },
      );
      final windows = StudioPlatformProfile.defaults();

      final personalization = StudioPersonalization(
        profiles: <StudioPlatform, StudioPlatformProfile>{
          StudioPlatform.android: android,
          StudioPlatform.windows: windows,
        },
      );

      final encoded = StudioPersonalization.encode(personalization);
      final decoded = StudioPersonalization.decode(encoded);

      expect(
        decoded
            .profileFor(StudioPlatform.android)
            .nowPlayingComponents
            .configFor(NowPlayingComponentId.metadata)['visible'],
        false,
      );
      expect(
        decoded
            .profileFor(StudioPlatform.windows)
            .nowPlayingComponents
            .configFor(NowPlayingComponentId.metadata)['visible'],
        true,
      ); // defaults, unaffected
      expect(decoded.profileFor(StudioPlatform.android).typography.scale, 1.1);
      expect(decoded.profileFor(StudioPlatform.windows).typography.scale, 1.0);
    });

    test('compatibilidad con perfiles Studio 01 (sin componentScopes)', () {
      final v1 = <String, Object?>{
        'schemaVersion': 1,
        'platforms': <String, Object?>{
          'android': <String, Object?>{
            'schemaVersion': 1,
            'theme': AppThemeConfig.defaults.toJson(),
            'themeProfiles': <Object?>[],
            'typography': TypographyConfig.defaults.toJson(),
            'compact': <String, Object?>{},
          },
        },
      };

      final decoded = StudioPersonalization.fromJson(v1);
      final android = decoded.profileFor(StudioPlatform.android);
      expect(android.theme, AppThemeConfig.defaults);
      expect(android.nowPlayingComponents.components, isEmpty);
      // Defaults remain available through catalog.
      expect(
        android.nowPlayingComponents.configFor(
          NowPlayingComponentId.title,
        )['alignment'],
        'center',
      );
    });

    test(
      'migración/lectura tolera schemaVersion ausente y JSON incompleto',
      () {
        final raw = <String, Object?>{
          'platforms': <String, Object?>{
            'windows': <String, Object?>{
              'theme': AppThemeConfig.defaults.toJson(),
              // no schemaVersion, no componentScopes
            },
          },
        };
        final decoded = StudioPersonalization.fromJson(raw);
        expect(
          decoded.profileFor(StudioPlatform.windows).componentScopes,
          isEmpty,
        );
        expect(
          decoded.profileFor(StudioPlatform.android),
          isA<StudioPlatformProfile>(),
        );
      },
    );

    test('preserva campos desconocidos de scope/componente/perfil', () {
      final raw = <String, Object?>{
        'schemaVersion': 2,
        'futureRoot': true,
        'platforms': <String, Object?>{
          'android': <String, Object?>{
            'schemaVersion': 2,
            'theme': AppThemeConfig.defaults.toJson(),
            'themeProfiles': <Object?>[],
            'typography': TypographyConfig.defaults.toJson(),
            'compact': <String, Object?>{},
            'componentScopes': <String, Object?>{
              'now_playing': <String, Object?>{
                'futureScopeFlag': 1,
                'components': <String, Object?>{
                  'now_playing.artwork': <String, Object?>{
                    'properties': <String, Object?>{
                      'scale': 1.05,
                      'future': 'x',
                    },
                    'futureComponentFlag': true,
                  },
                  'now_playing.unknown_future': <String, Object?>{
                    'properties': <String, Object?>{'foo': 'bar'},
                  },
                },
              },
            },
            'futureProfileFlag': 'ok',
          },
        },
      };

      final decoded = StudioPersonalization.fromJson(raw);
      final encoded = jsonDecode(
        StudioPersonalization.encode(decoded),
      ) as Map<String, Object?>;
      expect(encoded['futureRoot'], true);
      final platforms = encoded['platforms'] as Map<String, Object?>;
      final android = platforms['android'] as Map<String, Object?>;
      expect(android['futureProfileFlag'], 'ok');
      final scopes = android['componentScopes'] as Map<String, Object?>;
      final np = scopes['now_playing'] as Map<String, Object?>;
      expect(np['futureScopeFlag'], 1);
      final components = np['components'] as Map<String, Object?>;
      final artwork = components['now_playing.artwork'] as Map<String, Object?>;
      expect(artwork['futureComponentFlag'], true);
      final artworkProps = artwork['properties'] as Map<String, Object?>;
      expect(artworkProps['scale'], 1.05);
      expect(artworkProps['future'], 'x');
      final unknown =
          components['now_playing.unknown_future'] as Map<String, Object?>;
      expect((unknown['properties'] as Map)['foo'], 'bar');
    });
  });

  group('StudioComponentEditorService', () {
    test('normaliza scope y conserva IDs desconocidos', () {
      const service = StudioComponentEditorService();
      final scope = StudioComponentScopeConfig.fromJson(<String, Object?>{
        'components': <String, Object?>{
          NowPlayingComponentId.volume: <String, Object?>{
            'properties': <String, Object?>{'visible': false, 'scale': 99},
          },
          'now_playing.future_component': <String, Object?>{
            'properties': <String, Object?>{'x': 1},
          },
        },
      });

      final normalized = service.normalizedScope(scope);
      final volume = normalized.configFor(NowPlayingComponentId.volume);
      expect(volume['visible'], false);
      expect(volume['scale'], 1.2); // clamped
      expect(
        normalized.components.containsKey('now_playing.future_component'),
        isTrue,
      );
      // also includes defaults for known components
      expect(
        normalized.components.containsKey(NowPlayingComponentId.artwork),
        isTrue,
      );
    });
  });
}
