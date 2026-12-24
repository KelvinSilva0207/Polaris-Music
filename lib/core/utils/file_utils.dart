import 'dart:io';

import 'package:path/path.dart' as p;

import '../constants/app_constants.dart';

/// Resultado de listar archivos de audio en una ubicación.
class AudioListResult {
  const AudioListResult({required this.files, required this.complete});

  final List<String> files;

  /// `true` solo cuando la ubicación pudo verificarse por completo.
  final bool complete;
}

/// Utilidades de archivo sin dependencias de Flutter.
class FileUtils {
  FileUtils._();

  static String extensionOf(String path) {
    final String ext = p.extension(path);
    return ext.isEmpty ? '' : ext.substring(1).toLowerCase();
  }

  static bool isAudioFile(String path) =>
      AppConstants.audioExtensions.contains(extensionOf(path));

  static bool isLrcFile(String path) => extensionOf(path) == 'lrc';

  /// Hash FNV-1a de 32 bits en hexadecimal, estable entre ejecuciones.
  ///
  /// Se usa para nombrar carátulas cacheadas a partir de la ruta o metadatos.
  static String fnv1a(String input) {
    int hash = 0x811c9dc5;
    for (final int codeUnit in input.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  static String sanitizeFileName(String input) {
    final String cleaned = input.replaceAll(
      RegExp(r'[<>:"/\\|?*\x00-\x1F]'),
      '_',
    );
    return cleaned.trim().isEmpty ? 'sin_nombre' : cleaned.trim();
  }

  static Future<Directory> ensureDirectory(String path) async {
    final Directory dir = Directory(path);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Recorre una carpeta devolviendo solo archivos de audio.
  ///
  /// [complete] es `true` solo si la ubicación existió y pudo leerse entera.
  /// Un error de lectura/permisos o una carpeta inexistente marca el resultado
  /// como incompleto para evitar limpiezas destructivas con datos parciales.
  static Future<AudioListResult> listAudioFiles(
    String root, {
    bool recursive = true,
  }) async {
    final List<String> found = <String>[];
    bool complete = true;

    // Se recorre carpeta a carpeta para que una subcarpeta ilegible no aborte
    // la lectura del resto (habitual en Android) pero sí marque el resultado
    // como incompleto. Interpretar ese fallo como una carpeta vacía borraría
    // pistas válidas de la biblioteca.
    Future<void> walk(Directory dir) async {
      final List<FileSystemEntity> entries;
      try {
        entries = await dir.list(followLinks: false).toList();
      } on FileSystemException {
        complete = false;
        return;
      }
      for (final FileSystemEntity entity in entries) {
        if (entity is Directory) {
          if (recursive) await walk(entity);
        } else if (entity is File && isAudioFile(entity.path)) {
          found.add(entity.path);
        }
      }
    }

    try {
      final Directory dir = Directory(root);
      if (!await dir.exists()) {
        return AudioListResult(files: found, complete: false);
      }
      await walk(dir);
      return AudioListResult(files: found, complete: complete);
    } on FileSystemException {
      // Permiso denegado, ruta ausente o error de lectura: resultado
      // incompleto. Nunca se debe interpretar como una carpeta vacía.
      return AudioListResult(files: found, complete: false);
    }
  }

  static Future<int> fileSize(String path) async {
    try {
      return await File(path).length();
    } on FileSystemException {
      return 0;
    }
  }

  /// Busca un `.lrc` junto al archivo de audio (`cancion.mp3` → `cancion.lrc`).
  static Future<File?> siblingLyrics(String audioPath) async {
    final String lrcPath = p.setExtension(audioPath, '.lrc');
    final File file = File(lrcPath);
    return await file.exists() ? file : null;
  }
}
