import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart'
    show ApeMetadata, AudioMetadata, Mp3Metadata, readAllMetadata, readMetadata;
import 'package:drift/drift.dart' show QueryRow, Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:polaris_music/core/database/app_database.dart';
import 'package:polaris_music/core/utils/audio_tag_snapshot.dart';
import 'package:polaris_music/core/models/track.dart';
import 'package:polaris_music/core/utils/replay_gain.dart';
import 'package:polaris_music/core/utils/replay_gain_tags.dart';
import 'package:polaris_music/features/library/data/library_scanner.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('Normalización de valores ReplayGain', () {
    test('acepta formatos numéricos habituales', () {
      expect(ReplayGain.parseTag('-7.50 dB'), closeTo(-7.5, 0.0001));
      expect(ReplayGain.parseTag('+2.1dB'), closeTo(2.1, 0.0001));
      expect(ReplayGain.parseTag('-7.50'), closeTo(-7.5, 0.0001));
      expect(ReplayGain.parseTag('-7,50 dB'), closeTo(-7.5, 0.0001));
      expect(ReplayGain.parseTag('  +0.50 dB  '), closeTo(0.5, 0.0001));
      expect(ReplayGain.parseTag('1.5e-1'), closeTo(0.15, 0.0001));
      expect(ReplayGain.parsePeak('0.988'), closeTo(0.988, 0.0001));
      expect(ReplayGain.parsePeak('0,97656'), closeTo(0.97656, 0.0001));
      expect(ReplayGain.parsePeak('0'), 0);
    });

    test('rechaza etiquetas inválidas, NaN e infinito', () {
      expect(ReplayGain.parseTag(null), isNull);
      expect(ReplayGain.parseTag(''), isNull);
      expect(ReplayGain.parseTag('sin datos'), isNull);
      expect(ReplayGain.parseTag('NaN'), isNull);
      expect(ReplayGain.parseTag('Infinity'), isNull);
      expect(ReplayGain.parseTag('-Infinity'), isNull);
      expect(ReplayGain.parseTag('1e999'), isNull);
      expect(ReplayGain.parsePeak('NaN'), isNull);
      expect(ReplayGain.parsePeak('Infinity'), isNull);
      expect(ReplayGain.parsePeak('-0.5'), isNull);
    });

    test(
      'normaliza claves sin distinguir mayúsculas y ausentes quedan null',
      () {
        final ReplayGainTags tags = ReplayGainTags.fromTagMap(<String, String>{
          'replaygain_track_gain': '-7.50 dB',
          'REPLAYGAIN_TRACK_PEAK': '0.988',
        });

        expect(tags.trackGainDb, closeTo(-7.5, 0.0001));
        expect(tags.trackPeak, closeTo(0.988, 0.0001));
        expect(tags.albumGainDb, isNull);
        expect(tags.albumPeak, isNull);
      },
    );

    test('mapea Mp3Metadata y ApeMetadata', () {
      final Mp3Metadata mp3 = Mp3Metadata();
      mp3.customMetadata['REPLAYGAIN_TRACK_GAIN'] = '-6.02 dB';
      mp3.customMetadata['REPLAYGAIN_TRACK_PEAK'] = '0.95';
      final ReplayGainTags fromMp3 = ReplayGainTags.fromMetadata(mp3);
      expect(fromMp3.trackGainDb, closeTo(-6.02, 0.0001));
      expect(fromMp3.trackPeak, closeTo(0.95, 0.0001));
      expect(fromMp3.albumGainDb, isNull);

      final ApeMetadata ape = ApeMetadata();
      ape.unknowns['REPLAYGAIN_ALBUM_GAIN'] = '-5.5 dB';
      ape.unknowns['REPLAYGAIN_ALBUM_PEAK'] = '0.87';
      final ReplayGainTags fromApe = ReplayGainTags.fromMetadata(ape);
      expect(fromApe.albumGainDb, closeTo(-5.5, 0.0001));
      expect(fromApe.albumPeak, closeTo(0.87, 0.0001));
    });
  });

  group('Lectura de etiquetas desde archivos', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('polaris-rg-tags-');
    });

    tearDown(() async {
      try {
        if (await temp.exists()) await temp.delete(recursive: true);
      } catch (_) {
        // Un temporal bloqueado no debe ocultar el resultado de la prueba.
      }
    });

    test('archivo con Track Gain y Track Peak', () async {
      final File file = File(p.join(temp.path, 'track.flac'));
      _writeFlac(file, <String>[
        'TITLE=Track',
        'REPLAYGAIN_TRACK_GAIN=-7.50 dB',
        'REPLAYGAIN_TRACK_PEAK=0.988',
      ]);

      final ReplayGainTags? tags = readReplayGainTags(file);

      expect(tags, isNotNull);
      expect(tags!.trackGainDb, closeTo(-7.5, 0.0001));
      expect(tags.trackPeak, closeTo(0.988, 0.0001));
      expect(tags.albumGainDb, isNull);
      expect(tags.albumPeak, isNull);
    });

    test('archivo con Album Gain y Album Peak', () async {
      final File file = File(p.join(temp.path, 'album.flac'));
      _writeFlac(file, <String>[
        'REPLAYGAIN_ALBUM_GAIN=-6.02 dB',
        'REPLAYGAIN_ALBUM_PEAK=0,97656',
      ]);

      final ReplayGainTags? tags = readReplayGainTags(file);

      expect(tags, isNotNull);
      expect(tags!.albumGainDb, closeTo(-6.02, 0.0001));
      expect(tags.albumPeak, closeTo(0.97656, 0.0001));
      expect(tags.trackGainDb, isNull);
      expect(tags.trackPeak, isNull);
    });

    test(
      'archivo con ambas modalidades y formatos numéricos distintos',
      () async {
        final File file = File(p.join(temp.path, 'ambas.flac'));
        _writeFlac(file, <String>[
          'REPLAYGAIN_TRACK_GAIN=+2,5 dB',
          'REPLAYGAIN_ALBUM_GAIN=-7.250',
          'REPLAYGAIN_TRACK_PEAK=9.88e-1',
          'REPLAYGAIN_ALBUM_PEAK=0.90',
        ]);

        final ReplayGainTags? tags = readReplayGainTags(file);

        expect(tags, isNotNull);
        expect(tags!.trackGainDb, closeTo(2.5, 0.0001));
        expect(tags.albumGainDb, closeTo(-7.25, 0.0001));
        expect(tags.trackPeak, closeTo(0.988, 0.0001));
        expect(tags.albumPeak, closeTo(0.9, 0.0001));
      },
    );

    test('archivo sin etiquetas ReplayGain devuelve campos null', () async {
      final File file = File(p.join(temp.path, 'sin-etiquetas.flac'));
      _writeFlac(file, <String>['TITLE=Sin ReplayGain', 'ARTIST=Artista']);

      final ReplayGainTags? tags = readReplayGainTags(file);

      expect(tags, isNotNull);
      expect(tags!.isEmpty, isTrue);
      expect(tags.trackGainDb, isNull);
      expect(tags.albumGainDb, isNull);
      expect(tags.trackPeak, isNull);
      expect(tags.albumPeak, isNull);
    });

    test('ignora etiquetas con NaN, infinito o texto inválido', () async {
      final File file = File(p.join(temp.path, 'invalidas.flac'));
      _writeFlac(file, <String>[
        'REPLAYGAIN_TRACK_GAIN=NaN',
        'REPLAYGAIN_ALBUM_GAIN=Infinity',
        'REPLAYGAIN_TRACK_PEAK=-Infinity',
        'REPLAYGAIN_ALBUM_PEAK=texto',
      ]);

      final ReplayGainTags? tags = readReplayGainTags(file);

      expect(tags, isNotNull);
      expect(tags!.trackGainDb, isNull);
      expect(tags.albumGainDb, isNull);
      expect(tags.trackPeak, isNull);
      expect(tags.albumPeak, isNull);
    });

    test('un formato no cubierto devuelve null', () async {
      final File file = File(p.join(temp.path, 'sin-soporte.wav'));
      _writeTinyWav(file);

      expect(readReplayGainTags(file), isNull);
    });

    test('MP3 con TXXX de ReplayGain se extrae con el lector actual', () async {
      final File file = File(p.join(temp.path, 'etiquetado.mp3'));
      _writeMp3WithTxxx(file, <String, String>{
        'TITLE': 'MP3 ReplayGain',
        'REPLAYGAIN_TRACK_GAIN': '-6.02 dB',
        'REPLAYGAIN_ALBUM_GAIN': '-5.50 dB',
        'REPLAYGAIN_TRACK_PEAK': '0.955',
        'REPLAYGAIN_ALBUM_PEAK': '0.900',
      });

      final ReplayGainTags? tags = readReplayGainTags(file);

      expect(tags, isNotNull);
      expect(tags!.trackGainDb, closeTo(-6.02, 0.0001));
      expect(tags.albumGainDb, closeTo(-5.5, 0.0001));
      expect(tags.trackPeak, closeTo(0.955, 0.0001));
      expect(tags.albumPeak, closeTo(0.9, 0.0001));
    });
  });

  group('Lectura única de metadatos y ReplayGain', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('polaris-rg-single-');
    });

    tearDown(() async {
      try {
        if (await temp.exists()) await temp.delete(recursive: true);
      } catch (_) {
        // Los temporales bloqueados no deben ocultar el resultado.
      }
    });

    test('una sola lectura aporta metadatos comunes y ReplayGain', () async {
      final File file = File(p.join(temp.path, 'unica.flac'));
      _writeFlac(file, <String>[
        'TITLE=Lectura única',
        'ARTIST=Artista',
        'REPLAYGAIN_TRACK_GAIN=-7.50 dB',
        'REPLAYGAIN_TRACK_PEAK=0.988',
        'REPLAYGAIN_ALBUM_GAIN=-6.02 dB',
        'REPLAYGAIN_ALBUM_PEAK=0.900',
      ]);
      int reads = 0;
      final AudioTagSnapshot snapshot = readAudioTagSnapshot(
        file,
        getImage: false,
        reader: (File target, {bool getImage = false}) {
          reads += 1;
          return readAllMetadata(target, getImage: getImage);
        },
      );

      expect(reads, 1);
      expect(snapshot.metadata.title, 'Lectura única');
      expect(snapshot.metadata.artist, 'Artista');
      expect(snapshot.replayGain, isNotNull);
      expect(snapshot.replayGain!.trackGainDb, closeTo(-7.5, 0.0001));
      expect(snapshot.replayGain!.trackPeak, closeTo(0.988, 0.0001));
      expect(snapshot.replayGain!.albumGainDb, closeTo(-6.02, 0.0001));
      expect(snapshot.replayGain!.albumPeak, closeTo(0.9, 0.0001));
    });

    test('los metadatos comunes coinciden con readMetadata', () async {
      final File flac = File(p.join(temp.path, 'paridad.flac'));
      _writeFlac(flac, <String>[
        'TITLE=Título',
        'ARTIST=Artista',
        'ALBUM=Álbum',
        'ALBUMARTIST=Artista Álbum',
        'GENRE=Rock',
        'DATE=2024',
        'TRACKNUMBER=3',
        'DISCNUMBER=2',
        'LYRICS=letra de prueba',
        'REPLAYGAIN_TRACK_GAIN=-7.50 dB',
      ]);
      final File mp3 = File(p.join(temp.path, 'paridad.mp3'));
      _writeMp3WithTxxx(mp3, <String, String>{
        'TITLE': 'MP3',
        'REPLAYGAIN_TRACK_GAIN': '-6.02 dB',
      });
      final File wav = File(p.join(temp.path, 'paridad.wav'));
      _writeTinyWav(wav);

      void expectSame(AudioMetadata current, AudioMetadata legacy) {
        expect(current.title, legacy.title);
        expect(current.artist, legacy.artist);
        expect(current.album, legacy.album);
        expect(current.albumArtist, legacy.albumArtist);
        expect(current.genres, legacy.genres);
        expect(current.year, legacy.year);
        expect(current.trackNumber, legacy.trackNumber);
        expect(current.discNumber, legacy.discNumber);
        expect(current.duration, legacy.duration);
        expect(current.bitrate, legacy.bitrate);
        expect(current.sampleRate, legacy.sampleRate);
        expect(current.lyrics, legacy.lyrics);
        expect(current.performers, legacy.performers);
        expect(current.pictures.length, legacy.pictures.length);
      }

      for (final File file in <File>[flac, mp3, wav]) {
        final AudioMetadata legacy = readMetadata(file, getImage: false);
        final AudioMetadata current = readAudioTagSnapshot(
          file,
          getImage: false,
        ).metadata;
        expectSame(current, legacy);
      }
    });

    test(
      'un formato no cubierto usa una lectura y no marca ReplayGain',
      () async {
        final File wav = File(p.join(temp.path, 'sin-soporte.wav'));
        _writeTinyWav(wav);
        int reads = 0;
        final AudioTagSnapshot snapshot = readAudioTagSnapshot(
          wav,
          getImage: false,
          reader: (File target, {bool getImage = false}) {
            reads += 1;
            return readAllMetadata(target, getImage: getImage);
          },
        );

        expect(reads, 1);
        expect(snapshot.replayGain, isNull);
        expect(snapshot.metadata, isNotNull);
      },
    );
  });

  group('Escáner y persistencia ReplayGain', () {
    late Directory temp;
    late AppDatabase db;
    late LibraryScanner scanner;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('polaris-rg-scan-');
      db = AppDatabase.forTesting(NativeDatabase.memory());
      scanner = LibraryScanner(db);
    });

    tearDown(() async {
      await scanner.dispose();
      await db.close();
      try {
        if (await temp.exists()) await temp.delete(recursive: true);
      } catch (_) {
        // Los temporales bloqueados no deben ocultar el resultado.
      }
    });

    test('guarda ganancias al escanear y Track.fromRow las recupera', () async {
      final File file = File(p.join(temp.path, 'cancion.flac'));
      _writeFlac(file, <String>[
        'TITLE=Canción',
        'REPLAYGAIN_TRACK_GAIN=-7.50 dB',
        'REPLAYGAIN_ALBUM_GAIN=-6.02 dB',
        'REPLAYGAIN_TRACK_PEAK=0.988',
        'REPLAYGAIN_ALBUM_PEAK=0.900',
      ]);
      await db.folderDao.add(temp.path);

      final ScanSummary summary = await scanner.scanAll();

      expect(summary.inserted, 1);
      expect(summary.failed, 0);
      final TrackRow? row = await db.trackDao.byPath(file.path);
      expect(row, isNotNull);
      expect(row!.replayGainTrackDb, closeTo(-7.5, 0.0001));
      expect(row.replayGainAlbumDb, closeTo(-6.02, 0.0001));
      expect(row.replayGainTrackPeak, closeTo(0.988, 0.0001));
      expect(row.replayGainAlbumPeak, closeTo(0.9, 0.0001));

      final Track track = Track.fromRow(row);
      expect(track.replayGainTrackDb, closeTo(-7.5, 0.0001));
      expect(track.replayGainAlbumDb, closeTo(-6.02, 0.0001));
      expect(track.replayGainTrackPeak, closeTo(0.988, 0.0001));
      expect(track.replayGainAlbumPeak, closeTo(0.9, 0.0001));
    });

    test(
      'un archivo sin etiquetas deja las columnas en null, no en cero',
      () async {
        final File file = File(p.join(temp.path, 'sin-rg.flac'));
        _writeFlac(file, <String>['TITLE=Sin ReplayGain']);
        await db.folderDao.add(temp.path);

        await scanner.scanAll();

        final TrackRow? row = await db.trackDao.byPath(file.path);
        expect(row, isNotNull);
        expect(row!.replayGainTrackDb, isNull);
        expect(row.replayGainAlbumDb, isNull);
        expect(row.replayGainTrackPeak, isNull);
        expect(row.replayGainAlbumPeak, isNull);
      },
    );

    test('picos inválidos quedan NULL sin afectar ganancias válidas', () async {
      final File file = File(p.join(temp.path, 'picos-invalidos.flac'));
      _writeFlac(file, <String>[
        'TITLE=Picos inválidos',
        'REPLAYGAIN_TRACK_GAIN=-7.50 dB',
        'REPLAYGAIN_TRACK_PEAK=NaN',
        'REPLAYGAIN_ALBUM_PEAK=-0.5',
      ]);
      await db.folderDao.add(temp.path);

      await scanner.scanAll();

      final TrackRow? row = await db.trackDao.byPath(file.path);
      expect(row!.replayGainTrackDb, closeTo(-7.5, 0.0001));
      expect(row.replayGainTrackPeak, isNull);
      expect(row.replayGainAlbumPeak, isNull);
    });

    test('reescaneo con etiquetas nuevas actualiza los valores', () async {
      final File file = File(p.join(temp.path, 'cambia.flac'));
      _writeFlac(file, <String>[
        'TITLE=Cambia',
        'REPLAYGAIN_TRACK_GAIN=-7.50 dB',
        'REPLAYGAIN_TRACK_PEAK=0.950',
      ]);
      await db.folderDao.add(temp.path);
      await scanner.scanAll();

      _writeFlac(file, <String>[
        'TITLE=Cambia',
        'REPLAYGAIN_TRACK_GAIN=-4.00 dB',
        'REPLAYGAIN_ALBUM_GAIN=-8.25 dB',
        'REPLAYGAIN_TRACK_PEAK=0.700',
        'REPLAYGAIN_ALBUM_PEAK=0.600',
      ]);
      final ScanSummary summary = await scanner.scanAll(force: true);

      expect(summary.updated, 1);
      final TrackRow? row = await db.trackDao.byPath(file.path);
      expect(row!.replayGainTrackDb, closeTo(-4.0, 0.0001));
      expect(row.replayGainAlbumDb, closeTo(-8.25, 0.0001));
      expect(row.replayGainTrackPeak, closeTo(0.7, 0.0001));
      expect(row.replayGainAlbumPeak, closeTo(0.6, 0.0001));
    });

    test('reescaneo sin etiquetas limpia valores anteriores', () async {
      final File file = File(p.join(temp.path, 'limpia.flac'));
      _writeFlac(file, <String>[
        'TITLE=Limpia',
        'REPLAYGAIN_TRACK_GAIN=-7.50 dB',
        'REPLAYGAIN_ALBUM_GAIN=-6.02 dB',
        'REPLAYGAIN_TRACK_PEAK=0.950',
        'REPLAYGAIN_ALBUM_PEAK=0.880',
      ]);
      await db.folderDao.add(temp.path);
      await scanner.scanAll();
      expect(
        (await db.trackDao.byPath(file.path))!.replayGainTrackDb,
        isNotNull,
      );

      _writeFlac(file, <String>['TITLE=Limpia']);
      final ScanSummary summary = await scanner.scanAll(force: true);

      expect(summary.updated, 1);
      final TrackRow? row = await db.trackDao.byPath(file.path);
      expect(row!.replayGainTrackDb, isNull);
      expect(row.replayGainAlbumDb, isNull);
      expect(row.replayGainTrackPeak, isNull);
      expect(row.replayGainAlbumPeak, isNull);
    });

    test('una extracción fallida no borra valores válidos guardados', () async {
      final File corrupt = File(p.join(temp.path, 'roto.flac'));
      corrupt.writeAsBytesSync(<int>[0x66, 0x4c, 0x61, 0x43, 0xff, 0x00]);
      await db.trackDao.upsertScanned(
        TracksCompanion.insert(
          path: corrupt.path,
          title: 'Roto',
          replayGainTrackDb: const Value<double?>(-7.5),
          replayGainAlbumDb: const Value<double?>(-6.02),
          replayGainTrackPeak: const Value<double?>(0.95),
          replayGainAlbumPeak: const Value<double?>(0.87),
        ),
      );
      await db.folderDao.add(temp.path);

      final ScanSummary summary = await scanner.scanAll(force: true);

      expect(summary.failed, 1);
      final TrackRow? row = await db.trackDao.byPath(corrupt.path);
      expect(row, isNotNull);
      expect(row!.replayGainTrackDb, closeTo(-7.5, 0.0001));
      expect(row.replayGainAlbumDb, closeTo(-6.02, 0.0001));
      expect(row.replayGainTrackPeak, closeTo(0.95, 0.0001));
      expect(row.replayGainAlbumPeak, closeTo(0.87, 0.0001));
    });

    test('un formato no cubierto conserva los valores guardados', () async {
      final File wav = File(p.join(temp.path, 'pista.wav'));
      _writeTinyWav(wav);
      await db.trackDao.upsertScanned(
        TracksCompanion.insert(
          path: wav.path,
          title: 'Pista',
          replayGainTrackDb: const Value<double?>(-5.0),
          replayGainTrackPeak: const Value<double?>(0.91),
        ),
      );
      await db.folderDao.add(temp.path);

      await scanner.scanAll(force: true);

      final TrackRow? row = await db.trackDao.byPath(wav.path);
      expect(row!.replayGainTrackDb, closeTo(-5.0, 0.0001));
      expect(row.replayGainTrackPeak, closeTo(0.91, 0.0001));
    });
  });

  group('Migración v5 a v6 y registros antiguos', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('polaris-rg-migrate-');
    });

    tearDown(() async {
      try {
        if (await temp.exists()) await temp.delete(recursive: true);
      } catch (_) {
        // Los temporales bloqueados no deben ocultar el resultado.
      }
    });

    test(
      'añade los picos y conserva ganancias y metadatos de registros v5',
      () async {
        final String dbPath = p.join(temp.path, 'polaris.sqlite');
        final File dbFile = File(dbPath);
        final String trackPath = p.join(temp.path, 'antigua.mp3');
        await File(trackPath).writeAsBytes(<int>[1, 2, 3]);

        // Crea el esquema v6 con una pista antigua (solo ganancias) y luego
        // quita las columnas nuevas para simular una base v5 real.
        AppDatabase db = AppDatabase.forTesting(NativeDatabase(dbFile));
        await db.trackDao.upsertScanned(
          TracksCompanion.insert(
            path: trackPath,
            title: 'Pista antigua',
            artist: const Value('Artista'),
            album: const Value('Álbum'),
            genre: const Value('Rock'),
            replayGainTrackDb: const Value<double?>(-7.5),
            replayGainAlbumDb: const Value<double?>(-6.02),
          ),
        );
        await db.close();

        final sqlite.Database raw = sqlite.sqlite3.open(dbPath);
        raw.execute('ALTER TABLE tracks DROP COLUMN replay_gain_track_peak');
        raw.execute('ALTER TABLE tracks DROP COLUMN replay_gain_album_peak');
        raw.execute('PRAGMA user_version = 5');
        raw.close();

        db = AppDatabase.forTesting(NativeDatabase(dbFile));
        addTearDown(db.close);

        final List<QueryRow> version = await db
            .customSelect('PRAGMA user_version')
            .get();
        expect(version.first.data.values.first, 6);

        final TrackRow? row = await db.trackDao.byPath(trackPath);
        expect(row, isNotNull);
        expect(row!.title, 'Pista antigua');
        expect(row.artist, 'Artista');
        expect(row.album, 'Álbum');
        expect(row.genre, 'Rock');
        expect(row.replayGainTrackDb, closeTo(-7.5, 0.0001));
        expect(row.replayGainAlbumDb, closeTo(-6.02, 0.0001));
        expect(row.replayGainTrackPeak, isNull);
        expect(row.replayGainAlbumPeak, isNull);

        final Track legacyTrack = Track.fromRow(row);
        expect(legacyTrack.replayGainTrackDb, closeTo(-7.5, 0.0001));
        expect(legacyTrack.replayGainAlbumDb, closeTo(-6.02, 0.0001));
        expect(legacyTrack.replayGainTrackPeak, isNull);
        expect(legacyTrack.replayGainAlbumPeak, isNull);

        // Tras migrar, los picos se pueden escribir sin tocar las ganancias.
        await db.trackDao.upsertScanned(
          TracksCompanion.insert(
            path: trackPath,
            title: 'Pista antigua',
            replayGainTrackPeak: const Value<double?>(0.955),
            replayGainAlbumPeak: const Value<double?>(0.9),
          ),
        );
        final TrackRow? updated = await db.trackDao.byPath(trackPath);
        expect(updated!.replayGainTrackPeak, closeTo(0.955, 0.0001));
        expect(updated.replayGainAlbumPeak, closeTo(0.9, 0.0001));
        expect(updated.replayGainTrackDb, closeTo(-7.5, 0.0001));
        expect(updated.replayGainAlbumDb, closeTo(-6.02, 0.0001));
        expect(updated.artist, 'Artista');
      },
    );
  });
}

