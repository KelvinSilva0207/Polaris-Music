import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/models/equalizer_config.dart';
import '../../../core/models/equalizer_preset.dart';
import '../../../core/services/audio_device_profile_service.dart';
import '../../../core/services/audio_engine_service.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/services/system_audio_service.dart';
import '../../../core/utils/equalizer_dsp.dart';

/// Nombre reservado que indica que la curva actual no coincide con ningún
/// preset guardado (porque el usuario la editó).
const String kEqualizerCustomPreset = 'Personalizado';

/// Resultado de guardar un perfil personalizado.
enum PresetSaveResult { saved, overwritten, conflict, reservedName, emptyName }

/// Resultado de renombrar o eliminar un perfil.
enum PresetActionResult {
  ok,
  emptyName,
  reservedName,
  duplicateName,
  builtIn,
  notFound,
}

/// Estado del ecualizador: configuración DSP + perfiles guardados.
@immutable
class EqualizerState {
  const EqualizerState({
    this.enabled = false,
    this.config = const EqualizerConfig(),
    this.presets = const <EqualizerPreset>[],
    this.selectedPreset = 'Flat',
    this.loaded = false,
    this.activeDeviceName,
    this.usingDeviceProfile = false,
    this.pure = false,
    this.perDeviceProfiles = false,
    this.dspDegraded = false,
  });

  final bool enabled;

  /// Bypass temporal de todo el DSP; la [config] no se toca.
  final bool pure;
  final EqualizerConfig config;
  final List<EqualizerPreset> presets;
  final String selectedPreset;
  final bool loaded;

  /// Nombre de la salida activa cuando hay perfiles por dispositivo activos.
  final String? activeDeviceName;

  /// `true` cuando la configuración visible pertenece al perfil del dispositivo
  /// (en vez del perfil global). Determina dónde se persisten los cambios.
  final bool usingDeviceProfile;

  /// Aplicación automática de perfiles por salida. Vive en el estado (no solo
  /// en el servicio) para que el interruptor responda aunque no haya salida
  /// detectada y por tanto no llegue ningún evento del servicio.
  final bool perDeviceProfiles;

  /// `true` cuando libmpv degradó la cadena pedida a un fallback. La UI debe
  /// decirlo en vez de anunciar un DSP activo que no está sonando.
  final bool dspDegraded;

  List<double> get bands => config.bands;
  double get preampDb => config.preampDb;
  EqMode get mode => config.mode;
  List<double> get frequencies => config.frequencies;
  List<ParametricFilter> get filters => config.filters;
  SubHarmonicSettings get sub => config.sub;

  EqualizerState copyWith({
    bool? enabled,
    EqualizerConfig? config,
    List<EqualizerPreset>? presets,
    String? selectedPreset,
    bool? loaded,
    Object? activeDeviceName = _unset,
    bool? usingDeviceProfile,
    bool? pure,
    bool? perDeviceProfiles,
    bool? dspDegraded,
  }) => EqualizerState(
    enabled: enabled ?? this.enabled,
    pure: pure ?? this.pure,
    config: config ?? this.config,
    presets: presets ?? this.presets,
    selectedPreset: selectedPreset ?? this.selectedPreset,
    loaded: loaded ?? this.loaded,
    activeDeviceName: identical(activeDeviceName, _unset)
        ? this.activeDeviceName
        : activeDeviceName as String?,
    usingDeviceProfile: usingDeviceProfile ?? this.usingDeviceProfile,
    perDeviceProfiles: perDeviceProfiles ?? this.perDeviceProfiles,
    dspDegraded: dspDegraded ?? this.dspDegraded,
  );

  static const Object _unset = Object();
}

