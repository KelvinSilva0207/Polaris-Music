import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:drift/drift.dart' show Value;
import 'package:path/path.dart' as p;

import '../../../core/constants/app_paths.dart';
import '../../../core/debug/memory_probe.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/utils/audio_tag_snapshot.dart';
import '../../../core/utils/file_utils.dart';
import '../../../core/utils/logger.dart';
import '../../../core/utils/metadata_text.dart';
import '../../../core/utils/replay_gain_tags.dart';
import '../domain/scan_index.dart'
    show FileSignature, ScanIndex, pendingScanPaths;

/// Progreso del escaneo de la biblioteca.
class ScanProgress {
  const ScanProgress({
    required this.processed,
    required this.total,
    this.currentFile = '',
  });

  final int processed;
  final int total;
  final String currentFile;

  double get fraction => total == 0 ? 0 : processed / total;
}

/// Resumen del último escaneo.
class ScanSummary {
  const ScanSummary({
    this.filesFound = 0,
    this.inserted = 0,
    this.updated = 0,
    this.removed = 0,
    this.failed = 0,
    this.duration = Duration.zero,
  });

  final int filesFound;
  final int inserted;
  final int updated;
  final int removed;
  final int failed;
  final Duration duration;

  int get totalProcessed => inserted + updated;

  @override
  String toString() =>
      'ScanSummary(encontrados: $filesFound, '
      'nuevos: $inserted, actualizados: $updated, eliminados: $removed, '
      'errores: $failed)';
}

/// Argumentos enviados al isolate: **solo** datos planos y enviables.
///
/// Nunca debe contener `AppDatabase`, `DatabaseConnection`, `LibraryScanner`,
/// `Future` ni closures: el VM serializa este objeto para cruzar el límite.
class _ScanBatchArgs {
  const _ScanBatchArgs(this.paths, this.artworkDir, this.needsImage);

  final List<String> paths;
  final String artworkDir;
  final List<bool> needsImage;
}

/// Metadata serializable extraída en un isolate de fondo.
///
/// Todos sus campos son primitivos (`String`/`int`/`bool`) o `null`: es el DTO
/// que cruza el puente del isolate. No guarda bytes de carátulas.
class _ScannedFile {
  const _ScannedFile({
    required this.path,
    required this.title,
    required this.artist,
    required this.album,
    required this.albumArtist,
    required this.genre,
    required this.year,
    required this.trackNumber,
    required this.discNumber,
    required this.durationMs,
    required this.bitrate,
    required this.sampleRate,
    required this.format,
    required this.size,
    required this.modifiedMs,
    this.artworkPath,
    this.lyrics,
    this.lyricsSynced = false,
    this.replayGain,
  });

  final String path;
  final String title;
  final String artist;
  final String album;
  final String albumArtist;
  final String genre;
  final int? year;
  final int? trackNumber;
  final int? discNumber;
  final int durationMs;
  final int? bitrate;
  final int? sampleRate;
  final String format;
  final int size;
  final int modifiedMs;

  /// Huella calculada en el isolate junto a la metadata que se acaba de leer.
  /// Evita un segundo `statSync` por pista en el isolate principal.
  FileSignature get signature => FileSignature(size, modifiedMs);

  /// Ruta ya escrita en disco por el isolate (nunca bytes en memoria).
  final String? artworkPath;
  final String? lyrics;
  final bool lyricsSynced;

  /// null = formato no cubierto o lectura fallida (no tocar lo guardado).
  final ReplayGainTags? replayGain;
}

/// Escanea carpetas en isolates y persiste en Drift.
///
/// - La metadata se lee con `audio_metadata_reader` en lotes dentro de
///   `Isolate.run`, así la UI no se congela con bibliotecas grandes.
/// - El upsert conserva favoritos, playCount y fechas de alta.
/// - Las carátulas se cachean en `AppPaths.artwork()` con un hash estable de
///   la ruta (no se duplica la imagen en la base de datos).
class LibraryScanner {
  LibraryScanner(this._db, {this._settings})
    : _folders = _db.folderDao,
      _tracks = _db.trackDao,
      _lyrics = _db.lyricsDao;

