import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/core/constants/app_constants.dart';
import 'package:polaris_music/core/database/app_database.dart';
import 'package:polaris_music/core/di/service_locator.dart';
import 'package:polaris_music/core/providers/app_providers.dart';
import 'package:polaris_music/core/providers/theme_provider.dart';
import 'package:polaris_music/core/services/settings_service.dart';
import 'package:polaris_music/core/studio/now_playing_component_catalog.dart';
import 'package:polaris_music/core/studio/now_playing_component_ids.dart';
import 'package:polaris_music/core/studio/now_playing_layout.dart';
import 'package:polaris_music/core/studio/now_playing_studio_resolver.dart';
import 'package:polaris_music/core/studio/studio_component_config.dart';
import 'package:polaris_music/core/studio/studio_component_editor_service.dart';
import 'package:polaris_music/core/studio/studio_personalization.dart';
import 'package:polaris_music/core/studio/studio_personalization_service.dart';
import 'package:polaris_music/core/studio/studio_platform.dart';
import 'package:polaris_music/core/theme/app_theme_config.dart';

Future<void> _pumpMicrotasks() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  late AppDatabase db;
  late SettingsService settings;
  late StudioPersonalizationService studio;

  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  setUp(() async {
    await sl.reset();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    settings = SettingsService(db.settingsDao);
    await settings.load();
    studio = StudioPersonalizationService(settings);
    await studio.load();
  });

  tearDown(() async {
    await settings.dispose();
    await db.close();
    await sl.reset();
  });

  group('resetPlatform() con personalizaciones de Studio', () {
    test('restablece componentScopes preservando themeProfiles, extra y la otra plataforma', () async {
      final CustomThemeProfile savedTheme = CustomThemeProfile(
        id: 't1',
        name: 'Mi tema',
        config: AppThemeConfig.defaults.copyWith(
          accent: const Color(0xFF22D3EE),
        ),
      );
      const StudioComponentEditorService editor =
          StudioComponentEditorService();
      final StudioComponentScopeConfig customScope = editor
          .updateScopeProperty(
            scope: const StudioComponentScopeConfig(),
            componentId: NowPlayingComponentId.volume,
            propertyKey: 'visible',
            value: false,
          )
          .withLayout(
            NowPlayingLayoutConfig.defaults.copyWith(spacingScale: 1.5),
          );

      await studio.saveProfile(
        StudioPlatform.android,
        StudioPlatformProfile.defaults().copyWith(
          themeProfiles: <CustomThemeProfile>[savedTheme],
          componentScopes: <String, StudioComponentScopeConfig>{
            NowPlayingComponentCatalog.scopeId: customScope,
          },
          extra: const <String, Object?>{'futureAndroid': 'keep-me'},
        ),
      );
      await studio.saveProfile(
        StudioPlatform.windows,
        StudioPlatformProfile.defaults().copyWith(
          componentScopes: <String, StudioComponentScopeConfig>{
            NowPlayingComponentCatalog.scopeId: customScope,
          },
        ),
      );

      await studio.resetPlatform(StudioPlatform.android);

      final StudioPlatformProfile android = studio.profileFor(
        StudioPlatform.android,
      );
      final StudioPlatformProfile windows = studio.profileFor(
        StudioPlatform.windows,
      );

      expect(android.componentScopes, isEmpty);
      expect(
        android.nowPlayingComponents.layout,
        NowPlayingLayoutConfig.defaults,
      );
      expect(android.themeProfiles, <CustomThemeProfile>[savedTheme]);
      expect(android.extra['futureAndroid'], 'keep-me');
      // Windows permanece aislado e intacto.
      expect(
        windows.nowPlayingComponents.configFor(
          NowPlayingComponentId.volume,
        )['visible'],
        isFalse,
      );
      expect(windows.nowPlayingComponents.layout.spacingScale, 1.5);
    });

    test('restablece namedProfiles y activeProfileId aunque tema/tipografía sigan por defecto', () async {
      final StudioNamedProfile created = await studio.createNowPlayingProfile(
        StudioPlatform.android,
        'Compacto',
      );
      expect(
        studio.profileFor(StudioPlatform.android).activeProfileId,
        created.id,
      );
      expect(
        studio.profileFor(StudioPlatform.android).namedProfiles,
        hasLength(1),
      );

      await studio.resetPlatform(StudioPlatform.android);

      final StudioPlatformProfile reset = studio.profileFor(
        StudioPlatform.android,
      );
      expect(reset.namedProfiles, isEmpty);
      expect(reset.activeProfileId, StudioNamedProfile.defaultId);
    });

    test(
      'restablece defaultProfileName aunque no cambie ninguna otra propiedad',
      () async {
        await studio.renameNowPlayingProfile(
          StudioPlatform.windows,
          StudioNamedProfile.defaultId,
          'Escritorio minimal',
        );
        expect(
          studio.profileFor(StudioPlatform.windows).defaultProfileName,
          'Escritorio minimal',
        );

        await studio.resetPlatform(StudioPlatform.windows);

        expect(
          studio.profileFor(StudioPlatform.windows).defaultProfileName,
          StudioNamedProfile.defaultName,
        );
      },
    );
  });

  group('Perfiles con nombre y aislamiento Android / Windows', () {
    test('crear, duplicar, renombrar, activar y eliminar mantiene aislamiento por plataforma', () async {
      const StudioComponentEditorService editor =
          StudioComponentEditorService();
      final StudioComponentScopeConfig androidScope = editor
          .updateScopeProperty(
            scope: const StudioComponentScopeConfig(),
            componentId: NowPlayingComponentId.artwork,
            propertyKey: 'scale',
            value: 0.85,
          );

      final StudioNamedProfile androidProfile = await studio
          .createNowPlayingProfile(
            StudioPlatform.android,
            'En ruta',
            scope: androidScope,
          );
      final StudioNamedProfile duplicate = await studio
          .duplicateNowPlayingProfile(
            StudioPlatform.android,
            androidProfile.id,
          );
      await studio.renameNowPlayingProfile(
        StudioPlatform.android,
        duplicate.id,
        'Noche',
      );

      expect(
        studio.profileFor(StudioPlatform.android).activeProfileId,
        duplicate.id,
      );
      expect(
        studio.profileFor(StudioPlatform.android).profileName(duplicate.id),
        'Noche',
      );
      expect(studio.profileFor(StudioPlatform.windows).namedProfiles, isEmpty);
      expect(
        studio.profileFor(StudioPlatform.windows).activeProfileId,
        StudioNamedProfile.defaultId,
      );

      await studio.activateNowPlayingProfile(
        StudioPlatform.android,
        androidProfile.id,
      );
      expect(
        studio
            .profileFor(StudioPlatform.android)
            .activeNowPlayingComponents
            .configFor(NowPlayingComponentId.artwork)['scale'],
        0.85,
      );

      await studio.deleteNowPlayingProfile(
        StudioPlatform.android,
        androidProfile.id,
      );
      expect(
        studio.profileFor(StudioPlatform.android).activeProfileId,
        StudioNamedProfile.defaultId,
      );

      // Releer desde SettingsService conserva los perfiles restantes.
      await studio.reload();
      expect(
        studio
            .profileFor(StudioPlatform.android)
            .namedProfiles
            .map((p) => p.id),
        <String>[duplicate.id],
      );
    });
  });

  group('Instancia compartida de DI', () {
    test(
      'provider y ThemeController reutilizan el singleton registrado en sl',
      () {
        sl.registerSingleton<SettingsService>(settings);
        sl.registerSingleton<StudioPersonalizationService>(studio);

        final ProviderContainer container = ProviderContainer();
        addTearDown(container.dispose);

        expect(
          identical(
            container.read(studioPersonalizationServiceProvider),
            studio,
          ),
          isTrue,
        );

        final ThemeController controller = ThemeController(settings);
        addTearDown(controller.dispose);
        expect(controller.config, studio.currentProfileOrDefaults().theme);
      },
    );

    test('provider crea instancia aislada si tests sustituyen settingsServiceProvider', () async {
      final AppDatabase otherDb = AppDatabase.forTesting(
        NativeDatabase.memory(),
      );
      final SettingsService otherSettings = SettingsService(
        otherDb.settingsDao,
      );
      await otherSettings.load();
      addTearDown(() async {
        await otherSettings.dispose();
        await otherDb.close();
      });

      sl.registerSingleton<SettingsService>(settings);
      sl.registerSingleton<StudioPersonalizationService>(studio);

      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          settingsServiceProvider.overrideWithValue(otherSettings),
        ],
      );
      addTearDown(container.dispose);

      expect(
        identical(container.read(studioPersonalizationServiceProvider), studio),
        isFalse,
      );
    });
  });

  group('Studio 03 — defaults, esenciales y reactividad', () {
    test(
      'valores por defecto conservan el diseño actual y protegen esenciales',
      () {
        final NowPlayingStudioResolver defaults =
            NowPlayingStudioResolver.defaults;
        expect(defaults.hasLayoutOverrides, isFalse);
        expect(defaults.artworkScale, 1.0);
        expect(defaults.artworkOpacity, 1.0);
        expect(defaults.artworkShadowEnabled, isTrue);
        expect(defaults.titleColor, isNull);
        expect(defaults.artistColor, isNull);
        expect(defaults.progressAccentColor, isNull);
        expect(defaults.progressShowTimes, isTrue);

        final StudioComponentScopeConfig hostile =
            StudioComponentScopeConfig.fromJson(<String, Object?>{
              'components': <String, Object?>{
                for (final String id in NowPlayingComponentId.essentials)
                  id: <String, Object?>{
                    'properties': <String, Object?>{'visible': false},
                  },
                NowPlayingComponentId.metadata: <String, Object?>{
                  'properties': <String, Object?>{'visible': false},
                },
              },
            });
        final NowPlayingStudioResolver resolver = NowPlayingStudioResolver(
          hostile,
        );
        final ResolvedNowPlayingLayout resolved = resolver.resolveLayout(
          width: 390,
          height: 844,
          textScale: 1.0,
        );
        for (final String id in NowPlayingComponentId.essentials) {
          expect(resolved.visibleComponentIds, contains(id), reason: id);
        }
        expect(resolver.metadataVisible, isFalse);
      },
    );

    test(
      'leer Studio antes del primer evento del stream usa el valor ya cargado',
      () async {
        final StudioPlatform current =
            studio.resolveCurrentPlatform() ?? StudioPlatform.windows;
        final StudioComponentScopeConfig scope =
            const StudioComponentEditorService().updateScopeProperty(
              scope: const StudioComponentScopeConfig(),
              componentId: NowPlayingComponentId.artwork,
              propertyKey: 'scale',
              value: 0.75,
            );
        await studio.saveNowPlayingScope(current, scope);

        final ProviderContainer container = ProviderContainer(
          overrides: <Override>[
            settingsServiceProvider.overrideWithValue(settings),
            studioPersonalizationServiceProvider.overrideWithValue(studio),
            studioCurrentPlatformProvider.overrideWithValue(current),
          ],
        );
        addTearDown(container.dispose);

        // Sin esperar ningún evento nuevo en settings.changes:
        expect(
          container.read(nowPlayingStudioResolverProvider).artworkScale,
          0.75,
        );
      },
    );

    test('guardar en SettingsService actualiza nowPlayingStudioResolverProvider sin reiniciar ni mezclar plataformas', () async {
      const StudioPlatform active = StudioPlatform.windows;
      const StudioPlatform other = StudioPlatform.android;

      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          settingsServiceProvider.overrideWithValue(settings),
          studioPersonalizationServiceProvider.overrideWithValue(studio),
          studioCurrentPlatformProvider.overrideWithValue(active),
        ],
      );
      addTearDown(container.dispose);

      int personalizationBuilds = 0;
      container.listen<StudioPersonalization>(
        studioPersonalizationProvider,
        (_, _) => personalizationBuilds++,
        fireImmediately: false,
      );

      final ProviderSubscription<NowPlayingStudioResolver> resolverSub =
          container.listen<NowPlayingStudioResolver>(
            nowPlayingStudioResolverProvider,
            (_, _) {},
            fireImmediately: true,
          );
      addTearDown(resolverSub.close);

      expect(resolverSub.read().artworkScale, 1.0);
      expect(resolverSub.read().volumeVisible, isTrue);

      // Un ajuste ajeno no debe reconstruir Studio.
      await settings.setString('unrelated.key', 'value');
      await _pumpMicrotasks();
      expect(personalizationBuilds, 0);

      // Guardar un cambio en la otra plataforma no altera Windows.
      final StudioComponentScopeConfig otherScope =
          const StudioComponentEditorService().updateScopeProperty(
            scope: const StudioComponentScopeConfig(),
            componentId: NowPlayingComponentId.artwork,
            propertyKey: 'scale',
            value: 0.8,
          );
      await studio.saveNowPlayingScope(other, otherScope);
      await _pumpMicrotasks();
      expect(resolverSub.read().artworkScale, 1.0);

      // Guardar en la plataforma activa sí se refleja inmediatamente.
      final StudioComponentScopeConfig activeScope =
          const StudioComponentEditorService()
              .updateScopeProperty(
                scope: const StudioComponentScopeConfig(),
                componentId: NowPlayingComponentId.artwork,
                propertyKey: 'scale',
                value: 1.15,
              )
              .withComponentConfig(
                StudioComponentConfig.fromJson(
                  NowPlayingComponentId.volume,
                  <String, Object?>{
                    'properties': <String, Object?>{'visible': false},
                  },
                ),
              );
      await studio.saveNowPlayingScope(active, activeScope);
      await _pumpMicrotasks();

      expect(resolverSub.read().artworkScale, 1.15);
      expect(resolverSub.read().volumeVisible, isFalse);

      // Eliminar la clave vuelve a defaults en vivo.
      await settings.remove(AppConstants.keyStudioPersonalization);
      await _pumpMicrotasks();
      expect(resolverSub.read().artworkScale, 1.0);
      expect(resolverSub.read().volumeVisible, isTrue);
    });
  });
}