/// Controlador del ecualizador.
///
/// Los ajustes se persisten en Drift y se envían a libmpv como una cadena
/// `lavfi` (preamp + bandas o filtros paramétricos + sub-armónico + anti-clip).
/// [EqualizerState.pure] bypassa esa cadena sin borrar la curva. En plataformas
/// sin libmpv nativo el DSP se omite y la UI lo indica.
class EqualizerController extends StateNotifier<EqualizerState> {
  EqualizerController(this._dao, this._settings, this._engine, [this._profiles])
    : super(const EqualizerState()) {
    _dspDegradedListener = () {
      if (!_controllerDisposed) {
        state = state.copyWith(dspDegraded: _engine.audioFilterDegraded.value);
      }
    };
    _engine.audioFilterDegraded.addListener(_dspDegradedListener);
  }

  final EqDao _dao;
  final SettingsService _settings;
  final AudioEngineService _engine;
  final AudioDeviceProfileService? _profiles;

  /// Los deslizadores envían muchos eventos por segundo. Solo la última
  /// configuración llega a libmpv: así el grafo de audio se reconstruye una vez
  /// por arrastre y no se percibe ningún corte mientras el dedo se mueve.
  static const Duration _liveDspWindow = Duration(milliseconds: 180);

  Timer? _dspDebounce;

  /// Serializa las escrituras de `af`: si dos acciones rápidas se solapan,
  /// la última configuración es la que queda en libmpv.
  Future<void> _dspTail = Future<void>.value();
  StreamSubscription<EqualizerConfig?>? _profileSub;
  late final VoidCallback _dspDegradedListener;
  bool _controllerDisposed = false;

  /// Perfil global (fuente de verdad cuando no hay perfil de dispositivo).
  EqualizerConfig _globalConfig = const EqualizerConfig();

  bool get backendAvailable => _engine.dspAvailable;

  bool get perDeviceProfilesEnabled => _profiles?.enabled ?? false;
  AudioOutputDevice? get currentDevice => _profiles?.currentDevice;

  Future<void> load() async {
    final List<EqPresetRow> rows = await _dao.getAll();
    final List<EqualizerPreset> presets = rows
        .map(EqualizerPreset.fromRow)
        .toList(growable: false);
    final String presetName = _settings.stringOr(
      AppConstants.keyEqPreset,
      'Flat',
    );
    final String rawConfig = _settings.stringOr(AppConstants.keyEqConfig, '');

    EqualizerConfig config;
    String selectedName = presetName;
    if (rawConfig.isNotEmpty) {
      config = EqualizerConfig.deserialize(rawConfig);
      final EqualizerPreset? match = _presetByName(presets, presetName);
      if (match == null || !_sameConfig(match.config, config)) {
        selectedName = kEqualizerCustomPreset;
      }
    } else if (presetName == kEqualizerCustomPreset) {
      config = EqualizerConfig.fromLegacy(
        gains: _parseBands(
          _settings.stringOr(AppConstants.keyEqCustomBands, ''),
        ),
        preampDb: _settings.doubleOr(AppConstants.keyEqCustomPreamp),
      );
    } else {
      final EqualizerPreset selected = presets.firstWhere(
        (EqualizerPreset p) => p.name == presetName,
        orElse: () => presets.isEmpty ? EqualizerPreset.flat() : presets.first,
      );
      config = selected.config;
      selectedName = selected.name;
    }

    _globalConfig = config;
    state = state.copyWith(
      enabled: _settings.boolOr(AppConstants.keyEqEnabled, fallback: false),
      pure: _settings.pureAudio,
      config: config,
      presets: presets,
      selectedPreset: selectedName,
      loaded: true,
      perDeviceProfiles: _profiles?.enabled ?? false,
      dspDegraded: _engine.audioFilterDegraded.value,
    );

    if (_profiles != null) {
      _profileSub ??= _profiles.activeProfileChanged.listen(_onActiveProfile);
      // El servicio se crea antes que este controlador: puede haber emitido un
      // perfil antes de que existiéramos. Se recupera el último valor.
      await _onActiveProfile(_profiles.activeConfig);
    } else {
      await _applyDsp();
    }
  }

