import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/core/constants/app_constants.dart';
import 'package:polaris_music/core/models/equalizer_config.dart';
import 'package:polaris_music/core/utils/equalizer_dsp.dart';
import 'package:polaris_music/core/utils/replay_gain.dart';

/// Modelo de campana RBJ idéntico al que describe `FrequencyResponse`.
///
/// La prueba sintética procesa muestras reales con estas ecuaciones para medir
/// el pico de la cadena. No sustituye una medición con libmpv/FFmpeg: el
/// limitador se modela aquí de forma ideal (salida acotada al techo).
class _PeakingFilter {
  _PeakingFilter({
    required double frequencyHz,
    required double gainDb,
    double q = 1,
  }) {
    const double sr = AppConstants.dspSampleRate;
    final double w0 = 2 * math.pi * frequencyHz / sr;
    final double cw = math.cos(w0);
    final double sw = math.sin(w0);
    final double alpha = sw / (2 * q);
    final double a = math.pow(10, gainDb / 40).toDouble();
    final double a0 = 1 + alpha / a;
    final double b0 = 1 + alpha * a;
    final double b1 = -2 * cw;
    final double b2 = 1 - alpha * a;
    final double a1 = -2 * cw;
    final double a2 = 1 - alpha / a;
    _b0 = b0 / a0;
    _b1 = b1 / a0;
    _b2 = b2 / a0;
    _a1 = a1 / a0;
    _a2 = a2 / a0;
  }

  late final double _b0;
  late final double _b1;
  late final double _b2;
  late final double _a1;
  late final double _a2;
  double _x1 = 0;
  double _x2 = 0;
  double _y1 = 0;
  double _y2 = 0;

  double process(double x) {
    final double y = _b0 * x + _b1 * _x1 + _b2 * _x2 - _a1 * _y1 - _a2 * _y2;
    _x2 = _x1;
    _x1 = x;
    _y2 = _y1;
    _y1 = y;
    return y;
  }
}

const double _limiterCeiling = 0.89;

double _volumeDb(String chain) {
  final RegExpMatch? match = RegExp(r'volume=(-?[0-9.]+)dB').firstMatch(chain);
  return match == null ? 0 : double.parse(match.group(1)!);
}