  static const String _tag = 'Scanner';
  // Lote pequeño: el isolate lee y guarda las carátulas antes de devolver la
  // metadata. 48 archivos podían retener decenas de MB de golpe; con 12 el
  // pico baja mucho y el escaneo sigue siendo rápido.
  static const int _batchSize = 12;
  // Si la app se cierra a mitad de un escaneo largo, como mucho se reabren
  // este número de pistas; el resto ya tiene su huella persistida.
  static const int _indexFlushEvery = 200;

  final AppDatabase _db;
  final SettingsService? _settings;
  final FolderDao _folders;
  final TrackDao _tracks;
  final LyricsDao _lyrics;

  final StreamController<ScanProgress> _progress =
      StreamController<ScanProgress>.broadcast();
  bool _running = false;

  Stream<ScanProgress> get progress => _progress.stream;
  bool get isRunning => _running;

  /// Escanea explícitamente un conjunto de rutas sin tocar el resto de la
  /// biblioteca. Es el modo usado por el importador de Metrolist: añade/binda
  /// archivos pero nunca elimina pistas de otras carpetas.
  Future<ScanSummary> scanPaths(Iterable<String> paths) async {
    _ensureNotRunning();
    _running = true;
    try {
      final List<String> found = <String>[];
      bool scanComplete = true;
      for (final String path in paths) {
        final AudioListResult result = await FileUtils.listAudioFiles(
          path,
          recursive: true,
        );
        found.addAll(result.files);
        if (!result.complete) scanComplete = false;
      }
      final Set<String> unique = found.toSet();
      if (!scanComplete) {
        // Importación parcial: igual que en `scanAll`, se descarta todo antes
        // de escribir para no confirmar una visión incompleta del disco.
        return ScanSummary(filesFound: unique.length);
      }
      if (unique.isEmpty) return const ScanSummary();
      final Set<String> knownPaths = (await _tracks.allPaths()).toSet();
      final ScanIndex index = _readIndex();
      final Set<String> pending = await pendingScanPaths(
        paths: unique,
        knownPaths: knownPaths,
        index: index,
      );
      return await _index(
        found: unique,
        pending: pending,
        knownPaths: knownPaths,
        index: index,
        removeMissing: false,
      );
    } finally {
      _running = false;
    }
  }

  /// Solo las rutas nuevas o cuyo tamaño/fecha cambió necesitan abrirse.
  ///
  /// `stat()` es una llamada al sistema muy barata frente a leer etiquetas y
  /// carátulas. Las pistas ya indexadas y sin cambios no se vuelven a tocar.
  ScanIndex _readIndex() =>
      ScanIndex(_settings?.scanIndex ?? const <String, String>{});

  void _ensureNotRunning() {
    if (_running) throw StateError('Ya hay un escaneo en curso.');
  }

  /// [force] solo lo pide la acción “Escanear” del usuario (o un cambio de
  /// carpetas). El arranque usa el índice y no reabre archivos sin cambios.
  Future<ScanSummary> scanAll({
    bool removeMissing = true,
    bool force = false,
  }) async {
    _ensureNotRunning();
    _running = true;
    try {
      final List<ScanFolderRow> folders = await _folders.getAll();
      final Set<String> found = <String>{};
      var scanComplete = true;
      for (final ScanFolderRow folder in folders) {
        final result = await FileUtils.listAudioFiles(
          folder.path,
          recursive: folder.recursive,
        );
        found.addAll(result.files);
        if (!result.complete) scanComplete = false;
      }
      if (!scanComplete) {
        // La recopilación falló en al menos una ubicación: se descarta el
        // resultado antes de abrir la transacción. Así un escaneo incompleto
        // no escribe metadatos, letras, pistas, índice ni `lastScanAt`.
        AppLog.w(
          _tag,
          'Escaneo incompleto: se descartan ${found.length} archivos '
          'encontrados en las ubicaciones legibles.',
        );
        return ScanSummary(filesFound: found.length);
      }
      final Set<String> knownPaths = (await _tracks.allPaths()).toSet();
      final ScanIndex index = force
          ? ScanIndex(const <String, String>{})
          : _readIndex();
      final Set<String> pending = await pendingScanPaths(
        paths: found,
        knownPaths: knownPaths,
        index: index,
        force: force,
      );
      // Sin ubicaciones configuradas no hay nada que verificar: borrar todas
      // las pistas locales sería una limpieza destructiva, no un escaneo.
      final bool canRemoveMissing =
          removeMissing && scanComplete && folders.isNotEmpty;
      final ScanSummary summary = await _index(
        found: found,
        pending: pending,
        knownPaths: knownPaths,
        index: index,
        removeMissing: canRemoveMissing,
        scanComplete: scanComplete,
      );
      if (scanComplete) {
        for (final ScanFolderRow folder in folders) {
          await _folders.markScanned(folder.id);
        }
      }
      return summary;
    } finally {
      _running = false;
    }
  }

