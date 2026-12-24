import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:polaris_music/core/models/track.dart';
import 'package:polaris_music/core/services/audio_engine_service.dart';

/// Deck controlable que registra aperturas, búsquedas y transporte.
class _TrimPlatform extends PlatformPlayer {
  _TrimPlatform() : super(configuration: const PlayerConfiguration());

  /// Si está presente, la próxima `open` espera a que se complete. Permite
  /// simular una reapertura lenta mientras llega un cambio de pista.
  Completer<void>? openGate;

  final List<bool> opens = <bool>[];
  final List<Duration> seeks = <Duration>[];
  final List<String> calls = <String>[];
  bool _disposed = false;

  int get openCount => opens.length;

  @override
  Future<void> setVolume(double value) async {}

  @override
  Future<void> setRate(double value) async {}

  @override
  Future<void> setShuffle(bool value) async {}

  @override
  Future<void> setPlaylistMode(PlaylistMode mode) async {}

  @override
  Future<void> seek(Duration duration) async {
    seeks.add(duration);
    calls.add('seek:${duration.inMilliseconds}');
  }

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    opens.add(play);
    calls.add('open:$play');
    final Completer<void>? gate = openGate;
    if (gate != null) await gate.future;
    if (_disposed) return;
    state = state.copyWith(playlist: playable as Playlist);
    if (!playlistController.isClosed) playlistController.add(state.playlist);
  }

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> play() async => calls.add('play');

  @override
  Future<void> jump(int index) async => calls.add('jump:$index');

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<void> dispose() async {
    _disposed = true;
    await super.dispose();
  }

  void emitPosition(Duration position) => positionController.add(position);
}

class _Harness {
  _Harness(this.engine, this.platform);

  final AudioEngineService engine;
  final _TrimPlatform platform;
}

Future<void> _pump() => Future<void>.delayed(const Duration(milliseconds: 20));

