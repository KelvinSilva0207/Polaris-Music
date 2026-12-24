import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/models/playback_state.dart';
import '../../../core/models/track.dart';
import '../../../core/services/audio_engine_service.dart';
import '../../../core/services/playback_session_service.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/utils/logger.dart';
import '../../../core/utils/replay_gain.dart';

/// Estado que consume la UI del reproductor.
///
/// Envuelve el [PlaybackSnapshot] del motor (única fuente de verdad) y añade
/// estado de interfaz: temporizador de sueño y ajustes de audio.
@immutable
class PlayerUiState {
  const PlayerUiState({
    this.playback = const PlaybackSnapshot(),
    this.notice,
    this.sleepRemaining,
    this.sleepEndsAtTrack = false,
    this.crossfadeEnabled = false,
    this.crossfadeMs = 3000,
    this.silenceTrimEnabled = false,
    this.silenceTrimStartMs = 0,
    this.silenceTrimEndMs = 0,
    this.replayGainEnabled = true,
    this.replayGainMode = ReplayGainMode.track,
    this.gaplessEnabled = true,
    this.activePlaylistId,
    this.loopA,
    this.loopB,
  });

  final PlaybackSnapshot playback;

  /// Aviso efímero para la UI (archivo no disponible, error de apertura...).
  final String? notice;

  final Duration? sleepRemaining;
  final bool sleepEndsAtTrack;
  final bool crossfadeEnabled;
  final int crossfadeMs;
  final bool silenceTrimEnabled;
  final int silenceTrimStartMs;
  final int silenceTrimEndMs;
  final bool replayGainEnabled;
  final ReplayGainMode replayGainMode;
  final bool gaplessEnabled;

  /// Playlist que originó la cola actual, si la hubo. Se persiste con la sesión.
  final int? activePlaylistId;

  Track? get track => playback.currentTrack;
  bool get hasTrack => playback.hasTrack;
  bool get playing => playback.playing;
  bool get hasNext => playback.hasNext;

  /// Puntos A/B del repetidor de fragmento (`null` = sin marcar).
  final Duration? loopA;
  final Duration? loopB;

  /// `true` cuando hay un fragmento válido y el repetidor está armado.
  bool get loopActive => loopA != null && loopB != null && loopB! > loopA!;

  PlayerUiState copyWith({
    PlaybackSnapshot? playback,
    Object? notice = _unset,
    Object? sleepRemaining = _unset,
    bool? sleepEndsAtTrack,
    bool? crossfadeEnabled,
    int? crossfadeMs,
    bool? silenceTrimEnabled,
    int? silenceTrimStartMs,
    int? silenceTrimEndMs,
    bool? replayGainEnabled,
    ReplayGainMode? replayGainMode,
    bool? gaplessEnabled,
    Object? activePlaylistId = _unset,
    Object? loopA = _unset,
    Object? loopB = _unset,
  }) => PlayerUiState(
    playback: playback ?? this.playback,
    notice: identical(notice, _unset) ? this.notice : notice as String?,
    sleepRemaining: identical(sleepRemaining, _unset)
        ? this.sleepRemaining
        : sleepRemaining as Duration?,
    sleepEndsAtTrack: sleepEndsAtTrack ?? this.sleepEndsAtTrack,
    crossfadeEnabled: crossfadeEnabled ?? this.crossfadeEnabled,
    crossfadeMs: crossfadeMs ?? this.crossfadeMs,
    silenceTrimEnabled: silenceTrimEnabled ?? this.silenceTrimEnabled,
    silenceTrimStartMs: silenceTrimStartMs ?? this.silenceTrimStartMs,
    silenceTrimEndMs: silenceTrimEndMs ?? this.silenceTrimEndMs,
    replayGainEnabled: replayGainEnabled ?? this.replayGainEnabled,
    replayGainMode: replayGainMode ?? this.replayGainMode,
    gaplessEnabled: gaplessEnabled ?? this.gaplessEnabled,
    activePlaylistId: identical(activePlaylistId, _unset)
        ? this.activePlaylistId
        : activePlaylistId as int?,
    loopA: identical(loopA, _unset) ? this.loopA : loopA as Duration?,
    loopB: identical(loopB, _unset) ? this.loopB : loopB as Duration?,
  );
}

