part of '../app_database.dart';

/// Entrada de lista con su identificador propio.
///
/// El `entryId` distingue dos entradas de la misma pista en una lista, de modo
/// que quitar o reordenar una copia no afecta a la otra.
class PlaylistEntryWithTrack {
  const PlaylistEntryWithTrack({required this.entryId, required this.track});

  final int entryId;
  final TrackRow track;
}

@DriftAccessor(tables: [Playlists, PlaylistEntries, Tracks])
class PlaylistDao extends DatabaseAccessor<AppDatabase>
    with _$PlaylistDaoMixin {
  PlaylistDao(super.db);

  Stream<List<PlaylistRow>> watchAll() => (select(
    playlists,
  )..orderBy([(p) => OrderingTerm(expression: p.createdAt)])).watch();

  Future<List<PlaylistRow>> getAll() => select(playlists).get();

  Future<int> create(String name, {String? description}) => into(playlists)
      .insert(
        PlaylistsCompanion.insert(name: name, description: Value(description)),
      );

  /// Lista inteligente: la regla se guarda en `description` y se evalúa en
  /// memoria contra la biblioteca, sin duplicar filas de pistas.
  Future<int> createSmart(String name, String rule) => into(playlists).insert(
    PlaylistsCompanion.insert(
      name: name,
      description: Value(rule),
      isSmart: const Value(true),
    ),
  );

  Future<void> rename(int id, String name) =>
      (update(playlists)..where((p) => p.id.equals(id))).write(
        PlaylistsCompanion(name: Value(name), updatedAt: Value(DateTime.now())),
      );

  Future<void> deletePlaylist(int id) =>
      (delete(playlists)..where((p) => p.id.equals(id))).go();

  /// Añade una pista al final sin comprobar duplicados.
  ///
  /// Se conserva para importaciones y respaldos, que necesitan reproducir el
  /// contenido tal cual. La UI usa [addTracks] con `skipDuplicates: true`.
  Future<void> addTrack(int playlistId, int trackId) async {
    await addTracks(playlistId, <int>[trackId], skipDuplicates: false);
  }

  /// Añade varias pistas al final en el orden recibido.
  ///
  /// Con [skipDuplicates] omite las pistas que ya están en la lista (incluidas
  /// las repetidas dentro del mismo lote). Devuelve cuántas se insertaron.
  Future<int> addTracks(
    int playlistId,
    List<int> trackIds, {
    bool skipDuplicates = true,
  }) => transaction(() async {
    if (trackIds.isEmpty) return 0;
    final Expression<int> maxPos = playlistEntries.position.max();
    final TypedResult row =
        await (selectOnly(playlistEntries)
              ..addColumns([maxPos])
              ..where(playlistEntries.playlistId.equals(playlistId)))
            .getSingle();
    int position = (row.read(maxPos) ?? -1) + 1;

    Set<int> existing = <int>{};
    if (skipDuplicates) {
      final List<TypedResult> rows =
          await (selectOnly(playlistEntries)
                ..addColumns([playlistEntries.trackId])
                ..where(playlistEntries.playlistId.equals(playlistId)))
              .get();
      existing = rows
          .map((TypedResult r) => r.read(playlistEntries.trackId)!)
          .toSet();
    }

    int added = 0;
    for (final int trackId in trackIds) {
      if (skipDuplicates && !existing.add(trackId)) continue;
      await into(playlistEntries).insert(
        PlaylistEntriesCompanion.insert(
          playlistId: playlistId,
          trackId: trackId,
          position: Value(position++),
        ),
      );
      added++;
    }
    if (added > 0) {
      await (update(playlists)..where((p) => p.id.equals(playlistId))).write(
        PlaylistsCompanion(updatedAt: Value(DateTime.now())),
      );
    }
    return added;
  });

  /// Quita una entrada de la lista sin tocar la pista de la biblioteca.
  ///
  /// Si se indica [playlistId], solo borra la entrada si pertenece a esa lista
  /// y actualiza `updatedAt`. Devuelve cuántas entradas se borraron.
  Future<int> removeEntry(int entryId, {int? playlistId}) =>
      transaction(() async {
        final int removed;
        if (playlistId != null) {
          removed =
              await (delete(playlistEntries)..where(
                    (e) =>
                        e.id.equals(entryId) & e.playlistId.equals(playlistId),
                  ))
                  .go();
        } else {
          removed = await (delete(
            playlistEntries,
          )..where((e) => e.id.equals(entryId))).go();
        }
        if (removed > 0 && playlistId != null) {
          await (update(playlists)..where((p) => p.id.equals(playlistId)))
              .write(PlaylistsCompanion(updatedAt: Value(DateTime.now())));
        }
        return removed;
      });

  /// Consulta base de entradas de una lista con su pista, en orden estable.
  ///
  /// El desempate por `id` mantiene el orden de inserción aunque dos entradas
  /// compartan la misma `position` por datos antiguos.
  JoinedSelectStatement<HasResultSet, dynamic> _entriesQuery(int playlistId) =>
      select(playlistEntries).join([
          innerJoin(tracks, tracks.id.equalsExp(playlistEntries.trackId)),
        ])
        ..where(playlistEntries.playlistId.equals(playlistId))
        ..orderBy([
          OrderingTerm.asc(playlistEntries.position),
          OrderingTerm.asc(playlistEntries.id),
        ]);

  PlaylistEntryWithTrack _mapEntry(TypedResult row) => PlaylistEntryWithTrack(
    entryId: row.readTable(playlistEntries).id,
    track: row.readTable(tracks),
  );

  Stream<List<PlaylistEntryWithTrack>> watchEntries(int playlistId) =>
      _entriesQuery(playlistId).watch().map(
        (List<TypedResult> rows) => rows.map(_mapEntry).toList(growable: false),
      );

  Future<List<PlaylistEntryWithTrack>> entriesOf(int playlistId) async {
    final List<TypedResult> rows = await _entriesQuery(playlistId).get();
    return rows.map(_mapEntry).toList(growable: false);
  }

  Future<List<TrackRow>> tracksOf(int playlistId) async {
    final List<TypedResult> rows = await _entriesQuery(playlistId).get();
    return rows
        .map((TypedResult row) => row.readTable(tracks))
        .toList(growable: false);
  }

  Future<int> trackCount(int playlistId) async {
    final Expression<int> count = playlistEntries.id.count();
    final TypedResult row =
        await (selectOnly(playlistEntries)
              ..addColumns([count])
              ..where(playlistEntries.playlistId.equals(playlistId)))
            .getSingle();
    return row.read(count) ?? 0;
  }

  /// Rutas de las pistas, en el orden de la lista (para backups).
  Future<List<String>> trackPaths(int playlistId) async {
    final List<QueryRow> rows = await customSelect(
      'SELECT t.path AS path FROM playlist_entries e '
      'INNER JOIN tracks t ON t.id = e.track_id '
      'WHERE e.playlist_id = ? ORDER BY e.position',
      variables: [Variable.withInt(playlistId)],
      readsFrom: {playlistEntries, tracks},
    ).get();
    return rows
        .map((QueryRow row) => row.read<String>('path'))
        .toList(growable: false);
  }

  /// Reordena en una transacción para mantener consistencia si algo falla.
  ///
  /// [entryIdsInOrder] debe contener exactamente las entradas de la lista, sin
  /// repetir ni mezclar entradas ajenas. Las posiciones quedan 0..n-1.
  Future<void> reorder(int playlistId, List<int> entryIdsInOrder) =>
      transaction(() async {
        final List<TypedResult> rows =
            await (selectOnly(playlistEntries)
                  ..addColumns([playlistEntries.id])
                  ..where(playlistEntries.playlistId.equals(playlistId)))
                .get();
        final Set<int> currentIds = rows
            .map((TypedResult r) => r.read(playlistEntries.id)!)
            .toSet();
        final Set<int> requested = entryIdsInOrder.toSet();
        if (requested.length != entryIdsInOrder.length ||
            currentIds.length != requested.length ||
            !currentIds.containsAll(requested)) {
          throw ArgumentError(
            'El orden debe incluir exactamente las entradas de la lista',
          );
        }
        for (int i = 0; i < entryIdsInOrder.length; i++) {
          await (update(playlistEntries)..where(
                (e) =>
                    e.id.equals(entryIdsInOrder[i]) &
                    e.playlistId.equals(playlistId),
              ))
              .write(PlaylistEntriesCompanion(position: Value(i)));
        }
        await (update(playlists)..where((p) => p.id.equals(playlistId))).write(
          PlaylistsCompanion(updatedAt: Value(DateTime.now())),
        );
      });
}
