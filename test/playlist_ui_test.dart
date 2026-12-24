import 'dart:async';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:polaris_music/core/database/app_database.dart';
import 'package:polaris_music/core/models/playback_state.dart';
import 'package:polaris_music/core/models/track.dart';
import 'package:polaris_music/core/services/audio_engine_service.dart';
import 'package:polaris_music/core/services/playback_session_service.dart';
import 'package:polaris_music/features/library/data/library_repository.dart';
import 'package:polaris_music/features/library/data/playlist_service.dart';
import 'package:polaris_music/features/library/domain/playlist_entry.dart';
import 'package:polaris_music/features/library/domain/smart_playlist.dart';
import 'package:polaris_music/features/library/presentation/library_providers.dart';
import 'package:polaris_music/features/library/presentation/playlist_detail_screen.dart';
import 'package:polaris_music/features/library/presentation/playlists_dialog.dart';
import 'package:polaris_music/features/player/domain/player_controller.dart';
import 'package:polaris_music/features/player/presentation/player_providers.dart';
import 'package:polaris_music/shared/widgets/track_artwork.dart';
import 'package:polaris_music/shared/widgets/track_tile.dart';

import 'support/fake_settings_service.dart';

class _SilentPlatformPlayer extends PlatformPlayer {
  _SilentPlatformPlayer() : super(configuration: const PlayerConfiguration());
}

class _SetQueueCall {
  _SetQueueCall(this.tracks, this.startIndex, this.autoPlay);

  final List<Track> tracks;
  final int startIndex;
  final bool autoPlay;
}

class _FakeEngine extends AudioEngineService {
  _FakeEngine()
    : _states = StreamController<PlaybackSnapshot>.broadcast(),
      super(player: Player(platformPlayer: _SilentPlatformPlayer()));

  PlaybackSnapshot _state = const PlaybackSnapshot();
  final StreamController<PlaybackSnapshot> _states;
  final List<_SetQueueCall> setQueueCalls = <_SetQueueCall>[];

  @override
  PlaybackSnapshot get state => _state;

  @override
  Stream<PlaybackSnapshot> get states => _states.stream;

  @override
  Stream<Duration> get positionStream => const Stream<Duration>.empty();

  @override
  Future<void> configureCrossfade({
    required bool enabled,
    required int ms,
  }) async {}

  @override
  Future<void> configureSilenceTrim({
    required bool enabled,
    required int startMs,
    required int endMs,
  }) async {}

  @override
  Future<void> setFadeFactor(double value) async {}

  @override
  Future<void> setQueue(
    List<Track> tracks, {
    int startIndex = 0,
    bool autoPlay = true,
  }) async {
    setQueueCalls.add(_SetQueueCall(tracks, startIndex, autoPlay));
    _state = _state.copyWith(
      queue: List<Track>.unmodifiable(tracks),
      index: startIndex,
      currentTrack: tracks.isEmpty ? null : tracks[startIndex],
    );
    _states.add(_state);
  }

  @override
  Future<void> addToQueue(Track track) async {
    _state = _state.copyWith(queue: <Track>[..._state.queue, track]);
    _states.add(_state);
  }

