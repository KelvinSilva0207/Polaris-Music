import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:polaris_music/core/models/track.dart';
import 'package:polaris_music/core/services/audio_engine_service.dart';
import 'package:polaris_music/core/utils/equalizer_dsp.dart';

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

class _MemoryFilterSink implements AudioFilterSink {
  final List<String> writes = <String>[];
  String current = '';

  @override
  Future<void> write(String filter) async {
    writes.add(filter);
    current = filter;
  }

  @override
  Future<String> read() async => current;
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String filter =
      'lavfi=[volume=-2.00dB,equalizer=f=100:t=q:w=1:g=4.00,'
      'alimiter=limit=0.89:level=0]';

  test('aplicar el EQ durante la reproducción no reabre la pista y conserva ReplayGain', () async {
    final Directory dir = await Directory.systemTemp.createTemp('polaris_eq_');
    addTearDown(() => dir.delete(recursive: true));
    final Track first = Track(
      id: 1,
      path: '${dir.path}${Platform.pathSeparator}primera.mp3',
      title: 'Primera',
      artist: 'Artista',
      album: 'Álbum',
      durationMs: 60000,
      replayGainTrackDb: -6.0206,
    );
    final Track second = Track(
      id: 2,
      path: '${dir.path}${Platform.pathSeparator}segunda.mp3',
      title: 'Segunda',
      artist: 'Artista',
      album: 'Álbum',
      durationMs: 60000,
      replayGainTrackDb: -12.0412,
    );
    await File(first.path).writeAsBytes(<int>[1, 2, 3]);
    await File(second.path).writeAsBytes(<int>[4, 5, 6]);

    final _RecordingPlatform main = _RecordingPlatform();
    final List<_RecordingPlatform> secondary = <_RecordingPlatform>[];
    final _MemoryFilterSink sink = _MemoryFilterSink();
    final AudioEngineService engine = AudioEngineService(
      player: Player(platformPlayer: main),
      filterSink: sink,
      createPlayer: () {
        final _RecordingPlatform platform = _RecordingPlatform();
        secondary.add(platform);
        return Player(platformPlayer: platform);
      },
    );
    addTearDown(engine.dispose);
    await engine.initialize();
    await engine.configureCrossfade(enabled: true, ms: 600);
    await engine.setQueue(<Track>[first, second], autoPlay: true);
    await _pump();
    await engine.setVolume(80);

    expect(engine.state.volume, closeTo(40, 0.7));
    final int opens = main.openCount;
    expect(opens, 1);

    // El filtro se escribe en `af` sin abrir de nuevo la pista.
    final String chain = EqualizerDsp.buildFilter(
      enabled: true,
      gains: const <double>[4, 0, 0, 0, 0, 0, 0, 0, 0, 0],
      preampDb: -2,
    );
    await engine.setAudioFilter(chain);
    expect(sink.writes.last, chain);
    expect(main.openCount, opens);
    expect(engine.state.volume, closeTo(40, 0.7));
    expect(engine.state.baseVolume, closeTo(80, 0.01));

    // ReplayGain cambia el volumen efectivo sin tocar la cadena DSP.
    await engine.setReplayGainEnabled(false);
    expect(engine.state.volume, closeTo(80, 0.01));
    expect(sink.writes.last, chain);

    // El crossfade entrega la ganancia ReplayGain de la pista entrante y la
    // cadena DSP no se pierde en el plan del motor.
    await engine.setReplayGainEnabled(true);
    await engine.setAudioFilter(filter);
    expect(sink.writes.last, filter);
    main.emitPosition(const Duration(milliseconds: 59500));
    await _waitFor(
      () => secondary.isNotEmpty && secondary.single.openCount == 1,
    );
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(secondary.single.volumes, isNotEmpty);
    expect(
      secondary.single.volumes.every((double v) => v >= 0 && v <= 80.01),
      isTrue,
    );
    expect(engine.state.baseVolume, closeTo(80, 0.01));
    await engine.pause();
  });
}