  /// Reacciona al cambio de salida: muestra y aplica el perfil correspondiente
  /// (o vuelve al global). Nunca escribe `af` directamente; [_applyDsp] sigue
  /// siendo el único productor de la cadena de filtros.
  Future<void> _onActiveProfile(EqualizerConfig? profile) async {
    // El usuario puede cambiar de salida justo al soltar un deslizador: sin
    // este flush el perfil anterior perdería el último valor.
    await _flushPendingDsp();
    if (profile != null && _profiles != null) {
      state = state.copyWith(
        config: profile,
        activeDeviceName: _profiles.currentDevice?.name,
        usingDeviceProfile: true,
        selectedPreset: kEqualizerCustomPreset,
      );
    } else {
      state = state.copyWith(
        config: _globalConfig,
        selectedPreset: _settings.stringOr(AppConstants.keyEqPreset, 'Flat'),
        activeDeviceName: null,
        usingDeviceProfile: false,
      );
    }
    await _applyDsp();
  }

  // ---------------------------------------------------------------------------
  // Perfiles por dispositivo de salida
  // ---------------------------------------------------------------------------

  /// Activa/desactiva la aplicación automática de perfiles por salida.
  Future<void> setPerDeviceProfiles(bool value) async {
    // Actualizamos la UI antes de tocar la base de datos: sin salida detectada
    // el servicio no emite nada y el interruptor antes se quedaba quieto.
    state = state.copyWith(perDeviceProfiles: value);
    await _profiles?.setEnabled(value);
    if (currentDevice == null) {
      await _onActiveProfile(null);
    }
  }

  /// Guarda la configuración actual como perfil de la salida activa.
  Future<void> saveProfileForCurrentDevice() async {
    await _profiles?.saveCurrent(state.config);
  }

  /// Borra el perfil de la salida activa y vuelve al global.
  Future<void> deleteProfileForCurrentDevice() async {
    final AudioOutputDevice? device = currentDevice;
    if (device == null) return;
    await _profiles!.deleteFor(device);
  }

  /// ¿Existe un perfil guardado para la salida activa?
  Future<bool> hasProfileForCurrentDevice() async {
    final AudioOutputDevice? device = currentDevice;
    if (device == null || _profiles == null) return false;
    return await _profiles.loadFor(device) != null;
  }

  Future<void> setEnabled(bool value) async {
    if (state.enabled == value) return;
    await _flushPendingDsp();
    state = state.copyWith(enabled: value);
    await _settings.setBool(AppConstants.keyEqEnabled, value, notify: false);
    await _applyDsp();
  }

  Future<void> toggleEnabled() => setEnabled(!state.enabled);

  /// Activa/desactiva el bypass sin alterar la curva ni el sub-armónico.
  ///
  /// Es la única fuente de verdad del modo puro: persistimos la preferencia y
  /// recalculamos `af` para que el silencio de filtros sea inmediato.
  Future<void> setPure(bool value) async {
    await _flushPendingDsp();
    if (state.pure == value) return;
    state = state.copyWith(pure: value);
    await _settings.setPureAudio(value, notify: false);
    await _applyDsp();
  }

  Future<void> togglePure() => setPure(!state.pure);

  Future<void> setMode(EqMode mode) async {
    if (state.config.mode == mode) return;
    await _update(state.config.copyWith(mode: mode));
  }

  /// Cambia el número de bandas del ecualizador gráfico conservando la curva.
  Future<void> setBandLayout(String layoutId) async {
    final List<double>? frequencies = AppConstants.eqBandLayouts[layoutId];
    if (frequencies == null) return;
    if (state.config.layoutId == layoutId) return;
    await _update(
      state.config.copyWith(
        frequencies: frequencies,
        bands: _remapBands(
          state.config.bands,
          state.config.frequencies,
          frequencies,
        ),
      ),
    );
  }

  /// Añade una banda personalizada en un hueco libre del espectro.
  Future<void> addBand() async {
    if (state.config.frequencies.length >= 31) return;
    final List<double> frequencies = List<double>.of(state.config.frequencies);
    final List<double> bands = List<double>.of(state.config.bands);
    final double last = frequencies.last;
    double next = math.min(AppConstants.eqMaxFrequency, last * 1.25);
    if (next <= last + 1) {
      next = math.max(AppConstants.eqMinFrequency, last / 1.1);
    }
    int insertAt = frequencies.indexWhere((double hz) => hz > next);
    if (insertAt < 0) insertAt = frequencies.length;
    frequencies.insert(insertAt, next);
    bands.insert(insertAt, 0);
    await _update(
      state.config.copyWith(frequencies: frequencies, bands: bands),
    );
  }

