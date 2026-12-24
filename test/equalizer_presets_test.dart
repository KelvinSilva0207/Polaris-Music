import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:polaris_music/core/constants/app_constants.dart';
import 'package:polaris_music/core/database/app_database.dart';
import 'package:polaris_music/core/models/equalizer_config.dart';
import 'package:polaris_music/core/models/equalizer_preset.dart';
import 'package:polaris_music/core/services/audio_engine_service.dart';
import 'package:polaris_music/core/utils/equalizer_dsp.dart';
import 'package:polaris_music/features/equalizer/domain/equalizer_controller.dart';

import 'support/fake_settings_service.dart';

class _SilentPlatformPlayer extends PlatformPlayer {
  _SilentPlatformPlayer() : super(configuration: const PlayerConfiguration());
}

class _RecordingEngine extends AudioEngineService {
  _RecordingEngine()
    : super(player: Player(platformPlayer: _SilentPlatformPlayer()));

  final List<String> filters = <String>[];
  final ValueNotifier<bool> degraded = ValueNotifier<bool>(false);

  @override
  bool get dspAvailable => true;

  @override
  ValueListenable<bool> get audioFilterDegraded => degraded;

  @override
  Future<void> setAudioFilter(
    String filter, {
    List<String> fallbacks = const <String>[],
  }) async {
    filters.add(filter);
  }
}

