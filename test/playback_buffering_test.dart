import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:polaris_music/core/models/track.dart';
import 'package:polaris_music/core/services/audio_engine_service.dart';

class _BufferingPlatform extends PlatformPlayer {
  _BufferingPlatform() : super(configuration: const PlayerConfiguration());

  final List<String> calls = <String>[];
  bool failPlay = false;

  @override
  Future<void> setVolume(double value) async {}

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
    calls.add('open');
    state = state.copyWith(playlist: playable as Playlist);
    playlistController.add(state.playlist);
  }

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> play() async {
    calls.add('play');
    if (failPlay) throw StateError('mpv no disponible');
  }

  @override
  Future<void> jump(int index) async => calls.add('jump:$index');

  @override
  Future<void> stop() async => calls.add('stop');

  void emitBuffering(bool value) => bufferingController.add(value);

  void emitPlaying(bool value) => playingController.add(value);
}

Future<void> pumpEvents() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late Track track;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('polaris_buffering_');
    track = Track(
      id: 1,
      path: '${dir.path}${Platform.pathSeparator}cancion.mp3',
      title: 'Canción',
      artist: 'Artista',
      album: 'Álbum',
      durationMs: 60000,
    );
    await File(track.path).writeAsBytes(<int>[1, 2, 3]);
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  Future<(AudioEngineService, _BufferingPlatform)> build() async {
    final _BufferingPlatform platform = _BufferingPlatform();
    final AudioEngineService engine = AudioEngineService(
      player: Player(platformPlayer: platform),
    );
    addTearDown(engine.dispose);
    await engine.initialize();
    await engine.setQueue(<Track>[track], autoPlay: true);
    await pumpEvents();
    return (engine, platform);
  }

  test('pulsar pausa retira un buffering que mpv nunca cerró', () async {
    final (AudioEngineService engine, _BufferingPlatform platform) =
        await build();

    platform.emitBuffering(true);
    await pumpEvents();
    expect(engine.state.buffering, isTrue);

    await engine.pause();
    await pumpEvents();

    expect(engine.state.buffering, isFalse);
    expect(engine.state.playing, isFalse);
    expect(platform.calls, contains('pause'));
  });

  test('playing real de mpv limpia el indicador de carga', () async {
    final (AudioEngineService engine, _BufferingPlatform platform) =
        await build();

    platform.emitBuffering(true);
    await pumpEvents();
    expect(engine.state.buffering, isTrue);

    platform.emitPlaying(true);
    await pumpEvents();

    expect(engine.state.playing, isTrue);
    expect(engine.state.buffering, isFalse);
  });

  test('un play que falla no deja el botón en carga', () async {
    final (AudioEngineService engine, _BufferingPlatform platform) =
        await build();
    platform.failPlay = true;

    await engine.play();
    await pumpEvents();

    expect(engine.state.playing, isFalse);
    expect(engine.state.buffering, isFalse);
    expect(engine.state.error, contains('mpv no disponible'));
  });
}
