import 'package:flutter/foundation.dart';

/// Información de una release de GitHub y disponibilidad de actualización.
@immutable
class UpdateInfo {
  const UpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.isUpdateAvailable,
    this.title = '',
    this.changelog = '',
    this.htmlUrl = '',
    this.downloadUrl,
    this.assetName,
    this.publishedAt,
    // Metadatos de integridad del activo seleccionado. Se aceptan varios
    // alias para no romper consumidores ni pruebas existentes.
    int? assetSize,
    int? expectedSize,
    int? expectedSizeBytes,
    int? size,
    String? assetDigest,
    String? expectedSha256,
    String? expectedDigest,
    String? digest,
    String? sha256,
  }) : _size = assetSize ?? expectedSize ?? expectedSizeBytes ?? size,
       _digest =
           assetDigest ?? expectedSha256 ?? expectedDigest ?? digest ?? sha256;

  final String currentVersion;
  final String latestVersion;
  final bool isUpdateAvailable;
  final String title;
  final String changelog;
  final String htmlUrl;
  final String? downloadUrl;
  final String? assetName;
  final DateTime? publishedAt;

  final int? _size;
  final String? _digest;

  /// Tamaño esperado del activo, en bytes. `null` si no está disponible.
  int? get assetSize => _size;

  /// Alias de [assetSize].
  int? get expectedSize => _size;

  /// Alias de [assetSize].
  int? get expectedSizeBytes => _size;

  /// Alias de [assetSize].
  int? get size => _size;

  /// SHA-256 esperado del activo, en hexadecimal minúsculas. `null` si no
  /// está disponible o es inválido.
  String? get assetDigest => _digest;

  /// Alias de [assetDigest].
  String? get expectedSha256 => _digest;

  /// Alias de [assetDigest].
  String? get expectedDigest => _digest;

  /// Alias de [assetDigest].
  String? get digest => _digest;

  /// Alias de [assetDigest].
  String? get sha256 => _digest;

  /// `true` si hay tamaño y SHA-256 disponibles para validar la descarga.
  bool get hasIntegrityMetadata => _size != null && _digest != null;

  /// Alias de [hasIntegrityMetadata].
  bool get hasMetadata => hasIntegrityMetadata;

  static const UpdateInfo upToDate = UpdateInfo(
    currentVersion: '',
    latestVersion: '',
    isUpdateAvailable: false,
  );
}