Future<void> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('La condición no se cumplió antes de $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory dir;
  late Track first;
  late Track second;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('polaris_silence_trim_');
    first = Track(
      id: 1,
      path: '${dir.path}${Platform.pathSeparator}primera.mp3',
      title: 'Primera',
      artist: 'Artista',
      album: 'Álbum',
      durationMs: 60000,
    );
    second = Track(
      id: 2,
      path: '${dir.path}${Platform.pathSeparator}segunda.mp3',
      title: 'Segunda',
      artist: 'Artista',
      album: 'Álbum',
      durationMs: 90000,
    );
    await File(first.path).writeAsBytes(<int>[1, 2, 3]);
    await File(second.path).writeAsBytes(<int>[4, 5, 6]);
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  Future<_Harness> build({bool autoPlay = true}) async {
    final _TrimPlatform platform = _TrimPlatform();
    final AudioEngineService engine = AudioEngineService(
      player: Player(platformPlayer: platform),
    );
    addTearDown(engine.dispose);
    await engine.initialize();
    await engine.setQueue(<Track>[first, second], autoPlay: autoPlay);
    await _pump();
    return _Harness(engine, platform);
  }

  /// Emite la posición absoluta que reportaría mpv y comprueba la lógica que
  /// deriva el motor con el recorte vigente.
  Future<void> placeAt(
    _Harness harness, {
    required Duration absolute,
    required Duration logical,
  }) async {
    harness.platform.emitPosition(absolute);
    await _pump();
    expect(harness.engine.state.position, logical);
  }

  test(
    'cambiar el recorte durante la reproducción conserva la posición',
    () async {
      final _Harness harness = await build();
      await placeAt(
        harness,
        absolute: const Duration(seconds: 30),
        logical: const Duration(seconds: 30),
      );

      await harness.engine.configureSilenceTrim(
        enabled: true,
        startMs: 5000,
        endMs: 0,
      );

      expect(harness.platform.openCount, 2);
      expect(harness.platform.opens.last, isTrue);
      // 30 s lógicos + 5 s de recorte inicial = 35 s absolutos en el archivo.
      expect(harness.platform.seeks.last, const Duration(seconds: 35));
      expect(harness.engine.state.position, const Duration(seconds: 30));
      expect(harness.engine.state.duration, const Duration(seconds: 55));
      expect(harness.engine.state.playing, isTrue);
      expect(harness.engine.state.currentTrack?.id, first.id);
    },
  );

  test('cambiar el recorte en pausa conserva la pausa y la posición', () async {
    final _Harness harness = await build();
    await harness.engine.pause();
    await placeAt(
      harness,
      absolute: const Duration(seconds: 10),
      logical: const Duration(seconds: 10),
    );

    await harness.engine.configureSilenceTrim(
      enabled: true,
      startMs: 2000,
      endMs: 1000,
    );

    expect(harness.platform.openCount, 2);
    expect(harness.platform.opens.last, isFalse);
    expect(harness.platform.seeks.last, const Duration(seconds: 12));
    expect(harness.engine.state.position, const Duration(seconds: 10));
    expect(harness.engine.state.duration, const Duration(seconds: 57));
    expect(harness.engine.state.playing, isFalse);
    // El open en pausa no debe ir seguido de un play del transporte.
    expect(harness.platform.calls, isNot(contains('play')));
  });

  test('restaura la posición lógica teniendo en cuenta trimStart', () async {
    final _Harness harness = await build();
    // Recorte inicial de 10 s: la UI marca 0 al empezar a sonar el fragmento.
    await harness.engine.configureSilenceTrim(
      enabled: true,
      startMs: 10000,
      endMs: 0,
    );
    await placeAt(
      harness,
      absolute: const Duration(seconds: 30),
      logical: const Duration(seconds: 20),
    );

    // Mover el inicio a 15 s: 20 s lógicos + 10 s previos = 30 s absolutos.
    await harness.engine.configureSilenceTrim(
      enabled: true,
      startMs: 15000,
      endMs: 0,
    );

    expect(harness.platform.seeks.last, const Duration(seconds: 35));
    expect(harness.engine.state.position, const Duration(seconds: 20));
    expect(harness.engine.state.duration, const Duration(seconds: 45));
  });

  test('cambios repetidos del recorte no pierden la posición', () async {
    final _Harness harness = await build();
    await placeAt(
      harness,
      absolute: const Duration(seconds: 30),
      logical: const Duration(seconds: 30),
    );

    for (final int startMs in <int>[5000, 10000, 20000]) {
      await harness.engine.configureSilenceTrim(
        enabled: true,
        startMs: startMs,
        endMs: 0,
      );
    }
    await harness.engine.configureSilenceTrim(
      enabled: false,
      startMs: 0,
      endMs: 0,
    );

    expect(harness.platform.seeks.length, 4);
    expect(harness.platform.seeks, <Duration>[
      const Duration(seconds: 35),
      const Duration(seconds: 40),
      const Duration(seconds: 50),
      const Duration(seconds: 30),
    ]);
    expect(harness.engine.state.position, const Duration(seconds: 30));
    expect(harness.engine.state.duration, const Duration(seconds: 60));
  });

  test(
    'una búsqueda durante la reapertura gana a la posición capturada',
    () async {
      final _Harness harness = await build();
      await placeAt(
        harness,
        absolute: const Duration(seconds: 20),
        logical: const Duration(seconds: 20),
      );

      final Completer<void> gate = Completer<void>();
      harness.platform.openGate = gate;
      final Future<void> reopening = harness.engine.configureSilenceTrim(
        enabled: true,
        startMs: 5000,
        endMs: 0,
      );
      await _waitFor(() => harness.platform.openCount == 2);

      // Mientras la reapertura sigue retenida, el usuario busca 40 s lógicos.
      await harness.engine.seek(const Duration(seconds: 40));
      gate.complete();
      harness.platform.openGate = null;
      await reopening;
      await _pump();

      // Se restaura la intención nueva (40 s + 5 s de recorte), no los 20 s viejos.
      expect(harness.platform.seeks.last, const Duration(seconds: 45));
      expect(harness.engine.state.position, const Duration(seconds: 40));
      expect(harness.engine.state.playing, isTrue);
    },
  );

  test(
    'una reapertura antigua no toca la posición de una pista nueva',
    () async {
      final _Harness harness = await build();
      await placeAt(
        harness,
        absolute: const Duration(seconds: 20),
        logical: const Duration(seconds: 20),
      );

      final Completer<void> gate = Completer<void>();
      harness.platform.openGate = gate;
      final Future<void> stale = harness.engine.configureSilenceTrim(
        enabled: true,
        startMs: 5000,
        endMs: 0,
      );
      await _waitFor(() => harness.platform.openCount == 2);

      // Mientras la reapertura antigua sigue retenida, el usuario cambia de pista.
      final Future<void> change = harness.engine.setQueue(<Track>[
        second,
      ], autoPlay: true);
      await _waitFor(() => harness.platform.openCount == 3);
      gate.complete();
      harness.platform.openGate = null;
      await stale;
      await change;
      await _pump();

      expect(harness.engine.state.currentTrack?.id, second.id);
      expect(harness.engine.state.position, Duration.zero);
      // La reapertura vieja no llegó a buscar 20 s + 5 s sobre la pista nueva.
      expect(harness.platform.seeks, isEmpty);
    },
  );
}
