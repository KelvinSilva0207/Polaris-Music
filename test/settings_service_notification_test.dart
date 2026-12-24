import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/core/constants/app_constants.dart';
import 'package:polaris_music/core/database/app_database.dart';
import 'package:polaris_music/core/services/settings_service.dart';

/// Comprueba cuántos eventos emite [SettingsService] con la base real en
/// memoria: sin escrituras repetidas ni avisos redundantes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late SettingsService settings;
  late List<Map<String, String>> events;
  late StreamSubscription<Map<String, String>> subscription;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    settings = SettingsService(db.settingsDao);
    await settings.load();
    events = <Map<String, String>>[];
    subscription = settings.changes.listen(events.add);
  });

  tearDown(() async {
    await subscription.cancel();
    await settings.dispose();
    await db.close();
  });

  test('la primera escritura emite un evento', () async {
    await settings.setString('prueba.clave', 'uno');
    await pumpEventQueue();

    expect(events, hasLength(1));
    expect(events.single['prueba.clave'], 'uno');
    expect(settings.getString('prueba.clave'), 'uno');
  });

  test('escribir el mismo valor no emite eventos adicionales', () async {
    await settings.setString('prueba.clave', 'uno');
    await pumpEventQueue();
    events.clear();

    await settings.setString('prueba.clave', 'uno');
    await pumpEventQueue();

    expect(events, isEmpty);
    expect(settings.getString('prueba.clave'), 'uno');
  });

  test('escribir otro valor emite un evento adicional', () async {
    await settings.setString('prueba.clave', 'uno');
    await pumpEventQueue();
    events.clear();

    await settings.setString('prueba.clave', 'dos');
    await pumpEventQueue();

    expect(events, hasLength(1));
    expect(events.single['prueba.clave'], 'dos');
    expect(settings.getString('prueba.clave'), 'dos');
  });

  test('notify: false guarda el valor sin emitir eventos', () async {
    await settings.setString('prueba.clave', 'silencioso', notify: false);
    await pumpEventQueue();

    expect(events, isEmpty);
    expect(settings.getString('prueba.clave'), 'silencioso');
  });

  test('eliminar una clave existente emite un evento', () async {
    await settings.setString('prueba.clave', 'uno');
    await pumpEventQueue();
    events.clear();

    await settings.remove('prueba.clave');
    await pumpEventQueue();

    expect(events, hasLength(1));
    expect(events.single.containsKey('prueba.clave'), isFalse);
    expect(settings.getString('prueba.clave'), isNull);
  });

  test('eliminar una clave inexistente no emite eventos', () async {
    await settings.remove('prueba.ausente');
    await pumpEventQueue();

    expect(events, isEmpty);
    expect(settings.getString('prueba.ausente'), isNull);
  });

  test('un error del DAO deja la caché sin cambios y no emite', () async {
    // Base propia para poder cerrarla y forzar el fallo de escritura.
    final AppDatabase failingDb = AppDatabase.forTesting(
      NativeDatabase.memory(),
    );
    final SettingsService failing = SettingsService(failingDb.settingsDao);
    await failing.load();
    final List<Map<String, String>> failingEvents = <Map<String, String>>[];
    final StreamSubscription<Map<String, String>> failingSub = failing.changes
        .listen(failingEvents.add);
    await failing.setString(AppConstants.keyVolume, '0.4000', notify: false);

    await failingDb.close();

    await expectLater(
      failing.setString(AppConstants.keyVolume, '0.9000'),
      throwsA(anything),
    );
    await pumpEventQueue();

    expect(failing.getString(AppConstants.keyVolume), '0.4000');
    expect(failingEvents, isEmpty);
    await failingSub.cancel();
    await failing.dispose();
  });

  group('Restablecimiento agrupado', () {
    Future<void> seed() async {
      await settings.setString(AppConstants.keyVolume, '0.4000');
      await settings.setString(AppConstants.keyGapless, 'false');
      await settings.setString(AppConstants.keyCrossfade, 'true');
      await settings.setString(AppConstants.keyPlaybackSession, 'sesion');
      await settings.setString(AppConstants.keyLastTrackId, '7');
      await pumpEventQueue();
      events.clear();
    }

    test('varias claves existentes emiten un solo evento', () async {
      await seed();

      await settings.resetPreferences();
      await pumpEventQueue();

      expect(events, hasLength(1));
    });

    test('el mapa emitido contiene el estado final', () async {
      await seed();

      await settings.resetPreferences();
      await pumpEventQueue();

      final Map<String, String> map = events.single;
      expect(map.containsKey(AppConstants.keyVolume), isFalse);
      expect(map.containsKey(AppConstants.keyGapless), isFalse);
      expect(map.containsKey(AppConstants.keyCrossfade), isFalse);
      expect(map[AppConstants.keyPlaybackSession], 'sesion');
      expect(map[AppConstants.keyLastTrackId], '7');
    });

    test('sin claves que restablecer no emite eventos', () async {
      await settings.resetPreferences();
      await pumpEventQueue();

      expect(events, isEmpty);
    });

    test('las claves ajenas a la lista permanecen intactas', () async {
      await seed();

      await settings.resetPreferences();
      await pumpEventQueue();

      expect(settings.getString(AppConstants.keyVolume), isNull);
      expect(settings.getString(AppConstants.keyGapless), isNull);
      expect(settings.getString(AppConstants.keyCrossfade), isNull);
      expect(settings.getString(AppConstants.keyPlaybackSession), 'sesion');
      expect(settings.getString(AppConstants.keyLastTrackId), '7');
    });

    test('la persistencia coincide con la caché', () async {
      await seed();

      await settings.resetPreferences();
      await pumpEventQueue();

      final Map<String, String> rows = await db.settingsDao.all();
      expect(rows, equals(settings.values));
      expect(rows.containsKey(AppConstants.keyVolume), isFalse);
      expect(rows[AppConstants.keyPlaybackSession], 'sesion');
      expect(rows[AppConstants.keyLastTrackId], '7');
    });

    test(
      'un error a mitad no marca el restablecimiento como completo',
      () async {
        final AppDatabase failingDb = AppDatabase.forTesting(
          NativeDatabase.memory(),
        );
        final SettingsService failing = SettingsService(failingDb.settingsDao);
        await failing.load();
        await failing.setString(AppConstants.keyVolume, '0.4000');
        await failing.setString(AppConstants.keyGapless, 'false');
        final List<Map<String, String>> failingEvents = <Map<String, String>>[];
        final StreamSubscription<Map<String, String>> failingSub = failing
            .changes
            .listen(failingEvents.add);

        await failingDb.close();

        await expectLater(failing.resetPreferences(), throwsA(anything));
        await pumpEventQueue();

        expect(failing.getString(AppConstants.keyVolume), '0.4000');
        expect(failing.getString(AppConstants.keyGapless), 'false');
        expect(failingEvents, isEmpty);
        await failingSub.cancel();
        await failing.dispose();
      },
    );
  });
}