/// Pico de una senoide sintética a [frequencyHz] tras el filtro y la ganancia
/// estática `volume` de la cadena. Se descartan 100 ms de transitorio.
double _measuredPeak({
  required double frequencyHz,
  required double amplitude,
  required double gainDb,
  _PeakingFilter? filter,
}) {
  const int warmup = 4800;
  const int measured = 4800;
  final double linearGain = math.pow(10, gainDb / 20).toDouble();
  double peak = 0;
  for (int i = 0; i < warmup + measured; i++) {
    final double sample =
        amplitude *
        math.sin(2 * math.pi * frequencyHz * i / AppConstants.dspSampleRate);
    final double filtered = filter == null ? sample : filter.process(sample);
    if (i >= warmup) {
      final double value = (filtered * linearGain).abs();
      if (value > peak) peak = value;
    }
  }
  return peak;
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
  test(
    'señal sintética: una banda +12 dB queda bajo -1 dB antes del limitador',
    () {
      const EqualizerConfig config = EqualizerConfig(
        bands: <double>[0, 0, 0, 0, 0, 12, 0, 0, 0, 0],
      );
      final String chain = _chain(config);
      expect('alimiter='.allMatches(chain).length, 1);

      final double preLimiter = _measuredPeak(
        frequencyHz: 1000,
        amplitude: 1,
        gainDb: _volumeDb(chain),
        filter: _PeakingFilter(frequencyHz: 1000, gainDb: 12),
      );
      expect(preLimiter, closeTo(0.891, 0.03));
      expect(preLimiter, lessThan(1));
      expect(math.min(preLimiter, _limiterCeiling), lessThanOrEqualTo(0.891));
    },
  );

  test('señal sintética: preamp +12 dB sin bandas se limita sin cancelar la ganancia', () {
    const EqualizerConfig config = EqualizerConfig(preampDb: 12);
    final String chain = _chain(config);
    expect(chain, 'lavfi=[volume=12.00dB,alimiter=limit=0.89:level=0]');

    // Señal ya caliente: sin limitador superaría el fondo de escala.
    final double hot = _measuredPeak(
      frequencyHz: 1000,
      amplitude: 0.5,
      gainDb: _volumeDb(chain),
    );
    expect(hot, closeTo(0.5 * math.pow(10, 12 / 20), 0.02));
    expect(hot, greaterThan(1));
    expect(math.min(hot, _limiterCeiling), lessThanOrEqualTo(_limiterCeiling));

    // Señal por debajo del techo: la ganancia pedida se conserva intacta.
    final double quiet = _measuredPeak(
      frequencyHz: 1000,
      amplitude: 0.1,
      gainDb: _volumeDb(chain),
    );
    expect(quiet, closeTo(0.1 * math.pow(10, 12 / 20), 0.01));
    expect(quiet, lessThan(_limiterCeiling));
  });

  test('señal sintética: preamp negativo no lleva limitador ni amplifica', () {
    const EqualizerConfig config = EqualizerConfig(preampDb: -6);
    final String chain = _chain(config);
    expect(chain, 'lavfi=[volume=-6.00dB]');
    expect(chain.contains('alimiter'), isFalse);

    final double peak = _measuredPeak(
      frequencyHz: 1000,
      amplitude: 1,
      gainDb: _volumeDb(chain),
    );
    expect(peak, closeTo(math.pow(10, -6 / 20), 0.005));
    expect(peak, lessThan(1));
  });

  test(
    'señal sintética: preamp + banda + ReplayGain positivo respeta el techo',
    () {
      const EqualizerConfig config = EqualizerConfig(
        preampDb: 12,
        bands: <double>[0, 0, 0, 0, 0, 12, 0, 0, 0, 0],
      );
      final String chain = _chain(config);
      expect('alimiter='.allMatches(chain).length, 1);

      final double preLimiter = _measuredPeak(
        frequencyHz: 1000,
        amplitude: 1,
        gainDb: _volumeDb(chain),
        filter: _PeakingFilter(frequencyHz: 1000, gainDb: 12),
      );
      final double volumePercent = ReplayGain.effectiveVolume(
        baseVolume: 0.8,
        gainDb: 6.0206,
      );
      expect(volumePercent, 100);
      final double afterLimiter =
          math.min(preLimiter, _limiterCeiling) * (volumePercent / 100);
      expect(afterLimiter, lessThanOrEqualTo(_limiterCeiling));

      // ReplayGain negativo reduce después del limitador; nunca añade ganancia.
      expect(
        ReplayGain.effectiveVolume(baseVolume: 0.8, gainDb: -6.0206),
        closeTo(40, 0.01),
      );
    },
  );

  test('señal sintética: campana Q=18 no se subestima en la rejilla', () {
    // 1031.6 Hz cae entre dos muestras de la rejilla logarítmica de 128 puntos.
    const double center = 1031.6;
    const EqualizerConfig config = EqualizerConfig(
      mode: EqMode.parametric,
      filters: <ParametricFilter>[
        ParametricFilter(frequencyHz: center, gainDb: 12, q: 18),
      ],
    );
    final double auto = EqualizerDsp.antiClipGainDb(
      gains: config.bands,
      frequencies: config.frequencies,
      mode: config.mode,
      filters: config.filters,
    );
    expect(auto, closeTo(-13, 0.2));

    final String chain = _chain(config);
    final double preLimiter = _measuredPeak(
      frequencyHz: center,
      amplitude: 1,
      gainDb: _volumeDb(chain),
      filter: _PeakingFilter(frequencyHz: center, gainDb: 12, q: 18),
    );
    expect(preLimiter, closeTo(0.891, 0.04));
    expect(preLimiter, lessThan(1));
  });
}
