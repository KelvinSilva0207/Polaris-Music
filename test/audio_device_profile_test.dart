import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:polaris_music/core/constants/app_constants.dart';
import 'package:polaris_music/core/database/app_database.dart';
import 'package:polaris_music/core/models/equalizer_config.dart';
import 'package:polaris_music/core/services/audio_device_profile_service.dart';
import 'package:polaris_music/core/services/audio_engine_service.dart';
import 'package:polaris_music/core/services/settings_service.dart';
import 'package:polaris_music/core/services/system_audio_service.dart';
import 'package:polaris_music/core/utils/equalizer_dsp.dart';
import 'package:polaris_music/features/equalizer/domain/equalizer_controller.dart';

class _SilentPlatformPlayer extends PlatformPlayer {
  _SilentPlatformPlayer() : super(configuration: const PlayerConfiguration());
}

class _RecordingEngine extends AudioEngineService {
  _RecordingEngine()
    : super(player: Player(platformPlayer: _SilentPlatformPlayer()));

  final List<String> filters = <String>[];

  @override
  bool get dspAvailable => true;

  @override
  Future<void> setAudioFilter(
    String filter, {
    List<String> fallbacks = const <String>[],
  }) async {
    filters.add(filter);
  }
}

class _MutableSystemAudio extends SystemAudioService {
  _MutableSystemAudio({
    required super.engine,
    required super.settings,
    required AudioOutputDevice initial,
  }) : _current = initial;

  final StreamController<AudioOutputDevice> _changes =
      StreamController<AudioOutputDevice>.broadcast();
  AudioOutputDevice _current;

  @override
  AudioOutputDevice? get currentOutput => _current;

  @override
  Stream<AudioOutputDevice> get outputChanged => _changes.stream;

  void emit(AudioOutputDevice device) {
    _current = device;
    _changes.add(device);
  }

  @override
  Future<void> dispose() async {
    await _changes.close();
    await super.dispose();
  }
}

String _expectedChain(EqualizerConfig config) => EqualizerDsp.buildFilter(
  enabled: true,
  gains: config.bands,
  frequencies: config.frequencies,
  preampDb: config.preampDb,
  mode: config.mode,
  filters: config.filters,
  sub: config.sub,
);