/// FLAC mínimo con STREAMINFO y un bloque VORBIS_COMMENT de varias entradas.
void _writeFlac(File file, List<String> comments) {
  final List<int> bytes = <int>[];

  void addAscii(String value) => bytes.addAll(value.codeUnits);

  void addUint32Le(List<int> target, int value) {
    target.addAll(<int>[
      value & 0xff,
      (value >> 8) & 0xff,
      (value >> 16) & 0xff,
      (value >> 24) & 0xff,
    ]);
  }

  addAscii('fLaC');

  // STREAMINFO (tipo 0, 34 bytes, no es el último bloque).
  bytes.addAll(<int>[0x00, 0x00, 0x00, 0x22]);
  bytes.addAll(List<int>.filled(10, 0));
  const int sampleRate = 44100;
  const int channelsMinusOne = 1;
  const int bitsPerSampleMinusOne = 15;
  const int totalSamples = 44100;
  final int packed =
      (sampleRate << 44) |
      (channelsMinusOne << 41) |
      (bitsPerSampleMinusOne << 36) |
      totalSamples;
  for (int shift = 56; shift >= 0; shift -= 8) {
    bytes.add((packed >> shift) & 0xff);
  }
  bytes.addAll(List<int>.filled(16, 0));

  final List<int> vendor = utf8.encode('polaris-test');
  final List<int> vorbis = <int>[];
  addUint32Le(vorbis, vendor.length);
  vorbis.addAll(vendor);
  addUint32Le(vorbis, comments.length);
  for (final String comment in comments) {
    final List<int> encoded = utf8.encode(comment);
    addUint32Le(vorbis, encoded.length);
    vorbis.addAll(encoded);
  }

  // Último bloque (0x80) de tipo 4 (Vorbis comment).
  bytes.add(0x84);
  bytes.addAll(<int>[
    (vorbis.length >> 16) & 0xff,
    (vorbis.length >> 8) & 0xff,
    vorbis.length & 0xff,
  ]);
  bytes.addAll(vorbis);

  file.writeAsBytesSync(bytes);
}

