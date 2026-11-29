import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/core/constants/app_constants.dart';
import 'package:polaris_music/features/library/domain/scan_index.dart'
    show FileSignature, ScanIndex, pendingScanPaths;

import 'support/fake_settings_service.dart';

void main() {
  group('Índice incremental de biblioteca', () {
    test('la huella distingue cambios de tamaño y de fecha', () {
      const FileSignature original = FileSignature(120, 1000);
      const FileSignature same = FileSignature(120, 1000);
      const FileSignature resized = FileSignature(121, 1000);
      const FileSignature touched = FileSignature(120, 1001);

      expect(original.encoded, '120@1000');
      expect(original, same);
      expect(original.hashCode, same.hashCode);
      expect(original == resized, isFalse);
      expect(original == touched, isFalse);
    });

    test('lee la firma de un archivo real y tolera rutas inaccesibles', () {
      final Directory temp = Directory.systemTemp.createTempSync(
        'polaris-scan-',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      final File file = File('${temp.path}/track.mp3')
        ..writeAsStringSync('contenido');
      final File missing = File('${temp.path}/absent.mp3');

      final FileSignature? signature = FileSignature.read(file.path);
      expect(signature, isNotNull);
      expect(signature!.size, greaterThan(0));
      expect(FileSignature.read(missing.path), isNull);
    });

    test('la firma asíncrona no bloquea y tolera rutas ausentes', () async {
      final Directory temp = Directory.systemTemp.createTempSync(
        'polaris-scan-async-',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      final File file = File('${temp.path}/track.flac')
        ..writeAsStringSync('contenido');

      final FileSignature? signature = await FileSignature.readAsync(file.path);
      expect(signature, isNotNull);
      expect(signature!.size, greaterThan(0));
      expect(await FileSignature.readAsync('${temp.path}/absent.flac'), isNull);
    });

    test('aplica muchas huellas en una sola actualización', () {
      ScanIndex index = ScanIndex(const <String, String>{
        '/a.mp3': '10@20',
        '/b.mp3': '30@40',
      });
      final ScanIndex original = index;

      index = index.withSignatures(<String, String>{
        '/a.mp3': '11@20',
        '/c.mp3': '50@60',
      });

      expect(index.isUnchanged('/a.mp3', const FileSignature(11, 20)), isTrue);
      expect(index.isUnchanged('/a.mp3', const FileSignature(10, 20)), isFalse);
      expect(index.isUnchanged('/c.mp3', const FileSignature(50, 60)), isTrue);
      expect(index.isUnchanged('/b.mp3', const FileSignature(30, 40)), isTrue);
      expect(
        original.isUnchanged('/a.mp3', const FileSignature(10, 20)),
        isTrue,
      );
    });

    test('solo marca pendientes las rutas nuevas o modificadas', () async {
      const FileSignature unchanged = FileSignature(10, 20);
      const FileSignature modified = FileSignature(11, 20);
      final ScanIndex index = ScanIndex(const <String, String>{
        '/a.mp3': '10@20',
        '/b.mp3': '30@40',
        '/unchanged.mp3': '50@60',
      });
      final Set<String> known = <String>{'/a.mp3', '/b.mp3', '/unchanged.mp3'};

      final Set<String> pending = await pendingScanPaths(
        paths: const <String>['/a.mp3', '/b.mp3', '/unchanged.mp3', '/new.mp3'],
        knownPaths: known,
        index: index,
        readSignature: (String path) async {
          switch (path) {
            case '/a.mp3':
              return unchanged;
            case '/b.mp3':
              return modified;
            case '/unchanged.mp3':
              return const FileSignature(50, 60);
            default:
              throw StateError('Las rutas nuevas no necesitan stat');
          }
        },
      );

      expect(pending, <String>{'/b.mp3', '/new.mp3'});

      final Set<String> forced = await pendingScanPaths(
        paths: const <String>['/a.mp3', '/unchanged.mp3'],
        knownPaths: known,
        index: index,
        force: true,
        readSignature: (String _) =>
            throw StateError('El escaneo forzado no consulta el índice'),
      );
      expect(forced, <String>{'/a.mp3', '/unchanged.mp3'});
    });

    test('codifica, decodifica y poda rutas desaparecidas', () {
      const FileSignature a = FileSignature(10, 20);
      const FileSignature b = FileSignature(30, 40);
      ScanIndex index = ScanIndex(const <String, String>{});
      expect(index.isUnchanged('/a.mp3', a), isFalse);

      index = index.withSignature('/a.mp3', a).withSignature('/b.mp3', b);
      final ScanIndex restored = ScanIndex.decode(index.encode());
      expect(restored.length, 2);
      expect(restored.isUnchanged('/a.mp3', a), isTrue);
      expect(restored.isUnchanged('/a.mp3', b), isFalse);

      final ScanIndex pruned = restored.retainAll(<String>['/a.mp3']);
      expect(pruned.length, 1);
      expect(pruned.isUnchanged('/b.mp3', b), isFalse);
    });

    test('un índice corrupto se trata como vacío', () {
      expect(ScanIndex.decode('{no es json').length, 0);
      expect(ScanIndex.decode('["no", "mapa"]').length, 0);
      expect(ScanIndex.decode(null).length, 0);
    });

    test('persistencia y límites de la escala de carátulas', () async {
      final FakeSettingsService settings = FakeSettingsService();
      expect(settings.libraryArtworkScale, 1);

      await settings.setLibraryArtworkScale(1.25);
      expect(settings.libraryArtworkScale, 1.25);

      await settings.setLibraryArtworkScale(9);
      expect(settings.libraryArtworkScale, 1.75);

      await settings.setLibraryArtworkScale(0.1);
      expect(settings.libraryArtworkScale, 0.75);
    });

    test(
      'el índice se guarda en preferencias pero la escala se restablece',
      () async {
        final FakeSettingsService settings = FakeSettingsService();
        await settings.setScanIndex(<String, String>{'/a.mp3': '10@20'});
        await settings.setLibraryArtworkScale(1.5);

        expect(
          ScanIndex(settings.scanIndex)
              .isUnchanged('/a.mp3', const FileSignature(10, 20)),
          isTrue,
        );

        await settings.resetPreferences();

        expect(
          AppConstants.resettablePreferenceKeys,
          contains(AppConstants.keyLibraryArtworkScale),
        );
        expect(
          AppConstants.resettablePreferenceKeys,
          isNot(contains(AppConstants.keyScanIndex)),
        );
        expect(settings.scanIndex, containsPair('/a.mp3', '10@20'));
        expect(settings.libraryArtworkScale, 1);
      },
    );
  });
}
