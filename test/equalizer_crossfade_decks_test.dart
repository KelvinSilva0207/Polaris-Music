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

class _FailingFilterSink implements AudioFilterSink {
  _FailingFilterSink({this.rejectPattern});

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

class _CrossfadeSetup {
  _CrossfadeSetup({
    required this.engine,
    required this.mainPlayer,
    required this.mainPlatform,
    required this.secondaryPlayers,
    required this.secondaryPlatforms,
    required this.sinks,
    required this.first,
    required this.second,
  });

  final AudioEngineService engine;
  final Player mainPlayer;
  final _RecordingPlatform mainPlatform;
  final List<Player> secondaryPlayers;
  final List<_RecordingPlatform> secondaryPlatforms;
  final Map<Player, _FailingFilterSink> sinks;
  final Track first;
  final Track second;

  _FailingFilterSink get mainSink => sinks[mainPlayer]!;
  _FailingFilterSink get secondarySink => sinks[secondaryPlayers.single]!;
}

Future<void> _pump() => Future<void>.delayed(const Duration(milliseconds: 20));

Future<void> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 4),
}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('La condición no se cumplió antes de $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Future<_CrossfadeSetup> _buildSetup({int crossfadeMs = 1000}) async {
  final Directory dir = await Directory.systemTemp.createTemp('polaris_xfade_');
  addTearDown(() => dir.delete(recursive: true));
  final Track first = Track(
    id: 1,
    path: '${dir.path}${Platform.pathSeparator}primera.mp3',
    title: 'Primera',
    artist: 'Artista',
    album: 'Álbum',
    durationMs: 60000,
  );
  final Track second = Track(
    id: 2,
    path: '${dir.path}${Platform.pathSeparator}segunda.mp3',
    title: 'Segunda',
    artist: 'Artista',
    album: 'Álbum',
    durationMs: 60000,
  );
  await File(first.path).writeAsBytes(<int>[1, 2, 3]);
  await File(second.path).writeAsBytes(<int>[4, 5, 6]);

  final _RecordingPlatform mainPlatform = _RecordingPlatform();
  final Player mainPlayer = Player(platformPlayer: mainPlatform);
  final List<Player> secondaryPlayers = <Player>[];
  final List<_RecordingPlatform> secondaryPlatforms = <_RecordingPlatform>[];
  final Map<Player, _FailingFilterSink> sinks = <Player, _FailingFilterSink>{};
  _FailingFilterSink sinkFor(Player deck) =>
      sinks.putIfAbsent(deck, _FailingFilterSink.new);
  final AudioEngineService engine = AudioEngineService(
    player: mainPlayer,
    deckFilterSink: sinkFor,
    createPlayer: () {
      final _RecordingPlatform platform = _RecordingPlatform();
      final Player player = Player(platformPlayer: platform);
      secondaryPlatforms.add(platform);
      secondaryPlayers.add(player);
      return player;
    },
  );
  addTearDown(engine.dispose);
  await engine.initialize();
  await engine.configureCrossfade(enabled: true, ms: crossfadeMs);
  await engine.setQueue(<Track>[first, second], autoPlay: true);
  await _pump();
  return _CrossfadeSetup(
    engine: engine,
    mainPlayer: mainPlayer,
    mainPlatform: mainPlatform,
    secondaryPlayers: secondaryPlayers,
    secondaryPlatforms: secondaryPlatforms,
    sinks: sinks,
    first: first,
    second: second,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String chainA =
      'lavfi=[volume=-2.00dB,equalizer=f=100:t=q:w=1:g=3.00,'
      'alimiter=limit=0.89:level=0]';
  const String chainB =
      'lavfi=[equalizer=f=250:t=q:w=1:g=4.00,'
      'equalizer=f=4000:t=q:w=1:g=5.00,'
      'alimiter=limit=0.89:level=0]';
  const String chainC =
      'lavfi=[volume=-1.00dB,equalizer=f=1000:t=q:w=1:g=2.00,'
      'alimiter=limit=0.89:level=0]';
  const String chainD =
      'lavfi=[volume=-4.00dB,equalizer=f=8000:t=q:w=1:g=-2.00,'
      'alimiter=limit=0.89:level=0]';

  test('ambos decks reciben los cambios y el relevo conserva la cadena', () async {
    final _CrossfadeSetup h = await _buildSetup();

    await h.engine.setAudioFilter(chainA);
    expect(h.mainSink.writes, <String>[chainA]);

    h.mainPlatform.emitPosition(const Duration(milliseconds: 59500));
    await _waitFor(
      () =>
          h.secondaryPlatforms.isNotEmpty &&
          h.secondaryPlatforms.single.openCount == 1,
    );
    await _waitFor(() => h.secondarySink.current == chainA);
    expect(h.secondarySink.writes, <String>[chainA]);

    // Cambio durante el fundido: se escribe una sola vez en cada deck.
    await h.engine.setAudioFilter(chainB);
    expect(h.mainSink.writes, <String>[chainA, chainB]);
    expect(h.secondarySink.writes, <String>[chainA, chainB]);

    // Desactivar el EQ a mitad del crossfade debe limpiar también el entrante.
    await h.engine.setAudioFilter('');
    expect(h.mainSink.current, '');
    expect(h.secondarySink.current, '');
    expect(h.mainSink.writes, <String>[chainA, chainB, '']);
    expect(h.secondarySink.writes, <String>[chainA, chainB, '']);

    // Reactivar con otra cadena mantiene ambos decks sincronizados.
    await h.engine.setAudioFilter(chainC);
    expect(h.mainSink.current, chainC);
    expect(h.secondarySink.current, chainC);

    await _waitFor(() => h.engine.state.currentTrack?.id == h.second.id);
    expect(h.engine.state.currentTrack?.id, h.second.id);
    // El deck que era entrante es ahora el activo y conserva la cadena C.
    expect(h.secondarySink.current, chainC);
    expect(h.mainSink.current, chainC);

    final int mainWrites = h.mainSink.writes.length;
    final int secondaryWrites = h.secondarySink.writes.length;
    await h.engine.setAudioFilter(chainD);
    expect(h.secondarySink.current, chainD);
    expect(h.secondarySink.writes.length, secondaryWrites + 1);
    expect(h.mainSink.writes.length, mainWrites);
    expect(h.mainSink.current, chainC);

    // Secuencia exacta: una escritura por cambio, sin filtros duplicados ni
    // escrituras al deck saliente después del relevo.
    expect(h.mainSink.writes, <String>[chainA, chainB, '', chainC]);
    expect(h.secondarySink.writes, <String>[
      chainA,
      chainB,
      '',
      chainC,
      chainD,
    ]);
    expect('equalizer=f='.allMatches(chainB).length, 2);
    expect('alimiter='.allMatches(chainB).length, 1);
    expect(h.mainSink.current.contains('alimiter=limit=0.89:level=0'), isTrue);
  });

  test('si falla el af del entrante se reaplica al relevar el deck', () async {
    final _CrossfadeSetup h = await _buildSetup(crossfadeMs: 700);

    await h.engine.setAudioFilter(chainA);
    h.mainPlatform.emitPosition(const Duration(milliseconds: 59500));
    await _waitFor(
      () =>
          h.secondaryPlatforms.isNotEmpty &&
          h.secondaryPlatforms.single.openCount == 1,
    );
    await _waitFor(() => h.secondarySink.current == chainA);

    h.secondarySink.failNext = true;
    await h.engine.setAudioFilter(chainB);
    expect(h.mainSink.current, chainB);
    expect(h.secondarySink.current, chainA);

    await _waitFor(() => h.engine.state.currentTrack?.id == h.second.id);
    await _waitFor(() => h.secondarySink.current == chainB);
    expect(h.secondarySink.writes.last, chainB);

    await h.engine.setAudioFilter(chainD);
    expect(h.secondarySink.current, chainD);
    expect(h.mainSink.current, chainB);
  });

  test(
    'preamp positivo sin bandas llega con limitador a ambos decks',
    () async {
      final _CrossfadeSetup h = await _buildSetup(crossfadeMs: 1000);
      final String chain = EqualizerDsp.buildFilter(
        enabled: true,
        gains: List<double>.filled(10, 0),
        preampDb: 12,
      );
      expect(chain, 'lavfi=[volume=12.00dB,alimiter=limit=0.89:level=0]');

      await h.engine.setAudioFilter(chain);
      expect(h.mainSink.current, chain);

      h.mainPlatform.emitPosition(const Duration(milliseconds: 59500));
      await _waitFor(
        () =>
            h.secondaryPlatforms.isNotEmpty &&
            h.secondaryPlatforms.single.openCount == 1,
      );
      await _waitFor(() => h.secondarySink.current == chain);

      // Cambiar el preamp a negativo durante el fundido actualiza ambos decks.
      final String negative = EqualizerDsp.buildFilter(
        enabled: true,
        gains: List<double>.filled(10, 0),
        preampDb: -3,
      );
      await h.engine.setAudioFilter(negative);
      expect(h.mainSink.current, negative);
      expect(h.secondarySink.current, negative);
      expect(negative.contains('alimiter'), isFalse);

      // Apagar el DSP limpia también el deck entrante.
      await h.engine.setAudioFilter('');
      expect(h.mainSink.current, '');
      expect(h.secondarySink.current, '');
    },
  );

  test('crossfade: alimiter rechazado durante fundido aplica fallback seguro y recupera en ambos decks', () async {
    final _CrossfadeSetup h = await _buildSetup(crossfadeMs: 1200);

    // 1) Dos decks activos.
    h.mainPlatform.emitPosition(const Duration(milliseconds: 59450));
    await _waitFor(
      () =>
          h.secondaryPlatforms.isNotEmpty &&
          h.secondaryPlatforms.single.openCount == 1,
    );
    await _waitFor(() => h.secondarySink.current == '');
    expect(h.secondaryPlayers.length, 1);

    // 2) Preamp positivo requiere limitador.
    final List<String> candidates = EqualizerDsp.buildFilterCandidates(
      enabled: true,
      gains: List<double>.filled(10, 0),
      preampDb: 12,
    );
    final String requested = candidates.first;
    expect(requested, contains('volume=12.00dB'));
    expect(requested, contains('alimiter'));

    // 3) El deck entrante rechaza la cadena con alimiter.
    h.secondarySink.rejectPattern = 'alimiter';
    h.mainSink.rejectPattern = 'alimiter';

    await h.engine.setAudioFilter(
      requested,
      fallbacks: candidates.skip(1).toList(growable: false),
    );

    bool hasUnprotectedPositiveGain(String filter) {
      final bool hasPositiveGain =
          RegExp(r'(^|[,\[])volume=(?!-)(\d)').hasMatch(filter) ||
          RegExp(r'g=(?!-)(\d)').hasMatch(filter);
      return hasPositiveGain && !filter.contains('alimiter');
    }

    // 4/5) Variante segura: ningún deck con ganancia positiva sin limitador.
    expect(hasUnprotectedPositiveGain(h.mainSink.current), isFalse);
    expect(hasUnprotectedPositiveGain(h.secondarySink.current), isFalse);
    expect(h.mainSink.current, isNot(contains('alimiter')));
    expect(h.secondarySink.current, isNot(contains('alimiter')));

    // 6) Estado de degradación comunicado.
    expect(h.engine.audioFilterDegraded.value, isTrue);
    expect(h.engine.state.error, isNull);

    // 7) Sin cadenas inseguras escritas.
    expect(
      h.mainSink.writes.where((String f) => hasUnprotectedPositiveGain(f)),
      isEmpty,
    );
    expect(
      h.secondarySink.writes.where((String f) => hasUnprotectedPositiveGain(f)),
      isEmpty,
    );
    final int mainWritesAfterFallback = h.mainSink.writes.length;
    final int secondaryWritesAfterFallback = h.secondarySink.writes.length;

    // 8) La reproducción continúa (crossfade completa el relevo).
    await _waitFor(() => h.engine.state.currentTrack?.id == h.second.id);
    expect(h.engine.state.playing, isTrue);

    // Recuperación: reaplicar recupera cadena original en deck activo y limpia degradación.
    h.mainSink.rejectPattern = null;
    h.secondarySink.rejectPattern = null;
    await h.engine.setAudioFilter(
      requested,
      fallbacks: candidates.skip(1).toList(growable: false),
    );

    expect(h.engine.audioFilterDegraded.value, isFalse);
    expect(h.secondarySink.current, requested); // deck activo tras relevo
    expect(h.secondarySink.writes.last, requested);
    expect(h.mainSink.writes.length, mainWritesAfterFallback);
    expect(
      h.secondarySink.writes.length,
      greaterThan(secondaryWritesAfterFallback),
    );
  });
}
