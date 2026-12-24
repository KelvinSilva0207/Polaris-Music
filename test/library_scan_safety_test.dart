import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:polaris_music/core/database/app_database.dart';
import 'package:polaris_music/core/services/settings_service.dart';
import 'package:polaris_music/core/utils/file_utils.dart';
import 'package:polaris_music/features/library/data/library_scanner.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory temp;
  late AppDatabase db;
  late LibraryScanner scanner;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('polaris-scan-safety-');
    db = AppDatabase.forTesting(NativeDatabase.memory());
    scanner = LibraryScanner(db);
  });

  tearDown(() async {
    await scanner.dispose();
    await db.close();
    try {
      if (await temp.exists()) await temp.delete(recursive: true);
    } catch (_) {
      // Una prueba de permisos puede dejar el temporal bloqueado en algunos
      // sistemas; no debe ocultar el resultado de la prueba.
    }
  });

  group('FileUtils.listAudioFiles', () {
    test(
      'encuentra canciones nuevas y separa los archivos que no son audio',
      () async {
        final Directory root = Directory(p.join(temp.path, 'musica'))
          ..createSync(recursive: true);
        final File song = File(p.join(root.path, 'nueva.mp3'))
          ..writeAsStringSync('audio');
        final File nested = File(p.join(root.path, 'album', 'otra.flac'))
          ..createSync(recursive: true)
          ..writeAsStringSync('audio');
        File(p.join(root.path, 'portada.jpg')).writeAsStringSync('imagen');

        final AudioListResult result = await FileUtils.listAudioFiles(
          root.path,
        );

        expect(result.complete, isTrue);
        expect(result.files.toSet(), <String>{song.path, nested.path});
      },
    );

    test(
      'una carpeta accesible pero vacía sí es un escaneo completo',
      () async {
        final Directory empty = Directory(p.join(temp.path, 'vacia'))
          ..createSync();

        final AudioListResult result = await FileUtils.listAudioFiles(
          empty.path,
        );

        expect(result.files, isEmpty);
        expect(result.complete, isTrue);
      },
    );

    test(
      'una carpeta inexistente no se confunde con una carpeta vacía',
      () async {
        final AudioListResult result = await FileUtils.listAudioFiles(
          p.join(temp.path, 'no-existe'),
        );

        expect(result.files, isEmpty);
        expect(result.complete, isFalse);
      },
    );

    test(
      'una ruta que no puede verificarse como carpeta es incompleta',
      () async {
        final File file = File(p.join(temp.path, 'archivo.mp3'))
          ..writeAsStringSync('audio');

        final AudioListResult result = await FileUtils.listAudioFiles(
          file.path,
        );

        expect(result.files, isEmpty);
        expect(result.complete, isFalse);
      },
    );

    test('un error de lectura no se interpreta como carpeta vacía', () async {
      final Directory root = Directory(p.join(temp.path, 'raiz'))..createSync();
      final File readable = File(p.join(root.path, 'visible.mp3'))
        ..writeAsStringSync('audio');
      final Directory locked = Directory(p.join(root.path, 'sin-permiso'))
        ..createSync();
      File(p.join(locked.path, 'oculta.mp3')).writeAsStringSync('audio');

      final bool denied = await _denyRead(locked);
      if (!denied) {
        markTestSkipped(
          'El sistema no permite preparar una carpeta sin lectura.',
        );
        return;
      }

      try {
        final AudioListResult result = await FileUtils.listAudioFiles(
          root.path,
        );
        if (result.complete) {
          markTestSkipped(
            'El entorno no aplica el permiso de solo denegación de lectura.',
          );
          return;
        }

        expect(result.complete, isFalse);
        expect(result.files, contains(readable.path));
      } finally {
        await _allowRead(locked);
      }
    });
  });

  group('LibraryScanner protege la biblioteca', () {
    test('conserva pistas y relaciones si una ubicación no existe', () async {
      final _StoredTrack stored = await _seedTrack(
        db,
        temp,
        'desaparecida.mp3',
      );
      await db.folderDao.add(p.join(temp.path, 'no-existe'));

      final ScanSummary summary = await scanner.scanAll();

      expect(summary.removed, 0);
      expect(await db.trackDao.byId(stored.id), isNotNull);
      expect(await db.playlistDao.trackCount(stored.playlistId), 1);
    });

    test(
      'conserva una pista dentro de una ubicación que no puede leerse',
      () async {
        final Directory locked = Directory(p.join(temp.path, 'sin-permiso'))
          ..createSync();
        final File inside = File(p.join(locked.path, 'dentro.wav'));
        _writeTinyWav(inside);
        final DateTime updatedAt = DateTime(2021, 5, 6, 7, 8, 9);
        final _StoredTrack stored = await _seedTrackAt(
          db,
          inside.path,
          updatedAt: updatedAt,
        );
        await db.folderDao.add(locked.path);

        final bool denied = await _denyRead(locked);
        if (!denied) {
          markTestSkipped(
            'El sistema no permite preparar una carpeta sin lectura.',
          );
          return;
        }

        try {
          final AudioListResult probe = await FileUtils.listAudioFiles(
            locked.path,
          );
          if (probe.complete) {
            markTestSkipped(
              'El entorno no aplica el permiso de solo denegación de lectura.',
            );
            return;
          }

          final ScanSummary summary = await scanner.scanAll();

          expect(summary.removed, 0);
          final TrackRow? row = await db.trackDao.byId(stored.id);
          expect(row, isNotNull);
          expect(row!.title, 'Desaparecida');
          expect(row.updatedAt, updatedAt);
          expect(await db.playlistDao.trackCount(stored.playlistId), 1);
          expect((await db.folderDao.getAll()).single.lastScanAt, isNull);
        } finally {
          await _allowRead(locked);
        }
      },
    );

    test('conserva pistas si una carpeta funciona y otra falla', () async {
      final Directory good = Directory(p.join(temp.path, 'buena'))
        ..createSync();
      final File nueva = File(p.join(good.path, 'nueva.wav'));
      _writeTinyWav(nueva);
      final _StoredTrack stored = await _seedTrack(
        db,
        temp,
        'desaparecida.mp3',
      );
      await db.folderDao.add(good.path);
      await db.folderDao.add(p.join(temp.path, 'rota'));

      final ScanSummary summary = await scanner.scanAll();

      expect(summary.removed, 0);
      expect(summary.inserted, 0);
      expect(await db.trackDao.byId(stored.id), isNotNull);
      expect(await db.trackDao.byPath(nueva.path), isNull);
      expect(await db.playlistDao.trackCount(stored.playlistId), 1);
    });

    test(
      'descarta metadatos, letras, índice y fechas de un escaneo mixto',
      () async {
        final Directory good = Directory(p.join(temp.path, 'buena'))
          ..createSync();
        final File existingFile = File(p.join(good.path, 'existente.wav'));
        _writeTinyWav(existingFile);
        final File newFile = File(p.join(good.path, 'nueva-con-letra.flac'));
        _writeTinyFlacWithLyrics(newFile, 'letra incrustada');

        final DateTime updatedAt = DateTime(2020, 1, 2, 3, 4, 5);
        final int trackId = await db.trackDao.upsertScanned(
          TracksCompanion.insert(
            path: existingFile.path,
            title: 'Título original',
            artist: const Value('Artista original'),
            album: const Value('Álbum original'),
            genre: const Value('Rock'),
            year: const Value(1999),
            updatedAt: Value(updatedAt),
          ),
        );
        await db.lyricsDao.save(trackId, 'letra original', synced: false);
        final int playlistId = await db.playlistDao.create('Lista de prueba');
        await db.playlistDao.addTrack(playlistId, trackId);

        final SettingsService settings = SettingsService(db.settingsDao);
        await settings.load();
        const Map<String, String> persistedIndex = <String, String>{
          r'C:\musica\antigua.mp3': '10@20',
        };
        await settings.setScanIndex(persistedIndex);
        addTearDown(settings.dispose);

        final int goodFolderId = await db.folderDao.add(good.path);
        final int brokenFolderId = await db.folderDao.add(
          p.join(temp.path, 'rota'),
        );
        final LibraryScanner strictScanner = LibraryScanner(
          db,
          settings: settings,
        );
        addTearDown(strictScanner.dispose);

        // `force` garantiza que, sin la corrección, la pista existente se
        // releería y se actualizaría aunque el escaneo sea incompleto.
        final ScanSummary summary = await strictScanner.scanAll(force: true);

        expect(summary.inserted, 0);
        expect(summary.updated, 0);
        expect(summary.removed, 0);

        final TrackRow row = (await db.trackDao.byId(trackId))!;
        expect(row.title, 'Título original');
        expect(row.artist, 'Artista original');
        expect(row.album, 'Álbum original');
        expect(row.genre, 'Rock');
        expect(row.year, 1999);
        expect(row.updatedAt, updatedAt);

        final LyricRow? lyric = await db.lyricsDao.forTrack(trackId);
        expect(lyric?.content, 'letra original');
        expect(lyric?.source, 'local');
        expect((await db.select(db.lyrics).get()).length, 1);

        expect(settings.scanIndex, persistedIndex);
        expect(await db.trackDao.count(), 1);
        expect(await db.trackDao.byPath(newFile.path), isNull);
        expect(await db.playlistDao.trackCount(playlistId), 1);

        final List<ScanFolderRow> folders = await db.folderDao.getAll();
        expect(
          folders
              .singleWhere((ScanFolderRow f) => f.id == goodFolderId)
              .lastScanAt,
          isNull,
        );
        expect(
          folders
              .singleWhere((ScanFolderRow f) => f.id == brokenFolderId)
              .lastScanAt,
          isNull,
        );

        // Los archivos originales no se tocan.
        expect(existingFile.existsSync(), isTrue);
        expect(newFile.existsSync(), isTrue);

        // Al retirar la ubicación rota, el mismo contenido sí se confirma:
        // demuestra que el escaneo anterior descartó un alta válida y su letra.
        await db.folderDao.remove(brokenFolderId);
        final ScanSummary complete = await strictScanner.scanAll(force: true);
        expect(complete.inserted, 1);
        final TrackRow inserted = (await db.trackDao.byPath(newFile.path))!;
        final LyricRow? newLyric = await db.lyricsDao.forTrack(inserted.id);
        expect(newLyric?.content, 'letra incrustada');
        expect(await db.playlistDao.trackCount(playlistId), 1);
      },
    );

    test(
      'scanPaths descarta la importación si una ruta es incompleta',
      () async {
        final Directory good = Directory(p.join(temp.path, 'buena'))
          ..createSync();
        final File song = File(p.join(good.path, 'nueva.wav'));
        _writeTinyWav(song);

        final ScanSummary summary = await scanner.scanPaths(<String>[
          good.path,
          p.join(temp.path, 'no-existe'),
        ]);

        expect(summary.inserted, 0);
        expect(await db.trackDao.count(), 0);
        expect(await db.trackDao.byPath(song.path), isNull);
      },
    );

    test(
      'elimina ausentes cuando todas las carpetas se leen completas',
      () async {
        final Directory good = Directory(p.join(temp.path, 'buena'))
          ..createSync();
        File(p.join(good.path, 'presente.mp3')).writeAsStringSync('audio');
        final _StoredTrack stored = await _seedTrack(
          db,
          temp,
          'desaparecida.mp3',
        );
        await db.folderDao.add(good.path);

        final ScanSummary summary = await scanner.scanAll();

        expect(summary.filesFound, 1);
        expect(summary.removed, 1);
        expect(await db.trackDao.byId(stored.id), isNull);
        expect(await db.playlistDao.trackCount(stored.playlistId), 0);
      },
    );

    test(
      'no limpia la biblioteca si no hay ubicaciones configuradas',
      () async {
        final _StoredTrack stored = await _seedTrack(
          db,
          temp,
          'desaparecida.mp3',
        );

        final ScanSummary summary = await scanner.scanAll();

        expect(summary.removed, 0);
        expect(await db.trackDao.byId(stored.id), isNotNull);
        expect(await db.playlistDao.trackCount(stored.playlistId), 1);
      },
    );

    test('indexa canciones nuevas en un escaneo completo', () async {
      final Directory good = Directory(p.join(temp.path, 'buena'))
        ..createSync();
      final File song = File(p.join(good.path, 'nueva.wav'));
      _writeTinyWav(song);
      await db.folderDao.add(good.path);

      final ScanSummary summary = await scanner.scanAll();

      expect(summary.filesFound, 1);
      expect(summary.inserted, 1);
      final List<TrackRow> tracks = await db.trackDao.getAll();
      expect(tracks.single.path, song.path);
      expect(tracks.single.title, 'nueva');
    });

    test('una carpeta vacía completa permite la limpieza normal', () async {
      final Directory empty = Directory(p.join(temp.path, 'vacia'))
        ..createSync();
      final _StoredTrack stored = await _seedTrack(
        db,
        temp,
        'desaparecida.mp3',
      );
      final int folderId = await db.folderDao.add(empty.path);

      final ScanSummary summary = await scanner.scanAll();

      expect(summary.filesFound, 0);
      expect(summary.removed, 1);
      expect(await db.trackDao.byId(stored.id), isNull);
      expect(await db.playlistDao.trackCount(stored.playlistId), 0);
      expect(
        (await db.folderDao.getAll())
            .singleWhere((f) => f.id == folderId)
            .lastScanAt,
        isNotNull,
      );
    });
  });
}

