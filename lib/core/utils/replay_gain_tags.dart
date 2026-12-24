import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart'
    show ApeMetadata, Mp3Metadata, VorbisMetadata, readAllMetadata;
import 'package:path/path.dart' as p;

import 'replay_gain.dart';

/// Etiquetas ReplayGain extraídas de un archivo de audio.
///
/// Las ganancias y los picos se guardan en `Tracks` en columnas nullable.
/// Una etiqueta ausente o inválida queda en null, nunca en cero.
class ReplayGainTags {
  const ReplayGainTags({
    this.trackGainDb,
    this.albumGainDb,
    this.trackPeak,
    this.albumPeak,
  });

  /// Resultado de una lectura correcta sin etiquetas ReplayGain.
  static const ReplayGainTags empty = ReplayGainTags();

  final double? trackGainDb;
  final double? albumGainDb;
  final double? trackPeak;
  final double? albumPeak;

  bool get isEmpty =>
      trackGainDb == null &&
      albumGainDb == null &&
      trackPeak == null &&
      albumPeak == null;

  /// Extensiones donde el lector instalado expone ReplayGain.
  ///
  /// - Vorbis comments: FLAC, OGG/Opus y WebM/Matroska.
  /// - ID3v2 `TXXX` y APEv2: MP3, APE y variantes detectadas por contenido.
  ///
  /// MP4/M4A, WAV y AIFF no lo exponen en `audio_metadata_reader` 1.8.1.
  static const Set<String> supportedExtensions = <String>{
    'mp3',
    'ape',
    'flac',
    'ogg',
    'oga',
    'opus',
    'webm',
    'mkv',
    'mka',
  };

  static bool supportsFile(String path) {
    final String extension = p.extension(path).replaceFirst('.', '');
    return supportedExtensions.contains(extension.toLowerCase());
  }

  /// Normaliza un mapa de etiquetas `clave -> valor`.
  ///
  /// Las claves se comparan sin distinguir mayúsculas. Una etiqueta ausente o
  /// inválida queda en null; nunca se convierte en cero.
  factory ReplayGainTags.fromTagMap(Map<String, String> rawTags) {
    final Map<String, String> tags = <String, String>{};
    for (final MapEntry<String, String> entry in rawTags.entries) {
      final String key = entry.key.trim().toUpperCase();
      if (key.isNotEmpty) tags[key] = entry.value;
    }
    return ReplayGainTags(
      trackGainDb: ReplayGain.parseTag(tags['REPLAYGAIN_TRACK_GAIN']),
      albumGainDb: ReplayGain.parseTag(tags['REPLAYGAIN_ALBUM_GAIN']),
      trackPeak: ReplayGain.parsePeak(tags['REPLAYGAIN_TRACK_PEAK']),
      albumPeak: ReplayGain.parsePeak(tags['REPLAYGAIN_ALBUM_PEAK']),
    );
  }

  /// Extrae ReplayGain del resultado de `readAllMetadata`.
  factory ReplayGainTags.fromMetadata(Object metadata) {
    switch (metadata) {
      case VorbisMetadata m:
        return ReplayGainTags(
          trackGainDb: _firstParsed(m.replayGainTrackGain, ReplayGain.parseTag),
          albumGainDb: _firstParsed(m.replayGainAlbumGain, ReplayGain.parseTag),
          trackPeak: _firstParsed(m.replayGainTrackPeak, ReplayGain.parsePeak),
          albumPeak: _firstParsed(m.replayGainAlbumPeak, ReplayGain.parsePeak),
        );
      case Mp3Metadata m:
        return ReplayGainTags.fromTagMap(m.customMetadata);
      case ApeMetadata m:
        return ReplayGainTags.fromTagMap(m.unknowns);
      default:
        // MP4/M4A y RIFF/AIFF no exponen estas etiquetas en el lector actual.
        return const ReplayGainTags();
    }
  }

  static double? _firstParsed(
    List<String> values,
    double? Function(String?) parser,
  ) {
    for (final String value in values) {
      final double? parsed = parser(value);
      if (parsed != null) return parsed;
    }
    return null;
  }
}

/// Lee ReplayGain de [file] con `audio_metadata_reader`.
///
/// Devuelve null si la extensión no está cubierta o si la lectura falla. El
/// escáner usa null para no borrar valores válidos ya guardados. Un resultado
/// no nulo con campos nulos indica una lectura correcta sin esas etiquetas.
ReplayGainTags? readReplayGainTags(File file) {
  if (!ReplayGainTags.supportsFile(file.path)) return null;
  try {
    final Object metadata = readAllMetadata(file, getImage: false);
    return ReplayGainTags.fromMetadata(metadata);
  } catch (_) {
    return null;
  }
}
