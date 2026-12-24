import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/app_constants.dart';
import '../di/service_locator.dart';
import '../models/update_info.dart';
import '../services/app_updater_service.dart';
import '../services/audio_engine_service.dart';
import '../services/global_hotkey_service.dart';
import '../services/permission_service.dart';
import '../services/settings_service.dart';
import '../services/storage_paths_service.dart';
import '../services/tray_service.dart';
import '../services/update_service.dart';
import '../services/window_service.dart';
import '../studio/now_playing_studio_resolver.dart';
import '../studio/studio_personalization.dart';
import '../studio/studio_personalization_service.dart';
import '../studio/studio_platform.dart';

final Provider<SettingsService> settingsServiceProvider =
    Provider<SettingsService>((Ref ref) => sl<SettingsService>());

/// Motor de audio; se usa de forma puntual para consultar propiedades de mpv.
final Provider<AudioEngineService> audioEngineProvider =
    Provider<AudioEngineService>((Ref ref) => sl<AudioEngineService>());

/// Preferencias reactivas: emite la cachǸ actual y cada cambio.
final StreamProvider<Map<String, String>> settingsValuesProvider =
    StreamProvider<Map<String, String>>((Ref ref) {
      final SettingsService service = ref.watch(settingsServiceProvider);
      return service.changes;
    });

final Provider<bool> onboardingDoneProvider = Provider<bool>((Ref ref) {
  final AsyncValue<Map<String, String>> values = ref.watch(
    settingsValuesProvider,
  );
  return values.maybeWhen(
    data: (Map<String, String> map) =>
        map[AppConstants.keyOnboardingDone] == 'true',
    orElse: () => ref.watch(settingsServiceProvider).onboardingDone,
  );
});

final Provider<StoragePathsService> storagePathsServiceProvider =
    Provider<StoragePathsService>((Ref ref) => sl<StoragePathsService>());

final Provider<PermissionService> permissionServiceProvider =
    Provider<PermissionService>((Ref ref) => sl<PermissionService>());

final Provider<UpdateService> updateServiceProvider = Provider<UpdateService>(
  (Ref ref) => sl<UpdateService>(),
);

/// Proveedor concreto del updater (necesario para el diǭlogo y Android).
final Provider<AppUpdaterService> appUpdaterServiceProvider =
    Provider<AppUpdaterService>((Ref ref) => sl<AppUpdaterService>());

/// Desenlace del instalador del sistema: Ǹxito, cancelaci��n o error.
final StreamProvider<ApkInstallOutcome> apkInstallOutcomeProvider =
    StreamProvider<ApkInstallOutcome>((Ref ref) {
      return ref.watch(appUpdaterServiceProvider).installOutcomes;
    });

final Provider<WindowService> windowServiceProvider = Provider<WindowService>(
  (Ref ref) => sl<WindowService>(),
);

final Provider<TrayService> trayServiceProvider = Provider<TrayService>(
  (Ref ref) => sl<TrayService>(),
);

final Provider<GlobalHotkeyService> globalHotkeyServiceProvider =
    Provider<GlobalHotkeyService>((Ref ref) => sl<GlobalHotkeyService>());

/// Estado nativo de la ventana, observable por el shell.
final Provider<ValueNotifier<WindowUiState>> windowStateProvider =
    Provider<ValueNotifier<WindowUiState>>(
      (Ref ref) => ref.watch(windowServiceProvider).state,
    );

final FutureProvider<UpdateInfo?> latestUpdateProvider =
    FutureProvider<UpdateInfo?>((Ref ref) {
      return ref.watch(updateServiceProvider).checkForUpdates();
    });

final FutureProvider<String> currentVersionProvider = FutureProvider<String>((
  Ref ref,
) {
  return ref.watch(updateServiceProvider).currentVersion();
});

/// Servicio central de personalización Studio (persistencia + migración).
///
/// Reutiliza el singleton registrado en DI cuando comparte la misma instancia
/// de [SettingsService], evitando estados en memoria desincronizados.
final Provider<StudioPersonalizationService>
studioPersonalizationServiceProvider = Provider<StudioPersonalizationService>((
  Ref ref,
) {
  final SettingsService settings = ref.watch(settingsServiceProvider);
  if (sl.isRegistered<StudioPersonalizationService>() &&
      sl.isRegistered<SettingsService>() &&
      identical(sl<SettingsService>(), settings)) {
    return sl<StudioPersonalizationService>();
  }
  return StudioPersonalizationService(settings);
});

/// Plataforma Studio actual (null si no soportada).
final Provider<StudioPlatform?> studioCurrentPlatformProvider =
    Provider<StudioPlatform?>((Ref ref) {
      return ref
          .watch(studioPersonalizationServiceProvider)
          .resolveCurrentPlatform();
    });

/// Estado completo de personalización Studio, reactivo a cambios persistidos.
/// Solo se reconstruye cuando cambia la clave de Studio (no otros settings).
final Provider<StudioPersonalization> studioPersonalizationProvider =
    Provider<StudioPersonalization>((Ref ref) {
      final SettingsService settings = ref.watch(settingsServiceProvider);
      final String? streamRaw = ref.watch(
        settingsValuesProvider.select(
          (AsyncValue<Map<String, String>> v) => v.maybeWhen(
            data: (Map<String, String> values) =>
                values[AppConstants.keyStudioPersonalization],
            orElse: () =>
                settings.getString(AppConstants.keyStudioPersonalization),
          ),
        ),
      );
      final String? effectiveRaw =
          streamRaw ??
          settings.getString(AppConstants.keyStudioPersonalization);
      if (effectiveRaw != null && effectiveRaw.isNotEmpty) {
        return StudioPersonalization.decode(effectiveRaw);
      }
      // Fallback seguro: defaults (equivale a UI actual, sin overrides).
      return StudioPersonalization.defaults();
    });

/// Resolver efectivo de Now Playing para la plataforma activa.
/// Null platform => defaults seguros (sin overrides).
final Provider<NowPlayingStudioResolver> nowPlayingStudioResolverProvider =
    Provider<NowPlayingStudioResolver>((Ref ref) {
      final StudioPlatform? platform = ref.watch(studioCurrentPlatformProvider);
      final StudioPersonalization personalization = ref.watch(
        studioPersonalizationProvider,
      );
      final profile = studioProfileForPlatform(personalization, platform);
      return NowPlayingStudioResolver.fromProfile(profile);
    });
