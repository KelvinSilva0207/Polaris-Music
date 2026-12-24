import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:polaris_music/core/constants/app_constants.dart';
import 'package:polaris_music/core/models/track.dart';
import 'package:polaris_music/core/services/audio_engine_service.dart';
import 'package:polaris_music/core/services/playback_session_service.dart';
import 'package:polaris_music/core/utils/replay_gain.dart';
import 'package:polaris_music/features/player/domain/player_controller.dart';

import 'support/fake_settings_service.dart';

/// Deck falso que registra el volumen efectivo enviado al reproductor.
class _RecordingPlatform extends PlatformPlayer {
  _RecordingPlatform() : super(configuration: const PlayerConfiguration());

  final List<double> volumes = <double>[];
  int openCount = 0;

  @override
  Future<void> setVolume(double value) async => volumes.add(value);

  @override
  Future<void> setAudioDevice(AudioDevice device) async {}

  @override
  Future<void> setRate(double value) async {}

  @override
  Future<void> setPitch(double value) async {}

  @override
  Future<void> setShuffle(bool value) async {}

  @override
  Future<void> setPlaylistMode(PlaylistMode mode) async {}

  @override
  Future<void> seek(Duration duration) async {}

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    openCount += 1;
    state = state.copyWith(playlist: playable as Playlist);
    if (!playlistController.isClosed) playlistController.add(state.playlist);
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> jump(int index) async {}

  @override
  Future<void> stop() async {}

  void emitPosition(Duration position) => positionController.add(position);
}

class _CountingSettings extends FakeSettingsService {
  int writes = 0;

  @override
  Future<void> setString(String key, String value, {bool notify = true}) {
    writes += 1;
    return super.setString(key, value, notify: notify);
  }
}

class _Harness {
  _Harness(this.engine, this.main, this.secondary, this.first, this.second);

  final AudioEngineService engine;
  final _RecordingPlatform main;
  final List<_RecordingPlatform> secondary;
  final Track first;
  final Track second;
}

Future<void> _pump() => Future<void>.delayed(const Duration(milliseconds: 20));

