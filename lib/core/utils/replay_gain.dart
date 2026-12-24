import 'dart:math' as math;

/// Etiqueta preferida cuando ReplayGain está activo.
///
/// [track] usa la ganancia de la pista y [album] la del álbum. En ambos casos
/// se conserva el respaldo a la otra etiqueta cuando falta la preferida.
enum ReplayGainMode { track, album }

/// Utilidades de ReplayGain.
///
/// ReplayGain se expresa en dB respecto a un objetivo de -18 LUFS (o -14 en
/// algunos servicios). Convertimos la ganancia a un factor lineal que se aplica
/// sobre el volumen del usuario.
class ReplayGain {
  ReplayGain._();

  /// Convierte dB a factor lineal: `10^(db/20)`.
  static double dbToLinear(double db) => math.pow(10, db / 20).toDouble();

  /// Volumen efectivo (0..100 para media_kit) aplicando la ganancia.
  ///
  /// [baseVolume] va de 0 a 1. Se recorta a [minPercent]..[maxPercent] para
  /// evitar silencios o distorsión por clipping.
  static double effectiveVolume({
    required double baseVolume,
    double? gainDb,
    double minPercent = 0,
    double maxPercent = 100,
  }) {
    final double base = baseVolume.isFinite
        ? baseVolume.clamp(0.0, 1.0).toDouble()
        : 0.0;
    if (gainDb == null || gainDb.isNaN || gainDb.isInfinite) {
      return (base * 100).clamp(minPercent, maxPercent).toDouble();
    }
    final double factor = dbToLinear(gainDb);
    final double scaled = base * factor * 100;
    if (!scaled.isFinite) {
      // Una etiqueta extrema no debe enviar NaN ni infinito al motor. Un
      // volumen base en cero sigue siendo silencio.
      final double fallback = base <= 0 ? minPercent : maxPercent;
      return fallback.clamp(minPercent, maxPercent).toDouble();
    }
    return scaled.clamp(minPercent, maxPercent).toDouble();
  }

  /// Interpreta etiquetas tipo `-7.50 dB`, `+2.1dB`, `-7.50` o `-7,50 dB`.
  ///
  /// Rechaza texto no numérico, NaN e infinito (incluido `1e999`).
  static double? parseTag(String? raw) {
    if (raw == null) return null;
    final RegExpMatch? match = RegExp(
      r'([+-]?(?:\d+(?:[.,]\d*)?|[.,]\d+)(?:[eE][+-]?\d+)?)',
    ).firstMatch(raw);
    if (match == null) return null;
    final double? value = double.tryParse(match.group(1)!.replaceAll(',', '.'));
    if (value == null || !value.isFinite) return null;
    return value;
  }

  /// Interpreta un pico lineal (`0.988`, `0,988`).
  ///
  /// Un pico negativo, NaN o infinito se considera inválido y devuelve null.
  static double? parsePeak(String? raw) {
    final double? value = parseTag(raw);
    if (value == null || value < 0) return null;
    return value;
  }

  /// Ganancia preferida: pista, con fallback a álbum.
  static double? preferred({
    double? trackGainDb,
    double? albumGainDb,
    bool preferAlbum = false,
  }) {
    if (preferAlbum) return albumGainDb ?? trackGainDb;
    return trackGainDb ?? albumGainDb;
  }
}