class _StoredTrack {
  const _StoredTrack({required this.id, required this.playlistId});

  final int id;
  final int playlistId;
}

Future<_StoredTrack> _seedTrack(
  AppDatabase db,
  Directory temp,
  String fileName,
) => _seedTrackAt(db, p.join(temp.path, fileName));

Future<_StoredTrack> _seedTrackAt(
  AppDatabase db,
  String path, {
  DateTime? updatedAt,
}) async {
  final int id = await db.trackDao.upsertScanned(
    TracksCompanion.insert(
      path: path,
      title: 'Desaparecida',
      updatedAt: updatedAt == null
          ? const Value<DateTime>.absent()
          : Value(updatedAt),
    ),
  );
  final int playlistId = await db.playlistDao.create('Lista de prueba');
  await db.playlistDao.addTrack(playlistId, id);
  return _StoredTrack(id: id, playlistId: playlistId);
}

Future<bool> _denyRead(Directory dir) async {
  try {
    if (Platform.isWindows) {
      final String? user = Platform.environment['USERNAME'];
      if (user == null || user.isEmpty) return false;
      final ProcessResult result = await Process.run('icacls', <String>[
        dir.path,
        '/deny',
        '$user:(RD)',
      ]);
      return result.exitCode == 0;
    }
    final ProcessResult result = await Process.run('chmod', <String>[
      '000',
      dir.path,
    ]);
    return result.exitCode == 0;
  } catch (_) {
    return false;
  }
}