  /// Quita una banda del diseño personalizado (nunca deja menos de dos).
  Future<void> removeBand(int index) async {
    if (index < 0 ||
        index >= state.config.frequencies.length ||
        state.config.frequencies.length <= 2) {
      return;
    }
    final List<double> frequencies = List<double>.of(state.config.frequencies)
      ..removeAt(index);
    final List<double> bands = List<double>.of(state.config.bands)
      ..removeAt(index);
    await _update(
      state.config.copyWith(frequencies: frequencies, bands: bands),
    );
  }

  Future<void> setBand(int index, double gainDb) async {
    if (index < 0 || index >= state.config.bands.length) return;
    final double clamped = gainDb.isFinite
        ? gainDb
              .clamp(AppConstants.eqMinGain, AppConstants.eqMaxGain)
              .toDouble()
        : state.config.bands[index];
    if ((state.config.bands[index] - clamped).abs() < 1e-9) return;
    final List<double> bands = List<double>.of(state.config.bands);
    bands[index] = clamped;
    await _update(state.config.copyWith(bands: bands), immediate: false);
  }

  Future<void> setPreamp(double db) async {
    final double clamped = db.isFinite
        ? db.clamp(AppConstants.eqMinGain, AppConstants.eqMaxGain).toDouble()
        : state.config.preampDb;
    if ((state.config.preampDb - clamped).abs() < 1e-9) return;
    await _update(state.config.copyWith(preampDb: clamped), immediate: false);
  }

  Future<void> setParametricFilter(int index, ParametricFilter filter) async {
    if (index < 0 || index >= state.config.filters.length) return;
    final ParametricFilter current = state.config.filters[index];
    final ParametricFilter safe = filter.copyWith(
      frequencyHz: filter.frequencyHz.isFinite
          ? filter.frequencyHz
                .clamp(AppConstants.eqMinFrequency, AppConstants.eqMaxFrequency)
                .toDouble()
          : current.frequencyHz,
      gainDb: filter.gainDb.isFinite
          ? filter.gainDb
                .clamp(AppConstants.eqMinGain, AppConstants.eqMaxGain)
                .toDouble()
          : current.gainDb,
      q: filter.q.isFinite
          ? filter.q.clamp(AppConstants.eqMinQ, AppConstants.eqMaxQ).toDouble()
          : current.q,
    );
    if (_sameFilter(current, safe)) return;
    // Interruptor y tipo son decisiones discretas: deben oírse al instante.
    // Frecuencia, ganancia y Q siguen el debounce del arrastre.
    final bool discrete =
        safe.enabled != current.enabled || safe.type != current.type;
    if (discrete) await _flushPendingDsp();
    final List<ParametricFilter> filters = List<ParametricFilter>.of(
      state.config.filters,
    );
    filters[index] = safe;
    await _update(state.config.copyWith(filters: filters), immediate: discrete);
  }

  Future<void> addParametricFilter() async {
    if (state.config.filters.length >= AppConstants.eqMaxParametricFilters) {
      return;
    }
    final List<ParametricFilter> filters = List<ParametricFilter>.of(
      state.config.filters,
    );
    final double hz = math.min(
      AppConstants.eqMaxFrequency,
      (200 * math.pow(2, filters.length)).toDouble(),
    );
    filters.add(ParametricFilter(frequencyHz: hz));
    await _update(state.config.copyWith(filters: filters));
  }

  Future<void> removeParametricFilter(int index) async {
    if (index < 0 || index >= state.config.filters.length) return;
    final List<ParametricFilter> filters = List<ParametricFilter>.of(
      state.config.filters,
    )..removeAt(index);
    await _update(state.config.copyWith(filters: filters));
  }