const Object _unset = Object();

/// Controlador de reproducción para Riverpod.
///
/// La UI solo llama a estos métodos; el motor (`media_kit`) queda encapsulado
/// en [AudioEngineService].
class PlayerController extends StateNotifier<PlayerUiState> {
  PlayerController({
    required AudioEngineService engine,
    required this._settings,
    required this._session,
    this._resolveTracks,
    this._persistFavorite,
    this.isBackgrounded,
  }) : _engine = engine,
       super(
         PlayerUiState(
           playback: engine.state,
           replayGainEnabled: _settings.replayGainEnabled,
           replayGainMode: _settings.replayGainMode,
           // Crossfade usa dos decks: no puede convivir con gapless estricto.
           gaplessEnabled: _settings.crossfadeEnabled
               ? false
               : _settings.gaplessEnabled,
           crossfadeEnabled: _settings.crossfadeEnabled,
           crossfadeMs: _settings.crossfadeMs,
           silenceTrimEnabled: _settings.silenceTrimEnabled,
           silenceTrimStartMs: _settings.silenceTrimStartMs,
           silenceTrimEndMs: _settings.silenceTrimEndMs,
         ),
       ) {
    // Aplica la preferencia persistida al arrancar sin esperar a un cambio de
    // pista ni reiniciar la reproducción.
    unawaited(
      _engine.configureReplayGain(
        enabled: _settings.replayGainEnabled,
        mode: _settings.replayGainMode,
      ),
    );
    unawaited(
      _engine.configureCrossfade(
        enabled: _settings.crossfadeEnabled,
        ms: _settings.crossfadeMs,
      ),
    );
    unawaited(
      _engine.configureSilenceTrim(
        enabled: _settings.silenceTrimEnabled,
        startMs: _settings.silenceTrimStartMs,
        endMs: _settings.silenceTrimEndMs,
      ),
    );
    _stateSub = _engine.states.listen(_onEngineState);
    // El stream de posición del motor no está limitado por el throttle de UI,
    // así que el bucle A-B salta exactamente en B (no hasta el siguiente tick).
    _positionSub = _engine.positionStream.listen(_onPosition);
    _session.registerFlush(_saveSession);
    // Guardado periódico: captura la posición aunque la app se cierre de forma
    // brusca. Los cambios de pista/transporte se vuelcan además al instante.
    _sessionTimer = Timer.periodic(const Duration(seconds: 3), (Timer _) {
      _sessionTicks++;
      // En segundo plano bajamos de 20 a 2 escrituras de Drift por minuto.
      // Los cambios de pista y transporte ya vuelcan al instante.
      if ((isBackgrounded?.call() ?? false) && _sessionTicks % 10 != 0) {
        return;
      }
      unawaited(_saveSession());
    });
  }

  static const String _tag = 'Player';

  final AudioEngineService _engine;
  final SettingsService _settings;
  final PlaybackSessionService _session;

  /// Resuelve las rutas guardadas a pistas de la biblioteca. Lo inyecta la capa
  /// de presentación para que el dominio no conozca Drift.
  final Future<List<Track>> Function(List<String> paths)? _resolveTracks;
  final Future<void> Function(int id, bool value)? _persistFavorite;

  /// Inyectado por la capa de presentación para espaciar el guardado en
  /// segundo plano. Nunca controla `play()`/`pause()`.
  final bool Function()? isBackgrounded;

  StreamSubscription<PlaybackSnapshot>? _stateSub;
  StreamSubscription<Duration>? _positionSub;
  int? _loopTrackId;
  bool _loopSeeking = false;
  int _sessionTicks = 0;
  Timer? _sessionTimer;
  Timer? _sleepTicker;
  DateTime? _sleepDeadline;
  Timer? _sleepTimeout;
  Duration _sleepFadeDuration = Duration.zero;
  int? _sleepTrackId;
  bool _finishingSleep = false;
  Timer? _volumeSaveTimer;
  Timer? _noticeTimer;
  double? _pendingVolume;

