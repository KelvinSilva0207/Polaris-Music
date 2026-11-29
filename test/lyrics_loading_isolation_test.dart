import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/core/database/app_database.dart';
import 'package:polaris_music/core/models/track.dart';
import 'package:polaris_music/features/lyrics/data/lyrics_service.dart';

/// LRCLIB responde "sin letra": permite contar las peticiones exactas.
class _CountingAdapter implements HttpClientAdapter {
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    if (options.path.endsWith('/search')) {
      return ResponseBody.fromString(
        jsonEncode(<dynamic>[]),
        200,
        headers: <String, List<String>>{
          'content-type': <String>['application/json'],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode(<String, dynamic>{}),
      404,
      headers: <String, List<String>>{
        'content-type': <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Petición lo bastante lenta para poder cancelarla mientras está en vuelo.
/// Cada llamada crea su propia respuesta: un `ResponseBody` solo se puede
/// escuchar una vez.
class _SlowAdapter implements HttpClientAdapter {
  final Completer<void> started = Completer<void>();
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    if (!started.isCompleted) started.complete();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final Object body = options.path.endsWith('/search')
        ? <dynamic>[]
        : <String, dynamic>{};
    return ResponseBody.fromString(
      jsonEncode(body),
      options.path.endsWith('/search') ? 200 : 404,
      headers: <String, List<String>>{
        'content-type': <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Fallo de lectura controlado del caché local.
class _FailingLyricsDao extends LyricsDao {
  _FailingLyricsDao(super.db);

  @override
  Future<LyricRow?> forTrack(int trackId) async =>
      throw StateError('lectura de letra simulada');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late Directory folder;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    folder = await Directory.systemTemp.createTemp('polaris-lyrics-load-');
  });

  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });

  Track track(String name) => Track(
    id: name.hashCode,
    path: '${folder.path}${Platform.pathSeparator}$name.mp3',
    title: name,
    artist: 'Artista',
    album: 'Álbum',
    durationMs: 120000,
  );

  test(
    'una pista sin letra consulta una sola vez aunque se pida dos veces',
    () async {
      final _CountingAdapter adapter = _CountingAdapter();
      final LyricsService service = LyricsService(
        db.lyricsDao,
        dio: Dio()..httpClientAdapter = adapter,
      );
      final Track current = track('sin-letra');

      final LyricsResult? first = await service.resolve(current);
      final int callsAfterFirst = adapter.calls;
      final LyricsResult? second = await service.resolve(current);

      expect(callsAfterFirst, greaterThan(0));
      expect(
        adapter.calls,
        callsAfterFirst,
        reason: 'el resultado vacío se cachea',
      );
      expect(first?.isEmpty, isTrue);
      expect(second, same(first));
    },
  );

  test(
    'una lectura ilegible acaba en estado vacío sin propagar el error',
    () async {
      // Un fallo al leer el caché local no debe convertirse en un error de la
      // vista ni en un aviso global: termina en letra vacía y punto.
      final LyricsService service = LyricsService(_FailingLyricsDao(db));

      final LyricsResult? result = await service.resolve(
        track('roto'),
        allowOnline: false,
      );

      expect(result, isNotNull);
      expect(result!.isEmpty, isTrue);
      expect(result.issue, LyricsIssue.unreadableFile);
    },
  );

  test('cancelar una pista descarta su petición y permite una nueva', () async {
    final _SlowAdapter adapter = _SlowAdapter();
    final LyricsService service = LyricsService(
      db.lyricsDao,
      dio: Dio()..httpClientAdapter = adapter,
    );
    final Track current = track('cambiada');

    final Future<LyricsResult?> old = service.resolve(current);
    await adapter.started.future;
    service.cancel(current.id);

    expect(await old, isNull, reason: 'una respuesta tardía se descarta');

    final LyricsResult? fresh = await service.resolve(current);
    expect(adapter.calls, greaterThan(1));
    expect(fresh?.isEmpty, isTrue);
  });
}