  Future<void> setSub({bool? enabled, double? mix, double? crossoverHz}) async {
    final SubHarmonicSettings current = state.config.sub;
    final SubHarmonicSettings next = current.copyWith(
      enabled: enabled,
      mix: mix == null || !mix.isFinite
          ? current.mix
          : mix
                .clamp(AppConstants.subMinMix, AppConstants.subMaxMix)
                .toDouble(),
      crossoverHz: crossoverHz == null || !crossoverHz.isFinite
          ? current.crossoverHz
          : crossoverHz
                .clamp(
                  AppConstants.subMinCrossover,
                  AppConstants.subMaxCrossover,
                )
                .toDouble(),
    );
    if (_sameSub(current, next)) return;
    final bool discrete = next.enabled != current.enabled;
    // La UI envía los tres valores en cada evento: sin esta comparación,
    // encender el sub-armónico también esperaría al debounce del deslizador.
    if (discrete) await _flushPendingDsp();
    await _update(
      state.config.copyWith(sub: next),
      immediate: discrete || (mix == null && crossoverHz == null),
    );
  }

  /// Aplica un preset guardado sin modificar el original. Cualquier ajuste
  /// posterior pasa a [kEqualizerCustomPreset] y deja el preset intacto.
  Future<void> applyPreset(String name) async {
    final EqualizerPreset? preset = _presetByName(state.presets, name);
    if (preset == null) return;
    final bool sameConfig = _sameConfig(state.config, preset.config);
    if (sameConfig && state.selectedPreset == preset.name) return;
    _cancelPendingDsp();
    state = state.copyWith(config: preset.config, selectedPreset: preset.name);
    await _persistConfig();
    if (!sameConfig) await _applyDsp();
  }

  /// Guarda la curva actual como perfil personalizado.
  ///
  /// - Un nombre de fábrica o reservado ([kEqualizerCustomPreset]) se rechaza.
  /// - Si ya existe un perfil propio con ese nombre y [overwrite] es `false`,
  ///   devuelve [PresetSaveResult.conflict] para que la UI confirme.
  /// - Al terminar, el perfil guardado queda seleccionado y persistido; un
  ///   reinicio restaura la misma curva y el mismo nombre.
  Future<PresetSaveResult> saveAs(String name, {bool overwrite = false}) async {
    final String cleaned = name.trim();
    if (cleaned.isEmpty) return PresetSaveResult.emptyName;
    final String lower = cleaned.toLowerCase();
    if (lower == kEqualizerCustomPreset.toLowerCase()) {
      return PresetSaveResult.reservedName;
    }
    final EqualizerPreset? existing = _presetByName(
      state.presets,
      cleaned,
      caseInsensitive: true,
    );
    if (existing != null && existing.isBuiltIn) {
      return PresetSaveResult.reservedName;
    }
    if (existing != null && !overwrite) return PresetSaveResult.conflict;

    _cancelPendingDsp();
    // Al sobrescribir se conserva el nombre existente (y su createdAt).
    final String targetName = existing?.name ?? cleaned;
    await _dao.save(
      name: targetName,
      bands: state.config.bands,
      preampDb: state.config.preampDb,
      configJson: state.config.serialize(),
    );
    state = state.copyWith(selectedPreset: targetName);
    await _refreshPresets(selected: targetName);
    await _persistConfig(preset: targetName);
    return existing == null
        ? PresetSaveResult.saved
        : PresetSaveResult.overwritten;
  }

  /// Renombra un perfil propio; los de fábrica no se pueden renombrar.
  Future<PresetActionResult> renamePreset(
    EqualizerPreset preset,
    String newName,
  ) async {
    final int? id = preset.id;
    if (id == null || preset.isBuiltIn) return PresetActionResult.builtIn;
    final String cleaned = newName.trim();
    if (cleaned.isEmpty) return PresetActionResult.emptyName;
    final String lower = cleaned.toLowerCase();
    if (lower == kEqualizerCustomPreset.toLowerCase()) {
      return PresetActionResult.reservedName;
    }
    for (final EqualizerPreset candidate in state.presets) {
      if (candidate.id == id) continue;
      if (candidate.name.toLowerCase() != lower) continue;
      return candidate.isBuiltIn
          ? PresetActionResult.reservedName
          : PresetActionResult.duplicateName;
    }
    if (cleaned == preset.name) return PresetActionResult.ok;
    final bool renamed = await _dao.renamePreset(id, cleaned);
    if (!renamed) return PresetActionResult.notFound;
    final bool wasSelected = state.selectedPreset == preset.name;
    await _refreshPresets(
      selected: wasSelected ? cleaned : state.selectedPreset,
    );
    if (wasSelected) await _persistConfig(preset: cleaned);
    return PresetActionResult.ok;
  }

