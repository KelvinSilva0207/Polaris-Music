import 'dart:io';

import 'package:crypto/crypto.dart';

/// Resultado de la verificación de integridad de un archivo descargado.
///
/// Tres estados posibles:
/// - [Verified]: todas las comprobaciones disponibles pasaron.
/// - [Unverified]: no existen metadatos suficientes para verificar.
/// - [Rejected]: alguna comprobación disponible falló.
sealed class DownloadVerificationResult {
  const DownloadVerificationResult({
    required this.sizeChecked,
    required this.hashChecked,
  });

  /// `true` si se comprobó el tamaño contra `expectedSize`.
  final bool sizeChecked;

  /// `true` si se comprobó el SHA-256 contra `expectedSha256`.
  final bool hashChecked;

  /// `true` si el resultado es [Verified].
  bool get isVerified => this is Verified;

  /// `true` si el resultado es [Unverified].
  bool get isUnverified => this is Unverified;

  /// `true` si el resultado es [Rejected].
  bool get isRejected => this is Rejected;
}

/// Todas las comprobaciones disponibles pasaron.
class Verified extends DownloadVerificationResult {
  const Verified({required super.sizeChecked, required super.hashChecked});
}

/// No existen metadatos suficientes para verificar.
class Unverified extends DownloadVerificationResult {
  const Unverified({required super.sizeChecked, required super.hashChecked});
}

/// Alguna comprobación disponible falló.
class Rejected extends DownloadVerificationResult {
  /// Motivo legible del rechazo.
  final String reason;

  const Rejected({
    required super.sizeChecked,
    required super.hashChecked,
    required this.reason,
  });
}

/// Prefijo reconocido para digests SHA-256 provistos por GitHub.
const String _sha256Prefix = 'sha256:';

/// Longitud esperada de un digest SHA-256 en hexadecimal.
const int _sha256HexLength = 64;

/// Expresión regular para validar un digest SHA-256 en hexadecimal.
final RegExp _sha256Hex = RegExp(r'^[0-9a-fA-F]{64}$');

/// Verifica la integridad de un archivo descargado.
///
/// - Comprueba que el archivo exista y no esté vacío.
/// - Compara el tamaño contra [expectedSize] cuando no es `null`.
/// - Calcula el SHA-256 mediante streaming (`File.openRead()` + `crypto`) y
///   lo compara contra [expectedSha256] cuando no es `null`.
/// - Nunca carga el archivo completo en memoria.
/// - Si ambos metadatos son `null`, devuelve [DownloadVerificationResult.unverified].
/// - Si [expectedSha256] tiene formato inválido, devuelve
///   [DownloadVerificationResult.rejected] con razón `digest_malformado`.
Future<DownloadVerificationResult> verifyDownloadedFile(
  File file, {
  int? expectedSize,
  String? expectedSha256,
}) async {
  // 1. El archivo debe existir y ser accesible.
  if (!await file.exists()) {
    return const Rejected(
      sizeChecked: false,
      hashChecked: false,
      reason: 'archivo_inexistente',
    );
  }

  // 2. El archivo no debe estar vacío.
  final int size = await file.length();
  if (size == 0) {
    return const Rejected(
      sizeChecked: false,
      hashChecked: false,
      reason: 'archivo_vacio',
    );
  }

  bool sizeChecked = false;
  bool hashChecked = false;

  // 3. Comparar tamaño cuando está disponible.
  if (expectedSize != null) {
    sizeChecked = true;
    if (size != expectedSize) {
      return Rejected(
        sizeChecked: true,
        hashChecked: false,
        reason: 'tamaño_incorrecto',
      );
    }
  }

  // 4. Calcular y comparar SHA-256 cuando está disponible.
  if (expectedSha256 != null) {
    final String digest = expectedSha256.trim();

    // Rechazar digest malformado sin tratarlo como válido.
    final String normalized = _normalizeDigest(digest);
    if (normalized.isEmpty) {
      return Rejected(
        sizeChecked: sizeChecked,
        hashChecked: false,
        reason: 'digest_malformado',
      );
    }

    hashChecked = true;
    final String actualHash = await _computeSha256(file);
    if (actualHash != normalized) {
      return Rejected(
        sizeChecked: sizeChecked,
        hashChecked: true,
        reason: 'hash_incorrecto',
      );
    }
  }

  // 5. Sin metadatos suficientes: no verificado.
  if (!sizeChecked && !hashChecked) {
    return const Unverified(sizeChecked: false, hashChecked: false);
  }

  // 6. Todas las comprobaciones disponibles pasaron.
  return Verified(sizeChecked: sizeChecked, hashChecked: hashChecked);
}

/// Normaliza un digest SHA-256: elimina prefijo `sha256:` (cualquier caso),
/// trim, valida longitud y caracteres hex, devuelve minúsculas.
///
/// Devuelve string vacío si el digest es inválido.
String _normalizeDigest(String digest) {
  String value = digest.trim();
  if (value.toLowerCase().startsWith(_sha256Prefix)) {
    value = value.substring(_sha256Prefix.length).trim();
  }
  if (value.length != _sha256HexLength) return '';
  if (!_sha256Hex.hasMatch(value)) return '';
  return value.toLowerCase();
}

/// Calcula el SHA-256 de [file] mediante streaming, sin cargarlo completo en
/// memoria.
Future<String> _computeSha256(File file) async {
  final digest = await sha256.bind(file.openRead()).first;
  return digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
