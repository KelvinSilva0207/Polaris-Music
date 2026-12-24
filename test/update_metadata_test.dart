import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/core/models/update_info.dart';
import 'package:polaris_music/core/services/update_service.dart';

/// HttpClientAdapter falso que devuelve una respuesta JSON controlada.
/// Permite probar [UpdateService.checkForUpdates] sin red ni dependencias de mock.
class _FakeHttpClientAdapter implements HttpClientAdapter {
  final Map<String, dynamic>? jsonBody;
  final int statusCode;
  final DioException? error;

  _FakeHttpClientAdapter({this.jsonBody, this.statusCode = 200, this.error});

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (error != null) throw error!;

    final List<int> body = jsonBody == null
        ? <int>[]
        : utf8.encode(jsonEncode(jsonBody!));

    return ResponseBody(
      Stream.value(Uint8List.fromList(body)),
      statusCode,
      headers: <String, List<String>>{
        'content-type': <String>['application/json'],
      },
      isRedirect: false,
    );
  }

  @override
  void close({bool force = false}) {}
}

const String _kValidSha256 =
    'a3f5c2d1e4b6a7c8d9e0f1a2b3c4d5e6f7a8b9c0d1e2f3a4b5c6d7e8f9a0b1c2';

void main() {
  group('UpdateService.parseAssetSize', () {
    test('devuelve el tamaño cuando es un int válido positivo', () {
      expect(UpdateService.parseAssetSize({'size': 1048576}), 1048576);
    });

    test('devuelve el tamaño cuando es un double entero', () {
      expect(UpdateService.parseAssetSize({'size': 1024.0}), 1024);
    });

    test('devuelve null cuando la clave size está ausente', () {
      expect(UpdateService.parseAssetSize({}), isNull);
    });

    test('devuelve null cuando size es nulo explícito', () {
      expect(UpdateService.parseAssetSize({'size': null}), isNull);
    });

    test('devuelve null cuando size es cero', () {
      expect(UpdateService.parseAssetSize({'size': 0}), isNull);
    });

    test('devuelve null cuando size es negativo', () {
      expect(UpdateService.parseAssetSize({'size': -100}), isNull);
    });

    test('devuelve null cuando size es string numérico', () {
      expect(UpdateService.parseAssetSize({'size': '1024'}), isNull);
    });

    test('devuelve null cuando size es boolean', () {
      expect(UpdateService.parseAssetSize({'size': true}), isNull);
    });

    test('devuelve null cuando el asset es null', () {
      expect(UpdateService.parseAssetSize(null), isNull);
    });
  });
  group('UpdateService.parseAssetSha256', () {
    test('devuelve el digest hex puro en minúsculas', () {
      expect(
        UpdateService.parseAssetSha256({'digest': _kValidSha256}),
        _kValidSha256,
      );
    });

    test('normaliza prefijo sha256: minúscula', () {
      expect(
        UpdateService.parseAssetSha256({'digest': 'sha256:$_kValidSha256'}),
        _kValidSha256,
      );
    });

    test('normaliza prefijo SHA256: mayúscula', () {
      expect(
        UpdateService.parseAssetSha256({'digest': 'SHA256:$_kValidSha256'}),
        _kValidSha256,
      );
    });

    test('normaliza prefijo Sha256: mixta', () {
      expect(
        UpdateService.parseAssetSha256({'digest': 'Sha256:$_kValidSha256'}),
        _kValidSha256,
      );
    });

    test('ignora espacios alrededor del digest con prefijo', () {
      expect(
        UpdateService.parseAssetSha256({'digest': '  sha256:$_kValidSha256  '}),
        _kValidSha256,
      );
    });

    test('devuelve null cuando el digest tiene 63 caracteres', () {
      final short = _kValidSha256.substring(0, 63);
      expect(UpdateService.parseAssetSha256({'digest': short}), isNull);
    });

    test('devuelve null cuando el digest tiene 65 caracteres', () {
      final long = '${_kValidSha256}0';
      expect(UpdateService.parseAssetSha256({'digest': long}), isNull);
    });

    test('devuelve null cuando el digest contiene caracteres no hex', () {
      expect(
        UpdateService.parseAssetSha256({
          'digest': 'gggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggg',
        }),
        isNull,
      );
    });

    test('devuelve null cuando la clave digest está ausente', () {
      expect(UpdateService.parseAssetSha256({}), isNull);
    });

    test('devuelve null cuando digest es nulo', () {
      expect(UpdateService.parseAssetSha256({'digest': null}), isNull);
    });

    test('devuelve null cuando digest no es string', () {
      expect(UpdateService.parseAssetSha256({'digest': 12345}), isNull);
    });

    test('devuelve null cuando el asset es null', () {
      expect(UpdateService.parseAssetSha256(null), isNull);
    });
  });
  group('UpdateInfo', () {
    test('metadatos completos: tiene tamaño y digest', () {
      final info = UpdateInfo(
        currentVersion: '1.3.1',
        latestVersion: '2.0.0',
        isUpdateAvailable: true,
        assetSize: 1048576,
        expectedSha256: _kValidSha256,
      );
      expect(info.assetSize, 1048576);
      expect(info.expectedSha256, _kValidSha256);
      expect(info.hasIntegrityMetadata, isTrue);
      expect(info.hasMetadata, isTrue);
    });

    test('todos los aliases de tamaño apuntan al mismo valor', () {
      final info = UpdateInfo(
        currentVersion: '1.3.1',
        latestVersion: '2.0.0',
        isUpdateAvailable: false,
        assetSize: 5000,
      );
      expect(info.assetSize, 5000);
      expect(info.expectedSize, 5000);
      expect(info.expectedSizeBytes, 5000);
      expect(info.size, 5000);
    });

    test('todos los aliases de digest apuntan al mismo valor', () {
      final info = UpdateInfo(
        currentVersion: '1.3.1',
        latestVersion: '2.0.0',
        isUpdateAvailable: false,
        expectedSha256: _kValidSha256,
      );
      expect(info.assetDigest, _kValidSha256);
      expect(info.expectedSha256, _kValidSha256);
      expect(info.expectedDigest, _kValidSha256);
      expect(info.digest, _kValidSha256);
      expect(info.sha256, _kValidSha256);
    });

    test('solo tamaño: no tiene integridad', () {
      final info = UpdateInfo(
        currentVersion: '1.3.1',
        latestVersion: '2.0.0',
        isUpdateAvailable: false,
        assetSize: 100,
      );
      expect(info.assetSize, 100);
      expect(info.expectedSha256, isNull);
      expect(info.hasIntegrityMetadata, isFalse);
      expect(info.hasMetadata, isFalse);
    });

    test('solo digest: no tiene integridad', () {
      final info = UpdateInfo(
        currentVersion: '1.3.1',
        latestVersion: '2.0.0',
        isUpdateAvailable: false,
        expectedSha256: _kValidSha256,
      );
      expect(info.assetSize, isNull);
      expect(info.expectedSha256, _kValidSha256);
      expect(info.hasIntegrityMetadata, isFalse);
      expect(info.hasMetadata, isFalse);
    });

    test('sin metadatos: todo nulo', () {
      final info = UpdateInfo(
        currentVersion: '1.3.1',
        latestVersion: '2.0.0',
        isUpdateAvailable: false,
      );
      expect(info.assetSize, isNull);
      expect(info.expectedSha256, isNull);
      expect(info.hasIntegrityMetadata, isFalse);
      expect(info.hasMetadata, isFalse);
    });

    test('documenta que acepta digest inválido sin rechazarlo', () {
      // Comportamiento actual: el constructor no valida el formato del digest.
      final info = UpdateInfo(
        currentVersion: '1.3.1',
        latestVersion: '2.0.0',
        isUpdateAvailable: false,
        expectedSha256: 'no-es-un-sha256-valido',
      );
      expect(info.expectedSha256, 'no-es-un-sha256-valido');
      // Sin tamaño esperado no hay metadatos completos de integridad.
      expect(info.hasIntegrityMetadata, isFalse);
    });
  });
  group('UpdateService.selectAsset', () {
    test('devuelve null con lista vacía', () {
      expect(UpdateService.selectAsset(<dynamic>[]), isNull);
    });

    test('devuelve null con lista nula', () {
      expect(UpdateService.selectAsset(null), isNull);
    });

    test('devuelve null cuando solo hay assets ignorados', () {
      final assets = <dynamic>[
        {
          'name': 'SHA256SUMS',
          'browser_download_url': 'https://example.com/sums',
        },
        {
          'name': 'README.txt',
          'browser_download_url': 'https://example.com/readme',
        },
      ];
      expect(UpdateService.selectAsset(assets), isNull);
    });

    test('devuelve null cuando los assets no tienen browser_download_url', () {
      final assets = <dynamic>[
        {'name': 'polaris.apk', 'size': 1048576},
      ];
      expect(UpdateService.selectAsset(assets), isNull);
    });

    test('selecciona el único activo .apk cuando es el único candidato', () {
      final assets = <dynamic>[
        {
          'name': 'polaris.apk',
          'size': 1048576,
          'digest': 'sha256:$_kValidSha256',
          'browser_download_url': 'https://example.com/polaris.apk',
        },
      ];
      final selected = UpdateService.selectAsset(assets);
      expect(selected, isNotNull);
      expect(selected!['name'], 'polaris.apk');
      expect(UpdateService.parseAssetSize(selected), 1048576);
      expect(UpdateService.parseAssetSha256(selected), _kValidSha256);
    });

    test('selecciona el activo .exe en Windows', () {
      final assets = <dynamic>[
        {
          'name': 'Polaris-Music-Setup-2.0.0.exe',
          'size': 2097152,
          'browser_download_url':
              'https://example.com/Polaris-Music-Setup-2.0.0.exe',
        },
      ];
      final selected = UpdateService.selectAsset(assets);
      expect(selected, isNotNull);
      expect(selected!['name'], contains('.exe'));
      expect(UpdateService.parseAssetSize(selected), 2097152);
      expect(UpdateService.parseAssetSha256(selected), isNull);
    });

    test('prefiere .exe sobre .zip en Windows cuando ambos existen', () {
      final assets = <dynamic>[
        {
          'name': 'polaris.zip',
          'size': 500000,
          'browser_download_url': 'https://example.com/polaris.zip',
        },
        {
          'name': 'Polaris-Music-Setup-2.0.0.exe',
          'size': 2097152,
          'browser_download_url':
              'https://example.com/Polaris-Music-Setup-2.0.0.exe',
        },
      ];
      final selected = UpdateService.selectAsset(assets);
      expect(selected, isNotNull);
      expect(selected!['name'], endsWith('.exe'));
    });
  });
  group('UpdateService.checkForUpdates', () {
    late Dio dio;

    setUp(() {
      dio = Dio();
    });

    test(
      'devuelve UpdateInfo con metadatos cuando el activo tiene size y digest',
      () async {
        dio.httpClientAdapter = _FakeHttpClientAdapter(
          jsonBody: {
            'tag_name': 'v2.0.0',
            'name': 'v2.0.0',
            'body': 'Nueva versión con mejoras',
            'html_url': 'https://github.com/KelvinSilva0207/Polaris-Music/releases/tag/v2.0.0',
            'published_at': '2026-01-01T00:00:00Z',
            'assets': [
              {
                'name': 'polaris.apk',
                'size': 1048576,
                'digest': 'sha256:$_kValidSha256',
                'browser_download_url': 'https://example.com/polaris.apk',
              },
            ],
          },
        );

        final service = UpdateService(dio: dio);
        final info = await service.checkForUpdates();

        expect(info, isNotNull);
        expect(info!.assetSize, 1048576);
        expect(info.expectedSha256, _kValidSha256);
        expect(info.hasIntegrityMetadata, isTrue);
        expect(info.downloadUrl, 'https://example.com/polaris.apk');
      },
    );

    test(
      'devuelve UpdateInfo sin metadatos cuando el activo no los tiene',
      () async {
        dio.httpClientAdapter = _FakeHttpClientAdapter(
          jsonBody: {
            'tag_name': 'v2.0.0',
            'assets': [
              {
                'name': 'polaris.apk',
                'browser_download_url': 'https://example.com/polaris.apk',
              },
            ],
          },
        );

        final service = UpdateService(dio: dio);
        final info = await service.checkForUpdates();

        expect(info, isNotNull);
        expect(info!.assetSize, isNull);
        expect(info.expectedSha256, isNull);
        expect(info.hasIntegrityMetadata, isFalse);
        expect(info.downloadUrl, 'https://example.com/polaris.apk');
      },
    );

    test(
      'devuelve UpdateInfo con downloadUrl nulo cuando no hay assets',
      () async {
        dio.httpClientAdapter = _FakeHttpClientAdapter(
          jsonBody: {'tag_name': 'v2.0.0', 'assets': <dynamic>[]},
        );

        final service = UpdateService(dio: dio);
        final info = await service.checkForUpdates();

        expect(info, isNotNull);
        expect(info!.downloadUrl, isNull);
        expect(info.assetSize, isNull);
        expect(info.expectedSha256, isNull);
      },
    );

    test('devuelve null cuando response.data es null', () async {
      dio.httpClientAdapter = _FakeHttpClientAdapter(
        jsonBody: null,
        statusCode: 200,
      );

      final service = UpdateService(dio: dio);
      final info = await service.checkForUpdates();

      expect(info, isNull);
    });

    test('devuelve null cuando hay error de red (DioException)', () async {
      dio.httpClientAdapter = _FakeHttpClientAdapter(
        error: DioException(
          requestOptions: RequestOptions(
            path: 'https://api.github.com/repos/test/test/releases/latest',
          ),
          message: 'Network error',
          type: DioExceptionType.connectionError,
        ),
      );

      final service = UpdateService(dio: dio);
      final info = await service.checkForUpdates();

      expect(info, isNull);
    });
  });
}