  /// Duplica cualquier perfil (incluidos los de fábrica) como perfil propio.
  ///
  /// La copia se selecciona para poder editarla sin alterar el original. Si el
  /// nombre base ya existe, se añade un número hasta encontrar uno libre.
  Future<String?> duplicatePreset(EqualizerPreset preset) async {
    _cancelPendingDsp();
    final Set<String> used = <String>{
      kEqualizerCustomPreset.toLowerCase(),
      for (final EqualizerPreset p in state.presets) p.name.toLowerCase(),
    };
    final String base = '${preset.name} (copia)';
    String candidate = base;
    int suffix = 2;
    while (used.contains(candidate.toLowerCase())) {
      candidate = '$base $suffix';
      suffix += 1;
    }
    final EqualizerConfig config = preset.config;
    await _dao.save(
      name: candidate,
      bands: config.bands,
      preampDb: config.preampDb,
      configJson: config.serialize(),
    );
    final bool sameConfig = _sameConfig(state.config, config);
    state = state.copyWith(config: config, selectedPreset: candidate);
    await _refreshPresets(selected: candidate);
    await _persistConfig(preset: candidate);
    if (!sameConfig) await _applyDsp();
    return candidate;
  }

  Future<void> deletePreset(EqualizerPreset preset) async {
    final int? id = preset.id;
    if (id == null || preset.isBuiltIn) return;
    await _dao.deletePreset(id);
    final bool wasSelected = state.selectedPreset == preset.name;
    if (wasSelected) {
      _cancelPendingDsp();
      state = state.copyWith(
        config: const EqualizerConfig(),
        selectedPreset: 'Flat',
      );
      await _persistConfig();
      await _applyDsp();
    }
    await _refreshPresets(
      selected: wasSelected ? 'Flat' : state.selectedPreset,
    );
  }

  /// Restablece solo las ganancias de las bandas (y de los filtros
  /// paramétricos) a 0 dB. Conserva preamp, sub-armónico, diseño de bandas,
  /// tipos de filtro y modo activo.
  Future<void> resetBands() async {
    final EqualizerConfig current = state.config;
    final EqualizerConfig next = current.copyWith(
      bands: List<double>.filled(current.bands.length, 0),
      filters: current.filters
          .map(
            (ParametricFilter f) =>
                f.gainDb.abs() < 0.001 ? f : f.copyWith(gainDb: 0),
          )
          .toList(growable: false),
    );
    if (_sameConfig(current, next)) return;
    _cancelPendingDsp();
    await _update(next);
  }

  /// Restablece toda la configuración a plana y selecciona `Flat`.
  Future<void> reset() async {
    _cancelPendingDsp();
    state = state.copyWith(
      config: const EqualizerConfig(),
      selectedPreset: 'Flat',
    );
    await _persistConfig();
    await _applyDsp();
  }

  /// Actualiza la configuración y decide si se aplica ya o con debounce.
  Future<void> _update(EqualizerConfig config, {bool immediate = true}) async {
    state = state.copyWith(
      config: config,
      selectedPreset: kEqualizerCustomPreset,
    );
    if (immediate) {
      await _applyDsp();
      await _persistConfig();
    } else {
      _scheduleDsp();
    }
  }

  /// Cancela un arrastre pendiente cuando la configuración va a sustituirse
  /// por otra (aplicar preset, restablecer): el temporizador no debe guardar
  /// ni aplicar el estado anterior más tarde.
  void _cancelPendingDsp() {
    _dspDebounce?.cancel();
    _dspDebounce = null;
  }

