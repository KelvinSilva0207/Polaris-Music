import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/core/database/app_database.dart';
import 'package:polaris_music/core/services/backup_service.dart';
import 'package:polaris_music/features/library/data/library_repository.dart';
import 'package:polaris_music/features/library/data/playlist_service.dart';
import 'package:polaris_music/features/library/domain/playlist_entry.dart';
import 'package:polaris_music/features/library/domain/smart_playlist.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('polaris_backup_test_');
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  Future<int> seedTrack(
    AppDatabase db,
    String fileName, {
    required String title,
    bool favorite = false,
    int durationMs = 180000,
  }) {
    return db.trackDao.upsertScanned(
      TracksCompanion.insert(
        path: 'C:/Musica/$fileName',
        title: title,
        artist: const Value('Artista'),
        durationMs: Value(durationMs),
        isFavorite: Value(favorite),
      ),
    );
  }

  Future<File> writeJson(String name, Map<String, dynamic> json) async {
    final File file = File('${temp.path}${Platform.pathSeparator}$name');
    await file.writeAsString(jsonEncode(json), flush: true);
    return file;
  }

  Future<List<PlaylistRow>> playlistsOf(AppDatabase db) =>
      db.playlistDao.getAll();

  Future<List<int>> trackIdsOf(AppDatabase db, int playlistId) async {
    final PlaylistService service = PlaylistService(db, LibraryRepository(db));
    final List<PlaylistEntry> entries = await service.entriesOf(playlistId);
    return entries.map((PlaylistEntry entry) => entry.track.id).toList();
  }

  test('ida y vuelta de una lista normal conserva entradas y orden', () async {
    final AppDatabase source = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(source.close);
    final int a = await seedTrack(source, 'a.mp3', title: 'A');
    final int b = await seedTrack(source, 'b.mp3', title: 'B');
    final int c = await seedTrack(source, 'c.mp3', title: 'C');
    final PlaylistService sourceService = PlaylistService(
      source,
      LibraryRepository(source),
    );
    final int playlistId = await source.playlistDao.create(
      'Viaje',
      description: 'Para el coche',
    );
    await sourceService.addTracks(playlistId, <int>[c, a, b]);
    // Reordenar y conservar el orden resultante.
    final List<PlaylistEntry> entries = await sourceService.entriesOf(
      playlistId,
    );
    await sourceService.reorderEntries(playlistId, <int>[
      entries[2].entryId,
      entries[0].entryId,
      entries[1].entryId,
    ]);

    final Map<String, dynamic> backup = await BackupService(source)
        .buildBackup();
    final List<dynamic> exported = backup['playlists'] as List<dynamic>;
    expect(exported, hasLength(1));
    final Map<String, dynamic> exportedPlaylist =
        exported.single as Map<String, dynamic>;
    expect(exportedPlaylist['isSmart'], isFalse);
    expect(exportedPlaylist['tracks'], <String>[
      'C:/Musica/b.mp3',
      'C:/Musica/c.mp3',
      'C:/Musica/a.mp3',
    ]);

    final File file = File(
      await BackupService(source)
          .exportToFile(compress: false, directory: temp),
    );

    final AppDatabase target = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(target.close);
    final int targetA = await seedTrack(target, 'a.mp3', title: 'A');
    final int targetB = await seedTrack(target, 'b.mp3', title: 'B');
    final int targetC = await seedTrack(target, 'c.mp3', title: 'C');

    final BackupSummary summary = await BackupService(target)
        .importFromFile(file);
    expect(summary.playlists, 1);
    expect(summary.warnings, isEmpty);

    final PlaylistRow row = (await playlistsOf(target)).single;
    expect(row.name, 'Viaje');
    expect(row.description, 'Para el coche');
    expect(row.isSmart, isFalse);
    expect(await trackIdsOf(target, row.id), <int>[targetB, targetC, targetA]);
  });

  test('ida y vuelta de una lista inteligente conserva tipo y regla', () async {
    final AppDatabase source = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(source.close);
    await seedTrack(source, 'favorita.mp3', title: 'Favorita', favorite: true);
    await seedTrack(source, 'normal.mp3', title: 'Normal');
    final PlaylistService sourceService = PlaylistService(
      source,
      LibraryRepository(source),
    );
    final int smartId = await sourceService.createSmart(
      'Mis favoritas',
      SmartPlaylistRule.favorites,
    );
    expect(await sourceService.entriesOf(smartId), isEmpty);

    final Map<String, dynamic> backup = await BackupService(source)
        .buildBackup();
    final Map<String, dynamic> exported =
        (backup['playlists'] as List<dynamic>).single as Map<String, dynamic>;
    expect(exported['isSmart'], isTrue);
    expect(exported['smartRule'], SmartPlaylistRule.favorites.name);
    expect(exported['tracks'], isEmpty);

    final File file = File(
      await BackupService(source)
          .exportToFile(compress: false, directory: temp),
    );

    final AppDatabase target = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(target.close);
    final int favTarget = await seedTrack(
      target,
      'favorita.mp3',
      title: 'Favorita',
      favorite: true,
    );
    await seedTrack(target, 'normal.mp3', title: 'Normal');

    final BackupSummary summary = await BackupService(target)
        .importFromFile(file);
    expect(summary.playlists, 1);
    expect(summary.warnings, isEmpty);

    final PlaylistRow row = (await playlistsOf(target)).single;
    expect(row.name, 'Mis favoritas');
    expect(row.isSmart, isTrue);
    expect(row.description, SmartPlaylistRule.favorites.name);

    final PlaylistService targetService = PlaylistService(
      target,
      LibraryRepository(target),
    );
    expect(
      (await targetService.tracksOf(row)).map((dynamic t) => t.id).toList(),
      <int>[favTarget],
    );
    // La regla sigue evaluando contra la biblioteca sin entradas manuales.
    expect(await target.playlistDao.trackCount(row.id), 0);
  });

  test('restaurar dos veces el mismo respaldo no duplica listas', () async {
    final AppDatabase source = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(source.close);
    final int a = await seedTrack(source, 'a.mp3', title: 'A');
    final PlaylistService sourceService = PlaylistService(
      source,
      LibraryRepository(source),
    );
    final int id = await sourceService.create('Repetida');
    await sourceService.addTracks(id, <int>[a]);
    await sourceService.createSmart('Favoritas', SmartPlaylistRule.favorites);
    final File file = File(
      await BackupService(source)
          .exportToFile(compress: false, directory: temp),
    );

    final AppDatabase target = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(target.close);
    await seedTrack(target, 'a.mp3', title: 'A');
    final BackupService service = BackupService(target);

    final BackupSummary first = await service.importFromFile(file);
    expect(first.playlists, 2);
    expect(first.warnings, isEmpty);

    final BackupSummary second = await service.importFromFile(file);
    expect(second.playlists, 0);
    expect(second.warnings, hasLength(2));
    expect(
      second.warnings.every((String w) => w.contains('ya existe')),
      isTrue,
    );

    final List<PlaylistRow> rows = await playlistsOf(target);
    expect(rows, hasLength(2));
    expect(rows.where((PlaylistRow r) => r.isSmart), hasLength(1));
    final PlaylistRow normal = rows.singleWhere((PlaylistRow r) => !r.isSmart);
    expect(await trackIdsOf(target, normal.id), hasLength(1));
  });

  test('compatibilidad con respaldos antiguos (v1/v2)', () async {
    final File file = await writeJson('legacy.json', <String, dynamic>{
      'app': 'Polaris Music',
      'formatVersion': 2,
      'playlists': <dynamic>[
        <String, dynamic>{
          'name': 'Antigua',
          'description': 'Lista de antes',
          'tracks': <String>[
            'C:/Musica/b.mp3',
            'C:/Musica/a.mp3',
            'C:/Musica/no-existe.mp3',
          ],
        },
        <String, dynamic>{
          'name': 'Favoritas viejas',
          'description': SmartPlaylistRule.favorites.name,
          'tracks': <String>[],
        },
      ],
    });

    final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await seedTrack(db, 'a.mp3', title: 'A', favorite: true);
    final int b = await seedTrack(db, 'b.mp3', title: 'B');

    final BackupSummary summary = await BackupService(db).importFromFile(file);
    expect(summary.playlists, 2);
    expect(
      summary.warnings.any((String w) => w.contains('no encontrada')),
      isTrue,
    );

    final List<PlaylistRow> rows = await playlistsOf(db);
    final PlaylistRow old = rows.singleWhere(
      (PlaylistRow r) => r.name == 'Antigua',
    );
    expect(old.isSmart, isFalse);
    expect(old.description, 'Lista de antes');
    expect(await trackIdsOf(db, old.id), <int>[b, await _idOf(db, 'a.mp3')]);

    final PlaylistRow legacySmart = rows.singleWhere(
      (PlaylistRow r) => r.name == 'Favoritas viejas',
    );
    expect(legacySmart.isSmart, isTrue);
    expect(legacySmart.description, SmartPlaylistRule.favorites.name);
  });

  test(
    'pistas ausentes se informan sin abortar el resto del respaldo',
    () async {
      final File file = await writeJson('missing.json', <String, dynamic>{
        'formatVersion': 3,
        'playlists': <dynamic>[
          <String, dynamic>{
            'name': 'Con ausentes',
            'isSmart': false,
            'tracks': <String>[
              'C:/Musica/a.mp3',
              'C:/Musica/falta1.mp3',
              'C:/Musica/b.mp3',
              'C:/Musica/falta2.mp3',
            ],
          },
          <String, dynamic>{
            'name': 'Completa',
            'isSmart': false,
            'tracks': <String>['C:/Musica/b.mp3'],
          },
        ],
      });

      final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final int a = await seedTrack(db, 'a.mp3', title: 'A');
      final int b = await seedTrack(db, 'b.mp3', title: 'B');

      final BackupSummary summary = await BackupService(db)
          .importFromFile(file);
      expect(summary.playlists, 2);
      expect(
        summary.warnings.where(
          (String w) => w.contains('2 pista(s) no encontrada'),
        ),
        hasLength(1),
      );

      final List<PlaylistRow> rows = await playlistsOf(db);
      final PlaylistRow partial = rows.singleWhere(
        (PlaylistRow r) => r.name == 'Con ausentes',
      );
      final PlaylistRow full = rows.singleWhere(
        (PlaylistRow r) => r.name == 'Completa',
      );
      expect(await trackIdsOf(db, partial.id), <int>[a, b]);
      expect(await trackIdsOf(db, full.id), <int>[b]);
    },
  );

  test('datos inválidos o incompletos no rompen la restauración', () async {
    final File file = await writeJson('invalid.json', <String, dynamic>{
      'formatVersion': 3,
      'playlists': <dynamic>[
        'no es una lista',
        <String, dynamic>{'name': 42},
        <String, dynamic>{'name': '   ', 'tracks': <String>[]},
        <String, dynamic>{
          'name': 'Inteligente rota',
          'isSmart': true,
          'smartRule': 'regla_inexistente',
        },
        <String, dynamic>{
          'name': 'Pistas raras',
          'isSmart': false,
          'tracks': <dynamic>[123, null, 'C:/Musica/a.mp3'],
        },
        <String, dynamic>{
          'name': 'Válida',
          'isSmart': false,
          'tracks': <String>['C:/Musica/a.mp3'],
        },
      ],
    });

    final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final int a = await seedTrack(db, 'a.mp3', title: 'A');

    final BackupSummary summary = await BackupService(db).importFromFile(file);
    expect(summary.playlists, 2);
    expect(summary.warnings, isNotEmpty);

    final List<PlaylistRow> rows = await playlistsOf(db);
    expect(rows.map((PlaylistRow r) => r.name).toSet(), <String>{
      'Pistas raras',
      'Válida',
    });
    final PlaylistRow rare = rows.singleWhere(
      (PlaylistRow r) => r.name == 'Pistas raras',
    );
    expect(await trackIdsOf(db, rare.id), <int>[a]);
    expect(
      summary.warnings.any(
        (String w) => w.contains('2 pista(s) no encontrada'),
      ),
      isTrue,
    );
  });

  test('sección de listas inválida se omite con aviso', () async {
    final File file = await writeJson('bad_section.json', <String, dynamic>{
      'formatVersion': 3,
      'playlists': 'texto',
    });
    final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final BackupSummary summary = await BackupService(db).importFromFile(file);
    expect(summary.playlists, 0);
    expect(
      summary.warnings.any((String w) => w.contains('sección de listas')),
      isTrue,
    );
    expect(await playlistsOf(db), isEmpty);
  });

  test('un archivo que no es JSON falla con FormatException', () async {
    final File file = File('${temp.path}${Platform.pathSeparator}roto.json')
      ..writeAsStringSync('{no es json');
    final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await expectLater(
      BackupService(db).importFromFile(file),
      throwsA(isA<FormatException>()),
    );
    expect(await playlistsOf(db), isEmpty);
  });
}

Future<int> _idOf(AppDatabase db, String fileName) async {
  final TrackRow? row = await db.trackDao.byPath('C:/Musica/$fileName');
  return row!.id;
}
