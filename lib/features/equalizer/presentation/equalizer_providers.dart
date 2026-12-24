import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/audio_device_profile_service.dart';
import '../../../core/services/audio_engine_service.dart';
import '../../../core/services/settings_service.dart';
import '../domain/equalizer_controller.dart';

/// Dependencias del ecualizador, inyectables desde el árbol de providers.
///
/// Producción las sobrescribe en `main.dart` con las instancias del service
/// locator. Así la pantalla y sus pruebas no necesitan importar el localizador
/// completo (que a su vez arrastra el actualizador).
final Provider<EqDao> equalizerDaoProvider = Provider<EqDao>(
  (Ref ref) => throw StateError('equalizerDaoProvider no configurado'),
);

final Provider<SettingsService> equalizerSettingsProvider =
    Provider<SettingsService>(
      (Ref ref) => throw StateError('equalizerSettingsProvider no configurado'),
    );

final Provider<AudioEngineService> equalizerEngineProvider =
    Provider<AudioEngineService>(
      (Ref ref) => throw StateError('equalizerEngineProvider no configurado'),
    );

final Provider<AudioDeviceProfileService> equalizerProfilesProvider =
    Provider<AudioDeviceProfileService>(
      (Ref ref) => throw StateError('equalizerProfilesProvider no configurado'),
    );

final StateNotifierProvider<EqualizerController, EqualizerState>
equalizerControllerProvider =
    StateNotifierProvider<EqualizerController, EqualizerState>((Ref ref) {
      final EqualizerController controller = EqualizerController(
        ref.watch(equalizerDaoProvider),
        ref.watch(equalizerSettingsProvider),
        ref.watch(equalizerEngineProvider),
        ref.watch(equalizerProfilesProvider),
      );
      unawaited(controller.load());
      return controller;
    });

/// Atajo para saber si el DSP real está conectado (libmpv disponible).
final Provider<bool> equalizerBackendAvailableProvider = Provider<bool>(
  (Ref ref) => ref.watch(equalizerEngineProvider).dspAvailable,
);