  Future<void> _applyDsp() {
    _dspDebounce?.cancel();
    _dspDebounce = null;
    final EqualizerState snapshot = state;
    _dspTail = _dspTail.catchError((Object _) {}).then((_) {
      return _applyDspSnapshot(snapshot);
    });
    return _dspTail;
  }

  Future<void> _applyDspSnapshot(EqualizerState snapshot) async {
    if (_controllerDisposed) return;
    final List<String> candidates = EqualizerDsp.buildFilterCandidates(
      enabled: snapshot.enabled,
      gains: snapshot.config.bands,
      frequencies: snapshot.config.frequencies,
      preampDb: snapshot.config.preampDb,
      mode: snapshot.config.mode,
      filters: snapshot.config.filters,
      sub: snapshot.config.sub,
      pure: snapshot.pure,
    );
    await _engine.setAudioFilter(
      candidates.first,
      fallbacks: candidates.skip(1).toList(growable: false),
    );
  }

  /// Evita inundar libmpv mientras se arrastra un deslizador. La ventana se
  /// reinicia en cada evento, así que solo se aplica el valor final; la curva
  /// de la UI mientras tanto se actualiza de inmediato desde [state].
  void _scheduleDsp() {
    _dspDebounce?.cancel();
    _dspDebounce = Timer(_liveDspWindow, () {
      _dspDebounce = null;
      // El audio se actualiza antes de tocar la base de datos: esperar a la
      // persistencia añadía latencia al soltar el deslizador.
      unawaited(_applyDsp());
      unawaited(_persistConfig());
    });
  }

  /// Cancela la ventana de arrastre y guarda el valor final antes de que otra
  /// acción cambie el alcance de la configuración (salida, pure, enabled).
  ///
  /// No vuelve a aplicar el DSP aquí: quien llama ya va a hacerlo con el estado
  /// final, y duplicarlo reconstruiría el grafo dos veces.
  Future<void> _flushPendingDsp() async {
    final Timer? timer = _dspDebounce;
    if (timer == null) return;
    _dspDebounce = null;
    if (timer.isActive) timer.cancel();
    await _persistConfig();
  }

  /// Guarda la configuración completa y mantiene las claves históricas.
  ///
  /// Con un perfil de dispositivo activo se escribe en ese scope (no se pisa el
  /// perfil global), de modo que cada salida recuerde su propio EQ/sub-graves.
  Future<void> _setIfChanged(String key, String value) async {
    if (_settings.getString(key) == value) return;
    await _settings.setString(key, value, notify: false);
  }

  Future<void> _persistConfig({
    EqualizerConfig? config,
    String? preset,
    bool? usingDeviceProfile,
  }) async {
    final EqualizerConfig target = config ?? state.config;
    final String targetPreset = preset ?? state.selectedPreset;
    final bool targetUsingDevice =
        usingDeviceProfile ?? state.usingDeviceProfile;
    if (targetUsingDevice && _profiles != null) {
      // `notify: false`: el controlador ya aplicó el DSP con este mismo estado;
      // reemitir el perfil activo reconstruiría la cadena una segunda vez.
      await _profiles.saveCurrent(target, notify: false);
      return;
    }
    _globalConfig = target;
    final String bands = target.bands
        .map((double gain) => gain.toStringAsFixed(2))
        .join(',');
    // Notificar aquí haría que el selector de salida reaplicara `audio-device`
    // en mpv: el EQ no cambia la salida, así que las escrituras son silentes.
    // Omitir valores idénticos evita reconstrucciones innecesarias al arrastrar.
    await _setIfChanged(AppConstants.keyEqConfig, target.serialize());
    await _setIfChanged(AppConstants.keyEqPreset, targetPreset);
    await _setIfChanged(AppConstants.keyEqCustomBands, bands);
    final String preamp = target.preampDb.toStringAsFixed(4);
    if (_settings.stringOr(AppConstants.keyEqCustomPreamp, '') != preamp) {
      await _settings.setString(
        AppConstants.keyEqCustomPreamp,
        preamp,
        notify: false,
      );
    }
  }