  Future<ScanSummary> _index({
    required Set<String> found,
    required Set<String> pending,
    required Set<String> knownPaths,
    required ScanIndex index,
    required bool removeMissing,
    bool scanComplete = false,
  }) async {
    final Stopwatch watch = Stopwatch()..start();
    int inserted = 0;
    int updated = 0;
    int failed = 0;
    int removed = 0;
    // Se acumulan y se aplican en bloque: `withSignature` por archivo copiaba
    // el mapa completo tantas veces como pistas hubiera.
    final Map<String, String> scannedSignatures = <String, String>{};
    int flushedSignatures = 0;

    try {
      // Solo se abre lo que cambió. El resto ya está en Drift con sus
      // metadatos y carátula: releerlos era el coste principal del escaneo.
      // Las imágenes de varios MB siguen sin cruzar el isolate.
      final List<String> all = pending.toList(growable: false);
      final String artworkDir = (await AppPaths.artwork()).path;
      // Solo nombres: no se abren ni decodifican imágenes. Permite recuperar
      // la ruta de las pistas ya indexadas sin repetir la lectura incrustada.
      final Map<String, String> cachedArtwork = _readCachedArtwork(artworkDir);

      MemoryProbe.mark('scan:start');
      int processed = 0;

      // Todas las escrituras en una sola transacción: Drift publica el cambio
      // de `tracks` al confirmar, en vez de reemitir la biblioteca completa
      // (dos `List<Track>`) por cada archivo upsertado.
      await _db.transaction(() async {
        for (int start = 0; start < all.length; start += _batchSize) {
          final int end = (start + _batchSize) > all.length
              ? all.length
              : start + _batchSize;
          final List<String> batch = all.sublist(start, end);
          final List<bool> needsImage = <bool>[
            for (final String path in batch) pending.contains(path),
          ];
          // El isolate guarda la carátula en disco y devuelve solo la ruta:
          // ningún byte de imagen cruza al isolate principal. El helper es de
          // nivel superior para no capturar `this` ni la transacción de Drift.
          final List<_ScannedFile?> parsed = await _readBatchInIsolate(
            batch,
            artworkDir,
            needsImage,
          );

          for (final _ScannedFile? file in parsed) {
            if (file == null) {
              failed++;
              continue;
            }
            try {
              final bool isNew = !knownPaths.contains(file.path);
              // Si el isolate no leyó la carátula (pista ya indexada), se
              // reutiliza la copia en disco. `Value.absent()` evita borrar la
              // ruta existente cuando no hay ninguna copia cacheada.
              final String? cachedName =
                  cachedArtwork[FileUtils.fnv1a(file.path)];
              final String? artworkPath =
                  file.artworkPath ??
                  (cachedName == null ? null : p.join(artworkDir, cachedName));
              final int id = await _tracks.upsertScanned(
                TracksCompanion.insert(
                  path: file.path,
                  title: file.title,
                  artist: Value(file.artist),
                  album: Value(file.album),
                  albumArtist: Value(
                    file.albumArtist.isEmpty ? null : file.albumArtist,
                  ),
                  genre: Value(file.genre.isEmpty ? null : file.genre),
                  year: Value(file.year),
                  trackNumber: Value(file.trackNumber),
                  discNumber: Value(file.discNumber),
                  durationMs: Value(file.durationMs),
                  bitrate: Value(file.bitrate),
                  sampleRate: Value(file.sampleRate),
                  format: Value(file.format),
                  fileSize: Value(file.size),
                  replayGainTrackDb: _replayGainColumn(
                    file.replayGain,
                    (ReplayGainTags tags) => tags.trackGainDb,
                  ),
                  replayGainAlbumDb: _replayGainColumn(
                    file.replayGain,
                    (ReplayGainTags tags) => tags.albumGainDb,
                  ),
                  replayGainTrackPeak: _replayGainColumn(
                    file.replayGain,
                    (ReplayGainTags tags) => tags.trackPeak,
                  ),
                  replayGainAlbumPeak: _replayGainColumn(
                    file.replayGain,
                    (ReplayGainTags tags) => tags.albumPeak,
                  ),
                  artworkPath: artworkPath == null
                      ? const Value<String?>.absent()
                      : Value<String?>(artworkPath),
                ),
              );

              if (file.lyrics != null && file.lyrics!.trim().isNotEmpty) {
                await _lyrics.save(
                  id,
                  file.lyrics!,
                  synced: file.lyricsSynced,
                  source: 'embedded',
                );
              }

              // Solo se guarda la huella de lo que se indexó con éxito: un
              // fallo se reintenta en el próximo escaneo. La firma ya viene del
              // isolate, sin un segundo `stat` en el hilo de la interfaz.
              scannedSignatures[file.path] = file.signature.encoded;

              if (isNew) {
                inserted++;
              } else {
                updated++;
              }
            } catch (error, stack) {
              failed++;
              AppLog.w(_tag, 'No se pudo indexar ${file.path}', error, stack);
            }
          }

          processed += batch.length;
          if (!_progress.isClosed) {
            _progress.add(
              ScanProgress(
                processed: processed,
                total: all.length,
                currentFile: batch.isEmpty ? '' : batch.last,
              ),
            );
          }
          if (processed % (_batchSize * 10) == 0) {
            MemoryProbe.mark('scan:batch:$processed');
          }
          if (scannedSignatures.length - flushedSignatures >=
              _indexFlushEvery) {
            await _persistIndex(index.withSignatures(scannedSignatures));
            flushedSignatures = scannedSignatures.length;
          }
        }

        ScanIndex nextIndex = index.withSignatures(scannedSignatures);
        if (removeMissing && scanComplete) {
          final int before = await _tracks.count();
          await _tracks.deleteMissingPaths(found);
          final int after = await _tracks.count();
          removed = before - after;
          nextIndex = nextIndex.retainAll(found);
        }
        if (scannedSignatures.isNotEmpty || (removeMissing && scanComplete)) {
          await _persistIndex(nextIndex);
        }
      });
      MemoryProbe.mark('scan:end');

      watch.stop();
      final ScanSummary summary = ScanSummary(
        filesFound: found.length,
        inserted: inserted,
        updated: updated,
        removed: removed,
        failed: failed,
        duration: watch.elapsed,
      );
      AppLog.i(_tag, '$summary en ${watch.elapsed.inSeconds}s');
      return summary;
    } finally {
      watch.stop();
    }
  }

