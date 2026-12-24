import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:polaris_music/core/constants/app_constants.dart';
import 'package:polaris_music/core/models/playback_state.dart';
import 'package:polaris_music/core/models/track.dart';
import 'package:polaris_music/core/services/audio_engine_service.dart';
import 'package:polaris_music/core/services/playback_session_service.dart';
import 'package:polaris_music/features/player/domain/player_controller.dart';

import 'support/fake_settings_service.dart';

/// Deck controlable: registra las llamadas que haría libmpv y permite retener
/// la apertura para simular una transición a medias.
class _CrossfadePlatform extends PlatformPlayer {
  _CrossfadePlatform({this.openGate})
    : super(configuration: const PlayerConfiguration());

  final Completer<void>? openGate;
  final Completer<void> openStarted = Completer<void>();
  final List<String> calls = <String>[];
  bool _disposed = false;

  int get playCount => calls.where((String call) => call == 'play').length;

  @override
  Future<void> setVolume(double value) async {}

  @override
  Future<void> setAudioDevice(AudioDevice device) async {}

  @override
  Future<void> setRate(double value) async {
    calls.add('rate:$value');
    state = state.copyWith(rate: value);
  }

  @override
  Future<void> setPitch(double value) async {
    calls.add('pitch:$value');
    state = state.copyWith(pitch: value);
  }

  @override
  Future<void> setShuffle(bool value) async {
    calls.add('shuffle:$value');
    state = state.copyWith(shuffle: value);
  }

  @override
  Future<void> setPlaylistMode(PlaylistMode mode) async {
    calls.add('playlistMode:${mode.name}');
    state = state.copyWith(playlistMode: mode);
  }

  @override
  Future<void> seek(Duration duration) async {}

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    calls.add('open');
    if (!openStarted.isCompleted) openStarted.complete();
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
    calls.add('dispose');
    await super.dispose();
  }

  void emitPosition(Duration position) => positionController.add(position);

  /// Simula un error asíncrono de libmpv en este deck.
  void emitError(String message) => errorController.add(message);

  /// Indica si el motor sigue escuchando errores de este deck.
  bool get hasErrorListener => errorController.hasListener;
}

class _Harness {
  _Harness(this.engine, this.main, this.secondaryPlatforms);

  final AudioEngineService engine;
  final _CrossfadePlatform main;
  final List<_CrossfadePlatform> secondaryPlatforms;

  _CrossfadePlatform get secondary => secondaryPlatforms.single;
}

Future<void> pumpEvents() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

