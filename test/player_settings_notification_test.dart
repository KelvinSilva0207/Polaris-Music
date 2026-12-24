import 'dart:async';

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

class _SilentPlatformPlayer extends PlatformPlayer {
  _SilentPlatformPlayer() : super(configuration: const PlayerConfiguration());
}

class _FakeEngine extends AudioEngineService {
  _FakeEngine()
    : _states = StreamController<PlaybackSnapshot>.broadcast(),
      super(player: Player(platformPlayer: _SilentPlatformPlayer()));

  final PlaybackSnapshot _state = const PlaybackSnapshot();
  final StreamController<PlaybackSnapshot> _states;
  final List<Track> played = <Track>[];
  double volume = 50;

  @override
  PlaybackSnapshot get state => _state;

  @override
  Stream<PlaybackSnapshot> get states => _states.stream;

  @override
  Stream<Duration> get positionStream => const Stream<Duration>.empty();

  @override
  Future<void> playTrack(Track track) async {
    played.add(track);
  }

  @override
  Future<void> setVolume(double value) async {
    volume = value;
  }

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

const Track _persisted = Track(
  id: 7,
  path: r'C:\Music\pista.mp3',
  title: 'Pista local',
  artist: 'Artista',
  album: 'Álbum',
  durationMs: 2000,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late _FakeEngine engine;
  late FakeSettingsService settings;
  late PlayerController controller;
  bool disposed = false;

  setUp(() {
    disposed = false;
    engine = _FakeEngine();
    settings = FakeSettingsService();
    controller = PlayerController(
      engine: engine,
      settings: settings,
      session: PlaybackSessionService(settings),
    );
  });

  tearDown(() async {
    if (!disposed) controller.dispose();
    await engine.dispose();
  });

  test('last_track_id se guarda sin notificar', () async {
    await controller.playTrack(_persisted);
    await pumpEventQueue();

    expect(engine.played, <Track>[_persisted]);
    expect(settings.getString(AppConstants.keyLastTrackId), '7');
    expect(settings.intOr(AppConstants.keyLastTrackId), 7);
    expect(settings.notifiedKeys, isNot(contains(AppConstants.keyLastTrackId)));
  });

  test('el volumen se guarda tras el debounce sin notificar', () async {
    await controller.setVolume(40);

    // El debounce es de 400 ms: antes no debe haber escritura.
    expect(settings.getString(AppConstants.keyVolume), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 500));

    expect(engine.volume, 40);
    expect(settings.getString(AppConstants.keyVolume), '0.4000');
    expect(settings.notifiedKeys, isNot(contains(AppConstants.keyVolume)));
  });

  test(
    'el volumen pendiente al cerrar el controlador se guarda sin notificar',
    () async {
      await controller.setVolume(25);
      expect(settings.getString(AppConstants.keyVolume), isNull);

      controller.dispose();
      disposed = true;
      await pumpEventQueue();

      expect(settings.getString(AppConstants.keyVolume), '0.2500');
      expect(settings.notifiedKeys, isNot(contains(AppConstants.keyVolume)));
    },
  );

  test('varias pistas seguidas mantienen el último identificador', () async {
    await controller.playTrack(_persisted);
    const Track second = Track(
      id: 9,
      path: r'C:\Music\otra.mp3',
      title: 'Otra',
      artist: 'Artista',
      album: 'Álbum',
      durationMs: 3000,
    );
    await controller.playTrack(second);
    await pumpEventQueue();

    expect(settings.getString(AppConstants.keyLastTrackId), '9');
    expect(engine.played, hasLength(2));
    expect(settings.notifiedKeys, isNot(contains(AppConstants.keyLastTrackId)));
  });
}
