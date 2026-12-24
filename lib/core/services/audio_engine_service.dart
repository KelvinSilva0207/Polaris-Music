import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' hide Track;

import '../debug/memory_probe.dart';
import '../models/playback_state.dart';
import '../models/track.dart';
import '../models/track_technical_info.dart';
import '../utils/audio_filter_message.dart';
import '../utils/logger.dart';
import '../utils/media_uri.dart';
import '../utils/replay_gain.dart';
import 'audio_output_engine.dart';

/// Renueva el acceso a archivos locales (permisos en Android) antes de dar por
/// perdida una pista. Lo inyecta el DI porque el motor no conoce permisos.
typedef LocalAccessRefresher = Future<bool> Function();

/// Pide una URL nueva para una pista online cuyos enlaces han caducado.
///
/// Lo inyecta el DI porque el motor no conoce el catálogo online. Devuelve
/// `null` cuando la pista ya no se puede resolver; la cola sigue con su orden.
typedef StreamRefresher = Future<Track?> Function(Track track);

/// Escritura/lectura de la propiedad `af` de mpv.
///
/// Producción usa el [PlatformPlayer] nativo. Inyectar una implementación en
/// memoria permite probar la degradación del DSP sin abrir un archivo ni
/// recrear reproductores.
abstract class AudioFilterSink {
  Future<void> write(String filter);

  Future<String> read();
}

class _MpvAudioFilterSink implements AudioFilterSink {
  const _MpvAudioFilterSink(this._player);

  final NativePlayer _player;

  @override
  Future<void> write(String filter) => _player.setProperty('af', filter);

  @override
  Future<String> read() async => (await _player.getProperty('af')).toString();
}

/// Tipo de fallo de reproducción reconocido por el motor.
///
/// La taxonomía separa los fallos que pertenecen a la pista (apertura o
/// decodificación) de los que pertenecen al entorno (salida de audio, memoria).
/// Un error [unknown] nunca se presenta como archivo inválido.
enum PlaybackErrorKind {
  /// El archivo o la URL no se pudo abrir (inexistente, sin permisos).
  open,

  /// Fallo de red o HTTP de una fuente remota.
  stream,

  /// El contenedor o el códec no se puede decodificar.
  decode,

  /// Salida de audio, memoria u otro recurso del sistema.
  infrastructure,

  /// Sin firma conocida; no debe retenerse como pista inválida.
  unknown,
}

/// Motor de reproducción basado en media_kit (libmpv).
///
/// Es el único punto que conoce media_kit. La UI consume [states] y el resto de
/// servicios (sesión de medios, estadísticas, letras) escuchan el mismo stream.
///
/// Decisiones de Fase 1:
/// - Gapless real: delegado a la lista de reproducción de mpv.
/// - Repetición y aleatorio: delegados a mpv (`PlaylistMode` / `shuffle`).
/// - ReplayGain: se aplica sobre el volumen efectivo (no altera el volumen
///   elegido por el usuario).
/// - Crossfade real: dos decks mpv. El principal sigue alimentando [states] y
///   el handler protegido `_onPlaylistChanged`; el entrante se mantiene fuera de
///   la UI hasta el relevo.
/// - Recorte de silencios: offsets `start`/`end` de `Media` (mpv), sin tocar la
///   cadena `af` del ecualizador.
class AudioEngineService implements AudioOutputEngine {
  /// Caché demuxer por deck. 8 MB son suficientes para archivos locales y
  /// streaming normal, y se pagan DOS veces cuando hay crossfade: reducirlo
  /// de 16 MB recorta 16 MB de memoria nativa en cada fundido.
  static const int _demuxerBufferSize = 8 * 1024 * 1024;

  static Player _createPlayer() {
    return Player(
      configuration: const PlayerConfiguration(bufferSize: _demuxerBufferSize),
    );
  }

  /// Un archivo local debe existir y poder leerse; las pistas online no se tocan.
  static bool _isPlayable(Track track) => _isReadableLocalFile(track);

  /// Clasificación de un error emitido por libmpv.
  ///
  /// El motor usa esta taxonomía para decidir si el fallo pertenece a la pista
  /// (apertura o decodificación) o al entorno (salida de audio, memoria). Un
  /// error sin firma conocida se deja como [PlaybackErrorKind.unknown]: nunca se
  /// presenta como archivo inválido ni dispara reintentos.
  static PlaybackErrorKind classifyPlaybackError(Object message) {
    final String lower = message.toString().toLowerCase();

    // Recursos del sistema: no son culpa del archivo y no deben retenerlo.
    if (_infrastructureErrorSignatures.any(lower.contains)) {
      return PlaybackErrorKind.infrastructure;
    }
    // Contenedor/códec ilegible, truncado o sin stream de audio.
    if (_decodeErrorSignatures.any(lower.contains)) {
      return PlaybackErrorKind.decode;
    }
    // Archivo inexistente, sin permisos o que mpv no pudo abrir. Se comprueba
    // antes que las firmas de red para que una ruta local con palabras como
    // "proxy" o "socket" no se confunda con un fallo remoto.
    if (_openErrorSignatures.any(lower.contains)) {
      return PlaybackErrorKind.open;
    }
    // Red/HTTP de una fuente remota. Aquí solo llegan fallos sin una frase de
    // apertura clara (por ejemplo, "HTTP error 404" o "Connection refused").
    if (_streamErrorSignatures.any(lower.contains) ||
        _httpStatusPattern.hasMatch(lower)) {
      return PlaybackErrorKind.stream;
    }
    return PlaybackErrorKind.unknown;
  }

  static const List<String> _infrastructureErrorSignatures = <String>[
    'audio output',
    'audio device',
    'audio driver',
    'no such device',
    'device busy',
    'ao:',
    'wasapi',
    'alsa',
    'pulseaudio',
    'pipewire',
    'coreaudio',
    'out of memory',
    'not enough memory',
    'memory allocation',
    'failed to allocate',
    'failed to create thread',
    'too many open files',
    'resource temporarily unavailable',
  ];

  static const List<String> _decodeErrorSignatures = <String>[
    'failed to decode',
    'decode error',
    'decoding error',
    'error decoding',
    'error while decoding',
    'could not decode',
    'cannot decode',
    'can not decode',
    'decoder error',
    'decoder failed',
    'failed to initialize audio decoder',
    'failed to initialize decoder',
    'could not open codec',
    'cannot open codec',
    'can not open codec',
    'failed to open codec',
    'unknown codec',
    'unsupported codec',
    'codec not supported',
    'no decoder',
    'could not find codec',
    'failed to recognize file format',
    'unrecognized file format',
    'unknown file format',
    'unsupported format',
    'invalid data found',
    'moov atom not found',
    'corrupt',
    'truncated',
    'malformed',
    'invalid packet',
    'invalid sample',
    'failed to read frame',
    'no audio stream',
    'does not contain any stream',
    'no audio data',
  ];

  static const List<String> _streamErrorSignatures = <String>[
    'googlevideo',
    'https://',
    'http://',
    'http error',
    'http status',
    'status code',
    '403 forbidden',
    '404 not found',
    '410 gone',
    '429 too many requests',
    '500 internal server error',
    '502 bad gateway',
    '503 service unavailable',
    '504 gateway timeout',
    'connection refused',
    'connection reset',
    'connection aborted',
    'network is unreachable',
    'network error',
    'network unreachable',
    'timed out',
    'timeout',
    'certificate',
    'tls',
    'ssl',
    'socket',
    'dns',
    'proxy',
    'stream error',
  ];

  static const List<String> _openErrorSignatures = <String>[
    'failed to open',
    'cannot open',
    'can not open',
    'could not open',
    'error opening',
    'failed to load',
    'no such file',
    'file not found',
    'does not exist',
    'permission denied',
    'access denied',
    'operation not permitted',
    'is a directory',
    'not readable',
    'failed to read',
  ];

  /// Códigos HTTP que mpv suele incluir al fallar una URL remota. Se exige un
  /// contexto HTTP/status para no confundir números dentro de una ruta local
  /// (por ejemplo, `Track 404.mp3`) con una respuesta del servidor.
  static final RegExp _httpStatusPattern = RegExp(
    r'(?:http|https|status|status code|code|response|server)'
    r'[^0-9]{0,20}\b[45]\d\d\b',
  );