Future<void> _pump() => Future<void>.delayed(const Duration(milliseconds: 230));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late FakeSettingsService settings;
  late _RecordingEngine engine;
  late EqualizerController controller;

  Future<void> build({bool load = true, bool autoDispose = true}) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    settings = FakeSettingsService();
    engine = _RecordingEngine();
    controller = EqualizerController(db.eqDao, settings, engine);
    if (autoDispose) addTearDown(controller.dispose);
    addTearDown(db.close);
    if (load) await controller.load();
  }

  EqualizerPreset presetNamed(String name) => controller.state.presets
      .firstWhere((EqualizerPreset p) => p.name == name);

  test(
    'los presets de fábrica existen y editar no modifica el original',
    () async {
      await build();
      await controller.setEnabled(true);

      expect(controller.state.loaded, isTrue);
      expect(controller.state.selectedPreset, 'Flat');
      expect(controller.state.presets, hasLength(8));
      for (final EqualizerPreset preset in controller.state.presets) {
        expect(preset.isBuiltIn, isTrue, reason: preset.name);
      }

      await controller.applyPreset('Rock');
      expect(controller.state.selectedPreset, 'Rock');
      expect(controller.state.bands.first, closeTo(5, 0.001));
      expect(settings.stringOr(AppConstants.keyEqPreset, ''), 'Rock');
      expect(engine.filters.last, contains('equalizer=f=31:t=q:w=1:g=5.00'));

      final EqPresetRow? original = await db.eqDao.byName('Rock');
      await controller.setBand(0, 9);
      await _pump();

      expect(controller.state.selectedPreset, kEqualizerCustomPreset);
      expect(controller.state.bands.first, closeTo(9, 0.001));
      expect(
        settings.stringOr(AppConstants.keyEqPreset, ''),
        kEqualizerCustomPreset,
      );
      final EqPresetRow? afterEdit = await db.eqDao.byName('Rock');
      expect(afterEdit!.bandsJson, original!.bandsJson);
      expect(afterEdit.isBuiltIn, isTrue);
      expect(
        EqualizerConfig.deserialize(
          settings.stringOr(AppConstants.keyEqConfig, ''),
        ).bands.first,
        closeTo(9, 0.001),
      );

      // Volver a aplicar el preset restaura su curva original.
      await controller.applyPreset('Rock');
      expect(controller.state.bands.first, closeTo(5, 0.001));
      expect(controller.state.selectedPreset, 'Rock');
    },
  );

  test('guardar perfil persiste nombre y curva, y protege fábrica', () async {
    await build();
    await controller.applyPreset('Jazz');
    await controller.setBand(0, 8);
    await _pump();

    expect(await controller.saveAs('  '), PresetSaveResult.emptyName);
    expect(
      await controller.saveAs(kEqualizerCustomPreset),
      PresetSaveResult.reservedName,
    );
    expect(await controller.saveAs('rock'), PresetSaveResult.reservedName);
    expect((await db.eqDao.byName('Rock'))!.bandsJson, originalRockBands);

    final PresetSaveResult saved = await controller.saveAs('Mi firma');
    expect(saved, PresetSaveResult.saved);
    expect(controller.state.selectedPreset, 'Mi firma');
    expect(settings.stringOr(AppConstants.keyEqPreset, ''), 'Mi firma');
    final EqPresetRow? row = await db.eqDao.byName('Mi firma');
    expect(row, isNotNull);
    expect(row!.isBuiltIn, isFalse);
    expect(
      EqualizerConfig.deserialize(row.configJson!).bands.first,
      closeTo(8, 0.001),
    );

    // Guardar con el mismo nombre pide confirmación y no pisa sin permiso.
    expect(await controller.saveAs('mi firma'), PresetSaveResult.conflict);
    expect(
      EqualizerConfig.deserialize(
        (await db.eqDao.byName('Mi firma'))!.configJson!,
      ).bands.first,
      closeTo(8, 0.001),
    );
    await controller.setBand(0, -3);
    await _pump();
    expect(
      await controller.saveAs('mi firma', overwrite: true),
      PresetSaveResult.overwritten,
    );
    expect(
      EqualizerConfig.deserialize(
        (await db.eqDao.byName('Mi firma'))!.configJson!,
      ).bands.first,
      closeTo(-3, 0.001),
    );

    // Un temporizador pendiente no debe pisar lo recién guardado.
    await controller.setBand(0, 4);
    expect(await controller.saveAs('Otra'), PresetSaveResult.saved);
    await _pump();
    expect(
      EqualizerConfig.deserialize((await db.eqDao.byName('Otra'))!.configJson!)
          .bands
          .first,
      closeTo(4, 0.001),
    );
  });

  test(
    'renombrar, duplicar y eliminar respeta fábrica y persistencia',
    () async {
      await build();
      await controller.setEnabled(true);
      await controller.applyPreset('Vocal');
      expect(await controller.saveAs('Voz'), PresetSaveResult.saved);
      EqualizerPreset custom = presetNamed('Voz');

      expect(
        await controller.renamePreset(presetNamed('Rock'), 'Rock 2'),
        PresetActionResult.builtIn,
      );
      expect(
        await controller.renamePreset(custom, '  '),
        PresetActionResult.emptyName,
      );
      expect(
        await controller.renamePreset(custom, 'Flat'),
        PresetActionResult.reservedName,
      );
      expect(
        await controller.renamePreset(custom, kEqualizerCustomPreset),
        PresetActionResult.reservedName,
      );
      expect(
        await controller.renamePreset(custom, 'Voz'),
        PresetActionResult.ok,
      );

      final PresetActionResult renamed = await controller.renamePreset(
        custom,
        'Voz clara',
      );
      expect(renamed, PresetActionResult.ok);
      expect(controller.state.selectedPreset, 'Voz clara');
      expect(settings.stringOr(AppConstants.keyEqPreset, ''), 'Voz clara');
      expect(await db.eqDao.byName('Voz'), isNull);
      final EqPresetRow? renamedRow = await db.eqDao.byName('Voz clara');
      expect(renamedRow, isNotNull);
      expect(renamedRow!.configJson, isNotNull);

      // Duplicar una fábrica crea una copia propia seleccionada; original intacto.
      final String? copyName = await controller.duplicatePreset(
        presetNamed('Rock'),
      );
      expect(copyName, 'Rock (copia)');
      expect(controller.state.selectedPreset, 'Rock (copia)');
      expect(engine.filters.last, contains('equalizer=f=31:t=q:w=1:g=5.00'));
      final EqPresetRow? copyRow = await db.eqDao.byName('Rock (copia)');
      expect(copyRow, isNotNull);
      expect(copyRow!.isBuiltIn, isFalse);
      expect(copyRow.bandsJson, (await db.eqDao.byName('Rock'))!.bandsJson);

      // Un segundo duplicado usa un nombre libre.
      expect(
        await controller.duplicatePreset(presetNamed('Rock')),
        'Rock (copia) 2',
      );
      expect(
        await controller.renamePreset(
          presetNamed('Voz clara'),
          'Rock (copia) 2',
        ),
        PresetActionResult.duplicateName,
      );

      // Eliminar una fábrica no hace nada; eliminar la seleccionada vuelve a Flat.
      await controller.deletePreset(presetNamed('Rock'));
      expect(await db.eqDao.byName('Rock'), isNotNull);
      final int before = controller.state.presets.length;
      await controller.deletePreset(presetNamed('Rock (copia) 2'));
      expect(controller.state.presets, hasLength(before - 1));
      expect(controller.state.selectedPreset, 'Flat');
      expect(controller.state.config.isFlat, isTrue);
      expect(settings.stringOr(AppConstants.keyEqPreset, ''), 'Flat');
      expect(await db.eqDao.byName('Rock (copia) 2'), isNull);
    },
  );

  test(
    'la configuración y los perfiles se recuperan en el siguiente arranque',
    () async {
      await build(autoDispose: false);
      await controller.setEnabled(true);
      await controller.applyPreset('Electronic');
      await controller.setBand(2, 6);
      await controller.setPreamp(-3);
      await _pump();
      expect(await controller.saveAs('Nocturno'), PresetSaveResult.saved);

      final String savedConfig = settings.stringOr(
        AppConstants.keyEqConfig,
        '',
      );
      controller.dispose();

      final _RecordingEngine secondEngine = _RecordingEngine();
      final EqualizerController second = EqualizerController(
        db.eqDao,
        settings,
        secondEngine,
      );
      addTearDown(second.dispose);
      await second.load();

      expect(second.state.selectedPreset, 'Nocturno');
      expect(
        second.state.presets.any((EqualizerPreset p) => p.name == 'Nocturno'),
        isTrue,
      );
      expect(second.state.bands[2], closeTo(6, 0.001));
      expect(second.state.preampDb, closeTo(-3, 0.001));
      expect(second.state.config.serialize(), savedConfig);
      expect(
        secondEngine.filters.last,
        contains('equalizer=f=125:t=q:w=1:g=6.00'),
      );
    },
  );

  test('restablecer bandas conserva preamp, sub, modo y diseño', () async {
    await build();
    await controller.applyPreset('Bass Boost');
    await controller.setPreamp(-2);
    await controller.setSub(enabled: true, mix: 0.2, crossoverHz: 100);
    await _pump();
    expect(controller.state.bands.first, greaterThan(0));

    await controller.resetBands();

    expect(controller.state.bands.every((double g) => g == 0), isTrue);
    expect(controller.state.frequencies, AppConstants.eqBands);
    expect(controller.state.preampDb, closeTo(-2, 0.001));
    expect(controller.state.sub.enabled, isTrue);
    expect(controller.state.sub.mix, closeTo(0.2, 0.001));
    expect(controller.state.selectedPreset, kEqualizerCustomPreset);
    final EqualizerConfig persisted = EqualizerConfig.deserialize(
      settings.stringOr(AppConstants.keyEqConfig, ''),
    );
    expect(persisted.bands.every((double g) => g == 0), isTrue);
    expect(persisted.preampDb, closeTo(-2, 0.001));

    // En modo paramétrico se anulan las ganancias sin perder frecuencia/Q/tipo.
    await controller.setMode(EqMode.parametric);
    await controller.setParametricFilter(
      0,
      controller.state.filters.first.copyWith(
        frequencyHz: 420,
        gainDb: 7,
        q: 2.5,
      ),
    );
    await _pump();
    await controller.resetBands();
    expect(controller.state.mode, EqMode.parametric);
    expect(controller.state.filters.first.gainDb, 0);
    expect(controller.state.filters.first.frequencyHz, 420);
    expect(controller.state.filters.first.q, closeTo(2.5, 0.001));
    expect(controller.state.preampDb, closeTo(-2, 0.001));

    await controller.reset();
    expect(controller.state.config.isFlat, isTrue);
    expect(controller.state.selectedPreset, 'Flat');
    expect(controller.state.preampDb, 0);
    expect(controller.state.sub.enabled, isFalse);
    expect(settings.stringOr(AppConstants.keyEqPreset, ''), 'Flat');
  });

  test('extremos, NaN y anti-clip no generan cadenas inválidas', () async {
    await build();
    expect(engine.filters.last, '');
    await controller.setEnabled(true);
    await controller.setBand(0, 99);
    await controller.setPreamp(99);
    await _pump();

    expect(controller.state.bands.first, AppConstants.eqMaxGain);
    expect(controller.state.preampDb, AppConstants.eqMaxGain);
    final String extreme = engine.filters.last;
    expect(extreme, startsWith('lavfi=[volume='));
    expect(extreme, contains('equalizer=f=31:t=q:w=1:g=12.00'));
    expect(extreme, endsWith('alimiter=limit=0.89:level=0]'));
    expect(extreme, isNot(contains('NaN')));
    expect(extreme, isNot(contains('Infinity')));
    final double requested = double.parse(
      RegExp(r'volume=(-?[0-9.]+)dB').firstMatch(extreme)!.group(1)!,
    );
    expect(
      requested,
      greaterThanOrEqualTo(-AppConstants.antiClipMaxAttenuationDb),
    );
    final double auto = EqualizerDsp.antiClipGainDb(
      gains: controller.state.bands,
      preampDb: controller.state.preampDb,
    );
    expect(auto, greaterThanOrEqualTo(-AppConstants.antiClipMaxAttenuationDb));

    await controller.setBand(0, double.nan);
    await controller.setPreamp(double.nan);
    await controller.setParametricFilter(
      0,
      controller.state.filters.first.copyWith(
        frequencyHz: double.infinity,
        gainDb: double.nan,
        q: 0,
      ),
    );
    await _pump();
    expect(controller.state.bands.first, AppConstants.eqMaxGain);
    expect(controller.state.preampDb, AppConstants.eqMaxGain);
    expect(controller.state.filters.first.frequencyHz.isFinite, isTrue);
    expect(controller.state.filters.first.gainDb.isFinite, isTrue);
    expect(
      controller.state.filters.first.q,
      greaterThanOrEqualTo(AppConstants.eqMinQ),
    );

    final int filtersBefore = engine.filters.length;
    await controller.setBand(0, AppConstants.eqMaxGain);
    await controller.setPreamp(AppConstants.eqMaxGain);
    await controller.setEnabled(true);
    await _pump();
    expect(engine.filters, hasLength(filtersBefore));

    await controller.setEnabled(false);
    expect(engine.filters.last, '');
    final int afterDisable = engine.filters.length;
    await controller.setEnabled(false);
    expect(engine.filters, hasLength(afterDisable));
    expect(controller.state.enabled, isFalse);
    expect(settings.boolOr(AppConstants.keyEqEnabled), isFalse);
  });
}

const String originalRockBands = '5.0,3.0,1.0,-1.0,-2.0,-1.0,2.0,3.0,4.0,4.0';