  Future<void> _persistIndex(ScanIndex value) async {
    if (_settings == null) return;
    try {
      await _settings.setScanIndex(value.toMap(), notify: false);
    } catch (error, stack) {
      // Perder el índice solo encarece el próximo escaneo: nunca debe abortar
      // la indexación que ya se hizo en la base de datos.
      AppLog.w(_tag, 'No se pudo persistir el índice de escaneo', error, stack);
    }
  }

  /// Recupera rutas de carátula que un escaneo anterior dejó a NULL.
  ///
  /// Solo consulta nombres del caché en disco: no abre ni decodifica imágenes,
  /// por lo que no aumenta el pico de RAM. Se ejecuta una vez al arrancar,
  /// aunque el escaneo automático esté desactivado.
  Future<int> restoreArtworkPaths() async {
    final String artworkDir = (await AppPaths.artwork()).path;
    final Map<String, String> cached = _readCachedArtwork(artworkDir);
    if (cached.isEmpty) return 0;

    final List<TrackRow> rows = await _tracks.allRows();
    int restored = 0;
    for (final TrackRow row in rows) {
      final String? current = row.artworkPath;
      // async para no recorrer miles de rutas con `existsSync` antes de que
      // la interfaz pueda mostrar las pistas ya indexadas.
      if (current != null &&
          current.isNotEmpty &&
          await File(current).exists()) {
        continue;
      }
      final String? name = cached[FileUtils.fnv1a(row.path)];
      if (name == null) continue;
      await _tracks.setArtworkPath(row.id, p.join(artworkDir, name));
      restored++;
    }
    if (restored > 0) {
      AppLog.i(_tag, 'Carátulas recuperadas del caché en disco: $restored');
    }
    return restored;
  }

