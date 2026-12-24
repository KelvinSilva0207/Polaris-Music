import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/core/utils/download_integrity.dart';

void main() {
  group('DownloadVerificationResult', () {
    test('Verified expone sizeChecked y hashChecked', () {
      final result = const Verified(sizeChecked: true, hashChecked: true);
      expect(result.isVerified, isTrue);
      expect(result.isUnverified, isFalse);
      expect(result.isRejected, isFalse);
      expect(result.sizeChecked, isTrue);
      expect(result.hashChecked, isTrue);
    });

    test('Unverified expone sizeChecked y hashChecked', () {
      final result = const Unverified(sizeChecked: false, hashChecked: false);
      expect(result.isVerified, isFalse);
      expect(result.isUnverified, isTrue);
      expect(result.isRejected, isFalse);
    });

    test('Rejected expone reason', () {
      final result = const Rejected(
        sizeChecked: true,
        hashChecked: false,
        reason: 'tamaño_incorrecto',
      );
      expect(result.isVerified, isFalse);
      expect(result.isUnverified, isFalse);
      expect(result.isRejected, isTrue);
      expect(result.reason, 'tamaño_incorrecto');
    });
  });

  group('verifyDownloadedFile', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('polaris_integrity_test');
    });

    tearDown(() async {
      await tempDir.delete(recursive: true);
    });

    File createFile(String name, List<int> content) {
      final file = File('${tempDir.path}/$name');
      file.writeAsBytesSync(content);
      return file;
    }

    String sha256Of(List<int> bytes) {
      final digest = sha256.convert(bytes);
      return digest.bytes
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
    }

    test('metadatos ausentes → unverified', () async {
      final content = List<int>.generate(128, (i) => i % 256);
      final file = createFile('sin_meta.apk', content);

      final result = await verifyDownloadedFile(
        file,
        expectedSize: null,
        expectedSha256: null,
      );

      expect(result.isUnverified, isTrue);
      expect(result.sizeChecked, isFalse);
      expect(result.hashChecked, isFalse);
    });

    test('archivo inexistente → rejected con razón archivo_inexistente', () async {
      final file = File('${tempDir.path}/no_existe.apk');

      final result = await verifyDownloadedFile(
        file,
        expectedSize: 100,
        expectedSha256:
            'a3f5c2d1e4b6a7c8d9e0f1a2b3c4d5e6f7a8b9c0d1e2f3a4b5c6d7e8f9a0b1c2',
      );

      expect(result.isRejected, isTrue);
      expect(result.sizeChecked, isFalse);
      expect(result.hashChecked, isFalse);
      expect((result as Rejected).reason, 'archivo_inexistente');
    });

    test('archivo vacío → rejected con razón archivo_vacio', () async {
      final file = createFile('vacio.apk', <int>[]);

      final result = await verifyDownloadedFile(
        file,
        expectedSize: 0,
        expectedSha256: null,
      );

      expect(result.isRejected, isTrue);
      expect((result as Rejected).reason, 'archivo_vacio');
    });

    test('digest malformado → rejected con razón digest_malformado', () async {
      final content = List<int>.generate(64, (i) => i);
      final file = createFile('malformado.apk', content);

      final result = await verifyDownloadedFile(
        file,
        expectedSize: content.length,
        expectedSha256: 'no-es-un-sha256-valido',
      );

      expect(result.isRejected, isTrue);
      expect(result.sizeChecked, isTrue);
      expect(result.hashChecked, isFalse);
      expect((result as Rejected).reason, 'digest_malformado');
    });

    test(
      'digest con prefijo SHA256: mayúsculas → normalizado y verificado',
      () async {
        final content = List<int>.generate(128, (i) => i % 256);
        final file = createFile('prefijo.apk', content);
        final hash = sha256Of(content);

        final result = await verifyDownloadedFile(
          file,
          expectedSize: content.length,
          expectedSha256: 'SHA256:$hash',
        );

        expect(result.isVerified, isTrue);
        expect(result.hashChecked, isTrue);
      },
    );

    test('digest con espacios alrededor → trim y verificado', () async {
      final content = List<int>.generate(64, (i) => i % 256);
      final file = createFile('espacios.apk', content);
      final hash = sha256Of(content);

      final result = await verifyDownloadedFile(
        file,
        expectedSize: content.length,
        expectedSha256: '  sha256:$hash  ',
      );

      expect(result.isVerified, isTrue);
      expect(result.hashChecked, isTrue);
    });

    test('digest con longitud 63 → rejected digest_malformado', () async {
      final content = List<int>.generate(64, (i) => i);
      final file = createFile('corto.apk', content);
      final hash = sha256Of(content);
      final corto = hash.substring(0, 63);

      final result = await verifyDownloadedFile(
        file,
        expectedSize: content.length,
        expectedSha256: corto,
      );

      expect(result.isRejected, isTrue);
      expect((result as Rejected).reason, 'digest_malformado');
    });

    test('digest con caracteres no hex → rejected digest_malformado', () async {
      final content = List<int>.generate(64, (i) => i);
      final file = createFile('nohex.apk', content);

      final result = await verifyDownloadedFile(
        file,
        expectedSize: content.length,
        expectedSha256: 'g' * 64,
      );

      expect(result.isRejected, isTrue);
      expect((result as Rejected).reason, 'digest_malformado');
    });
  });
}