  /// Convierte un error de libmpv en un mensaje breve y sin URLs.
  ///
  /// mpv incluye la URL completa de googlevideo en `Failed to open ...`; eso no
  /// aporta nada al usuario y delata parámetros firmados con validez corta. El
  /// detalle crudo sigue escribiéndose en el log.
  static String sanitizePlaybackError(
    Object message, {
    String? sourceLabel,
    bool exhausted = false,
  }) {
    final String raw = message.toString().trim();
    final String source = sourceLabel ?? 'este servicio';
    final PlaybackErrorKind kind = classifyPlaybackError(raw);
    if (kind == PlaybackErrorKind.open || kind == PlaybackErrorKind.stream) {
      return exhausted
          ? 'No se pudo abrir el audio de $source. No hay más fuentes '
                'disponibles.'
          : 'No se pudo abrir el audio de $source. Reintentando…';
    }
    if (kind == PlaybackErrorKind.decode) {
      return 'No se pudo reproducir esta pista: el audio está dañado o usa '
          'un formato no compatible.';
    }
    if (kind == PlaybackErrorKind.infrastructure) {
      return 'No se pudo iniciar la salida de audio. Revisa el dispositivo '
          'de sonido e inténtalo de nuevo.';
    }
    // Si el mensaje trae una URL entremezclada, la quitamos antes de truncar.
    final String cleaned = raw
        .replaceAll(RegExp(r'https?://[^\s)\]]+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) {
      return 'No se pudo reproducir esta pista. Inténtalo de nuevo.';
    }
    const int max = 140;
    return cleaned.length <= max
        ? cleaned
        : '${cleaned.substring(0, max - 1)}…';
  }

  /// mpv precarga el `.lrc` hermano como subtítulo externo (`sub-auto=exact`).
  ///
  /// Ese sidecar no es audio: el lector de letras de la app lo abre por su
  /// cuenta con `dart:io` y ya tiene su propio fallback (local → LRCLIB). Un
  /// fallo del sidecar en mpv solo debe quedar en el log, nunca en la UI.
  @visibleForTesting
  static bool isExternalSidecarFailure(String message) {
    final String lower = message.toLowerCase();
    return lower.contains('can not open external file') ||
        lower.contains('cannot open external file');
  }

  /// Aviso de archivo local ilegible, sin exponer la ruta completa.
  static String localFileMessage(Track track) =>
      'No se encontró o no se puede leer “${track.title}”. '
      'Revisa los permisos de audio o vuelve a escanear la biblioteca.';

  /// Comprueba que el archivo exista y se pueda consultar (no solo `exists`).
  ///
  /// `existsSync` puede devolver `true` con permisos revocados tras reiniciar
  /// Android; `lengthSync` fuerza una llamada real al sistema de archivos.
  static bool _isReadableLocalFile(Track track) {
    if (track.isOnline) return true;
    if (track.path.isEmpty) return false;
    try {
      return File(track.path).lengthSync() >= 0;
    } catch (_) {
      return false;
    }
  }

  static String _streamKey(Track track) =>
      track.externalId ?? 'track:${track.id}';

  /// Prueba la siguiente URL alternativa de una pista online tras un fallo.
  ///
  /// Cada alternativa lleva sus propias cabeceras (User-Agent incluido), así
  /// que se sustituye la pista en los espejos de la cola y se reabre la playlist
  /// en la misma posición. Si ya no quedan alternativas (o todas dieron `403`
  /// por expiración) se pide una URL nueva al catálogo antes de declarar el
  /// fallo. Devuelve `true` cuando ha lanzado un reintento; el mensaje
  /// "Reintentando…" se limpia en cuanto mpv abre el nuevo media.
  Future<bool> _tryNextStreamAlternative(Track failed) async {
    if (_disposed) return false;
    final String key = _streamKey(failed);
    // Un mismo error pueden emitirlo varios listeners de mpv; solo actuamos
    // una vez por ronda para no quemar todas las alternativas de golpe.
    if (!_retryingStreams.add(key)) return false;
    try {
      final int attempt = _streamAttempts[key] ?? 0;
      final bool hasAlternative = attempt < failed.streamAlternatives.length;
      Track? replacement;
      String detail = 'URL disponible';

      if (hasAlternative) {
        final StreamAlternative alternative =
            failed.streamAlternatives[attempt];
        replacement = failed.copyWith(
          path: alternative.url,
          httpHeaders: alternative.httpHeaders,
        );
        _streamAttempts[key] = attempt + 1;
        detail = alternative.label.isEmpty
            ? 'alternativa ${attempt + 1}'
            : alternative.label;
      } else if (refreshStream != null && _refreshedStreams.add(key)) {
        // Todas las URLs conocidas expiraron: pedimos una resolución fresca.
        try {
          replacement = await refreshStream!(failed);
        } on Object catch (error, stack) {
          AppLog.w(
            _tag,
            'No se pudo refrescar “${failed.title}”',
            error,
            stack,
          );
        }
        detail = 'URL fresca';
      }

      if (replacement == null || _disposed) return false;
      final Duration resume = _state.position;
      if (!hasAlternative) {
        // La resolución nueva trae sus propias alternativas: se prueban desde
        // el principio si vuelve a fallar.
        _streamAttempts[key] = 0;
      }

      List<Track> replaceIn(List<Track> source) {
        final int at = source.indexWhere((Track item) => item.id == failed.id);
        if (at < 0) return source;
        return List<Track>.unmodifiable(<Track>[
          ...source.sublist(0, at),
          replacement!,
          ...source.sublist(at + 1),
        ]);
      }

      final String retryMessage = sanitizePlaybackError(
        'Failed to open ${replacement.path}',
        sourceLabel: failed.sourceLabel,
      );
      _state = _state.copyWith(
        queue: replaceIn(_state.queue),
        shuffledQueue: replaceIn(_state.shuffledQueue),
        currentTrack: replacement,
        buffering: true,
        playing: true,
        error: retryMessage,
      );
      _emit(_state);
      AppLog.w(_tag, 'Reintentando “${failed.title}” con $detail');
      await _open(autoPlay: true);
      if (!hasAlternative && resume > Duration.zero && !_disposed) {
        // Un refresco es la misma pista: el usuario no debe perder su sitio.
        await _player.seek(resume);
      }
      if (!_disposed && identical(_state.error, retryMessage)) {
        _emit(_state.copyWith(error: null, buffering: false));
      }
      return true;
    } finally {
      _retryingStreams.remove(key);
    }
  }

  /// Busca el índice reproducible más cercano a [from] en la dirección pedida.
  ///
  /// Con [wrap] recorre la cola completa (repetir todo, abrir una sesión); sin
  /// él se detiene en los extremos, igual que la playlist nativa de mpv.
  static int _nextPlayableIndex(
    List<Track> order,
    int from, {
    bool forward = true,
    bool wrap = true,
    int? excludeId,
  }) {
    final int length = order.length;
    if (length == 0) return -1;
    final int limit = wrap ? length : (forward ? length - from : from + 1);
    for (int i = 0; i < limit; i++) {
      final int raw = forward ? from + i : from - i;
      final Track candidate = order[raw % length];
      if (candidate.id == excludeId) continue;
      if (_isPlayable(candidate)) return raw % length;
    }
    return -1;
  }

  AudioEngineService({
    Player? player,
    Player Function()? createPlayer,
    this.isBackgrounded,
    this.refreshLocalAccess,
    this.refreshStream,
    this.filterSink,
    this.deckFilterSink,
  }) : _player = player ?? _createPlayer(),
       _createDeck = createPlayer ?? _createPlayer;

  static const String _tag = 'AudioEngine';

  /// Lo inyecta el DI para saber si la UI está en segundo plano. Nunca se usa
  /// para pausar la reproducción: solo reduce la frecuencia de eventos de UI.
  final bool Function()? isBackgrounded;

  /// Renueva permisos/URI de archivos locales tras un reinicio de la app.
  final LocalAccessRefresher? refreshLocalAccess;

  /// Resuelve de nuevo una pista online cuando todas sus URLs han expirado.
  final StreamRefresher? refreshStream;

  /// Inyectado solo en pruebas; en producción se usa el deck nativo.
  final AudioFilterSink? filterSink;

  /// Resuelve el sumidero `af` de cualquier deck (principal o entrante).
  ///
  /// En producción es `null` y se usa `NativePlayer.setProperty('af', ...)`.
  /// En pruebas permite observar y sincronizar ambos decks sin abrir libmpv.
  final AudioFilterSink Function(Player deck)? deckFilterSink;

  /// Fábrica del deck secundario del crossfade. En producción crea un `Player`
  /// nativo; las pruebas inyectan decks controlables sin abrir libmpv.
  final Player Function() _createDeck;

  /// Deck principal. No es `final` porque al terminar un crossfade se intercambia
  /// con el deck entrante; el handler `_onPlaylistChanged` no se modifica.
  Player _player;

  /// Última salida pedida por el selector. Se replica en el deck entrante del
  /// crossfade para que el relevo no cambie de dispositivo a mitad de canción.
  AudioDevice _selectedAudioDevice = AudioDevice.auto();

  /// Segundo deck (mpv), solo durante un crossfade. Se dispone al terminar:
  /// conservarlo caliente deja vivo un contexto mpv con su caché de demuxer
  /// y una copia de la playlist, lo que disparaba la RAM cientos de MB.
  Player? _fadePlayer;
  Timer? _crossfadeTimer;
  StreamSubscription<Duration>? _crossfadePositionSub;

  /// Errores del deck entrante. Solo vive durante la transición: se cancela al
  /// relevar o al abortar para no duplicar el handler del deck principal.
  StreamSubscription<String>? _crossfadeErrorSub;

  /// Pista que ya falló al prepararse como deck entrante. Evita que el último
  /// tramo de la pista actual reintente el fundido una y otra vez; se limpia al
  /// cambiar de pista o cuando el usuario elige explícitamente otra.
  String? _crossfadeFailedKey;

  bool _crossfading = false;
  bool _disposed = false;
  bool _awaitingShuffleEvent = false;
  int _crossfadeMs = 0;
  double _crossfadeGain = 1;

  /// Generación del crossfade. Cada inicio y cada cancelación la incrementan:
  /// un callback o un `await` de una transición antigua queda invalidado y no
  /// puede promover el deck entrante ni reanudar la reproducción.
  int _crossfadeEpoch = 0;

  /// Offsets de recorte de silencio aplicados a cada `Media` (0 = desactivado).
  Duration _trimStart = Duration.zero;
  Duration _trimEnd = Duration.zero;

  /// Generación de la reapertura por Silence Trim. Cada cambio invalida la
  /// restauración de posiciones de configuraciones anteriores.
  int _trimConfigEpoch = 0;

  /// Última posición lógica pedida por el usuario y su generación. Si un seek
  /// llega mientras la reapertura por recorte está en curso, se restaura esa
  /// intención nueva en lugar de la posición capturada al empezar.
  int _seekEpoch = 0;
  Duration? _lastRequestedSeek;

  /// Generación del transporte (play/pause/stop). Permite respetar una pausa o
  /// reanudación pulsada durante la reapertura.
  int _transportEpoch = 0;

  final StreamController<PlaybackSnapshot> _states =
      StreamController<PlaybackSnapshot>.broadcast();
  final List<StreamSubscription<dynamic>> _subscriptions =
      <StreamSubscription<dynamic>>[];

  PlaybackSnapshot _state = const PlaybackSnapshot(volume: 50, baseVolume: 50);
  double _baseVolume = 0.5;

  /// Multiplicador temporal aplicado por el temporizador de sueño.
  ///
  /// No altera [_baseVolume]: al cancelar el temporizador el volumen del usuario
  /// se recupera exactamente como estaba.
  double _fadeFactor = 1;

  /// Tono relativo vigente (mpv `pitch`). No forma parte de [PlaybackSnapshot],
  /// así que se replica explícitamente en el deck entrante del crossfade.
  double _pitch = 1;
  bool _replayGainEnabled = true;
  ReplayGainMode _replayGainMode = ReplayGainMode.track;

  /// Pista y avance del crossfade vigente para aplicar ReplayGain al deck
  /// entrante con sus propias etiquetas.
  Track? _crossfadeTrack;
  double _crossfadeProgress = 0;
  int _openEpoch = 0;
  bool _initialized = false;

  /// Intentos ya probados con las URLs alternativas de cada pista online.
  /// La clave es el `externalId` (o el id efímero) para no confundir dos
  /// pistas con el mismo título.
  final Map<String, int> _streamAttempts = <String, int>{};
  final Set<String> _retryingStreams = <String>{};

  /// Claves a las que ya se pidió una URL fresca. Evita bucles de reintento
  /// cuando el servicio de streams sigue devolviendo enlaces caducados.
  final Set<String> _refreshedStreams = <String>{};

  /// Plan de filtros ordenado de más completo a más seguro. mpv no informa al
  /// asignar `af`, así que un fallo al abrir la pista siguiente hace retroceder
  /// un paso en vez de llenar la UI de avisos rojos.
  List<String> _audioFilterPlan = const <String>[''];
  int _audioFilterStep = 0;
  String _appliedAudioFilter = '';
  DateTime? _lastFilterFailure;
  static const Duration _filterFailureDebounce = Duration(milliseconds: 900);

  /// mpv acepta `af` aunque no pueda reconstruir el grafo en la pista abierta;
  /// la lectura de la propiedad no distingue ese caso. Al cambiar de pista
  /// reenviamos la cadena intentada para que la configuración no quede muerta.
  bool _audioFilterNeedsReapply = false;

  /// Dice si la cadena que suena es un fallback (o bypass) del plan pedido.
  /// La UI lo usa para no anunciar un DSP activo que no está sonando.
  final ValueNotifier<bool> _audioFilterDegraded = ValueNotifier<bool>(false);

  /// Estado del DSP para la capa de presentación.
  ValueListenable<bool> get audioFilterDegraded => _audioFilterDegraded;

  /// Control de accesos locales: se pide una sola vez por ronda para no
  /// encadenar diálogos de permisos al restaurar una cola larga.
  DateTime? _lastAccessRefresh;
  bool _accessRefreshInFlight = false;
  bool _handlingLocalFailure = false;

  /// Pista local que ha fallado y se mantiene en pantalla hasta que el usuario
  /// elija explícitamente otra. Así ni mpv ni un evento duplicado pueden
  /// encadenar saltos sobre una pista que no se puede abrir.
  String? _heldLocalKey;
  Timer? _errorClearTimer;

  /// mpv puede publicar `buffering=true` y nunca el `false` si el archivo
  /// termina fallando en silencio. Sin este guardia el botón principal queda
  /// permanentemente en spinner aunque ya no haya nada cargando.
  Timer? _bufferingTimer;
  static const Duration _bufferingTimeout = Duration(seconds: 12);

  DateTime _lastPositionEmit = DateTime.fromMillisecondsSinceEpoch(0);
  Duration? _pendingPosition;
  Timer? _positionTrailingTimer;

  /// Posición sin filtrar, reenlazada al deck activo en cada `_bindPlayer()`.
  /// Así los consumidores (controlador, A-B, letras) nunca quedan suscritos
  /// al reproductor que se descartó durante un crossfade.
  final StreamController<Duration> _positionEvents =
      StreamController<Duration>.broadcast();

  PlaybackSnapshot get state => _state;
  Stream<PlaybackSnapshot> get states => _states.stream;
  Stream<Duration> get positionStream => _positionEvents.stream;
  Stream<bool> get playingStream => _player.stream.playing;
  Stream<String> get errorStream => _player.stream.error;

  /// Acceso de bajo nivel para DSP/ecualizador.
  Player get player => _player;

  @override
  List<AudioDevice> get availableAudioDevices => _player.state.audioDevices;

  @override
  Stream<List<AudioDevice>> get availableAudioDevicesChanged =>
      _player.stream.audioDevices;

  @override
  AudioDevice get currentAudioDevice => _player.state.audioDevice;

  @override
  Stream<AudioDevice> get currentAudioDeviceChanged =>
      _player.stream.audioDevice;

  @override
  bool get audioOutputSelectionAvailable => _player.platform is NativePlayer;

  /// Cambia el `audio-device` de mpv sin reabrir la playlist.
  ///
  /// A diferencia de `open(Playlist(...))`, esto conserva la cola, el índice y
  /// la posición: el mismo proceso mpv sigue reproduciendo, solo mueve el
  /// sink. Si hay un crossfade en curso, el deck entrante recibe la misma
  /// salida para que el fundido no se corte a mitad.
  @override
  Future<void> setAudioDevice(AudioDevice device) async {
    if (_disposed) return;
    await _player.setAudioDevice(device);
    _selectedAudioDevice = device;
    final Player? fade = _fadePlayer;
    if (fade != null && !identical(fade, _player)) {
      try {
        await fade.setAudioDevice(device);
      } catch (error, stack) {
        AppLog.w(
          _tag,
          'No se pudo fijar la salida en el deck secundario',
          error,
          stack,
        );
      }
    }
  }

  /// `true` cuando el deck entrante no confirmó el último `af` durante el
  /// fundido (fallo al escribir). Se reaplica al relevar el deck.
  bool _fadeFilterDirty = false;

  /// `true` cuando libmpv está disponible y acepta filtros de audio.
  ///
  /// En Windows y Android `media_kit` usa [NativePlayer]; en web no hay DSP.
  bool get dspAvailable => _player.platform is NativePlayer;

  /// Aplica la cadena de filtros de audio (`af`) o la limpia con `''`.
  ///
  /// La cadena la construye `EqualizerDsp`; aquí solo se habla con libmpv.
  /// Si mpv rechaza una cadena (por ejemplo, un filtro no disponible en su
  /// build de FFmpeg), se restaura la última cadena válida para no interrumpir
  /// la reproducción.
  Future<void> setAudioFilter(
    String filter, {
    List<String> fallbacks = const <String>[],
  }) async {
    final List<String> plan = <String>[
      filter,
      ...fallbacks.where((String value) => value != filter),
    ];
    _audioFilterPlan = List<String>.unmodifiable(plan);
    _audioFilterStep = 0;
    _lastFilterFailure = null;
    _fadeFilterDirty = false;
    _audioFilterDegraded.value = false;
    // Modo puro llega como cadena vacía: no hay nada que reintentar. Si el
    // reproductor aún no está listo, la cadena se aplica en initialize/open.
    // `force` evita que una configuración idéntica a la anterior se descarte
    // después de un fallo silencioso de mpv.
    await _applyAudioFilterStep(force: true);
  }

  bool get _canApplyAudioFilter =>
      _initialized && !_disposed && _filterSinkFor(_player) != null;

  /// Resuelve el sumidero `af` de un deck concreto.
  ///
  /// Orden: doble inyectado para cualquier deck, doble del deck principal y,
  /// por último, la propiedad `af` de un `NativePlayer` real. Devuelve `null`
  /// si el deck no puede recibir filtros.
  AudioFilterSink? _filterSinkFor(Player deck) {
    final AudioFilterSink Function(Player deck)? custom = deckFilterSink;
    if (custom != null) return custom(deck);
    if (identical(deck, _player) && filterSink != null) return filterSink;
    final PlatformPlayer? platform = deck.platform;
    return platform is NativePlayer ? _MpvAudioFilterSink(platform) : null;
  }

  AudioFilterSink _sink() {
    final AudioFilterSink? sink = _filterSinkFor(_player);
    if (sink != null) return sink;
    return _MpvAudioFilterSink(_player.platform as NativePlayer);
  }

  Future<void> _applyAudioFilterStep({bool force = false}) async {
    if (!_canApplyAudioFilter || _audioFilterPlan.isEmpty) return;
    final int step = _audioFilterStep.clamp(0, _audioFilterPlan.length - 1);
    await _writeAudioFilter(_audioFilterPlan[step], force: force);
  }

  /// Escribe `af` en libmpv sin convertir un rechazo del DSP en error de pista.
  Future<void> _writeAudioFilter(String filter, {bool force = false}) async {
    if (_disposed || !_canApplyAudioFilter) return;
    final AudioFilterSink sink = _sink();
    final String previous = _appliedAudioFilter;
    // Antes un simple `filter == previous` impedía reintentar la misma cadena
    // tras un fallo silencioso de reinit. Solo se omite si nunca hubo fallo.
    if (!force && filter == previous && !_audioFilterNeedsReapply) return;

    try {
      await sink.write(filter);

      String? applied;
      try {
        applied = await sink.read();
      } catch (_) {
        // Algunas versiones de mpv no exponen la lectura antes del primer
        // archivo; en ese caso confiamos en setProperty.
        applied = null;
      }
      if (applied != null && !_filterWasApplied(filter, applied)) {
        await _restoreFilter(sink, previous);
        AppLog.w(_tag, 'libmpv rechazó la cadena DSP; se restauró la anterior');
        await _advanceFilterFallback();
        return;
      }

      _appliedAudioFilter = filter;
      _audioFilterNeedsReapply = filter.isNotEmpty;
      _audioFilterDegraded.value = _audioFilterPlan.first != filter;
      // El deck entrante debe llevar la misma cadena (incluida la cadena
      // vacía) cuando el relevo ocurra mientras el usuario ajusta el EQ.
      // Escribir también `''` evita que un filtro antiguo quede vivo en el
      // deck entrante si el EQ se desactiva a mitad del fundido.
      // `_crossfadeTrack` se limpia en el relevo atómico: a partir de ahí
      // `_fadePlayer` es el deck saliente y no debe recibir filtros nuevos.
      if (_crossfading && _crossfadeTrack != null) {
        final Player? fade = _fadePlayer;
        if (fade != null && !identical(fade, _player)) {
          final AudioFilterSink? fadeSink = _filterSinkFor(fade);
          if (fadeSink != null) {
            try {
              await fadeSink.write(filter);
              _fadeFilterDirty = false;
            } catch (_) {
              // Si falla, se reaplica en el relevo o al abrir la siguiente
              // pista; el deck principal no se interrumpe.
              _fadeFilterDirty = true;
            }
          }
        }
      }
      // Esta línea se escribe en cada cambio de filtro: usar el registro sin
      // disco evita un `writeAsStringSync(flush: true)` en el hilo de UI justo
      // cuando libmpv está reconstruyendo el grafo de audio.
      AppLog.iFast(_tag, filter.isEmpty ? 'DSP desactivado' : 'DSP: $filter');
    } catch (error, stack) {
      await _restoreFilter(sink, previous);
      AppLog.w(_tag, 'No se pudo aplicar el filtro de audio', error, stack);
      await _advanceFilterFallback();
    }
  }

  Future<void> _restoreFilter(AudioFilterSink sink, String filter) async {
    try {
      await sink.write(filter);
    } catch (_) {
      // Nada más que hacer: el reproductor sigue con su cadena anterior.
    }
    _appliedAudioFilter = filter;
  }

  /// Retrocede al siguiente candidato y lo escribe aunque sea igual al actual.
  Future<void> _advanceFilterFallback() async {
    if (_audioFilterStep < _audioFilterPlan.length - 1) {
      _audioFilterStep++;
    }
    _audioFilterDegraded.value =
        _audioFilterPlan.first != _audioFilterPlan[_audioFilterStep];
    await _applyAudioFilterStep(force: true);
  }

  /// mpv avisa del fallo al intentar inicializar el filtro en la pista abierta.
  /// Retrocedemos un paso del plan y, sobre todo, no publicamos el mensaje en
  /// el stream de errores de reproducción: el audio sigue sonando.
  Future<void> _handleAudioFilterFailure(String message) async {
    final DateTime now = DateTime.now();
    if (_lastFilterFailure != null &&
        now.difference(_lastFilterFailure!) < _filterFailureDebounce) {
      return;
    }
    _lastFilterFailure = now;
    AppLog.w(_tag, 'DSP rechazado por libmpv; degradando cadena', message);
    await _advanceFilterFallback();
  }

  /// Vuelve a intentar el plan completo al abrir la pista siguiente.
  ///
  /// `setProperty('af')` puede aceptar una cadena que mpv no logra inicializar
  /// hasta el próximo archivo. Reenviarla aquí (sin `open`, `pause` ni `stop`)
  /// permite recuperar el DSP en esa pista en vez de dejarlo degradado.
  @visibleForTesting
  Future<void> reassertAudioFilter() => _reassertAudioFilterOnTrackChange();

  Future<void> _reassertAudioFilterOnTrackChange() async {
    if (!_canApplyAudioFilter || _audioFilterPlan.isEmpty) return;
    if (!_audioFilterNeedsReapply && _audioFilterStep == 0) return;
    _audioFilterStep = 0;
    _audioFilterNeedsReapply = false;
    // Una degradación reciente no debe silenciar el reintento de esta pista.
    _lastFilterFailure = null;
    await _applyAudioFilterStep(force: true);
  }

  /// Emite un error con caducidad para que el banner no quede colgado.
  void _emitError(String message, {bool? playing}) {
    _emit(
      _state.copyWith(
        playing: playing ?? _state.playing,
        buffering: false,
        completed: false,
        error: message,
      ),
    );
    _scheduleErrorClear(message);
  }

  void _scheduleErrorClear(String message) {
    _errorClearTimer?.cancel();
    _errorClearTimer = Timer(const Duration(seconds: 5), () {
      if (!_disposed && _state.error == message) {
        _emit(_state.copyWith(error: null));
      }
    });
  }

  /// Pide permisos/renueva el acceso local una sola vez por ronda.
  Future<bool> _refreshLocalAccess() async {
    final LocalAccessRefresher? refresher = refreshLocalAccess;
    if (refresher == null) return false;
    if (_accessRefreshInFlight) return false;
    final DateTime now = DateTime.now();
    if (_lastAccessRefresh != null &&
        now.difference(_lastAccessRefresh!) < const Duration(seconds: 30)) {
      return false;
    }
    _lastAccessRefresh = now;
    _accessRefreshInFlight = true;
    try {
      return await refresher();
    } catch (error, stack) {
      AppLog.w(_tag, 'No se pudo renovar el acceso local', error, stack);
      return false;
    } finally {
      _accessRefreshInFlight = false;
    }
  }

  /// Comprueba la cola completa y renueva permisos antes de declararla muerta.
  ///
  /// Tras cerrar la app, Android puede revocar el acceso a las rutas guardadas;
  /// el fallo no debe marcar todas las pistas como inexistentes sin intentar
  /// recuperarlas primero.
  Future<bool> _ensureQueueAccessible(List<Track> order) async {
    if (!order.any((Track track) => !_isPlayable(track))) return true;
    final bool refreshed = await _refreshLocalAccess();
    if (!refreshed) return false;
    return order.any(_isPlayable);
  }

  /// mpv avisó de que no puede abrir un archivo local.
  ///
  /// Renueva permisos una sola vez y reintenta cuando el fallo es de apertura.
  /// Un contenedor corrupto o un códec no soportado no mejora reabriendo: en ese
  /// caso se retiene la pista directamente para no encadenar reintentos. Si el
  /// archivo sigue ilegible se detiene en esa pista con un único aviso claro: ni
  /// el motor ni mpv deben encadenar saltos. La cola, el índice y la sesión
  /// quedan intactos.
  Future<void> _handleLocalOpenFailure(
    String message,
    Track failed,
    PlaybackErrorKind kind,
  ) async {
    if (_handlingLocalFailure || _disposed) return;
    final String key = _streamKey(failed);
    if (_heldLocalKey == key) return;
    _handlingLocalFailure = true;
    try {
      // Solo un fallo de apertura puede resolverse renovando permisos. Reabrir
      // un archivo corrupto con cada evento de mpv provocaría un bucle infinito
      // de aperturas y avisos.
      if (kind == PlaybackErrorKind.open) {
        final bool refreshed = await _refreshLocalAccess();
        if (refreshed && _isPlayable(failed)) {
          AppLog.i(_tag, 'Acceso local renovado; reabriendo la cola');
          _heldLocalKey = null;
          await _open(autoPlay: true);
          return;
        }
      }
      await _holdFailedLocal(failed);
    } finally {
      _handlingLocalFailure = false;
    }
  }

  /// Pausa sin descargar la playlist y deja constancia del fallo en la pista
  /// fallida. `stop()` vaciaría la playlist de mpv; aquí solo se pausa para que
  /// no avance solo mientras el usuario decide qué hacer.
  Future<void> _holdFailedLocal(Track failed) async {
    final String key = _streamKey(failed);
    final String message = localFileMessage(failed);
    if (_heldLocalKey == key && _state.error == message) return;
    _heldLocalKey = key;
    try {
      await _player.pause();
    } on Object catch (error, stack) {
      AppLog.w(_tag, 'No se pudo pausar tras un fallo local', error, stack);
    }
    _emitError(message, playing: false);
  }

  /// Lee una sola vez las propiedades reales del archivo/stream de mpv.
  ///
  /// No hay suscripción ni polling: se llama únicamente al abrir el inspector,
  /// así que no añade coste mientras se reproduce. No se expone `path` (en
  /// streaming puede contener parámetros firmados); la fuente ya la conoce la
  /// interfaz a través de [Track].
  Future<TrackTechnicalInfo> readTechnicalInfo() async {
    final PlatformPlayer? platform = _player.platform;
    if (platform is! NativePlayer) return const TrackTechnicalInfo();

    Future<String?> read(String property) async {
      try {
        final String raw = await platform.getProperty(property);
        final String value = raw.trim();
        if (value.isEmpty || value == 'null') return null;
        return value;
      } catch (_) {
        // Propiedad no disponible en este contenedor o antes del primer open.
        return null;
      }
    }

    final List<String?> values = await Future.wait(<Future<String?>>[
      read('audio-codec-name'),
      read('audio-codec'),
      read('file-format'),
      read('audio-params/bitrate'),
      read('audio-bitrate'),
      read('audio-params/samplerate'),
      read('audio-params/channels'),
      read('duration'),
      read('file-size'),
    ]);

    return TrackTechnicalInfo.fromMpv(<String, String?>{
      'codec': values[0] ?? values[1],
      'container': values[2],
      'bitrate': values[3] ?? values[4],
      'samplerate': values[5],
      'channels': values[6],
      'duration': values[7],
      'file-size': values[8],
    });
  }

  /// Comprobación conservadora: solo descarta un cambio claramente perdido.
  static bool _filterWasApplied(String requested, String applied) {
    if (requested.trim().isEmpty) return applied.trim().isEmpty;
    if (applied.trim().isEmpty) return false;
    if (requested.contains('lavfi=') && !applied.contains('lavfi')) {
      return false;
    }
    return true;
  }

  Future<void> initialize() async {
    if (_initialized || _disposed) return;
    _initialized = true;

    await _player.setVolume(50);
    await _player.setRate(1);

    _bindPlayer();
    // La cadena elegida antes de que libmpv estuviera listo (por ejemplo, al
    // restaurar preferencias) se aplica aquí, nunca desde el constructor.
    await _applyAudioFilterStep();

    AppLog.i(_tag, 'Motor inicializado (${_player.platform.runtimeType})');
  }

  /// Suscribe el deck principal a los streams de estado.
  ///
  /// Se llama también tras el relevo de crossfade para que el nuevo deck
  /// alimente exactamente los mismos handlers (incluido `_onPlaylistChanged`).
  void _bindPlayer() {
    _subscriptions.addAll(<StreamSubscription<dynamic>>[
      _player.stream.playlist.listen(_onPlaylistChanged),
      _player.stream.playing.listen(
        (bool value) => _emit(
          // mpv ya está sonando: cualquier buffering previo quedó resuelto,
          // aunque no llegue a publicar el `buffering=false`.
          _state.copyWith(
            playing: value,
            buffering: value ? false : _state.buffering,
          ),
        ),
      ),
      _player.stream.position.listen(_onPositionChanged),
      _player.stream.duration.listen(
        (Duration value) => _emit(_state.copyWith(duration: value)),
      ),
      _player.stream.buffering.listen(
        (bool value) => _emit(_state.copyWith(buffering: value)),
      ),
      _player.stream.completed.listen((bool value) {
        // Un archivo que no se pudo abrir no es una pista terminada: contarlo
        // como completada engañaría al temporizador de sueño y a las stats.
        if (value && _state.error == null && _heldLocalKey == null) {
          _emit(_state.copyWith(playing: false, completed: true));
        }
      }),
      _player.stream.error.listen((String message) async {
        // El `.lrc` hermano se intenta cargar como subtítulo externo en cada
        // apertura. No es audio y el lector propio ya tiene su fallback: se
        // ignora en silencio para no repetir el banner al cambiar de pista.
        if (AudioEngineService.isExternalSidecarFailure(message)) {
          AppLog.w(_tag, 'Sidecar externo ignorado', message);
          return;
        }
        // mpv mezcla en este stream los fallos de `af` con los de apertura.
        // Un filtro rechazado no debe convertirse en banner rojo: degradamos
        // la cadena y seguimos reproduciendo.
        if (AudioFilterMessage.isFilterFailure(message)) {
          AppLog.w(
            _tag,
            'Mensaje de DSP ignorado por el stream de errores',
            message,
          );
          await _handleAudioFilterFailure(message);
          return;
        }
        // El log conserva el detalle técnico (incluida la URL); la UI no.
        AppLog.e(_tag, message);
        final Track? failed = _state.currentTrack;
        final PlaybackErrorKind kind = classifyPlaybackError(message);
        if (failed != null &&
            !failed.isOnline &&
            (kind == PlaybackErrorKind.open ||
                kind == PlaybackErrorKind.decode)) {
          await _handleLocalOpenFailure(message, failed, kind);
          return;
        }
        if (failed != null &&
            failed.isOnline &&
            (kind == PlaybackErrorKind.open ||
                kind == PlaybackErrorKind.stream ||
                kind == PlaybackErrorKind.decode) &&
            (failed.streamAlternatives.isNotEmpty || refreshStream != null)) {
          final bool retried = await _tryNextStreamAlternative(failed);
          if (retried) return;
          _emit(
            _state.copyWith(
              buffering: false,
              error: sanitizePlaybackError(
                message,
                sourceLabel: failed.sourceLabel,
                exhausted: true,
              ),
            ),
          );
          return;
        }
        // Un error puede llegar sin el `buffering=false` de mpv: lo limpiamos
        // aquí para que el spinner y la sesión de medios no queden colgados.
        // No forzamos `playing: false`: mpv también reporta avisos no fatales.
        _emit(
          _state.copyWith(
            buffering: false,
            error: sanitizePlaybackError(
              message,
              sourceLabel: failed?.sourceLabel,
            ),
          ),
        );
      }),
    ]);
    // Se guarda aparte para cancelarla sola al cambiar la configuración de
    // crossfade; no se añade a `_subscriptions` para no cancelarla dos veces.
    _crossfadePositionSub = _player.stream.position.listen(
      _onCrossfadePosition,
    );
  }

  /// La UI solo necesita ~5 posiciones por segundo para animar con suavidad
  /// (2 por segundo en segundo plano; 1 Hz hacía que el contador pareciera
  /// congelado cuando la ventana pierde el foco).
  ///
  /// libmpv puede entregar decenas por segundo; filtrar las instantáneas evita
  /// reconstruir toda la app de más. El flujo sin filtrar se rebroadcast para
  /// A-B/letras, y un único timer de cola garantiza que la última posición
  /// recibida siempre llegue a la UI aunque caiga dentro del intervalo.
  void _onPositionChanged(Duration value) {
    if (!_positionEvents.isClosed) _positionEvents.add(value);

    final DateTime now = DateTime.now();
    final Duration interval = (isBackgrounded?.call() ?? false)
        ? const Duration(milliseconds: 500)
        : const Duration(milliseconds: 200);
    if (now.difference(_lastPositionEmit) < interval) {
      _pendingPosition = value;
      _positionTrailingTimer ??= Timer(interval, () {
        _positionTrailingTimer = null;
        final Duration? pending = _pendingPosition;
        _pendingPosition = null;
        if (pending != null) _emitPosition(pending);
      });
      return;
    }
    _emitPosition(value);
  }

  void _emitPosition(Duration value) {
    _lastPositionEmit = DateTime.now();
    // Con recorte activo la UI trabaja en coordenadas "útiles" (0 = justo tras
    // el silencio inicial), mientras mpv informa del tiempo absoluto del archivo.
    final Duration effective = _toEffectivePosition(value);
    final Duration useful = _effectiveDuration(_state.currentTrack);
    if (useful > Duration.zero && _state.duration != useful) {
      _emit(_state.copyWith(duration: useful, position: effective));
      return;
    }
    _emit(_state.copyWith(position: effective));
  }

  /// Descarta posiciones pendientes del track anterior para que el primer tick
  /// de la nueva pista no se pierda en el filtro.
  void _resetPositionFeed() {
    _lastPositionEmit = DateTime.fromMillisecondsSinceEpoch(0);
    _pendingPosition = null;
    _positionTrailingTimer?.cancel();
    _positionTrailingTimer = null;
  }

  /// Refleja el estado de favorito en la cola y en la pista actual.
  ///
  /// La persistencia vive en `LibraryRepository`; este método mantiene la
  /// instantánea que consume la UI en sintonía para que el corazón cambie al
  /// instante sin esperar al siguiente evento del motor.
  void updateFavorite(int trackId, bool value) {
    final Track? current = _state.currentTrack;
    if (current != null &&
        current.id == trackId &&
        current.isFavorite != value) {
      _state = _state.copyWith(
        currentTrack: current.copyWith(isFavorite: value),
      );
    }

    bool queueChanged = false;
    List<Track> apply(List<Track> source) {
      return source
          .map((Track track) {
            if (track.id == trackId && track.isFavorite != value) {
              queueChanged = true;
              return track.copyWith(isFavorite: value);
            }
            return track;
          })
          .toList(growable: false);
    }

    final List<Track> queue = apply(_state.queue);
    final List<Track> shuffled = _state.shuffledQueue.isEmpty
        ? const <Track>[]
        : List<Track>.unmodifiable(apply(_state.shuffledQueue));

    if (queueChanged) {
      _state = _state.copyWith(
        queue: List<Track>.unmodifiable(queue),
        shuffledQueue: shuffled,
        currentTrack: _state.currentTrack,
      );
    }
    _emit(_state);
  }

  /// Índice URI normalizada → pista para traducir la playlist de mpv.
  ///
  /// Funciona tanto con la cola original como con la barajada porque compara la
  /// ruta del archivo y no una posición de lista que mpv ya haya reordenado.
  Map<String, Track> _tracksByUri() {
    final Map<String, Track> byUri = <String, Track>{};
    // La cola activa va primero: con shuffle ambos espejos pueden tener el
    // mismo archivo en posiciones distintas y mpv habla su orden, no el nuestro.
    for (final Track track in _state.activeQueue) {
      byUri.putIfAbsent(normalizeMediaUri(track.path), () => track);
    }
    for (final Track track in _state.queue) {
      byUri.putIfAbsent(normalizeMediaUri(track.path), () => track);
    }
    return byUri;
  }

  static bool _samePlaylistOrder(List<Track> a, List<Track> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id || a[i].path != b[i].path) return false;
    }
    return true;
  }

  void _onPlaylistChanged(Playlist playlist) {
    // mpv publica el cambio a la pista siguiente incluso cuando la actual no se
    // pudo abrir. Mientras haya un fallo local retenido no aceptamos ese avance:
    // la UI sigue señalando la pista fallida hasta una elección explícita.
    if (_heldLocalKey != null) return;
    final int eventIndex = playlist.index;
    // Construimos el índice una sola vez por evento. Antes cada Media recorría
    // toda la cola activa y toda la canónica (O(n²)) justo al cambiar de pista.
    final Map<String, Track> byUri = _tracksByUri();
    final List<Track> mapped = playlist.medias
        .map((Media media) => byUri[normalizeMediaUri(media.uri)])
        .whereType<Track>()
        .toList(growable: false);

    // `playlist-shuffle` reordena físicamente la playlist de mpv. El índice del
    // evento pertenece a ESE orden, nunca a `_state.queue`: lo reflejamos en
    // `shuffledQueue` y derivamos la pista del propio `Media` sonoro. Solo
    // inferimos aleatorio del orden cuando el evento viene de un `setShuffle`:
    // `add`/`move`/`remove` también reordenan transitoriamente y no deben
    // activar el modo aleatorio por error.
    final bool orderChanged =
        _awaitingShuffleEvent &&
        mapped.isNotEmpty &&
        !_samePlaylistOrder(mapped, _state.queue);
    final bool isShuffled = orderChanged || _state.shuffle;
    final List<Track> shuffled = isShuffled
        ? List<Track>.unmodifiable(mapped)
        : const <Track>[];
    final List<Track> active = shuffled.isNotEmpty ? shuffled : _state.queue;

    final int index = eventIndex < 0 || active.isEmpty
        ? _state.index
        : eventIndex.clamp(0, active.length - 1);
    final Track? track = eventIndex >= 0 && eventIndex < mapped.length
        ? mapped[eventIndex]
        : (index >= 0 && index < active.length
              ? active[index]
              : _state.currentTrack);

    final bool trackChanged =
        track != null && track.id != _state.currentTrack?.id;
    if (trackChanged) _resetPositionFeed();

    _emit(
      _state.copyWith(
        index: index,
        currentTrack: track,
        shuffledQueue: shuffled,
        shuffle: isShuffled,
        duration: trackChanged ? track.duration : _state.duration,
        position: trackChanged ? Duration.zero : _state.position,
        completed: trackChanged ? false : _state.completed,
        buffering: trackChanged ? false : _state.buffering,
        error: trackChanged ? null : _state.error,
      ),
    );

    if (trackChanged) {
      _crossfadeFailedKey = null;
      AppLog.i(_tag, 'Pista actual: ${track.artist} - ${track.title}');
      unawaited(_applyVolume());
      unawaited(_reassertAudioFilterOnTrackChange());
    }
  }

  /// Carga una cola y opcionalmente empieza a reproducir.
  ///
  /// [startIndex] es el índice dentro de [tracks] (orden de la cola).
  Future<void> setQueue(
    List<Track> tracks, {
    int startIndex = 0,
    bool autoPlay = true,
  }) async {
    if (tracks.isEmpty) {
      await clearQueue();
      return;
    }

    await _cancelCrossfade();
    _resetPositionFeed();
    // Cola nueva: los reintentos y el fallo retenido de la anterior ya no
    // proceden.
    _heldLocalKey = null;
    _crossfadeFailedKey = null;
    _streamAttempts.clear();
    _retryingStreams.clear();
    _refreshedStreams.clear();
    // Si una ruta local ya no es legible tras reiniciar Android, renovamos el
    // acceso antes de que `_open` decida saltarla.
    await _ensureQueueAccessible(tracks);
    final int index = startIndex.clamp(0, tracks.length - 1);
    _state = _state.copyWith(
      queue: List<Track>.unmodifiable(tracks),
      // La cola vieja no debe filtrarse: `_open` volverá a aplicar `shuffle`
      // sobre el orden original y `_onPlaylistChanged` reconstruirá el espejo.
      shuffledQueue: const <Track>[],
      index: index,
      currentTrack: tracks[index],
      position: Duration.zero,
      duration: tracks[index].duration,
      completed: false,
      buffering: false,
      playing: autoPlay,
      error: null,
    );
    _emit(_state);

    await _open(autoPlay: autoPlay);
    await _applyVolume();
  }

  /// Construye un `Media` aplicando los offsets de recorte configurados.
  ///
  /// `media_kit` traduce `start`/`end` a las propiedades `start`/`end` de mpv,
  /// por lo que no se añade ningún filtro a la cadena `af` del ecualizador.
  Media _mediaFor(Track track) {
    // Las pistas de InnerTube necesitan las cabeceras devueltas por `player`;
    // para el resto la ausencia de cabeceras es equivalente a `null`.
    final Map<String, String>? headers = track.httpHeaders.isEmpty
        ? null
        : track.httpHeaders;
    if (_trimStart <= Duration.zero && _trimEnd <= Duration.zero) {
      return Media(track.path, httpHeaders: headers);
    }
    final Duration end = track.duration - _trimEnd;
    return Media(
      track.path,
      start: _trimStart > Duration.zero ? _trimStart : null,
      end: end > _trimStart ? end : null,
      httpHeaders: headers,
    );
  }

  /// Traduce el `time-pos` absoluto de mpv a la posición útil que ve la UI.
  Duration _toEffectivePosition(Duration absolute) =>
      absolute > _trimStart ? absolute - _trimStart : Duration.zero;

  /// Duración real que el usuario oye tras recortar silencios.
  Duration _effectiveDuration(Track? track) {
    if (track == null) return Duration.zero;
    final Duration cut = _trimStart + _trimEnd;
    return cut >= track.duration ? Duration.zero : track.duration - cut;
  }

  /// Volumen que el usuario ha elegido tras ReplayGain y el fundido de sueño.
  ///
  /// El crossfade se aplica como multiplicador adicional sobre este valor, de
  /// modo que ambos fundidos pueden coexistir sin pisarse.
  double _replayGainVolumeFor(Track? track) {
    if (!_replayGainEnabled) return _baseVolume * 100;
    final double? gainDb = ReplayGain.preferred(
      trackGainDb: track?.replayGainTrackDb,
      albumGainDb: track?.replayGainAlbumDb,
      preferAlbum: _replayGainMode == ReplayGainMode.album,
    );
    return ReplayGain.effectiveVolume(baseVolume: _baseVolume, gainDb: gainDb);
  }

  double _currentEffectiveVolume() =>
      _replayGainVolumeFor(_state.currentTrack) * _fadeFactor;

  Future<void> _open({required bool autoPlay}) async {
    if (_disposed) return;
    final int epoch = ++_openEpoch;
    // La playlist nativa se abre SIEMPRE en el orden activo. Así `playlist.index`
    // y `activeQueue[index]` significan lo mismo incluso con aleatorio activo.
    final List<Track> order = _state.activeQueue;
    if (order.isEmpty) return;
    MemoryProbe.mark('queue:open:${order.length}');

    final int wanted = _state.index.clamp(0, order.length - 1);
    final Track target = order[wanted];
    // Antes se buscaba la siguiente pista legible y se saltaba en silencio: eso
    // encadenaba saltos al restaurar la sesión o tras un error de permisos. La
    // pista elegida se conserva y se informa en ella sin mover la cola.
    if (!_isPlayable(target)) {
      await _holdFailedLocal(target);
      return;
    }
    final int start = wanted;

    final List<Media> medias = order.map(_mediaFor).toList(growable: false);

    try {
      await _player.open(Playlist(medias, index: start), play: autoPlay);
      if (epoch != _openEpoch) return;
      await _applyPlaylistMode();
      await _player.setShuffle(_state.shuffle);
      // mpv informa de la duración completa del archivo; con recorte activo la
      // barra debe mostrar solo el fragmento reproducible desde el primer tick.
      final Duration useful = _effectiveDuration(_state.currentTrack);
      if (useful > Duration.zero) {
        _emit(_state.copyWith(duration: useful, position: Duration.zero));
      }
    } catch (error, stack) {
      AppLog.e(_tag, 'No se pudo abrir la cola', error, stack);
      _emit(
        _state.copyWith(
          buffering: false,
          playing: false,
          error: sanitizePlaybackError(
            error,
            sourceLabel: _state.currentTrack?.sourceLabel,
            exhausted: _state.currentTrack?.streamAlternatives.isEmpty ?? true,
          ),
        ),
      );
    }
  }

  Future<void> _applyPlaylistMode() async {
    final PlaylistMode mode = switch (_state.repeat) {
      RepeatMode.one => PlaylistMode.single,
      RepeatMode.all => PlaylistMode.loop,
      RepeatMode.off => PlaylistMode.none,
    };
    await _player.setPlaylistMode(mode);
  }

  Future<void> addToQueue(Track track) async {
    if (_state.queue.isEmpty) {
      await setQueue(<Track>[track]);
      return;
    }
    final List<Track> queue = <Track>[..._state.queue, track];
    final List<Track> shuffled = _state.shuffledQueue.isEmpty
        ? const <Track>[]
        : List<Track>.unmodifiable(<Track>[..._state.shuffledQueue, track]);
    _emit(
      _state.copyWith(
        queue: List<Track>.unmodifiable(queue),
        shuffledQueue: shuffled,
      ),
    );
    // mpv mantiene su playlist en el orden activo, así que `add` reproduce la
    // misma posición que acabamos de registrar en el espejo.
    await _player.add(_mediaFor(track));
  }

  /// Inserta una pista justo después de la que suena ahora.
  ///
  /// `media_kit` no expone `insert`, así que se añade al final y se reordena la
  /// lista nativa con `move`. El índice de la pista actual no cambia porque la
  /// inserción siempre es posterior a ella.
  Future<void> insertNext(Track track) async {
    if (_state.queue.isEmpty) {
      await setQueue(<Track>[track]);
      return;
    }

    // La inserción se calcula sobre el orden activo: con aleatorio, "a
    // continuación" significa después de la pista en orden barajado.
    final List<Track> active = _state.activeQueue;
    final int insertIndex = _state.index < 0
        ? 0
        : (_state.index + 1).clamp(0, active.length);
    final List<Track> updatedActive = <Track>[...active]
      ..insert(insertIndex, track);
    final bool isShuffled = _state.shuffledQueue.isNotEmpty;
    final List<Track> queue = isShuffled
        ? <Track>[..._state.queue, track]
        : updatedActive;
    _emit(
      _state.copyWith(
        queue: List<Track>.unmodifiable(queue),
        shuffledQueue: isShuffled
            ? List<Track>.unmodifiable(updatedActive)
            : const <Track>[],
      ),
    );

    final int appendedIndex = active.length;
    await _player.add(_mediaFor(track));
    if (appendedIndex != insertIndex) {
      await _player.move(appendedIndex, insertIndex);
    }
  }

  /// Refleja una edición de etiquetas en la instantánea de la cola.
  void updateMetadata(
    int trackId, {
    String? title,
    String? artist,
    String? album,
    String? albumArtist,
    String? genre,
    int? year,
    int? trackNumber,
    int? discNumber,
    String? artworkPath,
  }) {
    bool changed = false;
    Track updatedTrack(Track track) {
      if (track.id != trackId) return track;
      changed = true;
      return track.copyWith(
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
    }

    final Track? current = _state.currentTrack;
    final Track? updatedCurrent = current == null
        ? null
        : updatedTrack(current);
    final List<Track> queue = _state.queue
        .map(updatedTrack)
        .toList(growable: false);
    final List<Track> shuffled = _state.shuffledQueue.isEmpty
        ? const <Track>[]
        : List<Track>.unmodifiable(
            _state.shuffledQueue.map(updatedTrack).toList(growable: false),
          );
    if (!changed) return;

    _emit(
      _state.copyWith(
        currentTrack: updatedCurrent,
        queue: List<Track>.unmodifiable(queue),
        shuffledQueue: shuffled,
      ),
    );
  }

  /// Mueve una pista dentro del orden activo que ve la UI.
  ///
  /// La playlist nativa de mpv siempre se abre en orden activo, así que basta
  /// con reordenar ese mismo orden y aplicar el movimiento en el reproductor.
  /// Si hay aleatorio activo se reordena `shuffledQueue`; si no, `queue`.
  Future<void> moveInQueue(int from, int to) async {
    final List<Track> active = _state.activeQueue;
    if (from < 0 ||
        from >= active.length ||
        to < 0 ||
        to >= active.length ||
        from == to) {
      return;
    }
    await _cancelCrossfade();
    final List<Track> reordered = <Track>[...active];
    final Track moved = reordered.removeAt(from);
    reordered.insert(to, moved);

    int newIndex = _state.index;
    if (from == _state.index) {
      newIndex = to;
    } else if (from < _state.index && to >= _state.index) {
      newIndex = _state.index - 1;
    } else if (from > _state.index && to <= _state.index) {
      newIndex = _state.index + 1;
    }

    final bool isShuffled = _state.shuffle && _state.shuffledQueue.isNotEmpty;
    _emit(
      _state.copyWith(
        queue: isShuffled ? _state.queue : List<Track>.unmodifiable(reordered),
        shuffledQueue: isShuffled
            ? List<Track>.unmodifiable(reordered)
            : _state.shuffledQueue,
        index: newIndex,
      ),
    );
    await _player.move(from, to);
  }

  Future<void> removeAt(int index) async {
    // [index] viene de la cola que ve la UI: el orden activo.
    final List<Track> active = _state.activeQueue;
    if (index < 0 || index >= active.length) return;
    await _cancelCrossfade();
    final Track removed = active[index];
    final List<Track> updatedActive = <Track>[...active]..removeAt(index);
    final List<Track> queue = <Track>[..._state.queue]
      ..removeWhere(
        (Track track) =>
            identical(track, removed) ||
            (track.id == removed.id && track.path == removed.path),
      );

    int newIndex = _state.index;
    if (index < _state.index) {
      newIndex--;
    } else if (index == _state.index && updatedActive.isNotEmpty) {
      newIndex = index.clamp(0, updatedActive.length - 1);
    }
    final Track? nextTrack = updatedActive.isEmpty
        ? null
        : updatedActive[newIndex.clamp(0, updatedActive.length - 1)];
    _emit(
      _state.copyWith(
        queue: List<Track>.unmodifiable(queue),
        shuffledQueue: _state.shuffledQueue.isEmpty
            ? const <Track>[]
            : List<Track>.unmodifiable(updatedActive),
        index: newIndex < 0 ? 0 : newIndex,
        currentTrack: index == _state.index ? nextTrack : _state.currentTrack,
      ),
    );
    await _player.remove(index);
  }

  Future<void> clearQueue() async {
    await _cancelCrossfade();
    _heldLocalKey = null;
    _crossfadeFailedKey = null;
    _state = PlaybackSnapshot(
      volume: _baseVolume * 100,
      baseVolume: _baseVolume * 100,
    );
    _emit(_state);
    await _player.stop();
  }

  /// Reproduce una pista de la cola (o abre una nueva cola de una sola pista).
  Future<void> playTrack(Track track) async {
    // Buscar primero en el orden activo evita saltar a otra pista cuando el
    // mismo id aparece en una posición distinta de la cola original.
    final List<Track> active = _state.activeQueue;
    int index = active.indexWhere((Track t) => t.id == track.id);
    if (index < 0) {
      index = _state.queue.indexWhere((Track t) => t.id == track.id);
    }
    if (index >= 0 && index < active.length) {
      await playIndex(index);
    } else {
      await setQueue(<Track>[track]);
    }
  }

  Future<void> playIndex(int index) async {
    final List<Track> active = _state.activeQueue;
    if (index < 0 || index >= active.length) return;
    final Track target = active[index];
    // Elegir una pista es una acción del usuario: disuelve cualquier fallo
    // retenido, incluso si vuelve a elegir la misma pista para reintentarla.
    _heldLocalKey = null;
    _crossfadeFailedKey = null;
    if (!_isPlayable(target)) {
      // Puede ser un permiso revocado al reiniciar, no un archivo borrado.
      await _ensureQueueAccessible(active);
      if (!_isPlayable(target)) {
        await _holdFailedLocal(target);
        return;
      }
    }
    await _cancelCrossfade();
    _resetPositionFeed();
    // Elegir explícitamente una pista vuelve a intentar su URL principal y
    // permite pedir una nueva resolución si vuelve a caducar.
    _streamAttempts.remove(_streamKey(target));
    _refreshedStreams.remove(_streamKey(target));
    _state = _state.copyWith(
      index: index,
      currentTrack: target,
      position: Duration.zero,
      duration: target.duration,
      buffering: false,
      completed: false,
      playing: true,
      error: null,
    );
    _emit(_state);
    // Si la cola nativa no se abrió (sesión restaurada, open fallido o stop),
    // `jump` no hace nada y la pista nunca arrancaría: reabrimos la cola.
    if (_player.state.playlist.medias.isEmpty) {
      await _open(autoPlay: true);
      return;
    }
    // mpv ya tiene su playlist en el orden activo, así que el índice coincide.
    await _player.jump(index);
    await _player.play();
  }

  Future<void> play() async {
    _transportEpoch++;
    if (_heldLocalKey != null) {
      // Reanudar tras un fallo local vuelve a intentar esa misma pista; el
      // aviso se reemite porque `playIndex` limpia el error antes de reabrir.
      final int index = _state.index < 0 ? 0 : _state.index;
      await playIndex(index);
      return;
    }
    _emit(_state.copyWith(playing: true, buffering: false));
    try {
      await _player.play();
    } catch (error, stack) {
      // Un `play()` sin cola o con mpv cerrado no puede dejar el botón
      // anunciando reproducción: se informa y se vuelve al estado detenido.
      AppLog.e(_tag, 'No se pudo iniciar la reproducción', error, stack);
      _emitError(
        sanitizePlaybackError(
          error,
          sourceLabel: _state.currentTrack?.sourceLabel,
        ),
        playing: false,
      );
    }
  }

  Future<void> pause() async {
    _transportEpoch++;
    // Cancelar antes de pausar invalida el crossfade en vuelo: ni el temporizador
    // puede promover el deck entrante ni una apertura pendiente puede llamar a
    // `play()` después. El deck principal sigue siendo el que suena.
    await _cancelCrossfade();
    // Pulsar sobre un spinner debe sacarlo de la carga aunque mpv nunca haya
    // publicado el `buffering=false` correspondiente.
    _emit(_state.copyWith(playing: false, buffering: false));
    try {
      await _player.pause();
    } catch (error, stack) {
      AppLog.w(_tag, 'mpv no pudo pausar', error, stack);
    }
  }

  Future<void> playOrPause() => _state.playing ? pause() : play();

  Future<void> stop() async {
    _transportEpoch++;
    // Un stop es definitivo para la transición: el deck secundario se libera y
    // ningún callback pendiente puede reactivar la reproducción.
    await _cancelCrossfade();
    _resetPositionFeed();
    _heldLocalKey = null;
    _emit(_state.copyWith(playing: false, position: Duration.zero));
    await _player.stop();
  }

  Future<void> next() async {
    if (!_state.hasQueue) return;
    await _cancelCrossfade();
    final int target = _nextPlayableIndex(
      _state.activeQueue,
      _state.index + 1,
      wrap: _state.repeat == RepeatMode.all,
    );
    if (target < 0) return;
    await playIndex(target);
  }

  Future<void> previous() async {
    if (!_state.hasQueue) return;
    await _cancelCrossfade();
    // Comportamiento estándar: si llevamos más de 4 s, reinicia la pista.
    if (_state.position > const Duration(seconds: 4)) {
      await seek(Duration.zero);
      return;
    }
    final int target = _nextPlayableIndex(
      _state.activeQueue,
      _state.index - 1,
      forward: false,
      wrap: _state.repeat == RepeatMode.all,
    );
    if (target < 0) return;
    await playIndex(target);
  }

  /// [position] es la posición útil (0 = tras el silencio recortado).
  Future<void> seek(Duration position) {
    _seekEpoch++;
    _lastRequestedSeek = position;
    return _player.seek(_trimStart + position);
  }

  Future<void> seekToProgress(double progress) {
    final int ms = (progress.clamp(0.0, 1.0) * _state.duration.inMilliseconds)
        .round();
    return seek(Duration(milliseconds: ms));
  }

  Future<void> setVolume(double percent) async {
    _baseVolume = (percent.clamp(0, 100)) / 100;
    await _applyVolume();
  }

  /// Ajusta el fundido del temporizador de sueño sin tocar el volumen base.
  Future<void> setFadeFactor(double factor) async {
    final double value = factor.clamp(0.0, 1.0).toDouble();
    if (value == _fadeFactor) return;
    _fadeFactor = value;
    await _applyVolume();
  }

  Future<void> _applyVolume() async {
    final double effective = _currentEffectiveVolume() * _crossfadeGain;
    await _player.setVolume(effective);
    // Durante el crossfade el deck entrante suena con la ganancia de su propia
    // pista y la misma configuración de ReplayGain y fundido.
    final Player? incoming = _fadePlayer;
    final Track? next = _crossfadeTrack;
    if (_crossfading &&
        incoming != null &&
        next != null &&
        !identical(incoming, _player)) {
      final double progress = _crossfadeProgress.clamp(0.0, 1.0).toDouble();
      await incoming.setVolume(
        _replayGainVolumeFor(next) * _fadeFactor * progress,
      );
    }
    // `volume` es lo que suena (incluye ReplayGain, sueño y crossfade);
    // `baseVolume` es la preferencia del usuario y nunca la sobrescribe un
    // factor temporal. Así el slider no se auto-atenúa al persistir.
    _emit(_state.copyWith(volume: effective, baseVolume: _baseVolume * 100));
  }

  /// Configura el crossfade real (dos decks). `enabled == false` o `ms == 0`
  /// lo desactivan y restauran el volumen del deck principal.
  Future<void> configureCrossfade({
    required bool enabled,
    required int ms,
  }) async {
    final int duration = enabled ? ms.clamp(0, 12000) : 0;
    if (duration == _crossfadeMs) return;
    _crossfadeMs = duration;
    // La configuración cambió: se permite un nuevo intento con el deck entrante.
    _crossfadeFailedKey = null;
    if (duration <= 0) {
      await _cancelCrossfade();
      // Con el crossfade apagado no debe quedar ningún mpv secundario vivo.
      await _releaseFadeDeck();
    }
    AppLog.i(_tag, 'Crossfade: ${duration > 0 ? '$duration ms' : 'off'}');
  }

  /// Configura el recorte de silencios y reaplica la cola para que mpv use los
  /// nuevos offsets. Llamar con `enabled: false` restaura el comportamiento
  /// original (sin `start`/`end`).
  ///
  /// Reabrir la playlist reinicia mpv en el nuevo `start`; por eso se captura
  /// antes la posición lógica del usuario y, al volver a abrir, se busca el
  /// tiempo absoluto equivalente con los nuevos offsets. El estado de
  /// reproducción o pausa se conserva.
  Future<void> configureSilenceTrim({
    required bool enabled,
    required int startMs,
    required int endMs,
  }) async {
    final Duration start = enabled
        ? Duration(milliseconds: startMs.clamp(0, 60000))
        : Duration.zero;
    final Duration end = enabled
        ? Duration(milliseconds: endMs.clamp(0, 60000))
        : Duration.zero;
    if (start == _trimStart && end == _trimEnd) return;

    final Track? track = _state.currentTrack;
    final bool wasPlaying = _state.playing;
    // La UI trabaja en coordenadas útiles (0 = tras el silencio recortado).
    // Esa posición lógica es la que el usuario espera conservar; al reabrir se
    // vuelve a traducir a tiempo absoluto con los nuevos offsets.
    final Duration logical = _state.position;
    final int seekEpoch = _seekEpoch;
    final int transportEpoch = _transportEpoch;
    final int configEpoch = ++_trimConfigEpoch;

    _trimStart = start;
    _trimEnd = end;

    if (!_state.hasQueue || track == null) return;

    await _cancelCrossfade();
    if (_disposed || configEpoch != _trimConfigEpoch) return;

    _resetPositionFeed();
    final int openEpoch = _openEpoch;
    await _open(autoPlay: wasPlaying);

    // Una apertura más reciente (otra pista, otra configuración o un dispose)
    // invalida esta restauración: nunca se busca sobre contenido ajeno.
    if (_disposed || configEpoch != _trimConfigEpoch) return;
    if (_openEpoch != openEpoch + 1) return;
    if (_heldLocalKey != null) return;
    final Track? current = _state.currentTrack;
    if (current == null || current.id != track.id) return;

    // Un seek durante la reapertura es una intención más nueva que la captura.
    Duration target = seekEpoch == _seekEpoch
        ? logical
        : (_lastRequestedSeek ?? logical);
    if (target.isNegative) target = Duration.zero;
    final Duration useful = _effectiveDuration(current);
    if (useful <= Duration.zero) {
      target = Duration.zero;
    } else if (target > useful) {
      target = useful;
    }

    // Si el usuario pausó/reanudó mientras se abría, se respeta su último gesto
    // aunque el `open` haya arrancado con el estado anterior.
    final bool transportChanged = transportEpoch != _transportEpoch;
    if (transportChanged && !_state.playing) {
      await _player.pause();
      // La pausa también cede el hilo: otra apertura pudo reemplazar la pista.
      if (_disposed || configEpoch != _trimConfigEpoch) return;
      if (_openEpoch != openEpoch + 1 || _state.currentTrack?.id != track.id) {
        return;
      }
    }

    try {
      await _player.seek(_trimStart + target);
    } catch (error, stack) {
      AppLog.w(
        _tag,
        'No se pudo restaurar la posición tras el recorte',
        error,
        stack,
      );
      return;
    }

    // La pista pudo cambiar durante el seek: no se publica una posición vieja.
    if (_disposed || configEpoch != _trimConfigEpoch) return;
    if (_openEpoch != openEpoch + 1 || _state.currentTrack?.id != track.id) {
      return;
    }
    _emit(_state.copyWith(position: target, duration: useful));

    if (transportChanged && _state.playing) {
      await _player.play();
    }
  }

  /// Dispara el fundido cuando queda menos que la duración configurada.
  ///
  /// Usa el stream de posición sin throttling (a diferencia de [_onPositionChanged])
  /// para que el relevo no se retrase hasta el siguiente tick de UI.
  void _onCrossfadePosition(Duration position) {
    if (_crossfadeMs <= 0 || _crossfading || !_state.playing) return;
    if (_state.repeat == RepeatMode.one) return;
    final int nextIndex = _state.index + 1;
    final int activeLength = _state.activeQueue.length;
    if (activeLength == 0) return;
    if (nextIndex >= activeLength && _state.repeat != RepeatMode.all) {
      return;
    }
    final Track next = _state.activeQueue[nextIndex % activeLength];
    // Un deck entrante que ya falló no debe reintentarse en cada evento de
    // posición del último segundo: el avance normal de la cola se encarga.
    if (_crossfadeFailedKey != null &&
        _streamKey(next) == _crossfadeFailedKey) {
      return;
    }
    final Duration total = _effectiveDuration(_state.currentTrack);
    if (total <= Duration.zero) return;
    final Duration remaining = total - _toEffectivePosition(position);
    if (remaining > Duration(milliseconds: _crossfadeMs)) return;
    unawaited(_startCrossfade(nextIndex % activeLength));
  }

  Future<void> _startCrossfade(int nextIndex) async {
    final List<Track> active = _state.activeQueue;
    if (_crossfading || nextIndex < 0 || nextIndex >= active.length) {
      return;
    }
    // Si la siguiente pista no está disponible, se deja avanzar la playlist
    // normal: el handler de error/`next()` hará el salto seguro.
    if (!_isPlayable(active[nextIndex])) return;
    _crossfading = true;
    _crossfadeTrack = active[nextIndex];
    _crossfadeProgress = 0;
    final int epoch = ++_crossfadeEpoch;
    MemoryProbe.mark('crossfade:start');
    try {
      final Player incoming = _fadePlayer ??= _createDeck();
      // Un fallo asíncrono del deck entrante (apertura, decodificación o `af`)
      // aborta esta transición antes del relevo. El principal no se toca y el
      // handler habitual de errores gestionará la pista cuando la cola avance.
      _listenCrossfadeErrors(incoming, epoch, _streamKey(active[nextIndex]));
      await incoming.stop();
      // La pausa/stop pudo cancelar mientras se detenía el deck. No se debe
      // seguir abriendo ni, sobre todo, llamar a `play()` después.
      if (!_crossfadeCurrent(epoch)) return;
      // Un deck recién creado nace en `auto`; hereda la salida elegida antes de
      // abrir la playlist para que el fundido suene por el mismo dispositivo.
      try {
        await incoming.setAudioDevice(_selectedAudioDevice);
      } catch (error, stack) {
        AppLog.w(
          _tag,
          'No se pudo heredar la salida en el deck entrante',
          error,
          stack,
        );
      }
      if (!_crossfadeCurrent(epoch)) return;
      // El deck entrante usa el MISMO orden activo, así que su `playlist.index`
      // vuelve a significar lo mismo que `activeQueue[index]`.
      await incoming.open(
        Playlist(
          active.map(_mediaFor).toList(growable: false),
          index: nextIndex,
        ),
        play: false,
      );
      if (!_crossfadeCurrent(epoch)) return;
      await incoming.setVolume(0);
      // El relevo debe conservar repeat, velocidad, pitch y aleatorio del deck
      // principal; un deck nuevo nace en `PlaylistMode.none`, a 1x y sin
      // aleatorio, y el `open` nativo además reinicia `shuffle`.
      final PlaylistMode playlistMode = switch (_state.repeat) {
        RepeatMode.one => PlaylistMode.single,
        RepeatMode.all => PlaylistMode.loop,
        RepeatMode.off => PlaylistMode.none,
      };
      await incoming.setPlaylistMode(playlistMode);
      await incoming.setRate(_state.speed);
      await incoming.setPitch(_pitch);
      // Debe reaplicarse DESPUÉS de abrir: `open()` reinicia el aleatorio nativo.
      // mpv mantiene la pista sonora y reordena el resto, que es justo el orden
      // que el motor espeja tras el relevo.
      await incoming.setShuffle(_state.shuffle);
      final String filter = _audioFilterStep < _audioFilterPlan.length
          ? _audioFilterPlan[_audioFilterStep]
          : '';
      final AudioFilterSink? incomingSink = _filterSinkFor(incoming);
      if (incomingSink != null) {
        // Se escribe siempre, también la cadena vacía: así el estado de ambos
        // decks es explícito y un filtro antiguo nunca se hereda.
        await incomingSink.write(filter);
        _fadeFilterDirty = false;
      } else if (filter.isNotEmpty) {
        _fadeFilterDirty = true;
      }
      if (!_crossfadeCurrent(epoch)) return;
      await incoming.play();
      if (!_crossfadeCurrent(epoch)) return;

      final int steps = (_crossfadeMs / 50).round().clamp(8, 40);
      final DateTime started = DateTime.now();
      _crossfadeTimer = Timer.periodic(
        Duration(milliseconds: (_crossfadeMs / steps).round().clamp(10, 200)),
        (Timer timer) async {
          if (!_crossfadeCurrent(epoch)) {
            timer.cancel();
            return;
          }
          final double t =
              DateTime.now().difference(started).inMilliseconds / _crossfadeMs;
          if (t >= 1) {
            timer.cancel();
            await _finishCrossfade(incoming, epoch);
            return;
          }
          _crossfadeGain = (1 - t).clamp(0.0, 1.0);
          _crossfadeProgress = t.clamp(0.0, 1.0).toDouble();
          await _applyVolume();
          if (!_crossfadeCurrent(epoch)) return;
        },
      );
    } catch (error, stack) {
      AppLog.w(_tag, 'No se pudo iniciar el crossfade', error, stack);
      // Solo la transición vigente puede cancelarse: si pause()/stop() ya la
      // invalidó, no se debe tocar un crossfade nuevo ni bloquear su pista.
      if (_crossfadeCurrent(epoch)) {
        _crossfadeFailedKey = _streamKey(active[nextIndex]);
        await _cancelCrossfade();
      }
    }
  }

  /// Escucha los errores del deck entrante mientras dura la transición.
  ///
  /// Cualquier fallo real aborta el fundido sin promover el deck defectuoso:
  /// el principal sigue sonando con su estado intacto y el avance normal de la
  /// cola aplicará el mecanismo de errores ya existente a esa pista.
  void _listenCrossfadeErrors(Player incoming, int epoch, String targetKey) {
    final StreamSubscription<String>? previous = _crossfadeErrorSub;
    _crossfadeErrorSub = null;
    if (previous != null) unawaited(previous.cancel());
    _crossfadeErrorSub = incoming.stream.error.listen((String message) {
      // Un evento tardío de un deck ya relevado o de una transición cancelada
      // pertenece al handler del deck principal (o a una transición nueva).
      if (!_crossfadeCurrent(epoch) || !identical(_fadePlayer, incoming)) {
        return;
      }
      if (isExternalSidecarFailure(message)) {
        AppLog.w(_tag, 'Sidecar externo ignorado en el deck entrante', message);
        return;
      }
      // El `af` del deck entrante es el mismo plan que el principal ya conoce:
      // un filtro rechazado no invalida la transición ni debe degradar el DSP
      // de un deck que se va a descartar.
      if (AudioFilterMessage.isFilterFailure(message)) {
        AppLog.w(_tag, 'Fallo de DSP ignorado en el deck entrante', message);
        return;
      }
      AppLog.w(
        _tag,
        'El deck entrante falló; se cancela el crossfade',
        message,
      );
      _crossfadeFailedKey = targetKey;
      unawaited(_cancelCrossfade());
    });
  }

  /// `true` mientras [epoch] siga siendo la transición vigente.
  bool _crossfadeCurrent(int epoch) =>
      !_disposed && _crossfading && epoch == _crossfadeEpoch;

  /// Relevo: el deck entrante pasa a ser el principal y el antiguo se recicla.
  Future<void> _finishCrossfade(Player incoming, int epoch) async {
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    // La transición pudo cancelarse mientras el último tick estaba en curso.
    // En ese caso el deck ya se liberó y no se puede promover ni reproducir.
    if (!_crossfadeCurrent(epoch) || !identical(_fadePlayer, incoming)) return;
    _crossfadeGain = 1;

    final Player outgoing = _player;
    // Desde aquí hasta el intercambio no hay `await`: pause()/stop() no pueden
    // intercalarse y el relevo es atómico. Las suscripciones del deck saliente
    // se cancelan de inmediato (el `cancel()` corta los eventos al instante) y
    // sus futuros se esperan después, para no dejar el motor sin listeners si
    // una cancelación interrumpe el fundido.
    final StreamSubscription<Duration>? previousPositionSub =
        _crossfadePositionSub;
    _crossfadePositionSub = null;
    // El handler de errores del entrante se retira en el mismo tramo atómico:
    // desde `_bindPlayer()` su `stream.error` pasa a alimentar el motor como
    // deck principal, sin duplicar callbacks.
    final StreamSubscription<String>? incomingErrorSub = _crossfadeErrorSub;
    _crossfadeErrorSub = null;
    final List<Future<void>> previousCancellations = <Future<void>>[
      if (previousPositionSub != null) previousPositionSub.cancel(),
      if (incomingErrorSub != null) incomingErrorSub.cancel(),
      for (final StreamSubscription<dynamic> sub in _subscriptions)
        sub.cancel(),
    ];
    _subscriptions.clear();

    _player = incoming;
    _fadePlayer = outgoing;
    // El relevo ya tiene pista nueva: `_applyVolume` no debe tocar el deck
    // saliente como si fuera el entrante.
    _crossfadeTrack = null;
    _crossfadeProgress = 0;
    _crossfadeFailedKey = null;
    final Playlist incomingPlaylist = incoming.state.playlist;
    final int incomingIndex = incomingPlaylist.index;
    final Map<String, Track> byUri = _tracksByUri();
    // El deck entrante abrió la cola en el orden activo. Si el aleatorio estaba
    // activo, `setShuffle` pudo reordenar su playlist manteniendo la pista
    // sonora: ese es el orden que el motor debe espejar desde ahora.
    final List<Track> mapped = incomingPlaylist.medias
        .map((Media media) => byUri[normalizeMediaUri(media.uri)])
        .whereType<Track>()
        .toList(growable: false);
    final List<Track> shuffled = _state.shuffle && mapped.isNotEmpty
        ? List<Track>.unmodifiable(mapped)
        : const <Track>[];
    final List<Track> activeOrder = shuffled.isNotEmpty
        ? shuffled
        : _state.activeQueue;
    final int newIndex = incomingIndex < 0 || activeOrder.isEmpty
        ? _state.index
        : incomingIndex.clamp(0, activeOrder.length - 1);
    final Track? resolved =
        incomingIndex >= 0 && incomingIndex < incomingPlaylist.medias.length
        ? byUri[normalizeMediaUri(incomingPlaylist.medias[incomingIndex].uri)]
        : null;
    // Red de seguridad: un Media que no pueda resolverse (URI remota con
    // esquema distinto, pista efímera, etc.) nunca debe dejar la vista sin
    // pista mientras el deck entrante está sonando.
    final Track? newTrack =
        resolved ??
        (newIndex >= 0 && newIndex < activeOrder.length
            ? activeOrder[newIndex]
            : _state.currentTrack);
    _state = _state.copyWith(
      index: newIndex,
      currentTrack: newTrack,
      shuffledQueue: shuffled,
      position: Duration(milliseconds: _crossfadeMs),
      completed: false,
      error: null,
      duration: _effectiveDuration(newTrack),
    );
    _bindPlayer();

    try {
      for (final Future<void> cancellation in previousCancellations) {
        await cancellation;
      }
    } catch (error, stack) {
      // Un error al cerrar una suscripción no debe abortar el relevo ya hecho.
      AppLog.w(
        _tag,
        'No se pudo cancelar una suscripción del deck saliente',
        error,
        stack,
      );
    }
    if (epoch != _crossfadeEpoch) return;
    if (identical(_fadePlayer, outgoing)) {
      try {
        await outgoing.pause();
      } catch (error, stack) {
        // El saliente pudo liberarse desde pause()/stop() en paralelo.
        AppLog.w(_tag, 'No se pudo pausar el deck saliente', error, stack);
      }
      // El deck saliente ya no volverá a usarse: liberar su contexto mpv evita
      // retener para siempre una segunda caché de demuxer y otra playlist.
      await _releaseFadeDeck();
    }
    if (epoch != _crossfadeEpoch) return;
    final bool reapplyFilter = _fadeFilterDirty;
    _fadeFilterDirty = false;
    if (reapplyFilter) {
      // El entrante no confirmó el último `af` durante el fundido: se aplica
      // al deck ya activo antes de reanudar el volumen normal.
      _lastFilterFailure = null;
      await _applyAudioFilterStep(force: true);
      if (epoch != _crossfadeEpoch) return;
    }
    await _applyVolume();
    // Una cancelación durante `_applyVolume` ya dejó `_crossfading` en false y
    // pudo iniciar otra transición: no se debe apagar la nueva.
    if (epoch != _crossfadeEpoch) return;
    _crossfading = false;
    MemoryProbe.mark('crossfade:finish');
    AppLog.i(_tag, 'Crossfade completado');
  }

  /// Aborta un fundido en curso y devuelve el volumen al deck principal.
  ///
  /// Incrementa la generación para invalidar callbacks, temporizadores y
  /// aperturas pendientes: una transición cancelada no puede promover el deck
  /// secundario ni ejecutar `play()` después. Es idempotente.
  Future<void> _cancelCrossfade() async {
    _crossfadeEpoch++;
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    final StreamSubscription<String>? errorSub = _crossfadeErrorSub;
    _crossfadeErrorSub = null;
    final bool wasCrossfading =
        _crossfading || _fadePlayer != null || _crossfadeGain != 1;
    _crossfading = false;
    _crossfadeGain = 1;
    _crossfadeTrack = null;
    _crossfadeProgress = 0;
    await errorSub?.cancel();
    await _releaseFadeDeck();
    if (wasCrossfading) await _applyVolume();
  }

  /// Libera el deck secundario y sus recursos nativos (idempotente).
  Future<void> _releaseFadeDeck() async {
    final Player? deck = _fadePlayer;
    _fadePlayer = null;
    if (deck == null || identical(deck, _player)) return;
    try {
      await deck.stop();
    } catch (_) {
      // Un deck ya detenido no impide liberarlo.
    }
    try {
      await deck.dispose();
    } catch (_) {
      // No debe interrumpir la reproducción del deck principal.
    }
  }

  /// Aplica ReplayGain sin reiniciar la reproducción.
  ///
  /// Si la pista no tiene etiquetas, se conserva el volumen base. Nunca se
  /// modifica `_baseVolume` y, durante un crossfade, se actualizan ambos decks.
  Future<void> configureReplayGain({
    required bool enabled,
    required ReplayGainMode mode,
  }) async {
    if (_replayGainEnabled == enabled && _replayGainMode == mode) return;
    _replayGainEnabled = enabled;
    _replayGainMode = mode;
    await _applyVolume();
  }

  Future<void> setReplayGainEnabled(bool enabled) =>
      configureReplayGain(enabled: enabled, mode: _replayGainMode);

  Future<void> setReplayGainMode(ReplayGainMode mode) =>
      configureReplayGain(enabled: _replayGainEnabled, mode: mode);

  Future<void> setSpeed(double speed) async {
    final double value = speed.clamp(0.5, 2.0);
    await _player.setRate(value);
    _emit(_state.copyWith(speed: value));
  }

  /// Cambia el tono sin alterar la velocidad (mpv `pitch`).
  Future<void> setPitch(double pitch) async {
    await _player.setPitch(pitch);
    _pitch = pitch;
  }

  Future<void> toggleShuffle() async {
    await setShuffle(!_state.shuffle);
  }

  /// Activa/desactiva el aleatorio sin tocar la pista que suena.
  ///
  /// mpv ejecuta `playlist-shuffle`/`playlist-unshuffle` y conserva la entrada
  /// actual; `_onPlaylistChanged` reconstruye `shuffledQueue` desde el propio
  /// `Media` sonoro. Por eso la carátula nunca se elige por índice ni cambia al
  /// conmutar el modo.
  Future<void> setShuffle(bool value) async {
    if (_state.shuffle == value) return;
    _emit(_state.copyWith(shuffle: value));

    if (_player.state.shuffle == value) {
      // Tras un crossfade mpv ya está en el modo pedido; si aún arrastramos un
      // espejo barajado hay que reconstruir la playlist en orden secuencial.
      if (!value && _state.shuffledQueue.isNotEmpty) {
        final Track? current = _state.currentTrack;
        final Duration absolute = _trimStart + _state.position;
        final int found = current == null
            ? 0
            : _state.queue.indexWhere((Track track) => track.id == current.id);
        final int index = found < 0 ? 0 : found;
        _state = _state.copyWith(
          shuffledQueue: const <Track>[],
          index: index,
          currentTrack:
              current ?? (_state.queue.isEmpty ? null : _state.queue[index]),
        );
        final bool wasPlaying = _state.playing;
        await _open(autoPlay: wasPlaying);
        if (absolute > Duration.zero) await _player.seek(absolute);
      }
      return;
    }

    _awaitingShuffleEvent = true;
    try {
      await _player.setShuffle(value);
    } finally {
      _awaitingShuffleEvent = false;
    }
  }

  Future<void> cycleRepeat() async {
    await setRepeat(_state.repeat.next);
  }

  Future<void> setRepeat(RepeatMode mode) async {
    _emit(_state.copyWith(repeat: mode));
    await _applyPlaylistMode();
  }

  void _emit(PlaybackSnapshot snapshot) {
    final bool wasBuffering = _state.buffering;
    _state = snapshot;
    if (snapshot.buffering && !wasBuffering) {
      _armBufferingTimeout();
    } else if (!snapshot.buffering) {
      _bufferingTimer?.cancel();
      _bufferingTimer = null;
    }
    if (!_states.isClosed) {
      _states.add(snapshot);
    }
  }

  void _armBufferingTimeout() {
    _bufferingTimer?.cancel();
    _bufferingTimer = Timer(_bufferingTimeout, () {
      _bufferingTimer = null;
      if (_disposed || !_state.buffering) return;
      AppLog.w(_tag, 'Buffering sin progreso; se retira el indicador de carga');
      _emit(_state.copyWith(buffering: false));
    });
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _crossfadeEpoch++;
    _crossfading = false;
    _crossfadeGain = 1;
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    _errorClearTimer?.cancel();
    _errorClearTimer = null;
    _bufferingTimer?.cancel();
    _bufferingTimer = null;
    _positionTrailingTimer?.cancel();
    _positionTrailingTimer = null;
    await _crossfadePositionSub?.cancel();
    _crossfadePositionSub = null;
    await _crossfadeErrorSub?.cancel();
    _crossfadeErrorSub = null;
    for (final StreamSubscription<dynamic> sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
    await _states.close();
    await _positionEvents.close();
    _audioFilterDegraded.dispose();
    await _releaseFadeDeck();
    await _player.dispose();
  }
}
