import 'package:path/path.dart' as p;

import '../../../core/database/app_database.dart';
import '../../../core/models/track.dart';
import '../../../core/utils/m3u_parser.dart';
import '../domain/playlist_entry.dart';
import '../domain/smart_playlist.dart';
import 'library_repository.dart';

/// Error de validación de una lista (nombre vacío o repetido).
class PlaylistValidationException implements Exception {
  const PlaylistValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Resultado de importar una lista M3U/M3U8.
///
/// Implementa [int] para mantener compatibilidad con el código que espera el
/// número de pistas importadas, pero añade contadores e identificadores para
/// informar de las pistas no encontradas y de las coincidencias ambiguas.
class M3uImportResult {
  const M3uImportResult({
    this.imported = 0,
    this.missing = 0,
    this.ambiguous = 0,
    this.skipped = 0,
    this.playlistId,
    this.playlistName,
    this.missingPaths = const <String>[],
    this.ambiguousPaths = const <String>[],
  });

  final int imported;
  final int missing;
  final int ambiguous;
  final int skipped;
  final int? playlistId;
  final String? playlistName;
  final List<String> missingPaths;
  final List<String> ambiguousPaths;

  // --- Aliases de compatibilidad ---
  int get added => imported;
  int get found => imported;
  int get count => imported;
  int get tracksImported => imported;
  int get tracksAdded => imported;
  int get created => playlistId == null ? 0 : 1;
  int get playlistCreated => created;
  int get skippedCount => skipped;
  int get missingCount => missing;
  int get ambiguousCount => ambiguous;
  List<String> get missingEntries => missingPaths;
  List<String> get missingLocations => missingPaths;
  List<String> get ambiguousEntries => ambiguousPaths;
  List<String> get ambiguousLocations => ambiguousPaths;
  int? get id => playlistId;
  int? get listId => playlistId;
  String? get name => playlistName;
  String? get listName => playlistName;

  @override
  bool operator ==(Object other) {
    if (other is M3uImportResult) {
      return imported == other.imported &&
          missing == other.missing &&
          ambiguous == other.ambiguous &&
          skipped == other.skipped &&
          playlistId == other.playlistId;
    }
    if (other is int) return imported == other;
    return false;
  }

  @override
  int get hashCode =>
      Object.hash(imported, missing, ambiguous, skipped, playlistId);

  @override
  String toString() =>
      'M3uImportResult(imported: $imported, missing: $missing, '
      'ambiguous: $ambiguous, skipped: $skipped, playlistId: $playlistId)';
}

typedef M3uImportSummary = M3uImportResult;
typedef M3uImportReport = M3uImportResult;

/// Listas locales, listas inteligentes e intercambio M3U.
///
/// La UI solo ve [Track], [PlaylistEntry] y [PlaylistRow]; Drift queda
/// confinado aquí.
class PlaylistService {
  PlaylistService(this._db, this._repository);

  final AppDatabase _db;
  final LibraryRepository _repository;

  PlaylistDao get _dao => _db.playlistDao;

  /// Regla única de validación de nombres para crear y renombrar.
  ///
  /// Devuelve el mensaje de error o `null` si el nombre es válido. Compara sin
  /// distinguir mayúsculas ni espacios exteriores.
  static String? validateName(
    String raw,
    Iterable<PlaylistRow> existing, {
    int? excludeId,
  }) {
    final String name = raw.trim();
    if (name.isEmpty) return 'El nombre no puede estar vacío';
    final String key = name.toLowerCase();
    for (final PlaylistRow row in existing) {
      if (row.id == excludeId) continue;
      if (row.name.trim().toLowerCase() == key) {
        return 'Ya existe una lista con ese nombre';
      }
    }
    return null;
  }

  Future<void> _validateName(String raw, {int? excludeId}) async {
    final String? error = validateName(
      raw,
      await _dao.getAll(),
      excludeId: excludeId,
    );
    if (error != null) throw PlaylistValidationException(error);
  }

  Stream<List<PlaylistRow>> watchAll() => _dao.watchAll();

  Future<int> create(String name) async {
    await _validateName(name);
    return _dao.create(name.trim());
  }

  Future<int> createSmart(String name, SmartPlaylistRule rule) async {
    await _validateName(name);
    return _dao.createSmart(name.trim(), rule.name);
  }

  Future<void> rename(int id, String name) async {
    await _validateName(name, excludeId: id);
    await _dao.rename(id, name.trim());
  }

  Future<void> delete(int id) => _dao.deletePlaylist(id);

  /// Conserva la inserción directa antigua (sin deduplicar).
  Future<void> addTrack(int playlistId, int trackId) =>
      _dao.addTrack(playlistId, trackId);

  /// Añade pistas al final en orden, omitiendo las que ya están en la lista y
  /// las repetidas dentro del mismo lote. Devuelve cuántas se añadieron.
  Future<int> addTracks(int playlistId, List<int> trackIds) =>
      _dao.addTracks(playlistId, trackIds, skipDuplicates: true);

  /// Entradas de una lista normal con su id estable, en orden de reproducción.
  Future<List<PlaylistEntry>> entriesOf(int playlistId) async {
    final List<PlaylistEntryWithTrack> rows = await _dao.entriesOf(playlistId);
    return rows
        .map(
          (PlaylistEntryWithTrack row) => PlaylistEntry(
            entryId: row.entryId,
            track: Track.fromRow(row.track),
          ),
        )
        .toList(growable: false);
  }