Future<void> _allowRead(Directory dir) async {
  try {
    if (Platform.isWindows) {
      final String? user = Platform.environment['USERNAME'];
      if (user == null || user.isEmpty) return;
      await Process.run('icacls', <String>[dir.path, '/remove:d', user]);
      return;
    }
    await Process.run('chmod', <String>['700', dir.path]);
  } catch (_) {
    // El tearDown tolera temporales bloqueados.
  }
}

/// WAV PCM de silencio mínimo para comprobar el alta real de una pista.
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

/// FLAC mínimo con un comentario Vorbis `LYRICS=` incrustado.
///
/// El lector de metadatos acepta un STREAMINFO seguido de un VORBIS_COMMENT
/// marcado como último bloque, sin necesidad de tramas de audio reales. Esto
/// permite comprobar que un escaneo descartado tampoco guarda letras nuevas.
void _writeTinyFlacWithLyrics(File file, String lyrics) {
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
  const int channelsMinusOne = 1; // 2 canales
  const int bitsPerSampleMinusOne = 15; // 16 bits
  const int totalSamples = 44100; // 1 segundo
  final int packed =
      (sampleRate << 44) |
      (channelsMinusOne << 41) |
      (bitsPerSampleMinusOne << 36) |
      totalSamples;
  for (int shift = 56; shift >= 0; shift -= 8) {
    bytes.add((packed >> shift) & 0xff);
  }
  bytes.addAll(List<int>.filled(16, 0));

  // VORBIS_COMMENT: vendor + una entrada LYRICS.
  final List<int> vendor = utf8.encode('polaris-test');
  final List<int> comment = utf8.encode('LYRICS=$lyrics');
  final List<int> vorbis = <int>[];
  addUint32Le(vorbis, vendor.length);
  vorbis.addAll(vendor);
  addUint32Le(vorbis, 1);
  addUint32Le(vorbis, comment.length);
  vorbis.addAll(comment);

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
