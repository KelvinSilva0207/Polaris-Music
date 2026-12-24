import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';

import 'replay_gain_tags.dart';

/// Resultado de una única lectura de etiquetas de audio.
///
/// [metadata] conserva la misma proyección que `readMetadata()` del lector y
/// [replayGain] es null cuando el formato no está cubierto.
class AudioTagSnapshot {
  const AudioTagSnapshot({required this.metadata, required this.replayGain});

  final AudioMetadata metadata;
  final ReplayGainTags? replayGain;
}

/// Lector de bajo nivel. Se puede inyectar en pruebas para contar lecturas.
typedef RawTagReader = Object Function(File file, {bool getImage});

/// Lee metadatos comunes y ReplayGain con una sola llamada a
/// `readAllMetadata()` del lector instalado.
///
/// La proyección a [AudioMetadata] replica el mapeo de `readMetadata()` de
/// `audio_metadata_reader` 1.8.1 para no alterar metadatos existentes.
AudioTagSnapshot readAudioTagSnapshot(
  File file, {
  required bool getImage,
  RawTagReader reader = readAllMetadata,
}) {
  final Object tag = reader(file, getImage: getImage);
  return AudioTagSnapshot(
    metadata: _commonMetadata(file, tag),
    replayGain: ReplayGainTags.supportsFile(file.path)
        ? ReplayGainTags.fromMetadata(tag)
        : null,
  );
}

AudioMetadata _commonMetadata(File file, Object tag) {
  switch (tag) {
    case ApeMetadata m:
      final AudioMetadata metadata = AudioMetadata(
        file: file,
        album: m.album,
        albumArtist: m.albumArtist,
        artist: m.artist,
        bitrate: m.bitrate,
        discNumber: m.discNumber,
        duration: m.duration,
        language: _first(m.language),
        lyrics: m.lyric,
        sampleRate: m.sampleRate,
        title: m.title,
        totalDisc: m.discTotal,
        trackNumber: m.trackNumber,
        trackTotal: m.trackTotal,
        year: m.date,
      );
      metadata.genres = m.genres;
      metadata.pictures = m.pictures;
      metadata.performers.addAll(m.performer);
      return metadata;
    case Mp3Metadata m:
      final AudioMetadata metadata = AudioMetadata(
        file: file,
        album: m.album,
        artist: m.bandOrOrchestra ?? m.leadPerformer ?? m.originalArtist,
        bitrate: m.bitrate,
        duration: m.duration,
        language: m.languages,
        lyrics: m.lyric,
        sampleRate: m.samplerate,
        title: m.songName,
        totalDisc: m.totalDics,
        trackNumber: m.trackNumber,
        trackTotal: m.trackTotal,
        year: DateTime(m.originalReleaseYear ?? m.year ?? 0),
        discNumber: m.discNumber,
      );
      metadata.pictures = m.pictures;
      metadata.genres = m.genres;
      final String? guestArtist = m.customMetadata['GUEST ARTIST'];
      if (guestArtist != null) {
        metadata.performers.addAll(guestArtist.split('/'));
      }
      return metadata;
    case VorbisMetadata m:
      final AudioMetadata metadata = AudioMetadata(
        file: file,
        album: _first(m.album),
        albumArtist: _first(m.albumArtist),
        artist: _first(m.artist),
        bitrate: m.bitrate,
        discNumber: m.discNumber,
        duration: m.duration,
        language: _first(m.language),
        lyrics: m.lyric,
        sampleRate: m.sampleRate,
        title: _first(m.title),
        totalDisc: m.discTotal,
        trackNumber: _first(m.trackNumber),
        trackTotal: m.trackTotal,
        year: _first(m.date),
      );
      metadata.genres = m.genres;
      metadata.pictures = m.pictures;
      metadata.performers.addAll(m.performer);
      return metadata;
    case Mp4Metadata m:
      final AudioMetadata metadata = AudioMetadata(
        file: file,
        album: m.album,
        artist: m.artist,
        bitrate: m.bitrate,
        discNumber: m.discNumber,
        duration: m.duration,
        language: null,
        lyrics: m.lyrics,
        sampleRate: m.sampleRate,
        title: m.title,
        totalDisc: m.totalDiscs,
        trackNumber: m.trackNumber,
        trackTotal: m.totalTracks,
        year: m.year,
      );
      if (m.picture != null) {
        metadata.pictures.add(m.picture!);
      }
      if (m.genre != null) {
        metadata.genres.add(m.genre!);
      }
      metadata.chapters = List<Chapter>.of(m.chapters);
      return metadata;
    case RiffMetadata m:
      final AudioMetadata metadata = AudioMetadata(
        file: file,
        album: m.album,
        artist: m.artist,
        bitrate: m.bitrate,
        duration: m.duration,
        language: null,
        lyrics: null,
        sampleRate: m.samplerate,
        title: m.title,
        totalDisc: null,
        trackNumber: m.trackNumber,
        trackTotal: null,
        year: m.year,
        discNumber: null,
      );
      metadata.pictures = m.pictures;
      metadata.genres = m.genre != null ? <String>[m.genre!] : <String>[];
      return metadata;
    default:
      throw StateError('Tipo de etiquetas no soportado: ${tag.runtimeType}');
  }
}

T? _first<T>(List<T> values) => values.isEmpty ? null : values.first;