Future<void> waitFor(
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
    dir = await Directory.systemTemp.createTemp('polaris_crossfade_cancel_');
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

  Future<_Harness> build({Completer<void>? secondaryOpenGate}) async {
    final _CrossfadePlatform main = _CrossfadePlatform();
    final List<_CrossfadePlatform> secondaryPlatforms = <_CrossfadePlatform>[];
    final AudioEngineService engine = AudioEngineService(
      player: Player(platformPlayer: main),
      createPlayer: () {
        final _CrossfadePlatform platform = _CrossfadePlatform(
          openGate: secondaryOpenGate,
        );
        secondaryPlatforms.add(platform);
        return Player(platformPlayer: platform);
      },
    );
    addTearDown(engine.dispose);
    await engine.initialize();
    await engine.configureCrossfade(enabled: true, ms: 1000);
    await engine.setQueue(<Track>[first, second], autoPlay: true);
    await pumpEvents();
    return _Harness(engine, main, secondaryPlatforms);
  }

  /// Coloca el deck principal a 500 ms del final para disparar el fundido.
  void startCrossfade(_Harness harness) {
    harness.main.emitPosition(const Duration(milliseconds: 59500));
  }

  Future<void> awaitCrossfadePlaying(_Harness harness) async {
    await waitFor(
      () =>
          harness.secondaryPlatforms.isNotEmpty &&
          harness.secondary.playCount == 1,
    );
    await pumpEvents();
  }

  test('pause cancela el crossfade y no promueve el deck entrante', () async {
    final _Harness harness = await build();
    startCrossfade(harness);
    await awaitCrossfadePlaying(harness);

    await harness.engine.pause();
    // Más que la duración del fundido: el temporizador cancelado no debe
    // completar la transición ni reactivar la reproducción.
    await Future<void>.delayed(const Duration(milliseconds: 1200));

    expect(harness.engine.state.index, 0);
    expect(harness.engine.state.currentTrack?.id, first.id);
    expect(harness.engine.state.playing, isFalse);
    expect(harness.main.calls, contains('pause'));
    expect(harness.secondary.playCount, 1);
    expect(harness.secondary.calls, contains('stop'));
    expect(harness.secondary.calls, contains('dispose'));
  });

  test('stop cancela el crossfade y libera el deck secundario', () async {
    final _Harness harness = await build();
    startCrossfade(harness);
    await awaitCrossfadePlaying(harness);

    await harness.engine.stop();
    await Future<void>.delayed(const Duration(milliseconds: 1200));

    expect(harness.engine.state.index, 0);
    expect(harness.engine.state.currentTrack?.id, first.id);
    expect(harness.engine.state.playing, isFalse);
    expect(harness.engine.state.position, Duration.zero);
    expect(harness.main.calls, contains('stop'));
    expect(harness.secondary.playCount, 1);
    expect(harness.secondary.calls, contains('dispose'));
  });

  test('pause durante la apertura impide que el deck llegue a play', () async {
    final Completer<void> gate = Completer<void>();
    final _Harness harness = await build(secondaryOpenGate: gate);
    startCrossfade(harness);
    await waitFor(() => harness.secondaryPlatforms.isNotEmpty);
    await harness.secondary.openStarted.future.timeout(
      const Duration(seconds: 2),
    );

    await harness.engine.pause();
    gate.complete();
    await pumpEvents();

    expect(harness.secondary.playCount, 0);
    expect(harness.engine.state.index, 0);
    expect(harness.engine.state.currentTrack?.id, first.id);
    expect(harness.engine.state.playing, isFalse);
    expect(harness.main.calls, contains('pause'));
  });

  test('el temporizador de sueño pausa sin promover el crossfade', () async {
    final FakeSettingsService settings = FakeSettingsService();
    await settings.setString(AppConstants.keyCrossfade, 'true');
    await settings.setString(AppConstants.keyCrossfadeMs, '1000');
    await settings.setString(AppConstants.keyGapless, 'false');

    final _Harness harness = await build();
    final PlayerController controller = PlayerController(
      engine: harness.engine,
      settings: settings,
      session: PlaybackSessionService(FakeSettingsService()),
    );
    addTearDown(controller.dispose);

    startCrossfade(harness);
    await awaitCrossfadePlaying(harness);

    controller.startSleepTimer(
      const Duration(milliseconds: 120),
      fade: Duration.zero,
    );
    // El temporizador dispara el pause; se espera por encima de la duración
    // del fundido para comprobar que ya no puede completarse.
    await Future<void>.delayed(const Duration(milliseconds: 1300));

    expect(harness.engine.state.index, 0);
    expect(harness.engine.state.currentTrack?.id, first.id);
    expect(harness.engine.state.playing, isFalse);
    expect(harness.main.calls, contains('pause'));
    expect(harness.secondary.calls, contains('dispose'));
  });

  test('un error al abrir el deck entrante impide promoverlo', () async {
    final Completer<void> gate = Completer<void>();
    final _Harness harness = await build(secondaryOpenGate: gate);
    startCrossfade(harness);
    await waitFor(() => harness.secondaryPlatforms.isNotEmpty);
    await harness.secondary.openStarted.future.timeout(
      const Duration(seconds: 2),
    );

    harness.secondary.emitError('Failed to open ${second.path}');
    await waitFor(() => harness.secondary.calls.contains('dispose'));
    // La apertura pendiente termina después del fallo: no debe llegar a play.
    gate.complete();
    await Future<void>.delayed(const Duration(milliseconds: 1200));

    expect(harness.secondary.playCount, 0);
    expect(harness.engine.state.index, 0);
    expect(harness.engine.state.currentTrack?.id, first.id);
    expect(harness.engine.state.playing, isTrue);
    expect(harness.engine.state.error, isNull);
    expect(harness.secondary.hasErrorListener, isFalse);
  });

  test(
    'un error durante el crossfade no promueve el deck defectuoso',
    () async {
      final _Harness harness = await build();
      startCrossfade(harness);
      await awaitCrossfadePlaying(harness);
      final _CrossfadePlatform failed = harness.secondary;

      failed.emitError('Failed to open audio stream');
      await waitFor(() => failed.calls.contains('dispose'));

      // El último tramo de la pista actual no debe reintentar el deck fallido.
      harness.main.emitPosition(const Duration(milliseconds: 59600));
      await pumpEvents();
      await Future<void>.delayed(const Duration(milliseconds: 1200));

      expect(harness.secondaryPlatforms.length, 1);
      expect(failed.playCount, 1);
      expect(harness.engine.state.index, 0);
      expect(harness.engine.state.currentTrack?.id, first.id);
      expect(harness.engine.state.playing, isTrue);
      expect(harness.engine.state.error, isNull);
      expect(failed.hasErrorListener, isFalse);
    },
  );

  test('tras el error el deck principal conserva posición y volumen', () async {
    final _Harness harness = await build();
    startCrossfade(harness);
    await awaitCrossfadePlaying(harness);

    harness.secondary.emitError('Failed to open audio stream');
    await waitFor(() => harness.secondary.calls.contains('dispose'));
    await pumpEvents();

    expect(harness.engine.state.index, 0);
    expect(harness.engine.state.currentTrack?.id, first.id);
    expect(harness.engine.state.playing, isTrue);
    expect(
      harness.engine.state.position,
      greaterThanOrEqualTo(const Duration(seconds: 59)),
    );
    // El fundido cancelado no puede dejar el volumen del deck principal a 0.
    expect(harness.engine.state.volume, closeTo(50, 0.5));
    expect(harness.main.calls, isNot(contains('pause')));
    expect(harness.main.calls, isNot(contains('stop')));
  });

  test(
    'un aviso de sidecar del deck entrante no cancela el crossfade',
    () async {
      final _Harness harness = await build();
      startCrossfade(harness);
      await awaitCrossfadePlaying(harness);

      harness.secondary.emitError(
        'Can not open external file ${dir.path}\\segunda.lrc',
      );
      await pumpEvents();

      expect(harness.secondary.calls, isNot(contains('dispose')));
      await waitFor(
        () => harness.engine.state.index == 1,
        timeout: const Duration(seconds: 3),
      );
      expect(harness.engine.state.currentTrack?.id, second.id);
      expect(harness.engine.state.playing, isTrue);
    },
  );

  test('repeat activo se aplica al deck entrante y se conserva', () async {
    final _Harness harness = await build();
    await harness.engine.setRepeat(RepeatMode.all);

    startCrossfade(harness);
    await awaitCrossfadePlaying(harness);

    expect(harness.secondary.calls, contains('playlistMode:loop'));
    await waitFor(
      () => harness.engine.state.index == 1,
      timeout: const Duration(seconds: 3),
    );
    expect(harness.engine.state.repeat, RepeatMode.all);
    expect(harness.secondary.state.playlistMode, PlaylistMode.loop);
  });

  test('shuffle activo se aplica al deck entrante y se conserva', () async {
    final _Harness harness = await build();
    await harness.engine.setShuffle(true);

    startCrossfade(harness);
    await awaitCrossfadePlaying(harness);

    expect(harness.secondary.calls, contains('shuffle:true'));
    await waitFor(
      () => harness.engine.state.index == 1,
      timeout: const Duration(seconds: 3),
    );
    expect(harness.engine.state.shuffle, isTrue);
    expect(harness.secondary.state.shuffle, isTrue);
  });

  test('velocidad y pitch personalizados pasan al deck entrante', () async {
    final _Harness harness = await build();
    await harness.engine.setSpeed(1.5);
    await harness.engine.setPitch(0.8);

    startCrossfade(harness);
    await awaitCrossfadePlaying(harness);

    expect(harness.secondary.calls, contains('rate:1.5'));
    expect(harness.secondary.calls, contains('pitch:0.8'));
    await waitFor(
      () => harness.engine.state.index == 1,
      timeout: const Duration(seconds: 3),
    );
    expect(harness.engine.state.speed, closeTo(1.5, 0.001));
    expect(harness.secondary.state.rate, closeTo(1.5, 0.001));
    expect(harness.secondary.state.pitch, closeTo(0.8, 0.001));
  });

  test('el relevo conserva toda la configuración a la vez', () async {
    final _Harness harness = await build();
    await harness.engine.setRepeat(RepeatMode.all);
    await harness.engine.setShuffle(true);
    await harness.engine.setSpeed(1.25);
    await harness.engine.setPitch(0.75);

    startCrossfade(harness);
    await awaitCrossfadePlaying(harness);
    await waitFor(
      () => harness.engine.state.index == 1,
      timeout: const Duration(seconds: 3),
    );

    expect(harness.engine.state.currentTrack?.id, second.id);
    expect(harness.engine.state.repeat, RepeatMode.all);
    expect(harness.engine.state.shuffle, isTrue);
    expect(harness.engine.state.speed, closeTo(1.25, 0.001));
    expect(harness.secondary.state.playlistMode, PlaylistMode.loop);
    expect(harness.secondary.state.shuffle, isTrue);
    expect(harness.secondary.state.rate, closeTo(1.25, 0.001));
    expect(harness.secondary.state.pitch, closeTo(0.75, 0.001));
  });

  test(
    'un error cancela la transición sin alterar la configuración del principal',
    () async {
      final _Harness harness = await build();
      await harness.engine.setRepeat(RepeatMode.all);
      await harness.engine.setShuffle(true);
      await harness.engine.setSpeed(1.5);
      await harness.engine.setPitch(0.8);

      startCrossfade(harness);
      await awaitCrossfadePlaying(harness);

      harness.secondary.emitError('Failed to open audio stream');
      await waitFor(() => harness.secondary.calls.contains('dispose'));
      await Future<void>.delayed(const Duration(milliseconds: 1200));

      expect(harness.engine.state.index, 0);
      expect(harness.engine.state.currentTrack?.id, first.id);
      expect(harness.engine.state.repeat, RepeatMode.all);
      expect(harness.engine.state.shuffle, isTrue);
      expect(harness.engine.state.speed, closeTo(1.5, 0.001));
      expect(harness.main.state.playlistMode, PlaylistMode.loop);
      expect(harness.main.state.shuffle, isTrue);
      expect(harness.main.state.rate, closeTo(1.5, 0.001));
      expect(harness.main.state.pitch, closeTo(0.8, 0.001));
      expect(harness.main.calls, isNot(contains('stop')));
    },
  );

  test('el crossfade no sobrescribe el volumen base', () async {
    final _Harness harness = await build();
    await harness.engine.setVolume(80);

    startCrossfade(harness);
    await awaitCrossfadePlaying(harness);

    // La ganancia del fundido reduce `volume`, nunca `baseVolume`.
    expect(harness.engine.state.baseVolume, closeTo(80, 0.01));
    await waitFor(
      () => harness.engine.state.index == 1,
      timeout: const Duration(seconds: 3),
    );

    expect(harness.engine.state.baseVolume, closeTo(80, 0.01));
    expect(harness.engine.state.volume, closeTo(80, 0.01));
  });
}
