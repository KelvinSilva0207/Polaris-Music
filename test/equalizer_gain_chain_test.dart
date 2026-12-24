import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/core/constants/app_constants.dart';
import 'package:polaris_music/core/models/equalizer_config.dart';
import 'package:polaris_music/core/utils/equalizer_dsp.dart';
import 'package:polaris_music/core/utils/frequency_response.dart';
import 'package:polaris_music/core/utils/replay_gain.dart';

double _subBoostDb(SubHarmonicSettings sub) =>
    sub.enabled ? 20 * math.log(1 + sub.mix.clamp(0.0, 0.35)) / math.ln10 : 0;

double _peakAfterAuto({required EqualizerConfig config}) {
  final double subBoost = _subBoostDb(config.sub);
  final double auto = EqualizerDsp.antiClipGainDb(
    gains: config.bands,
    frequencies: config.frequencies,
    preampDb: config.preampDb,
    mode: config.mode,
    filters: config.filters,
    subBoostDb: subBoost,
  );
  return FrequencyResponse.peakDb(config, includePreamp: true) +
      subBoost +
      auto;
}

String _chain(EqualizerConfig config) => EqualizerDsp.buildFilter(
  enabled: true,
  gains: config.bands,
  frequencies: config.frequencies,
  preampDb: config.preampDb,
  mode: config.mode,
  filters: config.filters,
  sub: config.sub,
);

