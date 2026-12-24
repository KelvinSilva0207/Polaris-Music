import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:polaris_music/core/models/playback_state.dart';
import 'package:polaris_music/core/models/track.dart';
import 'package:polaris_music/core/services/audio_engine_service.dart';
import 'package:polaris_music/core/services/playback_session_service.dart';
import 'package:polaris_music/features/player/domain/player_controller.dart';
import 'package:polaris_music/features/player/presentation/player_providers.dart';
import 'package:polaris_music/shared/widgets/audio_progress_bar.dart';

import 'support/fake_settings_service.dart';

/// Deck que registra el volumen efectivo que el motor envía a libmpv.
class _VolumePlatform extends PlatformPlayer {
  _VolumePlatform() : super(configuration: const PlayerConfiguration());

  final List<double> volumes = <double>[];

  @override
  Future<void> setVolume(double value) async => volumes.add(value);

  @override
  Future<void> setRate(double value) async {}

  @override
  Future<void> setShuffle(bool value) async {}

  @override
  Future<void> setPlaylistMode(PlaylistMode mode) async {}

  @override
  Future<void> seek(Duration duration) async {}

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    state = state.copyWith(playlist: playable as Playlist);
    playlistController.add(state.playlist);
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> jump(int index) async {}

  @override
  Future<void> stop() async {}
}

class _Harness {
  _Harness(this.engine, this.platform, this.track);

  final AudioEngineService engine;
  final _VolumePlatform platform;
  final Track track;
}

Future<void> pumpEvents() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

/// Motor con un deck falso. [replayGainDb] permite simular una etiqueta
/// ReplayGain en la pista, que atenúa el volumen efectivo.
Future<_Harness> _build({double? replayGainDb}) async {
  final Directory dir = await Directory.systemTemp.createTemp(
    'polaris_volume_',
  );
  addTearDown(() => dir.delete(recursive: true));

  final Track track = Track(
    id: 1,
    path: '${dir.path}${Platform.pathSeparator}cancion.mp3',
    title: 'Canción',
    artist: 'Artista',
    album: 'Álbum',
    durationMs: 60000,
    replayGainTrackDb: replayGainDb,
  );
  await File(track.path).writeAsBytes(<int>[1, 2, 3]);

  final _VolumePlatform platform = _VolumePlatform();
  final AudioEngineService engine = AudioEngineService(
    player: Player(platformPlayer: platform),
  );
  addTearDown(engine.dispose);
  await engine.initialize();
  await engine.setQueue(<Track>[track], autoPlay: true);
  await pumpEvents();
  return _Harness(engine, platform, track);
}

/// Motor que entrega un snapshot fijo para probar el widget sin mpv.
class _SnapshotEngine extends AudioEngineService {
  _SnapshotEngine(this._state)
    : _states = StreamController<PlaybackSnapshot>.broadcast(),
      super(player: Player(platformPlayer: _SilentPlatformPlayer()));

  final PlaybackSnapshot _state;
  final StreamController<PlaybackSnapshot> _states;

  @override
  PlaybackSnapshot get state => _state;

  @override
  Stream<PlaybackSnapshot> get states => _states.stream;

  @override
  Stream<Duration> get positionStream => const Stream<Duration>.empty();

  @override
  Future<void> configureCrossfade({
    required bool enabled,
    required int ms,
  }) async {}

  @override
  Future<void> configureSilenceTrim({
    required bool enabled,
    required int startMs,
    required int endMs,
  }) async {}

  @override
  Future<void> setFadeFactor(double value) async {}

  @override
  Future<void> dispose() async {
    await _states.close();
  }
}

class _SilentPlatformPlayer extends PlatformPlayer {
  _SilentPlatformPlayer() : super(configuration: const PlayerConfiguration());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test(
    'setVolume actualiza el volumen base y lo envía al reproductor',
    () async {
      final _Harness harness = await _build();

      await harness.engine.setVolume(73);

      expect(harness.engine.state.baseVolume, closeTo(73, 0.01));
      expect(harness.engine.state.volume, closeTo(73, 0.01));
      expect(harness.platform.volumes.last, closeTo(73, 0.01));
    },
  );

  test('ReplayGain atenúa el efectivo sin alterar el volumen base', () async {
    // -6.02 dB ≈ factor 0.5.
    final _Harness harness = await _build(replayGainDb: -6.0206);
    await harness.engine.setVolume(80);

    expect(harness.engine.state.baseVolume, closeTo(80, 0.01));
    expect(harness.engine.state.volume, closeTo(40, 0.7));

    await harness.engine.setReplayGainEnabled(false);

    expect(harness.engine.state.baseVolume, closeTo(80, 0.01));
    expect(harness.engine.state.volume, closeTo(80, 0.01));
  });

  test('el fundido de sueño no sobrescribe el volumen base', () async {
    final _Harness harness = await _build();
    await harness.engine.setVolume(80);

    await harness.engine.setFadeFactor(0.25);

    expect(harness.engine.state.baseVolume, closeTo(80, 0.01));
    expect(harness.engine.state.volume, closeTo(20, 0.01));

    await harness.engine.setFadeFactor(1);

    expect(harness.engine.state.baseVolume, closeTo(80, 0.01));
    expect(harness.engine.state.volume, closeTo(80, 0.01));
  });

  test('cambiar el base durante un fundido conserva ambos factores', () async {
    final _Harness harness = await _build();
    await harness.engine.setVolume(80);
    await harness.engine.setFadeFactor(0.5);

    // El usuario mueve el slider mientras el sueño ya está atenuando.
    await harness.engine.setVolume(60);

    expect(harness.engine.state.baseVolume, closeTo(60, 0.01));
    expect(harness.engine.state.volume, closeTo(30, 0.01));

    await harness.engine.setFadeFactor(1);

    expect(harness.engine.state.baseVolume, closeTo(60, 0.01));
    expect(harness.engine.state.volume, closeTo(60, 0.01));
  });

  test('el controlador persiste el base y no el efectivo atenuado', () async {
    final _Harness harness = await _build(replayGainDb: -6.0206);
    final FakeSettingsService settings = FakeSettingsService();
    final PlayerController controller = PlayerController(
      engine: harness.engine,
      settings: settings,
      session: PlaybackSessionService(settings),
    );
    addTearDown(controller.dispose);

    await controller.setVolume(70);
    await Future<void>.delayed(const Duration(milliseconds: 450));

    expect(controller.volumePercent, closeTo(70, 0.01));
    expect(harness.engine.state.volume, lessThan(70));
    expect(settings.volume, closeTo(0.70, 0.001));
  });

  testWidgets('el slider muestra el volumen base, no el efectivo', (
    WidgetTester tester,
  ) async {
    final FakeSettingsService settings = FakeSettingsService();
    const PlaybackSnapshot snapshot = PlaybackSnapshot(
      volume: 20,
      baseVolume: 65,
      duration: Duration(seconds: 60),
    );
    final _SnapshotEngine engine = _SnapshotEngine(snapshot);
    final PlayerController controller = PlayerController(
      engine: engine,
      settings: settings,
      session: PlaybackSessionService(settings),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          playerControllerProvider.overrideWith((Ref ref) => controller),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: VolumeSlider(controller: controller),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('65%'), findsOneWidget);
    expect(find.text('20%'), findsNothing);
  });
}
