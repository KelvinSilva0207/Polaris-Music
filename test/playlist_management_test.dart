import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/core/database/app_database.dart';
import 'package:polaris_music/features/library/data/library_repository.dart';
import 'package:polaris_music/features/library/data/playlist_service.dart';
import 'package:polaris_music/features/library/domain/playlist_entry.dart';
import 'package:polaris_music/features/library/domain/smart_playlist.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late PlaylistService service;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    service = PlaylistService(db, LibraryRepository(db));
  });

  tearDown(() async {
    await db.close();
  });

  Future<int> seedTrack(
    String fileName, {
    required String title,
    String artist = 'Artista',
    int durationMs = 180000,
    bool favorite = false,
  }) {
    return db.trackDao.upsertScanned(
      TracksCompanion.insert(
        path: 'C:/Musica/$fileName',
        title: title,
        artist: Value(artist),
        durationMs: Value(durationMs),
        isFavorite: Value(favorite),
      ),
    );
  }

  group('Gestión de listas normales', () {
    test('crea, renombra y elimina listas con persistencia en Drift', () async {
      final int id = await service.create('  Viaje  ');
      List<PlaylistRow> rows = await db.playlistDao.getAll();
      expect(rows, hasLength(1));
      expect(rows.single.id, id);
      expect(rows.single.name, 'Viaje');
      expect(rows.single.isSmart, isFalse);

      await service.rename(id, 'Viaje de verano');
      rows = await db.playlistDao.getAll();
      expect(rows.single.name, 'Viaje de verano');

      await service.delete(id);
      expect(await db.playlistDao.getAll(), isEmpty);
    });

    test('rechaza nombres vacíos y duplicados al crear y renombrar', () async {
      await expectLater(
        service.create('   '),
        throwsA(
          isA<PlaylistValidationException>().having(
            (PlaylistValidationException e) => e.message,
            'message',
            'El nombre no puede estar vacío',
          ),
        ),
      );

      final int viaje = await service.create('Viaje');
      await expectLater(
        service.create('  viaje  '),
        throwsA(
          isA<PlaylistValidationException>().having(
            (PlaylistValidationException e) => e.message,
            'message',
            'Ya existe una lista con ese nombre',
          ),
        ),
      );

      final int favoritas = await service.createSmart(
        'Favoritas',
        SmartPlaylistRule.favorites,
      );
      await expectLater(
        service.create('FAVORITAS'),
        throwsA(isA<PlaylistValidationException>()),
      );

      await service.create('Otra');
      await expectLater(
        service.rename(viaje, 'Otra'),
        throwsA(isA<PlaylistValidationException>()),
      );
      await expectLater(
        service.rename(viaje, '   '),
        throwsA(isA<PlaylistValidationException>()),
      );

      // Renombrar solo cambiando mayúsculas conserva la misma lista.
      await service.rename(viaje, 'VIAJE');
      final List<PlaylistRow> rows = await db.playlistDao.getAll();
      expect(rows.singleWhere((PlaylistRow r) => r.id == viaje).name, 'VIAJE');
      expect(
        rows.singleWhere((PlaylistRow r) => r.id == favoritas).isSmart,
        isTrue,
      );
    });
  });

  group('Contenido, alta y orden', () {
    test('añade una y varias pistas en orden y evita duplicados', () async {
      final int a = await seedTrack('a.mp3', title: 'A');
      final int b = await seedTrack('b.mp3', title: 'B');
      final int c = await seedTrack('c.mp3', title: 'C');
      final int d = await seedTrack('d.mp3', title: 'D');
      final int playlistId = await service.create('Mezcla');

      expect(await service.addTracks(playlistId, <int>[a]), 1);
      expect(await service.addTracks(playlistId, <int>[b, c]), 2);
      // b ya está; d se añade; el duplicado interno de e se colapsa.
      final int e = await seedTrack('e.mp3', title: 'E');
      expect(await service.addTracks(playlistId, <int>[b, d, e, e]), 2);

      final List<PlaylistEntry> entries = await service.entriesOf(playlistId);
      expect(
        entries.map((PlaylistEntry entry) => entry.track.id).toList(),
        <int>[a, b, c, d, e],
      );
      expect(
        entries.map((PlaylistEntry entry) => entry.track.title).toList(),
        <String>['A', 'B', 'C', 'D', 'E'],
      );
      expect(
        entries.map((PlaylistEntry entry) => entry.entryId).toSet(),
        hasLength(5),
      );
      expect(await service.addTracks(playlistId, <int>[]), 0);
    });

    test('una lista vacía se consulta sin errores', () async {
      final int playlistId = await service.create('Vacía');
      final PlaylistRow row = (await db.playlistDao.getAll()).single;

      expect(await service.entriesOf(playlistId), isEmpty);
      expect(await service.tracksOf(row), isEmpty);
      expect(await db.playlistDao.trackCount(playlistId), 0);
      expect(await service.watchEntries(playlistId).first, isEmpty);
    });

    test('lee portada, metadatos y duración desde la biblioteca', () async {
      final int trackId = await seedTrack(
        'con-portada.flac',
        title: 'Con portada',
        artist: 'Banda',
        durationMs: 205000,
      );
      final Directory temp = Directory.systemTemp.createTempSync(
        'polaris_playlist_artwork_',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      final File artwork = File(
        '${temp.path}${Platform.pathSeparator}portada.jpg',
      )..writeAsBytesSync(<int>[1, 2, 3]);
      await db.trackDao.setArtworkPath(trackId, artwork.path);
      final int playlistId = await service.create('Metadatos');
      await service.addTracks(playlistId, <int>[trackId]);

      final PlaylistEntry entry = (await service.entriesOf(playlistId)).single;
      expect(entry.track.title, 'Con portada');
      expect(entry.track.artist, 'Banda');
      expect(entry.track.duration, const Duration(milliseconds: 205000));
      expect(entry.track.artworkPath, artwork.path);
    });

    test('quitar una entrada no elimina la pista de la biblioteca', () async {
      final int a = await seedTrack('a.mp3', title: 'A');
      final int b = await seedTrack('b.mp3', title: 'B');
      final int playlistId = await service.create('Lista');
      final int otherId = await service.create('Otra');
      await service.addTracks(playlistId, <int>[a, b]);

      final List<PlaylistEntry> entries = await service.entriesOf(playlistId);
      final int entryA = entries.first.entryId;

      // Un id de entrada no se puede borrar desde otra lista.
      expect(await service.removeEntry(otherId, entryA), isFalse);
      expect(await service.entriesOf(playlistId), hasLength(2));

      expect(await service.removeEntry(playlistId, entryA), isTrue);
      final List<PlaylistEntry> remaining = await service.entriesOf(playlistId);
      expect(
        remaining.map((PlaylistEntry entry) => entry.track.id).toList(),
        <int>[b],
      );
      expect(await db.trackDao.byId(a), isNotNull);
      expect(await db.trackDao.byId(b), isNotNull);
    });

    test('maneja pistas repetidas por id de entrada', () async {
      final int a = await seedTrack('repetida.mp3', title: 'Repetida');
      final int playlistId = await service.create('Con repetidas');
      // Inserción directa antigua: reproduce datos con duplicados legítimos.
      await service.addTrack(playlistId, a);
      await service.addTrack(playlistId, a);

      final List<PlaylistEntry> entries = await service.entriesOf(playlistId);
      expect(entries, hasLength(2));
      expect(entries[0].track.id, a);
      expect(entries[1].track.id, a);
      expect(entries[0].entryId, isNot(entries[1].entryId));

      // Añadir de nuevo desde la UI no crea una tercera copia.
      expect(await service.addTracks(playlistId, <int>[a]), 0);

      expect(
        await service.removeEntry(playlistId, entries.last.entryId),
        isTrue,
      );
      final List<PlaylistEntry> after = await service.entriesOf(playlistId);
      expect(after, hasLength(1));
      expect(after.single.entryId, entries.first.entryId);
      expect(await db.trackDao.byId(a), isNotNull);
    });

    test('reordena y persiste el orden; rechaza órdenes inválidos', () async {
      final int a = await seedTrack('a.mp3', title: 'A');
      final int b = await seedTrack('b.mp3', title: 'B');
      final int c = await seedTrack('c.mp3', title: 'C');
      final int playlistId = await service.create('Orden');
      final int otherId = await service.create('Ajena');
      await service.addTracks(playlistId, <int>[a, b, c]);
      await service.addTracks(otherId, <int>[a]);

      final List<PlaylistEntry> entries = await service.entriesOf(playlistId);
      final List<int> ids = entries
          .map((PlaylistEntry entry) => entry.entryId)
          .toList();
      final int foreignEntry = (await service.entriesOf(otherId))
          .single
          .entryId;
      final PlaylistRow row = (await db.playlistDao.getAll()).firstWhere(
        (PlaylistRow item) => item.id == playlistId,
      );

      await service.reorderEntries(playlistId, <int>[ids[2], ids[0], ids[1]]);
      expect(
        (await service.entriesOf(playlistId))
            .map((PlaylistEntry entry) => entry.track.id)
            .toList(),
        <int>[c, a, b],
      );
      expect(
        (await service.tracksOf(row)).map((dynamic t) => t.id).toList(),
        <int>[c, a, b],
      );

      await expectLater(
        service.reorderEntries(playlistId, <int>[ids[0], ids[1]]),
        throwsArgumentError,
      );
      await expectLater(
        service.reorderEntries(playlistId, <int>[ids[0], ids[0], ids[1]]),
        throwsArgumentError,
      );
      await expectLater(
        service.reorderEntries(playlistId, <int>[ids[0], ids[1], foreignEntry]),
        throwsArgumentError,
      );
      // El orden previo se mantiene intacto tras los intentos fallidos.
      expect(
        (await service.entriesOf(playlistId))
            .map((PlaylistEntry entry) => entry.track.id)
            .toList(),
        <int>[c, a, b],
      );
    });

    test('eliminar la lista borra entradas pero conserva las pistas', () async {
      final int a = await seedTrack('a.mp3', title: 'A');
      final int playlistId = await service.create('Temporal');
      await service.addTracks(playlistId, <int>[a]);

      await service.delete(playlistId);

      expect(await service.entriesOf(playlistId), isEmpty);
      expect(await db.trackDao.byId(a), isNotNull);
    });
  });

  group('Listas inteligentes', () {
    test('siguen evaluando su regla sin entradas manuales', () async {
      final int favorita = await seedTrack(
        'favorita.mp3',
        title: 'Favorita',
        favorite: true,
      );
      final int larga = await seedTrack(
        'larga.mp3',
        title: 'Larga',
        durationMs: 420000,
      );
      await seedTrack('corta.mp3', title: 'Corta');

      final int smartId = await service.createSmart(
        'Favoritas',
        SmartPlaylistRule.favorites,
      );
      final int largasId = await service.createSmart(
        'Largas',
        SmartPlaylistRule.longTracks,
      );
      final int normalId = await service.create('Normal');
      await service.addTracks(normalId, <int>[favorita]);

      final List<PlaylistRow> rows = await db.playlistDao.getAll();
      final PlaylistRow smart = rows.singleWhere(
        (PlaylistRow row) => row.id == smartId,
      );
      final PlaylistRow largas = rows.singleWhere(
        (PlaylistRow row) => row.id == largasId,
      );

      expect(smart.isSmart, isTrue);
      expect(
        (await service.tracksOf(smart)).map((dynamic t) => t.id).toList(),
        <int>[favorita],
      );
      expect(
        (await service.tracksOf(largas)).map((dynamic t) => t.id).toList(),
        <int>[larga],
      );

      // La regla se recalcula contra la biblioteca sin escribir entradas.
      await db.trackDao.setFavorite(larga, true);
      expect(
        (await service.tracksOf(smart)).map((dynamic t) => t.id).toSet(),
        <int>{favorita, larga},
      );
      expect(await db.playlistDao.trackCount(smartId), 0);
      expect(await db.playlistDao.trackCount(normalId), 1);
    });
  });
}