/// MP3 mínimo con ID3v2.3 (`TXXX` para claves personalizadas) y un frame MPEG.
void _writeMp3WithTxxx(File file, Map<String, String> tags) {
  List<int> frame(String id, List<int> payload) {
    return <int>[
      ...latin1.encode(id),
      (payload.length >> 24) & 0xff,
      (payload.length >> 16) & 0xff,
      (payload.length >> 8) & 0xff,
      payload.length & 0xff,
      0,
      0,
      ...payload,
    ];
  }

  final List<int> frames = <int>[];
  for (final MapEntry<String, String> entry in tags.entries) {
    if (entry.key.toUpperCase() == 'TITLE') {
      // TIT2: encoding 0 + texto.
      frames.addAll(frame('TIT2', <int>[0, ...latin1.encode(entry.value)]));
    } else {
      // TXXX: encoding 0 + descripción + 0 + valor.
      frames.addAll(
        frame('TXXX', <int>[
          0,
          ...latin1.encode(entry.key),
          0,
          ...latin1.encode(entry.value),
        ]),
      );
    }
  }

  final int size = frames.length;
  final List<int> header = <int>[
    0x49,
    0x44,
    0x33, // "ID3"
    3,
    0,
    0,
    (size >> 21) & 0x7f,
    (size >> 14) & 0x7f,
    (size >> 7) & 0x7f,
    size & 0x7f,
  ];

  // Cabecera MPEG1 Layer III 128 kbps 44100 Hz + relleno de un frame.
  final List<int> audio = <int>[0xff, 0xfb, 0x90, 0x64];
  audio.addAll(List<int>.filled(413, 0));

  file.writeAsBytesSync(<int>[...header, ...frames, ...audio]);
}

/// WAV PCM de silencio mínimo (formato sin extracción ReplayGain expuesta).
void _writeTinyWav(File file) {
  const int sampleRate = 8000;
  const int samples = 800;
  const int dataSize = samples * 2;
  final Uint8List bytes = Uint8List(44 + dataSize);
  final ByteData data = ByteData.view(bytes.buffer);

  void ascii(int offset, String value) {
    for (int i = 0; i < value.length; i++) {
      bytes[offset + i] = value.codeUnitAt(i);
    }
  }

  ascii(0, 'RIFF');
  data.setUint32(4, 36 + dataSize, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, sampleRate, Endian.little);
  data.setUint32(28, sampleRate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  data.setUint32(40, dataSize, Endian.little);
  file.writeAsBytesSync(bytes);
}