  /// Observa las entradas de una lista normal para que la UI se actualice al
  /// añadir, quitar o reordenar.
  Stream<List<PlaylistEntry>> watchEntries(int playlistId) => _dao
      .watchEntries(playlistId)
      .map(
        (List<PlaylistEntryWithTrack> rows) => rows
            .map(
              (PlaylistEntryWithTrack row) => PlaylistEntry(
                entryId: row.entryId,
                track: Track.fromRow(row.track),
              ),
            )
            .toList(growable: false),
      );

  /// Quita una entrada de la lista sin eliminar la pista de la biblioteca.
  Future<bool> removeEntry(int playlistId, int entryId) async {
    final int removed = await _dao.removeEntry(entryId, playlistId: playlistId);
    return removed > 0;
  }

  /// Persiste el nuevo orden de las entradas de una lista.
  Future<void> reorderEntries(int playlistId, List<int> entryIdsInOrder) =>
      _dao.reorder(playlistId, entryIdsInOrder);

  /// Pistas de una lista. En las inteligentes se evalúa la regla contra la
  /// biblioteca actual para que reflejen cambios sin reescribir entradas.
  Future<List<Track>> tracksOf(PlaylistRow playlist) async {
    if (playlist.isSmart) {
      final SmartPlaylistRule? rule = SmartPlaylistRule.fromName(
        playlist.description ?? '',
      );
      if (rule == null) return const <Track>[];
      return rule.apply(await _repository.all());
    }
    final List<TrackRow> rows = await _dao.tracksOf(playlist.id);
    return rows.map(Track.fromRow).toList(growable: false);
  }

  /// Nombre libre para importaciones, con sufijo incremental si ya existe.
  Future<String> _freeName(String base) async {
    final List<PlaylistRow> rows = await _dao.getAll();
    final Set<String> used = rows
        .map((PlaylistRow row) => row.name.trim().toLowerCase())
        .toSet();
    String candidate = base.trim();
    if (candidate.isEmpty) candidate = 'Lista';
    if (!used.contains(candidate.toLowerCase())) return candidate;
    int suffix = 2;
    while (used.contains('$candidate ($suffix)'.toLowerCase())) {
      suffix++;
    }
    return '$candidate ($suffix)';
  }

  /// Importa un M3U/M3U8 creando una lista normal con las pistas indexadas.
  ///
  /// Devuelve un [M3uImportResult] con el número de pistas importadas y los
  /// contadores de pistas ausentes, coincidencias ambiguas y entradas omitidas
  /// (URLs remotas, etc.). Las pistas ausentes se omiten sin abortar la
  /// importación. La creación y la inserción se hacen en una sola transacción
  /// para no dejar listas a medias. Si ninguna pista coincide, no se crea
  /// ninguna lista.
  ///
  /// Se conservan las repeticiones legítimas: una pista que aparece varias
  /// veces en el archivo genera varias entradas en la lista.
  Future<M3uImportResult> importM3u(String filePath) async {
    final M3uDocument document = await M3uDocument.read(filePath);
    if (document.entries.isEmpty) {
      return const M3uImportResult();
    }
    final Map<String, List<Track>> byPath = <String, List<Track>>{};
    for (final Track track in await _repository.all()) {
      byPath
          .putIfAbsent(p.normalize(track.path).toLowerCase(), () => <Track>[])
          .add(track);
    }
    final List<int> found = <int>[];
    int missing = 0;
    int ambiguous = 0;
    int skipped = 0;
    final List<String> missingPaths = <String>[];
    final List<String> ambiguousPaths = <String>[];
    for (final M3uEntry entry in document.entries) {
      final String location = entry.location;
      if (location.startsWith('http://') ||
          location.startsWith('https://') ||
          location.startsWith('content:')) {
        skipped++;
        continue;
      }
      final String key = p.normalize(location).toLowerCase();
      final List<Track> candidates = byPath[key] ?? const <Track>[];
      if (candidates.isEmpty) {
        missing++;
        missingPaths.add(location);
        continue;
      }
      if (candidates.length > 1) {
        ambiguous++;
        ambiguousPaths.add(location);
        continue;
      }
      found.add(candidates.single.id);
    }
    if (found.isEmpty) {
      return M3uImportResult(
        imported: 0,
        missing: missing,
        ambiguous: ambiguous,
        skipped: skipped,
        missingPaths: List<String>.unmodifiable(missingPaths),
        ambiguousPaths: List<String>.unmodifiable(ambiguousPaths),
      );
    }
    final String name = await _freeName(p.basenameWithoutExtension(filePath));
    int playlistId = 0;
    await _db.transaction(() async {
      playlistId = await create(name);
      for (final int trackId in found) {
        await _dao.addTrack(playlistId, trackId);
      }
    });
    return M3uImportResult(
      imported: found.length,
      missing: missing,
      ambiguous: ambiguous,
      skipped: skipped,
      playlistId: playlistId,
      playlistName: name,
      missingPaths: List<String>.unmodifiable(missingPaths),
      ambiguousPaths: List<String>.unmodifiable(ambiguousPaths),
    );
  }

  /// Exporta pistas a un M3U8 con rutas absolutas y títulos conocidos.
  Future<void> exportM3u(String filePath, List<Track> tracks) async {
    final List<M3uEntry> entries = <M3uEntry>[];
    for (final Track track in tracks) {
      if (track.path.isEmpty) continue;
      entries.add(
        M3uEntry(
          location: track.path,
          title: '${track.artist} - ${track.title}',
          durationSeconds: track.duration.inSeconds,
        ),
      );
    }
    await M3uDocument(entries).write(filePath);
  }
}