  Future<void> dispose() async {
    await _progress.close();
  }
}

/// Punto de entrada del isolate. Vive en el ámbito superior (no es método de
/// instancia ni está anidado en el callback de Drift), por lo que su closure no
/// puede capturar `this`, la conexión de base de datos ni un `_Future`.
Future<List<_ScannedFile?>> _readBatchInIsolate(
  List<String> paths,
  String artworkDir,
  List<bool> needsImage,
) {
  final _ScanBatchArgs args = _ScanBatchArgs(paths, artworkDir, needsImage);
  return Isolate.run<List<_ScannedFile?>>(() => _scanBatch(args));
}

/// Lee un lote de archivos y guarda sus carátulas en disco, dentro del isolate.
///
/// Devuelve solo rutas: los `Uint8List` de portadas nunca cruzan el puente y
/// mueren con el isolate al terminar el lote.
Future<List<_ScannedFile?>> _scanBatch(_ScanBatchArgs args) async {
  final Directory artworkDir = Directory(args.artworkDir);
  if (!artworkDir.existsSync()) {
    artworkDir.createSync(recursive: true);
  }
  final List<_ScannedFile?> result = <_ScannedFile?>[];
  for (int i = 0; i < args.paths.length; i++) {
    result.add(await _parseFile(args.paths[i], artworkDir, args.needsImage[i]));
  }
  return result;
}

Future<_ScannedFile?> _parseFile(
  String path,
  Directory artworkDir,
  bool needArtwork,
) async {
  final File file = File(path);
  try {
    // Una sola llamada asíncrona aporta size y mtime. Antes se hacía aquí un
    // `lengthSync()` y después otro `statSync()` en el hilo principal.
    final FileStat stat = await file.stat();
    // Una sola lectura del archivo aporta los metadatos comunes y ReplayGain.
    final AudioTagSnapshot snapshot = readAudioTagSnapshot(
      file,
      getImage: needArtwork,
    );
    final AudioMetadata metadata = snapshot.metadata;
    final String fallbackTitle = p.basenameWithoutExtension(path);
    final String rawArtist = (metadata.artist ?? '').trim();
    final String rawAlbum = (metadata.album ?? '').trim();
    final String title = MetadataText.clean(metadata.title, fallbackTitle);
    // Vacío mantiene el "Desconocido" de siempre; corrupto usa el archivo.
    final String artist = rawArtist.isEmpty
        ? 'Desconocido'
        : MetadataText.clean(rawArtist, fallbackTitle);
    final String album = rawAlbum.isEmpty
        ? 'Desconocido'
        : MetadataText.clean(rawAlbum, fallbackTitle);
    final String albumArtist = MetadataText.clean(metadata.albumArtist, '');
    final String genre = metadata.genres.isEmpty
        ? ''
        : MetadataText.clean(metadata.genres.first, '');
    // Las etiquetas incrustadas también llegan con mojibake: conservamos los
    // saltos de línea del LRC y reparamos solo la codificación.
    final String lyrics = MetadataText.repairLines(metadata.lyrics ?? '');

    final Picture? picture = needArtwork && metadata.pictures.isNotEmpty
        ? metadata.pictures.first
        : null;
    final String? artworkPath = picture == null
        ? null
        : await _writeArtwork(
            path,
            picture.bytes,
            picture.mimetype,
            artworkDir,
          );

    return _ScannedFile(
      path: path,
      title: title,
      artist: artist,
      album: album,
      albumArtist: albumArtist,
      genre: genre,
      year: metadata.year?.year == 0 ? null : metadata.year?.year,
      trackNumber: metadata.trackNumber,
      discNumber: metadata.discNumber,
      durationMs: metadata.duration?.inMilliseconds ?? 0,
      bitrate: metadata.bitrate,
      sampleRate: metadata.sampleRate,
      format: FileUtils.extensionOf(path).toUpperCase(),
      size: stat.size,
      modifiedMs: stat.modified.millisecondsSinceEpoch,
      artworkPath: artworkPath,
      lyrics: lyrics.trim().isEmpty ? null : lyrics,
      lyricsSynced: lyrics.contains('['),
      replayGain: snapshot.replayGain,
    );
  } catch (_) {
    // Formatos sin parser o archivos corruptos: se omiten sin abortar el lote.
    return null;
  }
}