  @override
  Future<void> dispose() async {
    await _states.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late LibraryRepository repository;
  late PlaylistService service;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = LibraryRepository(db);
    service = PlaylistService(db, repository);
  });

  tearDown(() async {
    await db.close();
  });

  Future<int> seedTrack(
    String fileName, {
    required String title,
    String artist = 'Artista',
    int durationMs = 180000,
    bool favorite = false,
  }) {
    return db.trackDao.upsertScanned(
      TracksCompanion.insert(
        path: 'C:/Musica/$fileName',
        title: title,
        artist: Value(artist),
        durationMs: Value(durationMs),
        isFavorite: Value(favorite),
      ),
    );
  }

  List<Override> baseOverrides() => <Override>[
    playlistServiceProvider.overrideWithValue(service),
    libraryRepositoryProvider.overrideWithValue(repository),
  ];

  Widget dialogHost(Widget Function(BuildContext) builder) {
    return MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => Center(
            child: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (BuildContext dialogContext) => builder(dialogContext),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
  }

  // Drift programa un Timer cero al cerrar sus streams; se consume antes de
  // que termine la prueba para que tearDown pueda cerrar la base de datos.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
  }

  Future<void> pumpDialog(
    WidgetTester tester,
    Widget Function(BuildContext) builder, {
    List<Override> extra = const <Override>[],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[...baseOverrides(), ...extra],
        child: dialogHost(builder),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  testWidgets('crear, validar duplicados, renombrar y eliminar desde la UI', (
    WidgetTester tester,
  ) async {
    await pumpDialog(tester, (BuildContext context) => const PlaylistsDialog());

    expect(find.textContaining('Todavía no hay listas'), findsOneWidget);

    // Nombre vacío: error en el diálogo y no se crea nada.
    await tester.tap(find.text('Nueva'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Crear'));
    await tester.pumpAndSettle();
    expect(find.text('El nombre no puede estar vacío'), findsOneWidget);
    expect(await db.playlistDao.getAll(), isEmpty);

    await tester.enterText(find.byType(TextField), 'Viaje');
    await tester.tap(find.widgetWithText(FilledButton, 'Crear'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Viaje'), findsOneWidget);

    // Duplicado sin distinguir mayúsculas ni espacios.
    await tester.tap(find.text('Nueva'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  viaje ');
    await tester.tap(find.widgetWithText(FilledButton, 'Crear'));
    await tester.pumpAndSettle();
    expect(find.text('Ya existe una lista con ese nombre'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Otra');
    await tester.tap(find.widgetWithText(FilledButton, 'Crear'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Viaje'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Otra'), findsOneWidget);

    // Abrir la lista y renombrarla desde el detalle.
    await tester.tap(find.widgetWithText(ListTile, 'Viaje'));
    await tester.pumpAndSettle();
    expect(find.text('Esta lista está vacía'), findsOneWidget);
    await tester.tap(find.byTooltip('Renombrar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Viaje 2026');
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Viaje 2026'), findsWidgets);
    final PlaylistRow renamed = (await db.playlistDao.getAll()).singleWhere(
      (PlaylistRow row) => row.name == 'Viaje 2026',
    );
    expect(renamed.id, isPositive);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Viaje 2026'), findsOneWidget);

    // Eliminar desde el menú de la lista; las pistas no se tocan.
    final Finder tile = find.widgetWithText(ListTile, 'Viaje 2026');
    await tester.tap(
      find.descendant(of: tile, matching: find.byTooltip('Más acciones')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Eliminar'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Viaje 2026'), findsNothing);
    expect(
      (await db.playlistDao.getAll()).map((PlaylistRow r) => r.name),
      <String>['Otra'],
    );
    await unmount(tester);
  });

  testWidgets(
    'añade varias canciones, muestra su orden, quita sin borrar de Biblioteca '
    'y persiste el reordenado',
    (WidgetTester tester) async {
      final int a = await seedTrack('a.mp3', title: 'Canción A');
      final int b = await seedTrack(
        'b.mp3',
        title: 'Canción B',
        durationMs: 240000,
      );
      final int c = await seedTrack('c.mp3', title: 'Canción C');
      final int playlistId = await service.create('Mezcla');

      await pumpDialog(
        tester,
        (BuildContext context) => const PlaylistsDialog(),
      );
      await tester.tap(find.widgetWithText(ListTile, 'Mezcla'));
      await tester.pumpAndSettle();
      expect(find.text('Esta lista está vacía'), findsOneWidget);

      // Alta múltiple.
      await tester.tap(find.text('Añadir canciones').first);
      await tester.pumpAndSettle();
      expect(find.text('Añadir canciones'), findsWidgets);
      await tester.tap(find.text('Canción A'));
      await tester.tap(find.text('Canción C'));
      await tester.pump();
      expect(find.text('Añadir (2)'), findsOneWidget);
      await tester.tap(find.text('Añadir (2)'));
      await tester.pumpAndSettle();

      expect(find.text('Canción A'), findsOneWidget);
      expect(find.text('Canción C'), findsOneWidget);
      expect(find.text('Artista'), findsNWidgets(2));
      expect(find.text('04:00'), findsNothing);
      expect(find.byType(TrackArtwork), findsAtLeastNWidgets(2));
      expect(
        tester.getTopLeft(find.text('Canción A')).dy,
        lessThan(tester.getTopLeft(find.text('Canción C')).dy),
      );

      // Reabrir el selector: las existentes aparecen deshabilitadas.
      await tester.tap(find.text('Añadir canciones'));
      await tester.pumpAndSettle();
      expect(find.text('Ya está en la lista'), findsNWidgets(2));
      await tester.tap(find.text('Canción B'));
      await tester.pump();
      expect(find.text('Añadir (1)'), findsOneWidget);
      await tester.tap(find.text('Añadir (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Canción B'), findsOneWidget);

      List<PlaylistEntry> entries = await service.entriesOf(playlistId);
      expect(entries.map((PlaylistEntry e) => e.track.id).toList(), <int>[
        a,
        c,
        b,
      ]);

      // Quitar B de la lista no la elimina de la biblioteca.
      final int entryB = entries
          .singleWhere((PlaylistEntry e) => e.track.id == b)
          .entryId;
      await tester.tap(find.byKey(ValueKey<String>('remove-entry-$entryB')));
      await tester.pumpAndSettle();
      expect(find.text('Canción B'), findsNothing);
      expect(await db.trackDao.byId(b), isNotNull);
      entries = await service.entriesOf(playlistId);
      expect(entries.map((PlaylistEntry e) => e.track.id).toList(), <int>[
        a,
        c,
      ]);

      // Reordenar arrastrando el asa de la primera entrada y comprobar
      // persistencia y actualización de la interfaz.
      expect(find.byIcon(Icons.drag_indicator_rounded), findsNWidgets(2));
      final Finder handleA = find.descendant(
        of: find.widgetWithText(ListTile, 'Canción A'),
        matching: find.byIcon(Icons.drag_indicator_rounded),
      );
      await tester.timedDrag(
        handleA,
        const Offset(0, 120),
        const Duration(milliseconds: 800),
      );
      await tester.pumpAndSettle();

      entries = await service.entriesOf(playlistId);
      expect(entries.map((PlaylistEntry e) => e.track.id).toList(), <int>[
        c,
        a,
      ]);
      final PlaylistRow persisted = (await db.playlistDao.getAll()).single;
      expect(
        (await service.tracksOf(persisted)).map((Track t) => t.id).toList(),
        <int>[c, a],
      );
      expect(
        tester.getTopLeft(find.text('Canción C')).dy,
        lessThan(tester.getTopLeft(find.text('Canción A')).dy),
      );
      expect(tester.takeException(), isNull);
      await unmount(tester);
    },
  );

  testWidgets('reproducir toda la lista o una canción usa la cola existente', (
    WidgetTester tester,
  ) async {
    final int a = await seedTrack('a.mp3', title: 'Canción A');
    final int b = await seedTrack('b.mp3', title: 'Canción B');
    final int playlistId = await service.create('Para sonar');
    await service.addTracks(playlistId, <int>[a, b]);
    final PlaylistRow row = (await db.playlistDao.getAll()).single;

    final _FakeEngine engine = _FakeEngine();
    final PlayerController controller = PlayerController(
      engine: engine,
      settings: FakeSettingsService(),
      session: PlaybackSessionService(FakeSettingsService()),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          ...baseOverrides(),
          playerControllerProvider.overrideWith((Ref ref) => controller),
        ],
        child: MaterialApp(home: PlaylistDetailScreen(playlist: row)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Reproducir todo'));
    await tester.pump();
    expect(engine.setQueueCalls, hasLength(1));
    expect(
      engine.setQueueCalls.single.tracks.map((Track t) => t.id).toList(),
      <int>[a, b],
    );
    expect(engine.setQueueCalls.single.startIndex, 0);

    await tester.tap(find.text('Canción B'));
    await tester.pump();
    expect(engine.setQueueCalls, hasLength(2));
    expect(engine.setQueueCalls.last.startIndex, 1);

    await unmount(tester);
    await engine.dispose();
  });

  testWidgets(
    'las pistas repetidas tienen claves estables y se quitan aparte',
    (WidgetTester tester) async {
      final int a = await seedTrack('repetida.mp3', title: 'Repetida');
      final int playlistId = await service.create('Repetidas');
      await service.addTrack(playlistId, a);
      await service.addTrack(playlistId, a);
      final PlaylistRow row = (await db.playlistDao.getAll()).single;
      final List<PlaylistEntry> entries = await service.entriesOf(playlistId);
      expect(entries, hasLength(2));
      expect(entries.first.entryId, isNot(entries.last.entryId));

      await tester.pumpWidget(
        ProviderScope(
          overrides: baseOverrides(),
          child: MaterialApp(home: PlaylistDetailScreen(playlist: row)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Repetida'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await tester.tap(
        find.byKey(ValueKey<String>('remove-entry-${entries.last.entryId}')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Repetida'), findsOneWidget);
      final List<PlaylistEntry> remaining = await service.entriesOf(playlistId);
      expect(remaining, hasLength(1));
      expect(remaining.single.entryId, entries.first.entryId);
      expect(await db.trackDao.byId(a), isNotNull);
      await unmount(tester);
    },
  );

  testWidgets('las listas inteligentes se abren en solo lectura y funcionan', (
    WidgetTester tester,
  ) async {
    await seedTrack('favorita.mp3', title: 'Canción favorita', favorite: true);
    await seedTrack('normal.mp3', title: 'Canción normal');
    final int smartId = await service.createSmart(
      'Favoritas',
      SmartPlaylistRule.favorites,
    );
    expect(smartId, isPositive);

    await pumpDialog(tester, (BuildContext context) => const PlaylistsDialog());
    expect(find.widgetWithText(ListTile, 'Favoritas'), findsOneWidget);
    expect(find.text('Pistas marcadas con estrella.'), findsOneWidget);

    await tester.tap(find.widgetWithText(ListTile, 'Favoritas'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Lista inteligente'), findsWidgets);
    expect(find.text('Canción favorita'), findsOneWidget);
    expect(find.text('Canción normal'), findsNothing);
    expect(find.text('Añadir canciones'), findsNothing);
    expect(find.byTooltip('Quitar de la lista'), findsNothing);
    expect(find.byType(ReorderableListView), findsNothing);
    expect(find.text('Reproducir todo'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('el menú de Biblioteca añade una canción a una lista', (
    WidgetTester tester,
  ) async {
    final int trackId = await seedTrack(
      'biblioteca.mp3',
      title: 'De biblioteca',
    );
    await service.create('Biblioteca');
    final TrackRow trackRow = (await db.trackDao.byId(trackId))!;
    final Track track = Track.fromRow(trackRow);

    final _FakeEngine engine = _FakeEngine();
    final PlayerController controller = PlayerController(
      engine: engine,
      settings: FakeSettingsService(),
      session: PlaybackSessionService(FakeSettingsService()),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          ...baseOverrides(),
          playerControllerProvider.overrideWith((Ref ref) => controller),
        ],
        child: MaterialApp(
          home: Scaffold(body: TrackTile(track: track)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Más acciones'));
    await tester.pumpAndSettle();
    expect(find.text('Añadir a lista…'), findsOneWidget);
    await tester.tap(find.text('Añadir a lista…'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Añadir “De biblioteca”'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'Biblioteca'));
    await tester.pumpAndSettle();

    final PlaylistRow playlist = (await db.playlistDao.getAll()).single;
    expect(await db.playlistDao.trackCount(playlist.id), 1);
    expect((await service.entriesOf(playlist.id)).single.track.id, trackId);
    expect(find.textContaining('añadida a «Biblioteca»'), findsOneWidget);

    // Repetir la acción no duplica la canción.
    await tester.tap(find.byTooltip('Más acciones'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Añadir a lista…'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Biblioteca'));
    await tester.pumpAndSettle();
    expect(await db.playlistDao.trackCount(playlist.id), 1);
    expect(find.textContaining('ya está en «Biblioteca»'), findsOneWidget);

    await unmount(tester);
    await engine.dispose();
  });
}