  void _onEngineState(PlaybackSnapshot snapshot) {
    if (snapshot.completed &&
        snapshot.error == null &&
        state.sleepEndsAtTrack) {
      // El snapshot debe seguir hacia la UI: si se descarta aquí, el contador
      // y el icono play/pause se quedan en el último valor aunque la pista
      // ya haya terminado.
      unawaited(_finishSleep());
    }

    // El bucle A-B pertenece a una pista concreta: al cambiar de canción se
    // desarma para no saltar a posiciones de otra pista.
    final int? trackId = snapshot.currentTrack?.id;
    if (_loopTrackId != null && trackId != _loopTrackId) {
      _loopTrackId = null;
      if (state.loopA != null || state.loopB != null) {
        state = state.copyWith(loopA: null, loopB: null);
      }
    }

    // En el modo "al terminar la pista" el fundido sigue a la pista que suena.
    // Si el usuario cambia de canción, se reinicia el volumen para no dejar una
    // cola entera a volumen reducido.
    if (state.sleepEndsAtTrack && snapshot.currentTrack?.id != _sleepTrackId) {
      _sleepTrackId = snapshot.currentTrack?.id;
      unawaited(_engine.setFadeFactor(1));
    }

    final PlaybackSnapshot previous = state.playback;
    state = state.copyWith(playback: snapshot);
    // El `error` del motor se limpia al cambiar de pista; el aviso se mantiene
    // unos segundos para que el usuario llegue a leerlo.
    if (snapshot.error != null && snapshot.error != previous.error) {
      _noticeTimer?.cancel();
      // Doble barrera: aunque otra capa emitiera un error con la URL cruda,
      // el aviso visible siempre es un mensaje corto y legible.
      state = state.copyWith(
        notice: AudioEngineService.sanitizePlaybackError(snapshot.error!),
      );
      _noticeTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) state = state.copyWith(notice: null);
      });
    }
    if (state.sleepRemaining != null || state.sleepEndsAtTrack) {
      _tickSleep();
    }
    // La posición cambia cada segundo: no la escribimos en SQLite cada vez.
    // Sí volcamos al instante cualquier cambio estructural de la sesión.
    if (previous.currentTrack?.id != snapshot.currentTrack?.id ||
        previous.playing != snapshot.playing ||
        previous.shuffle != snapshot.shuffle ||
        previous.repeat != snapshot.repeat ||
        previous.queue.length != snapshot.queue.length) {
      unawaited(_saveSession());
    }
  }

  /// vigila la posición para reiniciar el fragmento A-B al llegar a B.
  void _onPosition(Duration position) {
    if (!state.loopActive || _loopSeeking || !state.playing) return;
    final Duration end = state.loopB!;
    if (position < end) return;
    // Evita varios seeks disparados por eventos consecutivos por encima de B.
    _loopSeeking = true;
    unawaited(
      _engine.seek(state.loopA!).whenComplete(() {
        _loopSeeking = false;
      }),
    );
  }

  // ---------------------------------------------------------------------------
  // Repetidor A-B
  // ---------------------------------------------------------------------------

  /// Marca (o actualiza) el punto A en la posición actual.
  void markLoopA() {
    final Duration position = state.playback.position;
    final Duration? b = state.loopB;
    _loopTrackId = state.track?.id;
    state = state.copyWith(
      loopA: position,
      loopB: (b != null && b > position) ? b : null,
    );
  }

  /// Marca (o actualiza) el punto B en la posición actual.
  void markLoopB() {
    final Duration position = state.playback.position;
    final Duration? a = state.loopA;
    _loopTrackId = state.track?.id;
    state = state.copyWith(
      loopA: a,
      loopB: (a != null && position > a) ? position : null,
    );
  }

  /// Desactiva el bucle y limpia ambas marcas.
  void clearLoop() {
    _loopTrackId = null;
    state = state.copyWith(loopA: null, loopB: null);
  }

  // ---------------------------------------------------------------------------
  // Cola y transporte
  // ---------------------------------------------------------------------------

  Future<void> playTrack(Track track, {List<Track>? queue}) async {
    if (queue != null && queue.isNotEmpty) {
      final int index = queue.indexWhere((Track t) => t.id == track.id);
      await _engine.setQueue(queue, startIndex: index < 0 ? 0 : index);
    } else {
      await _engine.playTrack(track);
    }
    if (track.isPersisted) {
      // Silenciosa: la clave no tiene oyentes. El formato es el mismo que
      // `setInt` ('<id>'), así que `getInt` y los respaldos no cambian.
      unawaited(
        _settings.setString(
          AppConstants.keyLastTrackId,
          '${track.id}',
          notify: false,
        ),
      );
    }
  }

  Future<void> playQueue(List<Track> tracks, {int startIndex = 0}) async {
    if (tracks.isEmpty) return;
    await _engine.setQueue(tracks, startIndex: startIndex);
    final Track started = tracks[startIndex.clamp(0, tracks.length - 1)];
    if (started.isPersisted) {
      unawaited(
        _settings.setString(
          AppConstants.keyLastTrackId,
          '${started.id}',
          notify: false,
        ),
      );
    }
  }

  /// Añade un bloque de pistas al final de la cola sin iniciar reproducción.
  ///
  /// Con la cola vacía `addToQueue` usaría `setQueue` con `autoPlay: true`, así
  /// que se delega directamente en el motor con `autoPlay: false`.
  Future<void> enqueueQueue(List<Track> tracks) async {
    if (tracks.isEmpty) return;
    if (!state.playback.hasQueue) {
      await _engine.setQueue(tracks, autoPlay: false);
      return;
    }
    for (final Track track in tracks) {
      await _engine.addToQueue(track);
    }
  }

  Future<void> addToQueue(Track track) => _engine.addToQueue(track);

  /// Coloca la pista inmediatamente después de la actual, sin interrumpirla.
  Future<void> addAfterCurrent(Track track) => _engine.insertNext(track);

  /// Actualiza la cola y la pista actual tras editar etiquetas.
  Future<void> updateTrackMetadata(
    int id, {
    String? title,
    String? artist,
    String? album,
    String? albumArtist,
    String? genre,
    int? year,
    int? trackNumber,
    int? discNumber,
    String? artworkPath,
  }) async {
    _engine.updateMetadata(
      id,
      title: title,
      artist: artist,
      album: album,
      albumArtist: albumArtist,
      genre: genre,
      year: year,
      trackNumber: trackNumber,
      discNumber: discNumber,
      artworkPath: artworkPath,
    );
    await _saveSession();
  }

  Future<void> removeFromQueue(int index) => _engine.removeAt(index);

  /// Reordena la cola visible (índices del orden activo).
  Future<void> moveInQueue(int from, int to) => _engine.moveInQueue(from, to);

  Future<void> clearQueue() async {
    await _engine.clearQueue();
    // Cola vacía intencional: no debe reaparecer al reiniciar.
    await _session.save(const PlaybackSession());
  }

  Future<void> togglePlay() => _engine.playOrPause();

  Future<void> play() => _engine.play();

  Future<void> pause() async {
    await _engine.pause();
    await _saveSession();
  }

  Future<void> next() => _engine.next();

  Future<void> previous() => _engine.previous();

  Future<void> playAt(int index) => _engine.playIndex(index);

  Future<void> seek(Duration position) async {
    await _engine.seek(position);
    await _saveSession();
  }

  Future<void> seekFraction(double value) => _engine.seekToProgress(value);

  /// Volumen base del usuario (0–100) para gestos relativos.
  ///
  /// No es el volumen efectivo: ReplayGain, el fundido de sueño y el crossfade
  /// se aplican por debajo sin alterar esta preferencia.
  double get volumePercent => _engine.state.baseVolume;

  Future<void> setVolume(double percent) async {
    final double value = percent.clamp(0.0, 100.0);
    await _engine.setVolume(value);
    // Arrastrar el deslizador dispara decenas de eventos por segundo; la
    // escritura en SQLite se agrupa para no castigar el disco. Solo se guarda
    // el volumen base elegido, nunca el efectivo atenuado.
    _pendingVolume = value / 100;
    _volumeSaveTimer?.cancel();
    _volumeSaveTimer = Timer(const Duration(milliseconds: 400), () {
      final double? pending = _pendingVolume;
      _pendingVolume = null;
      // Silenciosa: el volumen se lee bajo demanda y ya está acotado a 0..1.
      if (pending != null) {
        unawaited(
          _settings.setDouble(AppConstants.keyVolume, pending, notify: false),
        );
      }
    });
  }

  /// Actualiza el corazón de favoritos de forma inmediata en la UI.
  ///
  /// El motor refleja el cambio en la cola al instante y la persistencia en
  /// Drift se delega en `LibraryRepository` a través del callback inyectado.
  Future<void> setFavorite(bool value) async {
    final Track? track = state.track;
    if (track == null) return;
    _engine.updateFavorite(track.id, value);
    await _persistFavorite?.call(track.id, value);
  }

  Future<void> setSpeed(double speed) => _engine.setSpeed(speed);

  Future<void> toggleShuffle() => _engine.toggleShuffle();

  Future<void> cycleRepeat() => _engine.cycleRepeat();

  Future<void> setRepeat(RepeatMode mode) => _engine.setRepeat(mode);

  // ---------------------------------------------------------------------------
  // Sesión persistida
  // ---------------------------------------------------------------------------

  /// Marca la playlist que originó la cola actual y la incluye en la sesión.
  void setActivePlaylist(int? id) {
    state = state.copyWith(activePlaylistId: id);
    unawaited(_saveSession());
  }

  /// Restaura la última sesión al arrancar: cola, índice, posición exacta,
  /// reproducción, aleatorio, repetición y playlist activa.
  Future<void> restoreSession() async {
    final PlaybackSession session = _session.current;
    if (session.isEmpty || _resolveTracks == null || !mounted) return;
    final List<Track> tracks = await _resolveTracks(session.paths);
    if (tracks.isEmpty || !mounted) return;

    // La sesión guarda el índice canónico; si alguna ruta intermedia ya no se
    // resolvió, remapeamos por ruta para no reanudar otra canción.
    final String? targetPath =
        session.index >= 0 && session.index < session.paths.length
        ? session.paths[session.index]
        : null;
    final int byPath = targetPath == null
        ? -1
        : tracks.indexWhere((Track track) => track.path == targetPath);
    final int start = byPath >= 0
        ? byPath
        : session.index.clamp(0, tracks.length - 1);
    await _engine.setQueue(
      tracks,
      startIndex: start,
      autoPlay: session.playing,
    );
    await _engine.setShuffle(session.shuffle);
    await _engine.setRepeat(session.repeat);
    if (session.positionMs > 0) {
      await _engine.seek(Duration(milliseconds: session.positionMs));
    }
    if (!mounted) return;
    state = state.copyWith(
      playback: _engine.state,
      activePlaylistId: session.playlistId,
    );
    await _saveSession();
    AppLog.i(
      _tag,
      'Sesión restaurada: ${tracks.length} pistas, índice $start, '
      '${session.positionMs} ms',
    );
  }

  /// Vuelca el estado actual a `settings`.
  Future<void> _saveSession() async {
    final PlaybackSnapshot playback = state.playback;
    // Nunca sobrescribimos una sesión guardada con el estado vacío del arranque.
    if (!playback.hasTrack && state.activePlaylistId == null) return;
    await _session.save(
      PlaybackSession(
        paths: playback.queue
            .map((Track track) => track.path)
            .toList(growable: false),
        // `playback.index` pertenece al orden activo (barajado si shuffle está
        // activo). La sesión se restaura sobre el orden original, así que
        // guardamos la posición canónica de la pista que suena.
        index: playback.currentTrack == null
            ? 0
            : (() {
                final int at = playback.queue.indexWhere(
                  (Track track) => track.id == playback.currentTrack!.id,
                );
                return at < 0 ? 0 : at;
              })(),
        positionMs: playback.position.inMilliseconds,
        playing: playback.playing,
        shuffle: playback.shuffle,
        repeat: playback.repeat,
        playlistId: state.activePlaylistId,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Ajustes de audio
  // ---------------------------------------------------------------------------

  Future<void> setReplayGainEnabled(bool value) =>
      _applyReplayGain(enabled: value, mode: state.replayGainMode);

  /// Cambia entre Track Gain y Album Gain y activa ReplayGain si estaba apagado.
  Future<void> setReplayGainMode(ReplayGainMode mode) =>
      _applyReplayGain(enabled: true, mode: mode);

  Future<void> _applyReplayGain({
    required bool enabled,
    required ReplayGainMode mode,
  }) async {
    // Mismo estado: no se reescribe SQLite ni se reaplica el volumen.
    if (state.replayGainEnabled == enabled && state.replayGainMode == mode) {
      return;
    }
    await _engine.configureReplayGain(enabled: enabled, mode: mode);
    if (_settings.replayGainEnabled != enabled) {
      await _settings.setBool(
        AppConstants.keyReplayGain,
        enabled,
        notify: false,
      );
    }
    if (_settings.replayGainMode != mode) {
      await _settings.setString(
        AppConstants.keyReplayGainMode,
        mode.name,
        notify: false,
      );
    }
    if (mounted) {
      state = state.copyWith(replayGainEnabled: enabled, replayGainMode: mode);
    }
  }

  /// Gapless estricto y crossfade son excluyentes: mpv encadena pistas sin
  /// hueco, mientras que el fundido usa un segundo deck y necesita solapamiento.
  Future<void> setGaplessEnabled(bool value) async {
    if (value && state.crossfadeEnabled) {
      await _writeCrossfade(enabled: false, ms: state.crossfadeMs);
      state = state.copyWith(crossfadeEnabled: false);
    }
    await _settings.setBool(AppConstants.keyGapless, value);
    state = state.copyWith(gaplessEnabled: value);
  }

  /// Crossfade real entre pistas mediante dos decks de libmpv.
  Future<void> setCrossfade({required bool enabled, int? ms}) async {
    final int duration = (ms ?? state.crossfadeMs).clamp(0, 12000);
    if (enabled && state.gaplessEnabled) {
      await _settings.setBool(AppConstants.keyGapless, false);
      state = state.copyWith(gaplessEnabled: false);
    }
    await _writeCrossfade(enabled: enabled, ms: duration);
    state = state.copyWith(crossfadeEnabled: enabled, crossfadeMs: duration);
  }

  Future<void> _writeCrossfade({required bool enabled, required int ms}) async {
    await _settings.setBool(AppConstants.keyCrossfade, enabled);
    await _settings.setInt(AppConstants.keyCrossfadeMs, ms);
    await _engine.configureCrossfade(enabled: enabled, ms: ms);
    AppLog.i(
      _tag,
      'Crossfade ${enabled ? 'activado' : 'desactivado'} ($ms ms)',
    );
  }

  /// Recorta silencios al inicio/final de cada pista vía offsets de mpv.
  Future<void> setSilenceTrim({
    required bool enabled,
    int? startMs,
    int? endMs,
  }) async {
    final int start = (startMs ?? state.silenceTrimStartMs).clamp(0, 60000);
    final int end = (endMs ?? state.silenceTrimEndMs).clamp(0, 60000);
    await _settings.setBool(AppConstants.keySilenceTrim, enabled);
    await _settings.setInt(AppConstants.keySilenceTrimStartMs, start);
    await _settings.setInt(AppConstants.keySilenceTrimEndMs, end);
    state = state.copyWith(
      silenceTrimEnabled: enabled,
      silenceTrimStartMs: start,
      silenceTrimEndMs: end,
    );
    await _engine.configureSilenceTrim(
      enabled: enabled,
      startMs: start,
      endMs: end,
    );
  }

  // ---------------------------------------------------------------------------
  // Temporizador de sueño
  // ---------------------------------------------------------------------------

  /// Preferencias del temporizador: minutos recordados y duración del fundido.
  Future<void> setSleepPreferences({
    required int minutes,
    required int fadeSeconds,
  }) async {
    await _settings.setInt(
      AppConstants.keySleepTimerDefault,
      minutes.clamp(1, 480),
    );
    await _settings.setInt(
      AppConstants.keySleepFadeSeconds,
      fadeSeconds.clamp(1, 30),
    );
  }

  void startSleepTimer(Duration duration, {Duration? fade}) {
    if (duration <= Duration.zero) return;
    _clearSleep();
    final Duration requested =
        fade ?? Duration(seconds: _settings.sleepFadeSeconds);
    _sleepDeadline = DateTime.now().add(duration);
    _sleepFadeDuration = duration < requested ? duration : requested;
    _sleepTrackId = state.playback.currentTrack?.id;
    state = state.copyWith(sleepRemaining: duration, sleepEndsAtTrack: false);
    _sleepTimeout = Timer(duration, () => unawaited(_finishSleep()));
    _sleepTicker = Timer.periodic(
      const Duration(milliseconds: 200),
      (Timer _) => _tickSleep(),
    );
  }

  void sleepAtEndOfTrack() {
    _clearSleep();
    final Duration trackDuration =
        state.playback.currentTrack?.duration ?? Duration.zero;
    final Duration requested = Duration(seconds: _settings.sleepFadeSeconds);
    _sleepFadeDuration = trackDuration < requested ? trackDuration : requested;
    _sleepTrackId = state.playback.currentTrack?.id;
    state = state.copyWith(sleepRemaining: null, sleepEndsAtTrack: true);
    _sleepTicker = Timer.periodic(
      const Duration(milliseconds: 200),
      (Timer _) => _tickSleep(),
    );
  }

  void cancelSleepTimer() => _clearSleep();

  /// Actualiza la cuenta atrás y aplica un fundido lineal en los últimos
  /// segundos. El volumen base del usuario nunca se modifica.
  void _tickSleep() {
    if (_finishingSleep) return;

    final DateTime? deadline = _sleepDeadline;
    if (deadline != null) {
      final Duration remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        unawaited(_finishSleep());
        return;
      }
      if (mounted) state = state.copyWith(sleepRemaining: remaining);
      _applySleepFade(remaining);
      return;
    }

    if (!state.sleepEndsAtTrack) return;
    final Track? track = state.playback.currentTrack;
    if (track == null) return;
    _sleepTrackId = track.id;
    final Duration remaining = track.duration - state.playback.position;
    if (remaining <= Duration.zero) {
      unawaited(_finishSleep());
      return;
    }
    _applySleepFade(remaining);
  }

  void _applySleepFade(Duration remaining) {
    if (_sleepFadeDuration <= Duration.zero) return;
    if (remaining > _sleepFadeDuration) {
      unawaited(_engine.setFadeFactor(1));
      return;
    }
    final double factor =
        remaining.inMilliseconds / _sleepFadeDuration.inMilliseconds;
    unawaited(_engine.setFadeFactor(factor.clamp(0.0, 1.0).toDouble()));
  }

  /// Pausa y devuelve el volumen a su valor original exacto.
  Future<void> _finishSleep() async {
    if (_finishingSleep) return;
    _finishingSleep = true;
    try {
      await _engine.setFadeFactor(1);
      if (_engine.state.playing) await _engine.pause();
      await _saveSession();
    } catch (error, stack) {
      AppLog.w(_tag, 'No se pudo detener la reproducción', error, stack);
    } finally {
      _finishingSleep = false;
      _clearSleep();
    }
  }

  void _clearSleep() {
    _sleepTicker?.cancel();
    _sleepTicker = null;
    _sleepTimeout?.cancel();
    _sleepTimeout = null;
    _sleepDeadline = null;
    _sleepFadeDuration = Duration.zero;
    _sleepTrackId = null;
    unawaited(_engine.setFadeFactor(1));
    if (mounted) {
      state = state.copyWith(sleepRemaining: null, sleepEndsAtTrack: false);
    }
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _positionSub?.cancel();
    _sessionTimer?.cancel();
    _sleepTicker?.cancel();
    _sleepTimeout?.cancel();
    _noticeTimer?.cancel();
    unawaited(_engine.setFadeFactor(1));
    _volumeSaveTimer?.cancel();
    final double? pending = _pendingVolume;
    if (pending != null) {
      unawaited(
        _settings.setDouble(AppConstants.keyVolume, pending, notify: false),
      );
    }
    unawaited(_saveSession());
    _session.unregisterFlush();
    super.dispose();
  }
}