/// Convierte un campo ReplayGain en el valor de Drift.
///
/// - Lectura no realizada o fallida (`tags == null`): `absent`, no se toca la
///   columna existente.
/// - Lectura correcta sin etiqueta: `null`, limpia un valor viejo si lo había.
/// - Lectura correcta con valor: lo guarda.
Value<double?> _replayGainColumn(
  ReplayGainTags? tags,
  double? Function(ReplayGainTags tags) select,
) {
  if (tags == null) return const Value<double?>.absent();
  return Value<double?>(select(tags));
}

/// Índice de las carátulas ya guardadas en disco, por hash de la ruta.
///
/// Solo lee nombres de archivo: el objetivo es conservar las rutas de las
/// pistas existentes sin volver a extraer ni decodificar imágenes (el pico de
/// RAM que se quiso evitar). Si no hay copia, se deja el valor ausente para
/// que Drift no sobrescriba la ruta ya persistida.
Map<String, String> _readCachedArtwork(String artworkDir) {
  final Directory dir = Directory(artworkDir);
  final Map<String, String> byHash = <String, String>{};
  if (!dir.existsSync()) return byHash;
  for (final FileSystemEntity entity in dir.listSync(followLinks: false)) {
    if (entity is! File) continue;
    final String name = p.basename(entity.path);
    byHash[p.basenameWithoutExtension(name)] = name;
  }
  return byHash;
}

/// Guarda la carátula ya redimensionada (máx. 600 px) y devuelve su ruta.
///
/// Se conserva el archivo original si la versión redimensionada ocupa más;
/// así el caché en disco nunca crece respecto a la carátula incrustada.
Future<String?> _writeArtwork(
  String path,
  Uint8List bytes,
  String mime,
  Directory artworkDir,
) async {
  if (bytes.isEmpty) return null;
  Uint8List output = bytes;
  String ext = _extensionForMime(mime);

  try {
    final ui.Codec codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 600,
    );
    ui.Image? decoded;
    try {
      final ui.FrameInfo frame = await codec.getNextFrame();
      decoded = frame.image;
      final ByteData? data = await decoded.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (data != null) {
        final Uint8List resized = data.buffer.asUint8List();
        if (resized.length < bytes.length) {
          output = resized;
          ext = 'png';
        }
      }
    } finally {
      decoded?.dispose();
      codec.dispose();
    }
  } catch (_) {
    // Códec no disponible para ese formato: se guarda el original tal cual.
  }

  try {
    final String name = '${FileUtils.fnv1a(path)}.$ext';
    final File target = File(p.join(artworkDir.path, name));
    if (!target.existsSync()) {
      await target.writeAsBytes(output, flush: true);
    }
    return target.path;
  } catch (_) {
    return null;
  }
}

String _extensionForMime(String mime) {
  final String normalized = mime.toLowerCase();
  if (normalized.contains('png')) return 'png';
  if (normalized.contains('webp')) return 'webp';
  if (normalized.contains('gif')) return 'gif';
  if (normalized.contains('bmp')) return 'bmp';
  return 'jpg';
}