Future<void> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('La condición no se cumplió antes de $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

/// Ajustes con crossfade activo para que el constructor del controlador no
/// lo desactive al aplicar las preferencias.
Future<FakeSettingsService> _settingsWithCrossfade(int ms) async {
  final FakeSettingsService settings = FakeSettingsService();
  await settings.setString(AppConstants.keyCrossfade, 'true');
  await settings.setString(AppConstants.keyCrossfadeMs, '$ms');
  await settings.setString(AppConstants.keyGapless, 'false');
  return settings;
}

/// Motor con dos decks falsos y dos pistas con etiquetas configurables.
Future<_Harness> _build({
  double? trackGainDb,
  double? albumGainDb,
  double? secondTrackGainDb,
  double? secondAlbumGainDb,
  bool crossfade = false,
  int crossfadeMs = 600,
}) async {
  final Directory dir = await Directory.systemTemp.createTemp('polaris_rg_');
  addTearDown(() => dir.delete(recursive: true));
  final Track first = Track(
    id: 1,
    path: '${dir.path}${Platform.pathSeparator}primera.mp3',
    title: 'Primera',
    artist: 'Artista',
    album: 'Álbum',
    durationMs: 60000,
    replayGainTrackDb: trackGainDb,
    replayGainAlbumDb: albumGainDb,
  );
  final Track second = Track(
    id: 2,
    path: '${dir.path}${Platform.pathSeparator}segunda.mp3',
    title: 'Segunda',
    artist: 'Artista',
    album: 'Álbum',
    durationMs: 60000,
    replayGainTrackDb: secondTrackGainDb,
    replayGainAlbumDb: secondAlbumGainDb,
  );
  await File(first.path).writeAsBytes(<int>[1, 2, 3]);
  await File(second.path).writeAsBytes(<int>[4, 5, 6]);

  final _RecordingPlatform main = _RecordingPlatform();
  final List<_RecordingPlatform> secondary = <_RecordingPlatform>[];
  final AudioEngineService engine = AudioEngineService(
    player: Player(platformPlayer: main),
    createPlayer: () {
      final _RecordingPlatform platform = _RecordingPlatform();
      secondary.add(platform);
      return Player(platformPlayer: platform);
    },
  );
  addTearDown(engine.dispose);
  await engine.initialize();
  if (crossfade) {
    await engine.configureCrossfade(enabled: true, ms: crossfadeMs);
  }
  await engine.setQueue(<Track>[first, second], autoPlay: true);
  await _pump();
  return _Harness(engine, main, secondary, first, second);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('effectiveVolume evita NaN e infinito con etiquetas extremas', () {
    expect(
      ReplayGain.effectiveVolume(baseVolume: 0, gainDb: 10000).isFinite,
      isTrue,
    );
    expect(ReplayGain.effectiveVolume(baseVolume: 0, gainDb: 10000), 0);
    expect(ReplayGain.effectiveVolume(baseVolume: 0.8, gainDb: 10000), 100);
    expect(ReplayGain.effectiveVolume(baseVolume: 0.8, gainDb: -10000), 0);
    expect(
      ReplayGain.effectiveVolume(baseVolume: 0.8, gainDb: double.nan),
      closeTo(80, 0.001),
    );
    expect(
      ReplayGain.effectiveVolume(baseVolume: double.nan, gainDb: -6.0206),
      0,
    );
  });

  test('ReplayGain positivo se limita al 100 % y no reabre la pista', () async {
    final _Harness h = await _build(trackGainDb: 6.0206);
    final int opens = h.main.openCount;

    await h.engine.setVolume(50);
    expect(h.engine.state.volume, closeTo(99.76, 0.8));
    expect(h.main.volumes.last, lessThanOrEqualTo(100));

    await h.engine.setVolume(80);
    expect(h.engine.state.volume, 100);
    expect(h.main.volumes.last, 100);
    expect(h.main.openCount, opens);
  });

  test(
    'Track, Album y Desactivado cambian el efectivo sin tocar el base',
    () async {
      final _Harness h = await _build(
        trackGainDb: -6.0206,
        albumGainDb: -12.0412,
      );
      await h.engine.setVolume(80);

      expect(h.engine.state.volume, closeTo(40, 0.7));

      await h.engine.setReplayGainMode(ReplayGainMode.album);
      expect(h.engine.state.volume, closeTo(20, 0.7));
      expect(h.engine.state.baseVolume, closeTo(80, 0.01));

      await h.engine.setReplayGainEnabled(false);
      expect(h.engine.state.volume, closeTo(80, 0.01));
      expect(h.engine.state.baseVolume, closeTo(80, 0.01));

      // Al reactivar se conserva el modo elegido antes de apagar.
      await h.engine.setReplayGainEnabled(true);
      expect(h.engine.state.volume, closeTo(20, 0.7));
    },
  );

  test('sin etiquetas el volumen no cambia en ningún modo', () async {
    final _Harness h = await _build();
    await h.engine.setVolume(73);

    expect(h.engine.state.volume, closeTo(73, 0.01));

    await h.engine.setReplayGainMode(ReplayGainMode.album);
    expect(h.engine.state.volume, closeTo(73, 0.01));

    await h.engine.setReplayGainEnabled(false);
    expect(h.engine.state.volume, closeTo(73, 0.01));
    expect(h.engine.state.baseVolume, closeTo(73, 0.01));
  });

  test('Album usa la pista cuando falta la etiqueta de álbum', () async {
    final _Harness h = await _build(trackGainDb: -6.0206);
    await h.engine.setVolume(80);

    await h.engine.setReplayGainMode(ReplayGainMode.album);

    expect(h.engine.state.volume, closeTo(40, 0.7));
    expect(h.engine.state.baseVolume, closeTo(80, 0.01));
  });

  test('la configuración persiste y se aplica al reiniciar', () async {
    final FakeSettingsService settings = FakeSettingsService();
    final _Harness first = await _build(
      trackGainDb: -6.0206,
      albumGainDb: -12.0412,
    );
    final PlayerController firstController = PlayerController(
      engine: first.engine,
      settings: settings,
      session: PlaybackSessionService(FakeSettingsService()),
    );
    await firstController.setReplayGainMode(ReplayGainMode.album);

    expect(settings.replayGainMode, ReplayGainMode.album);
    expect(settings.replayGainEnabled, isTrue);
    expect(
      settings.getString(AppConstants.keyReplayGainMode),
      ReplayGainMode.album.name,
    );
    firstController.dispose();

    // Un motor y controlador nuevos simulan el siguiente arranque.
    final _Harness restarted = await _build(
      trackGainDb: -6.0206,
      albumGainDb: -12.0412,
    );
    await restarted.engine.setVolume(80);
    final PlayerController restartedController = PlayerController(
      engine: restarted.engine,
      settings: settings,
      session: PlaybackSessionService(FakeSettingsService()),
    );
    addTearDown(restartedController.dispose);
    await _pump();

    expect(restartedController.state.replayGainMode, ReplayGainMode.album);
    expect(restartedController.state.replayGainEnabled, isTrue);
    expect(restarted.engine.state.volume, closeTo(20, 0.7));
    expect(restarted.engine.state.baseVolume, closeTo(80, 0.01));

    await restartedController.setReplayGainEnabled(false);
    expect(settings.replayGainEnabled, isFalse);
    expect(settings.replayGainMode, ReplayGainMode.album);

    final _Harness third = await _build(
      trackGainDb: -6.0206,
      albumGainDb: -12.0412,
    );
    await third.engine.setVolume(80);
    final PlayerController thirdController = PlayerController(
      engine: third.engine,
      settings: settings,
      session: PlaybackSessionService(FakeSettingsService()),
    );
    addTearDown(thirdController.dispose);
    await _pump();

    expect(thirdController.state.replayGainEnabled, isFalse);
    expect(third.engine.state.volume, closeTo(80, 0.01));
    expect(third.engine.state.baseVolume, closeTo(80, 0.01));
  });

  test('cambiar el modo durante la reproducción no reabre la pista', () async {
    final _Harness h = await _build(
      trackGainDb: -6.0206,
      albumGainDb: -12.0412,
    );
    final _CountingSettings settings = _CountingSettings();
    final PlayerController controller = PlayerController(
      engine: h.engine,
      settings: settings,
      session: PlaybackSessionService(FakeSettingsService()),
    );
    addTearDown(controller.dispose);
    await h.engine.setVolume(80);

    final int opens = h.main.openCount;
    expect(opens, 1);
    expect(h.engine.state.volume, closeTo(40, 0.7));

    await controller.setReplayGainMode(ReplayGainMode.album);
    expect(h.engine.state.volume, closeTo(20, 0.7));
    expect(h.main.openCount, opens);

    await controller.setReplayGainEnabled(false);
    expect(h.engine.state.volume, closeTo(80, 0.01));
    expect(h.main.openCount, opens);
    expect(h.engine.state.baseVolume, closeTo(80, 0.01));

    // Repetir el mismo estado no produce escrituras redundantes.
    final int writes = settings.writes;
    await controller.setReplayGainEnabled(false);
    expect(settings.writes, writes);
    await controller.setReplayGainMode(ReplayGainMode.album);
    expect(settings.writes, writes + 1);
    expect(h.engine.state.volume, closeTo(20, 0.7));
    await controller.setReplayGainMode(ReplayGainMode.album);
    expect(settings.writes, writes + 1);
  });

  test(
    'durante el crossfade el deck entrante usa la etiqueta de su pista',
    () async {
      final _Harness h = await _build(
        trackGainDb: -6.0206,
        albumGainDb: -12.0412,
        secondTrackGainDb: -12.0412,
        secondAlbumGainDb: -6.0206,
        crossfade: true,
        crossfadeMs: 4000,
      );
      final PlayerController controller = PlayerController(
        engine: h.engine,
        settings: await _settingsWithCrossfade(4000),
        session: PlaybackSessionService(FakeSettingsService()),
      );
      addTearDown(controller.dispose);
      await h.engine.setVolume(80);
      await controller.setReplayGainMode(ReplayGainMode.album);

      // Primera pista en Album Gain: -12 dB ≈ 20.
      expect(h.engine.state.volume, closeTo(20, 0.7));

      h.main.emitPosition(const Duration(milliseconds: 59500));
      await _waitFor(
        () => h.secondary.isNotEmpty && h.secondary.single.openCount == 1,
      );
      // Segunda pista en Album Gain: -6 dB ≈ 40 al 100 %. Con la ganancia de la
      // pista anterior (20) el deck entrante no superaría 7.5 en esta ventana.
      await _waitFor(
        () => h.secondary.single.volumes.any((double volume) => volume > 8),
        timeout: const Duration(milliseconds: 1300),
      );

      expect(h.engine.state.baseVolume, closeTo(80, 0.01));
      await h.engine.pause();
    },
  );

  test(
    'cambiar ReplayGain durante el crossfade conserva el volumen base',
    () async {
      final _Harness h = await _build(
        trackGainDb: -6.0206,
        albumGainDb: -12.0412,
        secondTrackGainDb: -12.0412,
        secondAlbumGainDb: -6.0206,
        crossfade: true,
        crossfadeMs: 4000,
      );
      final FakeSettingsService settings = await _settingsWithCrossfade(4000);
      final PlayerController controller = PlayerController(
        engine: h.engine,
        settings: settings,
        session: PlaybackSessionService(FakeSettingsService()),
      );
      addTearDown(controller.dispose);
      await h.engine.setVolume(80);

      h.main.emitPosition(const Duration(milliseconds: 59500));
      await _waitFor(
        () => h.secondary.isNotEmpty && h.secondary.single.openCount == 1,
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));

      await controller.setReplayGainMode(ReplayGainMode.album);
      await controller.setReplayGainEnabled(false);
      await _pump();

      expect(h.engine.state.baseVolume, closeTo(80, 0.01));
      expect(settings.replayGainEnabled, isFalse);
      expect(h.secondary.single.volumes.last, greaterThan(0));
      expect(h.secondary.single.volumes.last, lessThanOrEqualTo(80.01));

      await h.engine.pause();
      await _pump();

      expect(h.engine.state.baseVolume, closeTo(80, 0.01));
      expect(h.engine.state.volume, closeTo(80, 0.01));
    },
  );

  test(
    'tras el relevo del crossfade se conservan modo y volumen base',
    () async {
      final _Harness h = await _build(
        trackGainDb: -6.0206,
        albumGainDb: -12.0412,
        secondTrackGainDb: -12.0412,
        secondAlbumGainDb: -6.0206,
        crossfade: true,
        crossfadeMs: 600,
      );
      final FakeSettingsService settings = await _settingsWithCrossfade(600);
      final PlayerController controller = PlayerController(
        engine: h.engine,
        settings: settings,
        session: PlaybackSessionService(FakeSettingsService()),
      );
      addTearDown(controller.dispose);
      await h.engine.setVolume(80);
      await controller.setReplayGainMode(ReplayGainMode.album);

      h.main.emitPosition(const Duration(milliseconds: 59500));
      await _waitFor(() => h.engine.state.currentTrack?.id == h.second.id);

      expect(h.engine.state.currentTrack?.id, h.second.id);
      expect(h.engine.state.baseVolume, closeTo(80, 0.01));
      // Segunda pista en Album Gain: -6.02 dB ≈ 40.
      expect(h.engine.state.volume, closeTo(40, 0.9));
      expect(settings.replayGainMode, ReplayGainMode.album);
    },
  );

  test(
    'el crossfade reparte la ganancia sin exceder el objetivo ni saltar',
    () async {
      final _Harness h = await _build(
        trackGainDb: -6.0206,
        secondTrackGainDb: -6.0206,
        crossfade: true,
        crossfadeMs: 800,
      );
      await h.engine.setVolume(80);
      // Ambas pistas en -6.02 dB: objetivo 40 sobre base 80.
      expect(h.engine.state.volume, closeTo(40, 0.7));

      h.main.emitPosition(const Duration(milliseconds: 59500));
      await _waitFor(
        () => h.secondary.isNotEmpty && h.secondary.single.openCount == 1,
      );
      await _waitFor(() => h.secondary.single.volumes.length >= 4);

      // Cada tick escribe primero el deck saliente y luego el entrante con
      // ganancias lineales complementarias: la suma no supera el objetivo.
      final double outgoing = h.main.volumes.last;
      final double incoming = h.secondary.single.volumes.last;
      expect(outgoing, inInclusiveRange(0, 40.01));
      expect(incoming, inInclusiveRange(0, 40.01));
      expect(outgoing + incoming, closeTo(40, 0.8));

      // El relevo publica la pista nueva antes de terminar de aplicar el
      // volumen final; se espera a que el motor complete ese paso.
      await _waitFor(
        () =>
            h.engine.state.currentTrack?.id == h.second.id &&
            (h.engine.state.volume - 40).abs() < 0.7,
      );
      // Tras el relevo el deck activo queda en el objetivo, sin salto por
      // encima y con el volumen base intacto.
      expect(h.engine.state.volume, closeTo(40, 0.7));
      expect(h.engine.state.baseVolume, closeTo(80, 0.01));
      expect(h.secondary.single.volumes.last, closeTo(40, 0.7));
      expect(
        h.secondary.single.volumes.every((double v) => v <= 40.01),
        isTrue,
      );
    },
  );
}