void main() {
  test('ReplayGain positivo y negativo respeta el rango 0..100', () {
    // +6.0206 dB ≈ x2; +3 dB ≈ x1.414; -6.0206 dB ≈ x0.5.
    expect(
      ReplayGain.effectiveVolume(baseVolume: 0.5, gainDb: 6.0206),
      closeTo(100, 0.05),
    );
    expect(
      ReplayGain.effectiveVolume(baseVolume: 0.5, gainDb: 3),
      closeTo(70.63, 0.05),
    );
    expect(ReplayGain.effectiveVolume(baseVolume: 0.8, gainDb: 6.0206), 100);
    expect(
      ReplayGain.effectiveVolume(baseVolume: 0.8, gainDb: -6.0206),
      closeTo(40, 0.05),
    );
    expect(ReplayGain.effectiveVolume(baseVolume: 0.8, gainDb: 10000), 100);
    expect(ReplayGain.effectiveVolume(baseVolume: 0.8, gainDb: -10000), 0);
  });

  test('preamp positivo y negativo con bandas', () {
    const EqualizerConfig positive = EqualizerConfig(
      preampDb: 6,
      bands: <double>[3, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    );
    final String positiveChain = _chain(positive);
    expect(positiveChain, contains('alimiter=limit=0.89:level=0'));
    expect(_peakAfterAuto(config: positive), closeTo(-1, 0.35));
    // El volumen del preamp se compensa: queda un volumen negativo antes de
    // las bandas y el limitador al final.
    final int volumeAt = positiveChain.indexOf('volume=');
    final int filterAt = positiveChain.indexOf('equalizer=');
    final int limiterAt = positiveChain.indexOf('alimiter=');
    expect(volumeAt, lessThan(filterAt));
    expect(filterAt, lessThan(limiterAt));
    expect(
      positiveChain.substring(volumeAt, volumeAt + 10),
      startsWith('volume=-'),
    );

    const EqualizerConfig negative = EqualizerConfig(
      preampDb: -6,
      bands: <double>[6, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    );
    final String negativeChain = _chain(negative);
    expect(negativeChain, contains('volume=-6.00dB'));
    expect(negativeChain, contains('alimiter=limit=0.89:level=0'));
    expect(_peakAfterAuto(config: negative), lessThanOrEqualTo(0.01));
  });

  test('bandas positivas simultáneas activan margen y limitador', () {
    const EqualizerConfig bands = EqualizerConfig(
      bands: <double>[9, 12, 12, 10, 8, 7, 6, 5, 4, 3],
    );
    final String chain = _chain(bands);
    expect(chain, contains('volume=-'));
    expect(chain, contains('alimiter=limit=0.89:level=0'));
    expect(_peakAfterAuto(config: bands), closeTo(-1, 0.35));
    expect('alimiter='.allMatches(chain).length, 1);
    expect('equalizer=f='.allMatches(chain).length, 10);
  });

  test('sub-armónico activo suma refuerzo y un único limitador final', () {
    const EqualizerConfig sub = EqualizerConfig(
      sub: SubHarmonicSettings(enabled: true, mix: 0.35, crossoverHz: 90),
    );
    final String chain = _chain(sub);
    final double boost = _subBoostDb(sub.sub);
    expect(boost, closeTo(2.606, 0.01));
    expect(chain, contains('asplit=2'));
    expect(chain, contains('amix=inputs=2:duration=first:normalize=0'));
    expect(chain, contains('alimiter=limit=0.89:level=0'));
    expect('alimiter='.allMatches(chain).length, 1);
    expect(_peakAfterAuto(config: sub), closeTo(-1, 0.35));
    // El limitador va después de la rama sub-armónica.
    expect(chain.indexOf('asplit=2'), lessThan(chain.indexOf('alimiter=')));
  });

  test('combinación extrema alcanza el tope de 24 dB: límite explícito', () {
    const EqualizerConfig extreme = EqualizerConfig(
      preampDb: 12,
      bands: <double>[12, 12, 12, 12, 12, 12, 12, 12, 12, 12],
      sub: SubHarmonicSettings(enabled: true, mix: 0.35, crossoverHz: 90),
    );
    final double subBoost = _subBoostDb(extreme.sub);
    final double auto = EqualizerDsp.antiClipGainDb(
      gains: extreme.bands,
      frequencies: extreme.frequencies,
      preampDb: extreme.preampDb,
      subBoostDb: subBoost,
    );
    expect(auto, -AppConstants.antiClipMaxAttenuationDb);
    final double preLimiterPeak = _peakAfterAuto(config: extreme);
    // Con el tope de 24 dB la señal estimada puede seguir por encima de 0 dBFS
    // antes del limitador; el limitador de muestra lo acota a 0.89, pero no
    // garantiza ausencia de clipping entre muestras ni de saturación percibida.
    expect(preLimiterPeak, greaterThan(0));
    final String chain = _chain(extreme);
    expect('alimiter=limit=0.89:level=0'.allMatches(chain).length, 1);
    expect('asplit=2'.allMatches(chain).length, 1);
    expect(chain.endsWith('alimiter=limit=0.89:level=0]'), isTrue);
  });

  test('preamp positivo sin bandas conserva la ganancia y añade limitador', () {
    const EqualizerConfig preampOnly = EqualizerConfig(preampDb: 12);
    final String chain = _chain(preampOnly);
    expect(chain, 'lavfi=[volume=12.00dB,alimiter=limit=0.89:level=0]');
    expect('alimiter='.allMatches(chain).length, 1);
    expect(chain.contains('equalizer='), isFalse);
    // +12 dB sobre una fuente a 0 dBFS puede superar el fondo de escala: el
    // limitador acota el pico de muestra sin cancelar la ganancia pedida para
    // señales por debajo del techo.
    expect(math.pow(10, 12 / 20).toDouble(), greaterThan(1));
  });

  test('preamp negativo sin bandas no lleva limitador', () {
    const EqualizerConfig preampOnly = EqualizerConfig(preampDb: -6);
    final String chain = _chain(preampOnly);
    expect(chain, 'lavfi=[volume=-6.00dB]');
    expect(chain.contains('alimiter'), isFalse);
  });

  test(
    'preamp positivo con ReplayGain positivo y con bandas queda protegido',
    () {
      // ReplayGain +6.02 dB sobre base 0.8: el volumen de mpv se limita a 100.
      expect(ReplayGain.effectiveVolume(baseVolume: 0.8, gainDb: 6.0206), 100);
      final String preampOnly = _chain(const EqualizerConfig(preampDb: 8));
      expect(preampOnly, startsWith('lavfi=[volume=8.00dB'));
      expect(preampOnly, endsWith('alimiter=limit=0.89:level=0]'));

      const EqualizerConfig both = EqualizerConfig(
        preampDb: 8,
        bands: <double>[6, 0, 0, 0, 0, 0, 0, 0, 0, 0],
      );
      expect('alimiter='.allMatches(_chain(both)).length, 1);
      expect(_peakAfterAuto(config: both), closeTo(-1, 0.35));
    },
  );

  test('preamp con valores inválidos o extremos se normaliza', () {
    expect(_chain(const EqualizerConfig(preampDb: double.nan)), '');
    expect(_chain(const EqualizerConfig(preampDb: double.infinity)), '');
    expect(
      _chain(const EqualizerConfig(preampDb: 99)),
      'lavfi=[volume=12.00dB,alimiter=limit=0.89:level=0]',
    );
    expect(
      _chain(const EqualizerConfig(preampDb: -99)),
      'lavfi=[volume=-12.00dB]',
    );
  });

  test('filtros paramétricos positivos también reciben anti-clip', () {
    const EqualizerConfig parametric = EqualizerConfig(
      mode: EqMode.parametric,
      preampDb: 0,
      filters: <ParametricFilter>[
        ParametricFilter(frequencyHz: 80, gainDb: 12, q: 4),
        ParametricFilter(frequencyHz: 1000, gainDb: 12, q: 4),
        ParametricFilter(frequencyHz: 8000, gainDb: 6, q: 1),
      ],
    );
    final String chain = _chain(parametric);
    expect(chain, contains('equalizer=f=80:t=q:w=4.00:g=12.00'));
    expect(chain, contains('alimiter=limit=0.89:level=0'));
    expect(_peakAfterAuto(config: parametric), closeTo(-1, 0.35));
    expect('alimiter='.allMatches(chain).length, 1);
  });
}