  static List<double> _parseBands(String raw) {
    final int length = AppConstants.eqBands.length;
    if (raw.isEmpty) return List<double>.filled(length, 0);
    final List<double> parsed = raw
        .split(',')
        .map((String value) => double.tryParse(value.trim()) ?? 0)
        .toList(growable: false);
    return List<double>.generate(
      length,
      (int index) => index < parsed.length
          ? parsed[index].clamp(AppConstants.eqMinGain, AppConstants.eqMaxGain)
          : 0,
    );
  }

  /// Traslada las ganancias al nuevo conjunto de frecuencias por proximidad.
  static List<double> _remapBands(
    List<double> oldBands,
    List<double> oldFrequencies,
    List<double> newFrequencies,
  ) {
    return List<double>.generate(newFrequencies.length, (int i) {
      if (i < oldBands.length &&
          i < oldFrequencies.length &&
          (oldFrequencies[i] - newFrequencies[i]).abs() < 0.05) {
        return oldBands[i];
      }
      int best = -1;
      double distance = double.infinity;
      for (int j = 0; j < oldFrequencies.length && j < oldBands.length; j++) {
        final double d = (oldFrequencies[j] - newFrequencies[i]).abs();
        if (d < distance) {
          distance = d;
          best = j;
        }
      }
      return best >= 0 ? oldBands[best] : 0;
    });
  }

  @override
  void dispose() {
    _controllerDisposed = true;
    _engine.audioFilterDegraded.removeListener(_dspDegradedListener);
    // Si el usuario cierra la pantalla justo después de soltar un deslizador,
    // el temporizador aún no ha guardado el último valor: lo persistimos ahora.
    // No reaplicamos el DSP aquí: una invalidación del provider creará otro
    // controlador que aplicará su propia configuración al cargar.
    final Timer? timer = _dspDebounce;
    if (timer != null) {
      _dspDebounce = null;
      if (timer.isActive) timer.cancel();
      // Capturamos el estado antes de llamar a `super.dispose()`: el notifier
      // ya no debe leerse después de liberarse.
      final EqualizerConfig config = state.config;
      final String preset = state.selectedPreset;
      final bool usingDeviceProfile = state.usingDeviceProfile;
      unawaited(
        _persistConfig(
          config: config,
          preset: preset,
          usingDeviceProfile: usingDeviceProfile,
        ),
      );
    }
    unawaited(_profileSub?.cancel());
    super.dispose();
  }

  Future<void> _refreshPresets({required String selected}) async {
    final List<EqPresetRow> rows = await _dao.getAll();
    state = state.copyWith(
      presets: rows.map(EqualizerPreset.fromRow).toList(growable: false),
      selectedPreset: selected,
    );
  }

  static EqualizerPreset? _presetByName(
    List<EqualizerPreset> presets,
    String name, {
    bool caseInsensitive = false,
  }) {
    final String target = caseInsensitive ? name.toLowerCase() : name;
    for (final EqualizerPreset preset in presets) {
      final String candidate = caseInsensitive
          ? preset.name.toLowerCase()
          : preset.name;
      if (candidate == target) return preset;
    }
    return null;
  }

  static bool _sameConfig(EqualizerConfig a, EqualizerConfig b) =>
      a.serialize() == b.serialize();

  static bool _sameFilter(ParametricFilter a, ParametricFilter b) =>
      a.enabled == b.enabled &&
      a.type == b.type &&
      (a.frequencyHz - b.frequencyHz).abs() < 1e-9 &&
      (a.gainDb - b.gainDb).abs() < 1e-9 &&
      (a.q - b.q).abs() < 1e-9;

  static bool _sameSub(SubHarmonicSettings a, SubHarmonicSettings b) =>
      a.enabled == b.enabled &&
      (a.mix - b.mix).abs() < 1e-9 &&
      (a.crossoverHz - b.crossoverHz).abs() < 1e-9;
}
