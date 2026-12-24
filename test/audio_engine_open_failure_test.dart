import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:polaris_music/core/models/track.dart';
import 'package:polaris_music/core/services/audio_engine_service.dart';

class _RecordingPlatform extends PlatformPlayer {
  _RecordingPlatform() : super(configuration: const PlayerConfiguration());

  final List<String> calls = <String>[];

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
  Future<void> play() async => calls.add('play');

  @override
  Future<void> jump(int index) async => calls.add('jump:$index');

  @override
  Future<void> stop() async {
    calls.add('stop');
    state = state.copyWith(playlist: const Playlist(<Media>[]));
  }

  void emit(String message) => errorController.add(message);

  void emitPlaylistIndex(int index, List<Track> tracks) {
    final Playlist playlist = Playlist(
      tracks.map((Track track) => Media(track.path)).toList(),
      index: index,
    );
    state = state.copyWith(playlist: playlist);
    playlistController.add(playlist);
  }

  void emitCompleted() => completedController.add(true);
}

class _MemoryFilterSink implements AudioFilterSink {
  final List<String> writes = <String>[];

  @override
  Future<void> write(String filter) async => writes.add(filter);

  @override
  Future<String> read() async => '';
}

Future<void> pumpEvents() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late Track first;
  late Track second;
  late Track broken;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('polaris_open_failure_');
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
    // Una ruta que no existe nunca es legible, en ningún sistema operativo.
    broken = Track(
      id: 3,
      path: '${dir.path}${Platform.pathSeparator}desaparecida.mp3',
      title: 'Rota',
      artist: 'Artista',
      album: 'Álbum',
      durationMs: 30000,
    );
    await File(first.path).writeAsBytes(<int>[1, 2, 3]);
    await File(second.path).writeAsBytes(<int>[4, 5, 6]);
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  Future<(AudioEngineService, _RecordingPlatform, _MemoryFilterSink)> build({
    LocalAccessRefresher? refreshLocalAccess,
  }) async {
    final _RecordingPlatform platform = _RecordingPlatform();
    final _MemoryFilterSink sink = _MemoryFilterSink();
    final AudioEngineService engine = AudioEngineService(
      player: Player(platformPlayer: platform),
      filterSink: sink,
      refreshLocalAccess: refreshLocalAccess,
    );
    addTearDown(engine.dispose);
    await engine.initialize();
    await engine.setQueue(<Track>[first, second], autoPlay: true);
    await pumpEvents();
    return (engine, platform, sink);
  }

  test('un sidecar .lrc de mpv se ignora sin tocar el estado', () async {
    const String raw =
        'Can not open external file /storage/emulated/0/Music/Canción.lrc.';
    expect(AudioEngineService.isExternalSidecarFailure(raw), isTrue);
    expect(
      AudioEngineService.isExternalSidecarFailure(
        'Cannot open external file /storage/sdcard/Canción.lrc.',
      ),
      isTrue,
    );
    expect(
      AudioEngineService.isExternalSidecarFailure('Failed to open audio.mp3.'),
      isFalse,
    );

    final (engine, platform, _) = await build();
    platform.emit(raw);
    await pumpEvents();

    expect(engine.state.error, isNull);
    expect(engine.state.playing, isTrue);
    expect(platform.calls, isNot(contains('pause')));
    expect(platform.calls, isNot(contains('jump:1')));
  });

  test('un fallo local se detiene en la pista sin encadenar saltos', () async {
    final (engine, platform, sink) = await build();

    platform.emit('Failed to open ${first.path}.');
    await pumpEvents();

    expect(engine.state.index, 0);
    expect(engine.state.currentTrack?.id, first.id);
    expect(engine.state.playing, isFalse);
    expect(engine.state.error, contains(first.title));
    expect(engine.state.error, isNot(contains(dir.path)));
    expect(engine.state.queue.map((Track t) => t.id), <int>[1, 2]);
    expect(platform.calls, contains('pause'));
    expect(platform.calls, isNot(contains('jump:1')));
    expect(platform.calls, isNot(contains('stop')));
    // El DSP nunca se reconfigura por un fallo de apertura.
    expect(sink.writes, isEmpty);

    // mpv puede publicar el avance a la pista siguiente justo después del
    // error. No debe cambiar la pista señalada ni borrar el aviso.
    platform.emitPlaylistIndex(1, <Track>[first, second]);
    await pumpEvents();
    expect(engine.state.index, 0);
    expect(engine.state.error, contains(first.title));

    // Un error duplicado no rearma el aviso ni vuelve a pausar.
    final String? error = engine.state.error;
    final int calls = platform.calls.length;
    platform.emit('Failed to open ${first.path}.');
    await pumpEvents();
    expect(engine.state.error, error);
    expect(platform.calls.length, calls);
  });

  test('un archivo ilegible elegido a mano no dispara recursión', () async {
    final (engine, platform, _) = await build();
    await engine.setQueue(<Track>[first, broken], autoPlay: true);
    await pumpEvents();
    platform.calls.clear();

    await engine.playIndex(1);
    await pumpEvents();

    expect(engine.state.index, 0);
    expect(engine.state.currentTrack?.id, first.id);
    expect(engine.state.error, contains('Rota'));
    expect(platform.calls, isNot(contains('jump:1')));
    expect(platform.calls, isNot(contains('jump:0')));
  });

  test('un fallo no se contabiliza como pista completada', () async {
    final (engine, platform, _) = await build();

    platform.emit('Failed to open ${first.path}.');
    await pumpEvents();
    platform.emitCompleted();
    await pumpEvents();

    expect(engine.state.completed, isFalse);
  });

  test('reanudar reintenta la misma pista y permite volver a avisar', () async {
    final (engine, platform, _) = await build();

    platform.emit('Failed to open ${first.path}.');
    await pumpEvents();
    expect(engine.state.error, isNotNull);

    await engine.play();
    await pumpEvents();

    expect(engine.state.error, isNull);
    expect(platform.calls, contains('jump:0'));
    expect(platform.calls, contains('play'));

    platform.emit('Failed to open ${first.path}.');
    await pumpEvents();
    expect(engine.state.error, contains(first.title));
  });

  group('clasificación de errores', () {
    test('archivo inexistente y falta de permisos son apertura', () {
      expect(
        AudioEngineService.classifyPlaybackError(
          'Failed to open /music/a.mp3: No such file or directory',
        ),
        PlaybackErrorKind.open,
      );
      expect(
        AudioEngineService.classifyPlaybackError(
          'Can not open /music/a.mp3: Permission denied',
        ),
        PlaybackErrorKind.open,
      );
      // Un número dentro del nombre del archivo no lo convierte en stream.
      expect(
        AudioEngineService.classifyPlaybackError(
          'Failed to open /music/Track 404.mp3: No such file or directory',
        ),
        PlaybackErrorKind.open,
      );
      // mpv prefija también las URLs con "Failed to open": es un fallo de
      // apertura recuperable para la cola online.
      expect(
        AudioEngineService.classifyPlaybackError(
          'Failed to open https://googlevideo.com/videoplayback?id=abc',
        ),
        PlaybackErrorKind.open,
      );
    });

    test('archivo corrupto y fallo de decodificación se reconocen', () {
      const List<String> messages = <String>[
        'Failed to recognize file format.',
        'Invalid data found when processing input',
        'moov atom not found',
        'Could not open codec.',
        'Error decoding audio: invalid frame',
        'Does not contain any stream',
      ];
      for (final String message in messages) {
        expect(
          AudioEngineService.classifyPlaybackError(message),
          PlaybackErrorKind.decode,
          reason: message,
        );
      }
    });

    test('los fallos de infraestructura no son archivos corruptos', () {
      const List<String> messages = <String>[
        'AO: [wasapi] Failed to initialize audio output',
        'Could not open audio device: device busy',
        'Out of memory',
        'Failed to create thread',
      ];
      for (final String message in messages) {
        expect(
          AudioEngineService.classifyPlaybackError(message),
          PlaybackErrorKind.infrastructure,
          reason: message,
        );
      }
    });

    test('un error genérico no se clasifica como archivo inválido', () {
      const List<String> messages = <String>[
        'Bad state: mpv no disponible',
        'Null check operator used on a null value',
        'RangeError (index): Invalid value',
        'Algo inesperado ocurrió',
      ];
      for (final String message in messages) {
        expect(
          AudioEngineService.classifyPlaybackError(message),
          PlaybackErrorKind.unknown,
          reason: message,
        );
      }
    });

    test('los fallos de red y HTTP se clasifican como stream', () {
      expect(
        AudioEngineService.classifyPlaybackError('HTTP error 404'),
        PlaybackErrorKind.stream,
      );
      expect(
        AudioEngineService.classifyPlaybackError('404 Not Found'),
        PlaybackErrorKind.stream,
      );
      expect(
        AudioEngineService.classifyPlaybackError('Connection refused'),
        PlaybackErrorKind.stream,
      );
    });
  });

  test('un archivo inexistente se retiene sin avanzar la cola', () async {
    final (engine, platform, _) = await build();
    await engine.setQueue(<Track>[broken, second], autoPlay: true);
    await pumpEvents();

    expect(engine.state.currentTrack?.id, broken.id);
    expect(engine.state.playing, isFalse);
    expect(engine.state.error, contains(broken.title));
    expect(engine.state.error, isNot(contains(dir.path)));
    expect(platform.calls, isNot(contains('jump:1')));
  });

  test('un archivo vacío o corrupto retiene la pista', () async {
    final Track empty = Track(
      id: 9,
      path: '${dir.path}${Platform.pathSeparator}vacia.mp3',
      title: 'Vacía',
      artist: 'Artista',
      album: 'Álbum',
      durationMs: 1000,
    );
    await File(empty.path).writeAsBytes(const <int>[]);
    final (engine, platform, _) = await build();
    await engine.setQueue(<Track>[empty, second], autoPlay: true);
    await pumpEvents();
    platform.calls.clear();

    platform.emit('Failed to recognize file format.');
    await pumpEvents();

    expect(engine.state.index, 0);
    expect(engine.state.currentTrack?.id, empty.id);
    expect(engine.state.playing, isFalse);
    expect(engine.state.error, contains(empty.title));
    expect(platform.calls, contains('pause'));
    expect(platform.calls, isNot(contains('jump:1')));
  });

  test('un error de decodificación retiene la pista y no salta', () async {
    final (engine, platform, _) = await build();

    platform.emit('Could not open codec.');
    await pumpEvents();

    expect(engine.state.currentTrack?.id, first.id);
    expect(engine.state.playing, isFalse);
    expect(engine.state.error, contains(first.title));
    expect(platform.calls, contains('pause'));
    expect(platform.calls, isNot(contains('jump:1')));
  });

  test(
    'un fallo de infraestructura no se trata como archivo inválido',
    () async {
      final (engine, platform, _) = await build();

      platform.emit('AO: [wasapi] Failed to initialize audio output');
      await pumpEvents();

      expect(engine.state.currentTrack?.id, first.id);
      expect(engine.state.playing, isTrue);
      expect(engine.state.error, contains('salida de audio'));
      expect(engine.state.error, isNot(contains(first.title)));
      expect(platform.calls, isNot(contains('pause')));
      expect(platform.calls, isNot(contains('jump:1')));
    },
  );

  test('la cola continúa tras una pista inválida', () async {
    final (engine, platform, _) = await build();
    platform.emit('Invalid data found when processing input');
    await pumpEvents();
    expect(engine.state.playing, isFalse);

    platform.calls.clear();
    await engine.next();
    await pumpEvents();

    expect(engine.state.index, 1);
    expect(engine.state.currentTrack?.id, second.id);
    expect(engine.state.error, isNull);
    expect(engine.state.playing, isTrue);
    expect(platform.calls, contains('jump:1'));
    expect(platform.calls, contains('play'));
  });

  test(
    'un archivo corrupto no se reabre aunque el acceso se renueve',
    () async {
      final (engine, platform, _) = await build(
        refreshLocalAccess: () async => true,
      );
      final int opensBefore = platform.calls
          .where((String call) => call == 'open')
          .length;

      for (int i = 0; i < 4; i++) {
        platform.emit('Invalid data found when processing input');
        await pumpEvents();
      }

      expect(
        platform.calls.where((String call) => call == 'open').length,
        opensBefore,
      );
      expect(platform.calls.where((String call) => call == 'pause').length, 1);
      expect(engine.state.index, 0);
      expect(engine.state.currentTrack?.id, first.id);
      expect(engine.state.error, contains(first.title));
    },
  );
}
