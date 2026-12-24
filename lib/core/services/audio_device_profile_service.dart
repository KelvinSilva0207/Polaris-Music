import 'dart:async';

import '../constants/app_constants.dart';
import 'audio_output_selection_service.dart';
import '../models/equalizer_config.dart';
import '../utils/logger.dart';
import 'settings_service.dart';
import 'system_audio_service.dart';

/// Perfiles de audio (ecualizador + sub-armónico) por dispositivo de salida.
///
/// Cada salida tiene su propio `scope` en la tabla `settings`, con la misma
/// clave `eq.config` que el perfil global. Así no hace falta una tabla nueva ni
/// una migración de esquema, y los perfiles viajan en el respaldo JSON v2.
///
/// El servicio solo decide **qué configuración toca**; la cadena `af` la sigue
/// construyendo `EqualizerDsp` y la aplica `EqualizerController`.
class AudioDeviceProfileService {
  AudioDeviceProfileService({
    required this._settings,
    required this._systemAudio,
  }) {
    _outputSub = _systemAudio.outputChanged.listen(_onOutputChanged);
    final AudioOutputDevice? initial = _systemAudio.currentOutput;
    if (initial != null) _onOutputChanged(initial);
  }

  static const String _tag = 'AudioProfiles';
  static const String _scopePrefix = 'device:';

  final SettingsService _settings;
  final SystemAudioService _systemAudio;
  StreamSubscription<AudioOutputDevice>? _outputSub;
  AudioOutputSelectionService? _selection;

  final StreamController<EqualizerConfig?> _activeController =
      StreamController<EqualizerConfig?>.broadcast();

  /// Configuración que debe aplicarse a la salida activa (`null` = usar global).
  Stream<EqualizerConfig?> get activeProfileChanged => _activeController.stream;

  EqualizerConfig? _activeConfig;
  EqualizerConfig? get activeConfig => _activeConfig;

  /// Salida fijada por el usuario si la hay; si no, la que detecta el sistema.
  AudioOutputDevice? get currentDevice =>
      (_selection != null && _selection!.hasExplicitSelection)
      ? _selection!.currentSystemDevice ?? _systemAudio.currentOutput
      : _systemAudio.currentOutput;

  bool get enabled => _settings.perDeviceProfilesEnabled;

  String scopeFor(AudioOutputDevice device) => '$_scopePrefix${device.key}';

  /// Conecta el selector de salida creado por el provider de la hoja de audio.
  ///
  /// El perfil por salida debe seguir al dispositivo elegido por el usuario,
  /// aunque el dispositivo predeterminado del sistema siga siendo otro.
  void attachSelection(AudioOutputSelectionService selection) {
    if (identical(_selection, selection)) return;
    _selection?.removeListener(_onSelectionChanged);
    _selection = selection;
    _selection?.addListener(_onSelectionChanged);
    final AudioOutputDevice? device = currentDevice;
    if (device != null) unawaited(_applyProfile(device));
  }

  /// Devuelve el perfil guardado para una salida, o `null` si no existe.
  Future<EqualizerConfig?> loadFor(AudioOutputDevice device) async {
    final String? raw = await _settings.getScoped(
      scopeFor(device),
      AppConstants.keyEqConfig,
    );
    if (raw == null || raw.isEmpty) return null;
    try {
      return EqualizerConfig.deserialize(raw);
    } catch (error, stack) {
      AppLog.w(_tag, 'Perfil corrupto para ${device.name}', error, stack);
      return null;
    }
  }

  /// Guarda (o actualiza) el perfil de la salida indicada.
  ///
  /// [notify] se desactiva cuando quien guarda ya está aplicando el mismo
  /// cambio (el controlador del EQ): así no se reemite el perfil activo ni se
  /// reconstruye dos veces la cadena DSP por cada ajuste.
  Future<void> saveFor(
    AudioOutputDevice device,
    EqualizerConfig config, {
    bool notify = true,
  }) async {
    await _settings.setScoped(
      scopeFor(device),
      AppConstants.keyEqConfig,
      config.serialize(),
    );
    if (currentDevice == device && enabled) {
      _activeConfig = config;
      if (notify && !_activeController.isClosed) {
        _activeController.add(config);
      }
    }
    AppLog.i(_tag, 'Perfil guardado para ${device.name}');
  }

  /// Guarda la configuración actual para la salida activa.
  Future<void> saveCurrent(EqualizerConfig config, {bool notify = true}) async {
    final AudioOutputDevice? device = currentDevice;
    if (device != null) await saveFor(device, config, notify: notify);
  }

  /// Borra el perfil de una salida (no altera el perfil global).
  Future<void> deleteFor(AudioOutputDevice device) async {
    await _settings.removeScoped(scopeFor(device), AppConstants.keyEqConfig);
    if (currentDevice == device) {
      _activeConfig = null;
      if (!_activeController.isClosed) _activeController.add(null);
    }
  }

  /// Activa o desactiva la aplicación automática por salida.
  Future<void> setEnabled(bool value) async {
    // Este interruptor no cambia la salida: notificar haría que el selector
    // volviera a aplicar `audio-device` en mpv y se oyera un micro-corte.
    await _settings.setString(
      AppConstants.keyPerDeviceProfiles,
      value.toString(),
      notify: false,
    );
    final AudioOutputDevice? device = currentDevice;
    if (device != null) {
      _activeConfig = value ? await loadFor(device) : null;
      if (!_activeController.isClosed) _activeController.add(_activeConfig);
    }
  }

  void _onOutputChanged(AudioOutputDevice device) {
    // El dispositivo por defecto del sistema deja de mandar cuando el usuario
    // ha fijado una salida concreta en el selector.
    if (_selection != null && _selection!.hasExplicitSelection) return;
    unawaited(_applyProfile(device));
  }

  void _onSelectionChanged() {
    final AudioOutputDevice? device = currentDevice;
    if (device == null) return;
    unawaited(_applyProfile(device));
  }

  Future<void> _applyProfile(AudioOutputDevice device) async {
    if (!enabled) {
      _activeConfig = null;
      if (!_activeController.isClosed) _activeController.add(null);
      return;
    }
    _activeConfig = await loadFor(device);
    if (!_activeController.isClosed) _activeController.add(_activeConfig);
    AppLog.i(
      _tag,
      _activeConfig == null
          ? 'Sin perfil para ${device.name}; se usa el global'
          : 'Perfil aplicado para ${device.name}',
    );
  }

  Future<void> dispose() async {
    _selection?.removeListener(_onSelectionChanged);
    await _outputSub?.cancel();
    await _activeController.close();
  }
}
