import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/core/models/update_info.dart';
import 'package:polaris_music/core/services/update_service.dart';
import 'package:polaris_music/core/utils/download_integrity.dart';

/// HttpClientAdapter falso que escribe un cuerpo de bytes conocido en el
/// archivo destino de [Dio.download].
class _DownloadFakeAdapter implements HttpClientAdapter {
  final List<int> body;
  final DioException? error;
  final bool cancelMidStream;

  _DownloadFakeAdapter({
    required this.body,
    this.error,
    this.cancelMidStream = false,
  });

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (error != null) throw error!;

    if (cancelMidStream) {
      await cancelFuture?.then((_) {
        throw DioException(
          requestOptions: RequestOptions(path: 'cancelled'),
          message: 'Canceled by user',
          type: DioExceptionType.cancel,
        );
      });
    }

    return ResponseBody(
      Stream.fromIterable([Uint8List.fromList(body)]),
      200,
      isRedirect: false,
    );
  }

  @override
  void close({bool force = false}) {}
}

String _sha256Of(List<int> bytes) {
  final digest = sha256.convert(bytes);
  return digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

void main() {
  group('UpdateService.download con verificación de integridad', () {
    late Directory tempDir;
    late Dio dio;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('polaris_dl_integration');
      dio = Dio();
    });

    tearDown(() async {
      await tempDir.delete(recursive: true);
      dio.close();
    });

    UpdateService createService() {
      return UpdateService(dio: dio, updatesDirectory: () async => tempDir);
    }

    void mockDownload(List<int> content) {
      dio.httpClientAdapter = _DownloadFakeAdapter(body: content);
    }

    test(
      'descarga válida con tamaño y hash correctos → devuelve path y Verified',
      () async {
        final content = List<int>.generate(1024, (i) => i % 256);
        final hash = _sha256Of(content);
        mockDownload(content);

        final service = createService();
        final info = UpdateInfo(
          currentVersion: '1.3.1',
          latestVersion: '2.0.0',
          isUpdateAvailable: true,
          downloadUrl: 'https://example.com/polaris.apk',
          assetName: 'polaris.apk',
          assetSize: content.length,
          expectedSha256: hash,
        );

        final path = await service.download(info);

        expect(path, isNotNull);
        final result = service.verificationResultFor(path!);
        expect(result, isA<Verified>());
        expect((result as Verified).sizeChecked, isTrue);
        expect(result.hashChecked, isTrue);
        expect(File(path).existsSync(), isTrue);
      },
    );

    test('tamaño incorrecto → devuelve null, archivo eliminado', () async {
      final content = List<int>.generate(1024, (i) => i % 256);
      mockDownload(content);

      final service = createService();
      final info = UpdateInfo(
        currentVersion: '1.3.1',
        latestVersion: '2.0.0',
        isUpdateAvailable: true,
        downloadUrl: 'https://example.com/polaris.apk',
        assetName: 'polaris.apk',
        assetSize: 999999,
        expectedSha256: null,
      );

      final path = await service.download(info);

      expect(path, isNull);
      final file = File('${tempDir.path}/polaris.apk');
      expect(file.existsSync(), isFalse);
    });

    test('hash incorrecto → devuelve null, archivo eliminado', () async {
      final content = List<int>.generate(1024, (i) => i % 256);
      mockDownload(content);

      final service = createService();
      final info = UpdateInfo(
        currentVersion: '1.3.1',
        latestVersion: '2.0.0',
        isUpdateAvailable: true,
        downloadUrl: 'https://example.com/polaris.apk',
        assetName: 'polaris.apk',
        assetSize: content.length,
        expectedSha256:
            '0000000000000000000000000000000000000000000000000000000000000000',
      );

      final path = await service.download(info);

      expect(path, isNull);
      final file = File('${tempDir.path}/polaris.apk');
      expect(file.existsSync(), isFalse);
    });

    test(
      'solo tamaño disponible y correcto → devuelve path y Verified',
      () async {
        final content = List<int>.generate(512, (i) => i % 256);
        mockDownload(content);

        final service = createService();
        final info = UpdateInfo(
          currentVersion: '1.3.1',
          latestVersion: '2.0.0',
          isUpdateAvailable: true,
          downloadUrl: 'https://example.com/polaris.apk',
          assetName: 'polaris.apk',
          assetSize: content.length,
          expectedSha256: null,
        );

        final path = await service.download(info);

        expect(path, isNotNull);
        final result = service.verificationResultFor(path!);
        expect(result, isA<Verified>());
        expect((result as Verified).sizeChecked, isTrue);
        expect(result.hashChecked, isFalse);
      },
    );

    test(
      'solo hash disponible y correcto → devuelve path y Verified',
      () async {
        final content = List<int>.generate(256, (i) => i % 256);
        final hash = _sha256Of(content);
        mockDownload(content);

        final service = createService();
        final info = UpdateInfo(
          currentVersion: '1.3.1',
          latestVersion: '2.0.0',
          isUpdateAvailable: true,
          downloadUrl: 'https://example.com/polaris.apk',
          assetName: 'polaris.apk',
          assetSize: null,
          expectedSha256: hash,
        );

        final path = await service.download(info);

        expect(path, isNotNull);
        final result = service.verificationResultFor(path!);
        expect(result, isA<Verified>());
        expect((result as Verified).sizeChecked, isFalse);
        expect(result.hashChecked, isTrue);
      },
    );

    test('sin metadatos → devuelve path y Unverified', () async {
      final content = List<int>.generate(128, (i) => i % 256);
      mockDownload(content);

      final service = createService();
      final info = UpdateInfo(
        currentVersion: '1.3.1',
        latestVersion: '2.0.0',
        isUpdateAvailable: true,
        downloadUrl: 'https://example.com/polaris.apk',
        assetName: 'polaris.apk',
        assetSize: null,
        expectedSha256: null,
      );

      final path = await service.download(info);

      expect(path, isNotNull);
      final result = service.verificationResultFor(path!);
      expect(result, isA<Unverified>());
    });

    test('error de red durante descarga → devuelve null', () async {
      dio.httpClientAdapter = _DownloadFakeAdapter(
        body: [],
        error: DioException(
          requestOptions: RequestOptions(
            path: 'https://example.com/polaris.apk',
          ),
          message: 'Network error',
          type: DioExceptionType.connectionError,
        ),
      );

      final service = createService();
      final info = UpdateInfo(
        currentVersion: '1.3.1',
        latestVersion: '2.0.0',
        isUpdateAvailable: true,
        downloadUrl: 'https://example.com/polaris.apk',
        assetName: 'polaris.apk',
      );

      final path = await service.download(info);

      expect(path, isNull);
    });

    test('cancelación durante descarga → devuelve null', () async {
      final content = List<int>.generate(1024, (i) => i % 256);
      final cancelToken = CancelToken();
      dio.httpClientAdapter = _DownloadFakeAdapter(
        body: content,
        cancelMidStream: true,
      );

      cancelToken.cancel();

      final service = createService();
      final info = UpdateInfo(
        currentVersion: '1.3.1',
        latestVersion: '2.0.0',
        isUpdateAvailable: true,
        downloadUrl: 'https://example.com/polaris.apk',
        assetName: 'polaris.apk',
        assetSize: content.length,
      );

      final path = await service.download(info, cancelToken: cancelToken);

      expect(path, isNull);
    });

    test(
      'reemplazo de archivo → segundo resultado sobrescribe el primero',
      () async {
        final content1 = List<int>.generate(100, (i) => i);
        final hash1 = _sha256Of(content1);
        final content2 = List<int>.generate(200, (i) => (i * 2) % 256);
        final hash2 = _sha256Of(content2);

        final service = createService();
        final info1 = UpdateInfo(
          currentVersion: '1.3.1',
          latestVersion: '2.0.0',
          isUpdateAvailable: true,
          downloadUrl: 'https://example.com/polaris.apk',
          assetName: 'polaris.apk',
          assetSize: content1.length,
          expectedSha256: hash1,
        );
        final info2 = UpdateInfo(
          currentVersion: '1.3.1',
          latestVersion: '2.0.0',
          isUpdateAvailable: true,
          downloadUrl: 'https://example.com/polaris.apk',
          assetName: 'polaris.apk',
          assetSize: content2.length,
          expectedSha256: hash2,
        );

        mockDownload(content1);
        final path1 = await service.download(info1);
        expect(path1, isNotNull);
        expect(service.verificationResultFor(path1!), isA<Verified>());

        mockDownload(content2);
        final path2 = await service.download(info2);
        expect(path2, isNotNull);
        expect(path2, path1);
        final result2 = service.verificationResultFor(path2!);
        expect(result2, isA<Verified>());
        expect((result2 as Verified).sizeChecked, isTrue);
        expect(result2.hashChecked, isTrue);

        final file = File(path2);
        final actualBytes = await file.readAsBytes();
        expect(actualBytes, content2);
      },
    );
  });
}
