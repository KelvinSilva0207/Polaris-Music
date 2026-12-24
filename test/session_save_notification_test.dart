import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' show AudioDevice;
import 'package:polaris_music/core/constants/app_constants.dart';
import 'package:polaris_music/core/services/audio_output_engine.dart';
import 'package:polaris_music/core/services/audio_output_selection_service.dart';
import 'package:polaris_music/core/services/playback_session_service.dart';

import 'support/fake_settings_service.dart';

/// Motor de salida mínimo: cuenta cuántas veces se le pide cambiar de
/// dispositivo y no toca libmpv.
class _CountingOutputEngine implements AudioOutputEngine {
  _CountingOutputEngine(List<AudioDevice> devices)
    : _devices = List<AudioDevice>.of(devices);

  final List<AudioDevice> _devices;
  final StreamController<List<AudioDevice>> _devicesController =
      StreamController<List<AudioDevice>>.broadcast();
  final StreamController<AudioDevice> _selectedController =
      StreamController<AudioDevice>.broadcast();

  AudioDevice _current = AudioDevice.auto();
  int setAudioDeviceCalls = 0;

  @override
  List<AudioDevice> get availableAudioDevices =>
      List<AudioDevice>.unmodifiable(_devices);

  @override
  Stream<List<AudioDevice>> get availableAudioDevicesChanged =>
      _devicesController.stream;

  @override
  AudioDevice get currentAudioDevice => _current;

  @override
  Stream<AudioDevice> get currentAudioDeviceChanged =>
      _selectedController.stream;

  @override
  bool get audioOutputSelectionAvailable => true;

  @override
  Future<void> setAudioDevice(AudioDevice device) async {
    setAudioDeviceCalls++;
    _current = device;
    _selectedController.add(device);
  }

  Future<void> dispose() async {
    await _devicesController.close();
    await _selectedController.close();
  }
}

/// Preferencias en memoria que sí emiten por [changes] cuando `notify` es true,
/// igual que `SettingsService` en producción.
class _EmittingSettings extends FakeSettingsService {
  final StreamController<Map<String, String>> _controller =
      StreamController<Map<String, String>>.broadcast();

  @override
  Stream<Map<String, String>> get changes => _controller.stream;

  @override
  Future<void> setString(String key, String value, {bool notify = true}) async {
    await super.setString(key, value, notify: notify);
    if (notify && !_controller.isClosed) _controller.add(values);
  }

  Future<void> disposeEmitting() => _controller.close();
}

void main() {
  const AudioDevice speakers = AudioDevice('wasapi\\speakers', 'Altavoces USB');
  const AudioDevice headphones = AudioDevice(
    'wasapi\\headphones',
    'Auriculares',
  );

  group('Guardado de sesión', () {
    test('no notifica cambios globales de preferencias', () async {
      final FakeSettingsService settings = FakeSettingsService();
      final PlaybackSessionService service = PlaybackSessionService(settings);

      await service.save(
        const PlaybackSession(
          paths: <String>[r'C:\Music\a.mp3'],
          index: 0,
          positionMs: 1200,
          playing: true,
        ),
      );

      expect(settings.notifiedKeys, isEmpty);
      expect(settings.getString(AppConstants.keyPlaybackSession), isNotEmpty);
    });

    test('no reaplica el dispositivo de audio elegido', () async {
      final _EmittingSettings settings = _EmittingSettings();
      final _CountingOutputEngine engine = _CountingOutputEngine(<AudioDevice>[
        speakers,
        headphones,
      ]);
      await settings.setString(
        AppConstants.keyAudioOutputDevice,
        speakers.name,
        notify: false,
      );
      final AudioOutputSelectionService selector = AudioOutputSelectionService(
        engine: engine,
        settings: settings,
      );
      await selector.initialize();
      expect(selector.hasExplicitSelection, isTrue);
      final int callsAfterInit = engine.setAudioDeviceCalls;

      final PlaybackSessionService sessions = PlaybackSessionService(settings);
      await sessions.save(
        const PlaybackSession(
          paths: <String>[r'C:\Music\a.mp3', r'C:\Music\b.flac'],
          index: 1,
          positionMs: 42000,
          playing: true,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(engine.setAudioDeviceCalls, callsAfterInit);
      expect(selector.state.selected.name, speakers.name);
      selector.dispose();
      await settings.disposeEmitting();
      await engine.dispose();
    });

    test('la salida sigue reaccionando a su propia preferencia', () async {
      final _EmittingSettings settings = _EmittingSettings();
      final _CountingOutputEngine engine = _CountingOutputEngine(<AudioDevice>[
        speakers,
        headphones,
      ]);
      await settings.setString(
        AppConstants.keyAudioOutputDevice,
        speakers.name,
        notify: false,
      );
      final AudioOutputSelectionService selector = AudioOutputSelectionService(
        engine: engine,
        settings: settings,
      );
      await selector.initialize();
      final int callsBefore = engine.setAudioDeviceCalls;

      await settings.setString(
        AppConstants.keyAudioOutputDevice,
        headphones.name,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(engine.setAudioDeviceCalls, callsBefore + 1);
      expect(selector.state.selected.name, headphones.name);
      selector.dispose();
      await settings.disposeEmitting();
      await engine.dispose();
    });
  });
}