Future<void> _waitFor(
  Future<bool> Function() condition, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (!await condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('La condición no se cumplió antes de $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

class _FixedSystemAudio extends SystemAudioService {
  _FixedSystemAudio({
    required super.engine,
    required super.settings,
    required this.device,
  });

  final AudioOutputDevice device;

  @override
  AudioOutputDevice? get currentOutput => device;
}

const EqualizerConfig _windowsConfig = EqualizerConfig(
  preampDb: -2,
  bands: <double>[4, 2, 0, 0, 0, 0, 0, 0, 1, 1],
);

const EqualizerConfig _androidConfig = EqualizerConfig(
  preampDb: -1,
  bands: <double>[1, 0, 0, 2, 3, 2, 0, 0, 0, 0],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('los perfiles por salida quedan aislados y notify evita ecos', () async {
    final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final SettingsService settings = SettingsService(db.settingsDao);
    await settings.load();
    addTearDown(settings.dispose);

    const AudioOutputDevice windows = AudioOutputDevice(
      key: 'windows:wasapi-altavoces',
      name: 'Altavoces',
      platform: 'windows',
    );
    const AudioOutputDevice android = AudioOutputDevice(
      key: 'android:builtInSpeaker:Altavoz:2',
      name: 'Altavoz',
      platform: 'android',
    );
    final SystemAudioService system = _FixedSystemAudio(
      engine: _RecordingEngine(),
      settings: settings,
      device: windows,
    );
    addTearDown(system.dispose);
    final AudioDeviceProfileService profiles = AudioDeviceProfileService(
      settings: settings,
      systemAudio: system,
    );
    addTearDown(profiles.dispose);

    await profiles.setEnabled(true);
    final List<EqualizerConfig?> emissions = <EqualizerConfig?>[];
    final subscription = profiles.activeProfileChanged.listen(emissions.add);
    addTearDown(subscription.cancel);
    await Future<void>.delayed(Duration.zero);
    emissions.clear();

    await profiles.saveFor(windows, _windowsConfig, notify: false);
    await Future<void>.delayed(Duration.zero);
    expect(emissions, isEmpty);
    expect(
      await settings.getScoped(
        profiles.scopeFor(windows),
        AppConstants.keyEqConfig,
      ),
      _windowsConfig.serialize(),
    );
    expect(profiles.activeConfig?.serialize(), _windowsConfig.serialize());

    final EqualizerConfig updatedWindows = _windowsConfig.copyWith(
      preampDb: -3,
    );
    await profiles.saveFor(windows, updatedWindows);
    await Future<void>.delayed(Duration.zero);
    expect(emissions, hasLength(1));
    expect(emissions.single?.serialize(), updatedWindows.serialize());

    await profiles.saveFor(android, _androidConfig);
    await Future<void>.delayed(Duration.zero);
    expect(emissions, hasLength(1));
    expect(profiles.activeConfig?.serialize(), updatedWindows.serialize());

    expect(profiles.scopeFor(windows), isNot(profiles.scopeFor(android)));
    expect(
      (await profiles.loadFor(windows))?.serialize(),
      updatedWindows.serialize(),
    );
    expect(
      (await profiles.loadFor(android))?.serialize(),
      _androidConfig.serialize(),
    );

    // Borrar el perfil de Android no toca el de Windows ni el global.
    await profiles.deleteFor(android);
    expect(await profiles.loadFor(android), isNull);
    expect(
      (await profiles.loadFor(windows))?.serialize(),
      updatedWindows.serialize(),
    );
    expect(settings.stringOr(AppConstants.keyEqConfig, ''), '');
  });

  test('cambiar salida recupera el perfil, desconectar no lo borra y el global respalda', () async {
    final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final SettingsService settings = SettingsService(db.settingsDao);
    await settings.load();
    addTearDown(settings.dispose);

    const AudioOutputDevice windows = AudioOutputDevice(
      key: 'windows:wasapi-altavoces',
      name: 'Altavoces',
      platform: 'windows',
    );
    const AudioOutputDevice android = AudioOutputDevice(
      key: 'android:builtInSpeaker:Altavoz:2',
      name: 'Altavoz',
      platform: 'android',
    );
    const AudioOutputDevice disconnected = AudioOutputDevice(
      key: 'windows:wasapi-desconectado',
      name: 'Salida desconectada',
      platform: 'windows',
    );
    const EqualizerConfig globalConfig = EqualizerConfig(
      preampDb: -1.5,
      bands: <double>[1, 1, 0, 0, 0, 0, 0, 0, 0, 0],
    );
    await settings.setString(
      AppConstants.keyEqConfig,
      globalConfig.serialize(),
      notify: false,
    );
    await settings.setString(AppConstants.keyEqPreset, 'Flat', notify: false);
    await settings.setString(AppConstants.keyEqEnabled, 'true', notify: false);

    final _RecordingEngine engine = _RecordingEngine();
    final _MutableSystemAudio system = _MutableSystemAudio(
      engine: engine,
      settings: settings,
      initial: windows,
    );
    addTearDown(system.dispose);
    final AudioDeviceProfileService profiles = AudioDeviceProfileService(
      settings: settings,
      systemAudio: system,
    );
    addTearDown(profiles.dispose);

    // Ambos perfiles se guardan antes de activar la aplicación automática.
    await profiles.saveFor(windows, _windowsConfig);
    await profiles.saveFor(android, _androidConfig);
    await profiles.setEnabled(true);
    await Future<void>.delayed(Duration.zero);
    expect(profiles.activeConfig?.serialize(), _windowsConfig.serialize());

    final EqualizerController controller = EqualizerController(
      db.eqDao,
      settings,
      engine,
      profiles,
    );
    addTearDown(controller.dispose);
    await controller.load();

    expect(controller.state.perDeviceProfiles, isTrue);
    expect(controller.state.usingDeviceProfile, isTrue);
    expect(controller.state.activeDeviceName, windows.name);
    expect(controller.state.config.serialize(), _windowsConfig.serialize());
    expect(engine.filters.last, _expectedChain(_windowsConfig));

    // Cambiar de dispositivo recupera la configuración de Android.
    system.emit(android);
    await _waitFor(
      () async =>
          controller.state.activeDeviceName == android.name &&
          engine.filters.last == _expectedChain(_androidConfig),
    );
    expect(controller.state.usingDeviceProfile, isTrue);
    expect(controller.state.config.serialize(), _androidConfig.serialize());

    // Desconectar la salida no destruye los perfiles y cae al global.
    system.emit(disconnected);
    await _waitFor(
      () async =>
          !controller.state.usingDeviceProfile &&
          controller.state.config.serialize() == globalConfig.serialize(),
    );
    expect(controller.state.activeDeviceName, isNull);
    expect(engine.filters.last, _expectedChain(globalConfig));
    expect(
      (await profiles.loadFor(windows))?.serialize(),
      _windowsConfig.serialize(),
    );
    expect(
      (await profiles.loadFor(android))?.serialize(),
      _androidConfig.serialize(),
    );
    expect(
      settings.stringOr(AppConstants.keyEqConfig, ''),
      globalConfig.serialize(),
    );

    // Al reconectar vuelve el perfil guardado de esa salida.
    system.emit(android);
    await _waitFor(
      () async =>
          controller.state.activeDeviceName == android.name &&
          controller.state.usingDeviceProfile &&
          engine.filters.last == _expectedChain(_androidConfig),
    );

    // Editar una banda con perfil activo solo actualiza ese perfil.
    await controller.setBand(0, 7);
    final EqualizerConfig editedAndroid = controller.state.config;
    await _waitFor(
      () async =>
          (await profiles.loadFor(android))?.bands.first == 7 &&
          engine.filters.last == _expectedChain(editedAndroid),
    );
    expect(editedAndroid.bands.first, 7);
    expect(
      (await profiles.loadFor(windows))?.serialize(),
      _windowsConfig.serialize(),
    );
    expect(
      (await profiles.loadFor(android))?.serialize(),
      editedAndroid.serialize(),
    );
    expect(
      settings.stringOr(AppConstants.keyEqConfig, ''),
      globalConfig.serialize(),
    );

    // Volver a Windows restaura su perfil original sin cambios de Android.
    system.emit(windows);
    await _waitFor(
      () async =>
          controller.state.activeDeviceName == windows.name &&
          engine.filters.last == _expectedChain(_windowsConfig),
    );
    expect(controller.state.config.serialize(), _windowsConfig.serialize());
    expect(
      (await profiles.loadFor(android))?.serialize(),
      editedAndroid.serialize(),
    );

    // Guardar otro perfil no altera el activo, el de Android ni el global.
    final EqualizerConfig otherConfig = _androidConfig.copyWith(preampDb: -4);
    await profiles.saveFor(disconnected, otherConfig, notify: false);
    await Future<void>.delayed(Duration.zero);
    expect(controller.state.config.serialize(), _windowsConfig.serialize());
    expect(engine.filters.last, _expectedChain(_windowsConfig));
    expect(
      (await profiles.loadFor(disconnected))?.serialize(),
      otherConfig.serialize(),
    );
    expect(
      (await profiles.loadFor(windows))?.serialize(),
      _windowsConfig.serialize(),
    );
    expect(
      (await profiles.loadFor(android))?.serialize(),
      editedAndroid.serialize(),
    );
    expect(
      settings.stringOr(AppConstants.keyEqConfig, ''),
      globalConfig.serialize(),
    );
  });
}
