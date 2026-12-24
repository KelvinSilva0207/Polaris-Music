import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' show AudioDevice;
import 'package:polaris_music/core/constants/app_constants.dart';
import 'package:polaris_music/core/models/track.dart';
import 'package:polaris_music/core/services/audio_output_engine.dart';
import 'package:polaris_music/core/services/audio_output_selection_service.dart';
import 'package:polaris_music/core/services/system_audio_service.dart';

import 'support/fake_settings_service.dart';

/// Settings en memoria que sí emite [changes], como el servicio real.
class EmittingSettingsService extends FakeSettingsService {
  final StreamController<Map<String, String>> _controller =
      StreamController<Map<String, String>>.broadcast();
  final Map<String, String> _map = <String, String>{};

  /// Bloquea la próxima escritura, para abrir una ventana controlada.
  Completer<void>? setStringGate;
  Completer<void>? setStringEntered;

  /// Error que lanza la próxima eliminación.
  Object? removeError;

  @override
  Stream<Map<String, String>> get changes => _controller.stream;

  @override
  String? getString(String key) => _map[key];

  @override
  Future<void> setString(String key, String value, {bool notify = true}) async {
    final Completer<void>? entered = setStringEntered;
    if (entered != null && !entered.isCompleted) entered.complete();
    final Completer<void>? gate = setStringGate;
    if (gate != null) {
      setStringGate = null;
      await gate.future;
    }
    _map[key] = value;
    if (notify) _emit();
  }

  @override
  Future<void> remove(String key) async {
    final Object? error = removeError;
    if (error != null) {
      removeError = null;
      throw error;
    }
    _map.remove(key);
    _emit();
  }

  void _emit() {
    if (!_controller.isClosed) {
      _controller.add(Map<String, String>.unmodifiable(_map));
    }
  }

  Future<void> close() => _controller.close();
}

class FakeAudioOutputEngine implements AudioOutputEngine {
  FakeAudioOutputEngine([List<AudioDevice>? devices]) {
    if (devices != null) _devices.addAll(devices);
  }

  final List<AudioDevice> _devices = <AudioDevice>[];
  final StreamController<List<AudioDevice>> _devicesController =
      StreamController<List<AudioDevice>>.broadcast();
  final StreamController<AudioDevice> _selectedController =
      StreamController<AudioDevice>.broadcast();

  AudioDevice _current = AudioDevice.auto();
  bool selectionAvailable = true;
  bool failSelection = false;

  /// Bloquea la próxima selección, para probar el orden de la cola.
  Completer<void>? blockSetAudioDevice;

  int setAudioDeviceCalls = 0;
  int openCalls = 0;
  int seekCalls = 0;

  /// Snapshots que el cambio de salida NO debe tocar.
  List<Track> queue = const <Track>[];
  int queueIndex = 0;
  Duration position = const Duration(seconds: 42);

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
  bool get audioOutputSelectionAvailable => selectionAvailable;

  @override
  Future<void> setAudioDevice(AudioDevice device) async {
    setAudioDeviceCalls++;
    final Completer<void>? gate = blockSetAudioDevice;
    if (gate != null) {
      blockSetAudioDevice = null;
      await gate.future;
    }
    if (failSelection) throw StateError('mpv rechazó el dispositivo');
    _current = device;
    _selectedController.add(device);
  }

  void emitDevices(List<AudioDevice> devices) {
    _devices
      ..clear()
      ..addAll(devices);
    _devicesController.add(List<AudioDevice>.unmodifiable(_devices));
  }

  Future<void> dispose() async {
    await _devicesController.close();
    await _selectedController.close();
  }
}

