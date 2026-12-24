import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:polaris_music/core/models/equalizer_config.dart';
import 'package:polaris_music/core/models/track.dart';
import 'package:polaris_music/core/services/audio_engine_service.dart';
import 'package:polaris_music/core/utils/equalizer_dsp.dart';

class _RecordingPlatform extends PlatformPlayer {
  _RecordingPlatform() : super(configuration: const PlayerConfiguration());

  @override
  Future<void> setVolume(double value) async {}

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
}

class _PatternFailSink implements AudioFilterSink {
  _PatternFailSink({this.rejectPattern});

  String? rejectPattern;
  final List<String> writes = <String>[];
  String current = '';
  bool failNext = false;

  bool _rejects(String filter) {
    if (failNext) {
      failNext = false;
      return true;
    }
    final String? pattern = rejectPattern;
    return pattern != null && pattern.isNotEmpty && filter.contains(pattern);
  }

  @override
  Future<void> write(String filter) async {
    if (_rejects(filter)) {
      throw StateError('filtro rechazado: ');
    }
    writes.add(filter);
    current = filter;
  }

  @override
  Future<String> read() async => current;
}

Future<void> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('La condición no se cumplió antes de ');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('EqualizerDsp.buildFilterCandidates', () {
    test(
      'retira primero el sub-armónico y nunca deja refuerzo sin limitador',
      () {
        final List<String> candidates = EqualizerDsp.buildFilterCandidates(
          enabled: true,
          gains: const <double>[6, 3, 0, 0, 0, 0, 0, 0, 0, 0],
          preampDb: 3,
          sub: const SubHarmonicSettings(enabled: true, mix: 0.3),
        );

        expect(candidates, isNotEmpty);
        expect(candidates.first, contains('asetrate'));
        expect(candidates.first, contains('alimiter'));
        expect(candidates[1], isNot(contains('asetrate')));
        expect(candidates[1], contains('alimiter'));
        // Ningún candidato con ganancia positiva puede carecer de limitador.
        for (final String c in candidates) {
          final bool hasPositiveGain =
              RegExp(r'volume=(\d)').hasMatch(c) ||
              RegExp(r'g=(\d)').hasMatch(c);
          if (hasPositiveGain) {
            expect(c, contains('alimiter'));
          }
        }
        expect(candidates.last, isEmpty);
      },
    );

    test('el preamp positivo no cae a ganancia sin limitador', () {
      final List<String> candidates = EqualizerDsp.buildFilterCandidates(
        enabled: true,
        gains: List<double>.filled(10, 0),
        preampDb: 12,
      );
      expect(candidates, <String>[
        'lavfi=[volume=12.00dB,alimiter=limit=0.89:level=0]',
        '',
      ]);
      expect(
        candidates.any(
          (String c) => c.contains('volume=12.00dB') && !c.contains('alimiter'),
        ),
        isFalse,
      );
    });
    test('el preamp negativo no repite cadena ni añade limitador', () {
      final List<String> candidates = EqualizerDsp.buildFilterCandidates(
        enabled: true,
        gains: List<double>.filled(10, 0),
        preampDb: -6,
      );
      expect(candidates, <String>['lavfi=[volume=-6.00dB]', '']);
    });

    test('en modo puro solo ofrece la cadena vacía', () {
      expect(
        EqualizerDsp.buildFilterCandidates(
          enabled: true,
          gains: const <double>[12, 8, 0, 0, 0, 0, 0, 0, 0, 0],
          pure: true,
        ),
        <String>[''],
      );
    });
  });

  group('AudioEngineService DSP fallback seguro', () {
    test('preamp positivo sin limitador no deja ganancia desprotegida y mantiene reproducción', () async {
      final _PatternFailSink sink = _PatternFailSink(rejectPattern: 'alimiter');
      final AudioEngineService engine = AudioEngineService(
        player: Player(platformPlayer: _RecordingPlatform()),
        filterSink: sink,
      );
      addTearDown(engine.dispose);
      await engine.initialize();

      final List<String> candidates = EqualizerDsp.buildFilterCandidates(
        enabled: true,
        gains: List<double>.filled(10, 0),
        preampDb: 12,
      );
      await engine.setAudioFilter(
        candidates.first,
        fallbacks: candidates.skip(1).toList(),
      );

      expect(engine.audioFilterDegraded.value, isTrue);
      expect(sink.current, '');
      expect(
        sink.writes.any(
          (String f) => f.contains('volume=12.00dB') && !f.contains('alimiter'),
        ),
        isFalse,
      );
      expect(engine.state.error, isNull);
      expect(engine.state.playing, isFalse);
    });

    test('la configuración original no se modifica y el DSP se recupera cuando el limitador vuelve', () async {
      final _PatternFailSink sink = _PatternFailSink(rejectPattern: 'alimiter');
      final AudioEngineService engine = AudioEngineService(
        player: Player(platformPlayer: _RecordingPlatform()),
        filterSink: sink,
      );
      addTearDown(engine.dispose);
      await engine.initialize();

      final List<String> candidates = EqualizerDsp.buildFilterCandidates(
        enabled: true,
        gains: const <double>[6, 3, 0, 0, 0, 0, 0, 0, 0, 0],
        preampDb: 3,
      );
      final String requested = candidates.first;
      await engine.setAudioFilter(
        requested,
        fallbacks: candidates.skip(1).toList(),
      );
      expect(engine.audioFilterDegraded.value, isTrue);
      expect(sink.current, isNot(contains('alimiter')));

      // "Vuelve a estar disponible": se reintenta el plan completo.
      sink.rejectPattern = null;
      await engine.setAudioFilter(
        requested,
        fallbacks: candidates.skip(1).toList(),
      );
      expect(engine.audioFilterDegraded.value, isFalse);
      expect(sink.current, requested);
    });

    test('reaplica y puede recuperarse al cambiar de pista', () async {
      final _PatternFailSink sink = _PatternFailSink(rejectPattern: 'alimiter');
      final AudioEngineService engine = AudioEngineService(
        player: Player(platformPlayer: _RecordingPlatform()),
        filterSink: sink,
      );
      addTearDown(engine.dispose);
      await engine.initialize();

      final Directory dir = await Directory.systemTemp.createTemp(
        'polaris_dsp_',
      );
      addTearDown(() => dir.delete(recursive: true));
      final Track a = Track(
        id: 1,
        path: '${dir.path}${Platform.pathSeparator}a.mp3',
        title: 'A',
        artist: 'X',
        album: 'Y',
        durationMs: 1000,
      );
      final Track b = Track(
        id: 2,
        path: '${dir.path}${Platform.pathSeparator}b.mp3',
        title: 'B',
        artist: 'X',
        album: 'Y',
        durationMs: 1000,
      );
      await File(a.path).writeAsBytes(<int>[1]);
      await File(b.path).writeAsBytes(<int>[2]);
      await engine.setQueue(<Track>[a, b], autoPlay: false);

      final List<String> candidates = EqualizerDsp.buildFilterCandidates(
        enabled: true,
        gains: const <double>[6, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        preampDb: 4,
      );
      final String requested = candidates.first;
      await engine.setAudioFilter(
        requested,
        fallbacks: candidates.skip(1).toList(),
      );
      expect(engine.audioFilterDegraded.value, isTrue);
      final int writesBefore = sink.writes.length;

      // Simula que el limitador vuelve a estar disponible en la siguiente pista.
      sink.rejectPattern = null;
      await engine.playIndex(1);
      await _waitFor(() => engine.state.currentTrack?.id == b.id);
      await engine.reassertAudioFilter();
      expect(sink.writes.length, greaterThan(writesBefore));
      expect(sink.current, requested);
      expect(engine.audioFilterDegraded.value, isFalse);
    });

    test('el fallo en un deck no rompe la reproducción y el estado degradado queda visible', () async {
      final _PatternFailSink sink = _PatternFailSink(rejectPattern: 'alimiter');
      final AudioEngineService engine = AudioEngineService(
        player: Player(platformPlayer: _RecordingPlatform()),
        filterSink: sink,
      );
      addTearDown(engine.dispose);
      await engine.initialize();

      final List<String> candidates = EqualizerDsp.buildFilterCandidates(
        enabled: true,
        gains: List<double>.filled(10, 0),
        preampDb: 9,
      );
      await engine.setAudioFilter(
        candidates.first,
        fallbacks: candidates.skip(1).toList(),
      );

      expect(engine.audioFilterDegraded.value, isTrue);
      expect(engine.state.error, isNull);
      // No hay bucle infinito de reintentos: el plan termina en cadena segura.
      expect(
        sink.writes.where((String f) => f.contains('alimiter')).length,
        lessThanOrEqualTo(1),
      );
    });
  });
}