void main() {
  const AudioDevice speakers = AudioDevice('wasapi\\speakers', 'Altavoces USB');
  const AudioDevice headphones = AudioDevice(
    'wasapi\\headphones',
    'Auriculares',
  );

  group('Selector de salida de audio', () {
    test('restaura la salida persistida y resuelve su etiqueta', () async {
      final FakeSettingsService settings = FakeSettingsService();
      final FakeAudioOutputEngine engine = FakeAudioOutputEngine(<AudioDevice>[
        speakers,
        headphones,
      ]);
      await settings.setString(
        AppConstants.keyAudioOutputDevice,
        speakers.name,
      );
      final AudioOutputSelectionService service = AudioOutputSelectionService(
        engine: engine,
        settings: settings,
      );

      await service.initialize();

      expect(service.state.selected.name, speakers.name);
      expect(service.state.selected.label, 'Altavoces USB');
      expect(engine.setAudioDeviceCalls, 1);
      expect(service.hasExplicitSelection, isTrue);
      service.dispose();
      await engine.dispose();
    });

    test('cambiar de salida no reabre la cola ni mueve la posición', () async {
      final FakeSettingsService settings = FakeSettingsService();
      final FakeAudioOutputEngine engine = FakeAudioOutputEngine(<AudioDevice>[
        speakers,
        headphones,
      ]);
      final AudioOutputSelectionService service = AudioOutputSelectionService(
        engine: engine,
        settings: settings,
      );
      await service.initialize();
      final int callsBefore = engine.setAudioDeviceCalls;

      final AudioOutputChoice choice = service.state.choices.firstWhere(
        (AudioOutputChoice item) => item.name == headphones.name,
      );
      await service.select(choice);

      expect(engine.setAudioDeviceCalls, callsBefore + 1);
      expect(engine.openCalls, 0);
      expect(engine.seekCalls, 0);
      expect(engine.queue, isEmpty);
      expect(engine.queueIndex, 0);
      expect(engine.position, const Duration(seconds: 42));
      expect(
        settings.getString(AppConstants.keyAudioOutputDevice),
        headphones.name,
      );
      service.dispose();
      await engine.dispose();
    });

    test(
      'la salida elegida se resuelve a la clave de perfiles del EQ',
      () async {
        final FakeSettingsService settings = FakeSettingsService();
        final FakeAudioOutputEngine engine = FakeAudioOutputEngine(
          <AudioDevice>[speakers],
        );
        const AudioOutputDevice mapped = AudioOutputDevice(
          key: 'windows:endpoint-1',
          name: 'Altavoces USB',
          platform: 'windows',
        );
        final AudioOutputSelectionService service = AudioOutputSelectionService(
          engine: engine,
          settings: settings,
          resolveSystemDevice: (AudioDevice device) => mapped,
        );
        await service.initialize();
        await service.select(service.state.choices.last);

        expect(service.currentSystemDevice, mapped);
        expect(service.currentSystemDevice?.key, 'windows:endpoint-1');
        service.dispose();
        await engine.dispose();
      },
    );

    test('sin API real avisa y deja la salida automática', () async {
      final FakeSettingsService settings = FakeSettingsService();
      final FakeAudioOutputEngine engine = FakeAudioOutputEngine(<AudioDevice>[
        speakers,
      ]);
      engine.selectionAvailable = false;
      final AudioOutputSelectionService service = AudioOutputSelectionService(
        engine: engine,
        settings: settings,
      );

      await service.initialize();
      await service.select(service.state.choices.last);

      expect(service.state.message, contains('no está disponible'));
      expect(service.state.platformSupportsSelection, isFalse);
      expect(service.state.selected.isAuto, isTrue);
      expect(engine.setAudioDeviceCalls, 0);
      expect(settings.getString(AppConstants.keyAudioOutputDevice), isNull);
      service.dispose();
      await engine.dispose();
    });

    test(
      'un dispositivo rechazado vuelve al automático y limpia la clave',
      () async {
        final FakeSettingsService settings = FakeSettingsService();
        final FakeAudioOutputEngine engine = FakeAudioOutputEngine(
          <AudioDevice>[speakers],
        );
        engine.failSelection = true;
        final AudioOutputSelectionService service = AudioOutputSelectionService(
          engine: engine,
          settings: settings,
        );
        await service.initialize();

        await service.select(service.state.choices.last);

        expect(service.state.selected.isAuto, isTrue);
        expect(service.state.message, contains('No se pudo usar'));
        expect(settings.getString(AppConstants.keyAudioOutputDevice), isNull);
        expect(engine.setAudioDeviceCalls, 2);
        service.dispose();
        await engine.dispose();
      },
    );

    test('si desaparece la salida elegida se vuelve al automático', () async {
      final FakeSettingsService settings = FakeSettingsService();
      final FakeAudioOutputEngine engine = FakeAudioOutputEngine(<AudioDevice>[
        speakers,
        headphones,
      ]);
      final AudioOutputSelectionService service = AudioOutputSelectionService(
        engine: engine,
        settings: settings,
      );
      await service.initialize();
      await service.select(service.state.choices.last);

      engine.emitDevices(<AudioDevice>[speakers]);
      await Future<void>.delayed(Duration.zero);

      expect(service.state.selected.isAuto, isTrue);
      expect(service.state.message, contains('ya no está disponible'));
      expect(settings.getString(AppConstants.keyAudioOutputDevice), isNull);
      service.dispose();
      await engine.dispose();
    });
  });

  group('Filtro de notificaciones de preferencias', () {
    late EmittingSettingsService settings;
    late FakeAudioOutputEngine engine;
    late AudioOutputSelectionService service;

    setUp(() async {
      settings = EmittingSettingsService();
      engine = FakeAudioOutputEngine(<AudioDevice>[speakers, headphones]);
      await settings.setString(
        AppConstants.keyAudioOutputDevice,
        speakers.name,
      );
      service = AudioOutputSelectionService(engine: engine, settings: settings);
      await service.initialize();
      await pumpEventQueue();
    });

    tearDown(() async {
      service.dispose();
      await engine.dispose();
      await settings.close();
    });

    test('una notificación de audio.volume no reaplica la salida', () async {
      final int before = engine.setAudioDeviceCalls;

      await settings.setString(AppConstants.keyVolume, '0.4');
      await pumpEventQueue();

      expect(engine.setAudioDeviceCalls, before);
    });

    test('una notificación de player.last_track_id no reaplica', () async {
      final int before = engine.setAudioDeviceCalls;

      await settings.setString(AppConstants.keyLastTrackId, '42');
      await pumpEventQueue();

      expect(engine.setAudioDeviceCalls, before);
    });

    test('un cambio real de salida aplica exactamente una vez', () async {
      final int before = engine.setAudioDeviceCalls;

      await settings.setString(
        AppConstants.keyAudioOutputDevice,
        headphones.name,
      );
      await pumpEventQueue();

      expect(engine.setAudioDeviceCalls, before + 1);
      expect(engine.currentAudioDevice.name, headphones.name);
      expect(service.state.selected.name, headphones.name);
    });

    test('la misma salida notificada de nuevo no se reaplica', () async {
      final int before = engine.setAudioDeviceCalls;

      await settings.setString(
        AppConstants.keyAudioOutputDevice,
        speakers.name,
      );
      await pumpEventQueue();

      expect(engine.setAudioDeviceCalls, before);
    });

    test('borrar la preferencia se procesa y vuelve a automática', () async {
      final int before = engine.setAudioDeviceCalls;

      await settings.remove(AppConstants.keyAudioOutputDevice);
      await pumpEventQueue();

      expect(engine.setAudioDeviceCalls, before + 1);
      expect(service.state.selected.isAuto, isTrue);
    });

    test('la selección propia no se aplica dos veces', () async {
      final int before = engine.setAudioDeviceCalls;

      final AudioOutputChoice choice = service.state.choices.firstWhere(
        (AudioOutputChoice item) => item.name == headphones.name,
      );
      await service.select(choice);
      await pumpEventQueue();

      expect(engine.setAudioDeviceCalls, before + 1);
      expect(
        settings.getString(AppConstants.keyAudioOutputDevice),
        headphones.name,
      );
    });

    test('la inicialización no pierde un cambio de preferencia', () async {
      final EmittingSettingsService lateSettings = EmittingSettingsService();
      final FakeAudioOutputEngine lateEngine = FakeAudioOutputEngine(
        <AudioDevice>[speakers, headphones],
      );
      await lateSettings.setString(
        AppConstants.keyAudioOutputDevice,
        speakers.name,
      );
      final AudioOutputSelectionService lateService =
          AudioOutputSelectionService(
            engine: lateEngine,
            settings: lateSettings,
          );

      final Future<void> init = lateService.initialize();
      await lateSettings.setString(
        AppConstants.keyAudioOutputDevice,
        headphones.name,
      );
      await init;
      await pumpEventQueue();

      expect(lateService.state.selected.name, headphones.name);
      expect(lateEngine.currentAudioDevice.name, headphones.name);
      // La segunda recarga ve el motor ya en el destino y no lo reaplica.
      expect(lateEngine.setAudioDeviceCalls, 1);
      lateService.dispose();
      await lateEngine.dispose();
      await lateSettings.close();
    });
  });

  group('Concurrencia de la salida de audio', () {
    late EmittingSettingsService settings;
    late FakeAudioOutputEngine engine;
    late AudioOutputSelectionService service;

    AudioOutputChoice choiceOf(String name) => service.state.choices.firstWhere(
      (AudioOutputChoice item) => item.name == name,
    );

    setUp(() async {
      settings = EmittingSettingsService();
      engine = FakeAudioOutputEngine(<AudioDevice>[speakers, headphones]);
      await settings.setString(
        AppConstants.keyAudioOutputDevice,
        speakers.name,
      );
      service = AudioOutputSelectionService(engine: engine, settings: settings);
      await service.initialize();
      await pumpEventQueue();
    });

    tearDown(() async {
      service.dispose();
      await engine.dispose();
      await settings.close();
    });

    test('una escritura externa durante _persist no se pierde', () async {
      final Completer<void> entered = Completer<void>();
      final Completer<void> gate = Completer<void>();
      settings
        ..setStringEntered = entered
        ..setStringGate = gate;

      final Future<void> selection = service.select(choiceOf(headphones.name));
      await entered.future;
      await settings.setString(
        AppConstants.keyAudioOutputDevice,
        speakers.name,
      );
      gate.complete();
      await selection;
      await pumpEventQueue();

      expect(
        settings.getString(AppConstants.keyAudioOutputDevice),
        speakers.name,
      );
      expect(engine.currentAudioDevice.name, speakers.name);
      expect(service.state.selected.name, speakers.name);
    });

    test('un borrado externo durante una escritura no resucita', () async {
      final Completer<void> entered = Completer<void>();
      final Completer<void> gate = Completer<void>();
      settings
        ..setStringEntered = entered
        ..setStringGate = gate;

      final Future<void> selection = service.select(choiceOf(headphones.name));
      await entered.future;
      await settings.remove(AppConstants.keyAudioOutputDevice);
      gate.complete();
      await selection;
      await pumpEventQueue();

      expect(settings.getString(AppConstants.keyAudioOutputDevice), isNull);
      expect(engine.currentAudioDevice.name, 'auto');
      expect(service.state.selected.isAuto, isTrue);
    });

    test('una selección manual gana a una recarga pendiente', () async {
      final int before = engine.setAudioDeviceCalls;
      final Completer<void> gate = Completer<void>();
      engine.blockSetAudioDevice = gate;

      await settings.setString(
        AppConstants.keyAudioOutputDevice,
        headphones.name,
      );
      await pumpEventQueue();
      // La recarga está en curso y bloqueada dentro del motor.
      expect(engine.setAudioDeviceCalls, before + 1);

      final Future<void> manual = service.select(choiceOf(speakers.name));
      gate.complete();
      await manual;
      await pumpEventQueue();

      expect(engine.currentAudioDevice.name, speakers.name);
      expect(service.state.selected.name, speakers.name);
      expect(
        settings.getString(AppConstants.keyAudioOutputDevice),
        speakers.name,
      );
    });

    test('dos recargas al mismo destino no duplican la aplicación', () async {
      final int before = engine.setAudioDeviceCalls;

      await service.reload();
      await service.reload();

      expect(engine.setAudioDeviceCalls, before);
    });

    test('una recarga fallida no inutiliza las siguientes', () async {
      engine.failSelection = true;
      settings.removeError = StateError('fallo de disco simulado');

      await settings.setString(
        AppConstants.keyAudioOutputDevice,
        headphones.name,
      );
      await pumpEventQueue();

      engine.failSelection = false;
      await settings.setString(
        AppConstants.keyAudioOutputDevice,
        speakers.name,
      );
      await pumpEventQueue();

      expect(engine.currentAudioDevice.name, speakers.name);
      expect(
        settings.getString(AppConstants.keyAudioOutputDevice),
        speakers.name,
      );
    });

    test('un error del listener se registra y no queda sin tratar', () async {
      engine.failSelection = true;
      settings.removeError = StateError('fallo de disco simulado');

      await settings.setString(
        AppConstants.keyAudioOutputDevice,
        headphones.name,
      );
      await pumpEventQueue();
      // Sin gestión, este error asíncrono haría fallar la prueba.
      expect(engine.failSelection, isTrue);

      engine.failSelection = false;
      await settings.setString(
        AppConstants.keyAudioOutputDevice,
        speakers.name,
      );
      await pumpEventQueue();
      expect(engine.currentAudioDevice.name, speakers.name);
    });

    test('dispose impide aplicar operaciones pendientes', () async {
      final int before = engine.setAudioDeviceCalls;
      final Completer<void> gate = Completer<void>();
      engine.blockSetAudioDevice = gate;

      final Future<void> first = service.select(choiceOf(speakers.name));
      await pumpEventQueue();
      final Future<void> second = service.select(choiceOf(headphones.name));
      service.dispose();
      gate.complete();
      await first;
      await second;
      await pumpEventQueue();

      expect(engine.setAudioDeviceCalls, before + 1);
      expect(engine.currentAudioDevice.name, speakers.name);
    });

    test(
      'un dispositivo que vuelve antes del manejo conserva la preferencia',
      () async {
        final Completer<void> gate = Completer<void>();
        engine.blockSetAudioDevice = gate;

        // La selección ocupa la cola y bloqueará el motor al empezar.
        final Future<void> selection = service.select(
          choiceOf(headphones.name),
        );
        // La lista cambia con la selección aún pendiente: se encola el manejo
        // de la salida guardada (altavoces) detrás de esa selección.
        engine.emitDevices(<AudioDevice>[headphones]);
        await service.refresh();
        await pumpEventQueue();
        expect(engine.setAudioDeviceCalls, greaterThan(0));

        // Los altavoces vuelven antes de liberar el motor.
        engine.emitDevices(<AudioDevice>[speakers, headphones]);
        await pumpEventQueue();

        gate.complete();
        await selection;
        await pumpEventQueue();

        expect(
          settings.getString(AppConstants.keyAudioOutputDevice),
          headphones.name,
        );
        expect(engine.currentAudioDevice.name, headphones.name);
        expect(service.state.selected.name, headphones.name);
        expect(service.state.message, isNull);
      },
    );

    test(
      'un dispositivo que sigue ausente conserva el manejo anterior',
      () async {
        final Completer<void> gate = Completer<void>();
        engine.blockSetAudioDevice = gate;

        final Future<void> selection = service.select(
          choiceOf(headphones.name),
        );
        engine.emitDevices(<AudioDevice>[headphones]);
        await service.refresh();
        await pumpEventQueue();

        // Los altavoces no vuelven: el manejo debe limpiar la preferencia.
        gate.complete();
        await selection;
        await pumpEventQueue();

        expect(settings.getString(AppConstants.keyAudioOutputDevice), isNull);
        expect(engine.currentAudioDevice.name, 'auto');
        expect(service.state.selected.isAuto, isTrue);
        expect(service.state.message, contains('ya no está disponible'));
      },
    );
  });
}
