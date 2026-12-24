import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:polaris_music/app/app_navigation.dart';
import 'package:polaris_music/app/app_shell.dart';
import 'package:polaris_music/core/database/app_database.dart';
import 'package:polaris_music/core/models/playback_state.dart';
import 'package:polaris_music/core/models/track.dart';
import 'package:polaris_music/core/providers/app_providers.dart';
import 'package:polaris_music/core/providers/compact_style_provider.dart';
import 'package:polaris_music/core/providers/motion_provider.dart';
import 'package:polaris_music/core/providers/theme_provider.dart';
import 'package:polaris_music/core/services/audio_engine_service.dart';
import 'package:polaris_music/core/services/audio_output_selection_service.dart';
import 'package:polaris_music/core/services/playback_session_service.dart';
import 'package:polaris_music/core/services/settings_service.dart';
import 'package:polaris_music/core/services/window_service.dart';
import 'package:polaris_music/core/theme/app_theme.dart';
import 'package:polaris_music/core/theme/app_theme_config.dart';
import 'package:polaris_music/core/theme/compact_style_config.dart';
import 'package:polaris_music/core/utils/lrc_parser.dart';
import 'package:polaris_music/features/equalizer/domain/equalizer_controller.dart';
import 'package:polaris_music/features/equalizer/presentation/equalizer_providers.dart';
import 'package:polaris_music/features/player/domain/player_controller.dart';
import 'package:polaris_music/features/player/presentation/artwork_gestures.dart';
import 'package:polaris_music/features/player/presentation/audio_output_providers.dart';
import 'package:polaris_music/features/player/presentation/now_playing_screen.dart';
import 'package:polaris_music/features/player/presentation/player_providers.dart';
import 'package:polaris_music/features/lyrics/data/lyrics_service.dart';
import 'package:polaris_music/features/lyrics/presentation/expanded_lyrics_view.dart';
import 'package:polaris_music/features/lyrics/presentation/lyrics_providers.dart';
import 'package:polaris_music/shared/widgets/polaris_surface.dart';

import 'support/fake_settings_service.dart';

class _SilentPlatformPlayer extends PlatformPlayer {
  _SilentPlatformPlayer() : super(configuration: const PlayerConfiguration());
}

class _SnapshotEngine extends AudioEngineService {
  _SnapshotEngine(this._state)
    : _states = StreamController<PlaybackSnapshot>.broadcast(),
      super(player: Player(platformPlayer: _SilentPlatformPlayer()));

  final PlaybackSnapshot _state;
  final StreamController<PlaybackSnapshot> _states;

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
  Future<void> dispose() async {
    await _states.close();
  }
}

class _SnapshotEqualizerController extends EqualizerController {
  _SnapshotEqualizerController(
    AppDatabase db,
    SettingsService settings,
    AudioEngineService engine,
  ) : super(db.eqDao, settings, engine);
}

class _FakeLyricsService extends LyricsService {
  _FakeLyricsService(super.dao);

  @override
  Future<LyricsResult?> resolve(Track track, {bool allowOnline = true}) async {
    return LyricsResult(
      source: 'local',
      document: LrcDocument(
        synced: true,
        lines: <LyricLine>[
          const LyricLine(time: Duration.zero, text: 'Primera línea'),
          const LyricLine(time: Duration(seconds: 20), text: 'Segunda línea'),
        ],
      ),
    );
  }
}

/// Ejecutor inerte: el DAO del ecualizador nunca recibe consultas en este test.
class _InertExecutor extends drift.QueryExecutor {
  @override
  drift.SqlDialect get dialect => drift.SqlDialect.sqlite;

  @override
  Future<bool> ensureOpen(drift.QueryExecutorUser user) async => true;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    String statement,
    List<Object?> args,
  ) => throw UnimplementedError();

  @override
  Future<int> runInsert(String statement, List<Object?> args) =>
      throw UnimplementedError();

  @override
  Future<int> runUpdate(String statement, List<Object?> args) =>
      throw UnimplementedError();

  @override
  Future<int> runDelete(String statement, List<Object?> args) =>
      throw UnimplementedError();

  @override
  Future<void> runCustom(String statement, [List<Object?>? args]) =>
      throw UnimplementedError();

  @override
  Future<void> runBatched(drift.BatchedStatements statements) =>
      throw UnimplementedError();

  @override
  drift.TransactionExecutor beginTransaction() => throw UnimplementedError();

  @override
  drift.QueryExecutor beginExclusive() => throw UnimplementedError();
}

final Track _track = Track(
  id: 7,
  path: '/music/cancion.mp3',
  title: 'Canción de prueba',
  artist: 'Artista',
  album: 'Álbum',
  durationMs: 60000,
  isFavorite: true,
);

Future<void> _pumpPlayer(
  WidgetTester tester, {
  PlaybackSnapshot? snapshot,
  AppThemeConfig? config,
}) async {
  final AppThemeConfig theme = config ?? AppThemeConfig.defaults;
  final FakeSettingsService settings = FakeSettingsService();
  final _SnapshotEngine engine = _SnapshotEngine(
    snapshot ??
        PlaybackSnapshot(
          currentTrack: _track,
          queue: <Track>[_track],
          index: 0,
          playing: false,
          position: const Duration(seconds: 12),
          duration: const Duration(seconds: 60),
        ),
  );
  final PlayerController player = PlayerController(
    engine: engine,
    settings: settings,
    session: PlaybackSessionService(settings),
  );
  final AppDatabase db = AppDatabase.forTesting(_InertExecutor());
  final AudioOutputSelectionService output = AudioOutputSelectionService(
    engine: engine,
    settings: settings,
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        playerControllerProvider.overrideWith((Ref ref) => player),
        audioEngineProvider.overrideWithValue(engine),
        settingsServiceProvider.overrideWithValue(settings),
        themeConfigProvider.overrideWithValue(theme),
        compactStyleProvider(CompactSurface.player)
            .overrideWithValue(CompactStyleConfig.player),
        windowStateProvider.overrideWithValue(
          ValueNotifier<WindowUiState>(const WindowUiState()),
        ),
        motionControllerProvider.overrideWith(
          (Ref ref) => MotionController(settings),
        ),
        audioOutputSelectionProvider.overrideWith((Ref ref) => output),
        equalizerControllerProvider.overrideWith(
          (Ref ref) => _SnapshotEqualizerController(db, settings, engine),
        ),
        lyricsServiceProvider.overrideWithValue(
          _FakeLyricsService(db.lyricsDao),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.fromConfig(theme),
        home: Scaffold(
          body: Column(
            children: <Widget>[
              const _SectionProbe(),
              Expanded(
                child: SizedBox(
                  width: 420,
                  height: 520,
                  child: NowPlayingScreen(),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

class _SectionProbe extends ConsumerWidget {
  const _SectionProbe();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      Text('section:${ref.watch(appSectionProvider).name}');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    drift.driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  test('el reproductor no paga el hueco de la mini barra', () {
    expect(navClearanceFor(AppSection.player, 24), 24);
    expect(navClearanceFor(AppSection.library, 24), 108);
    expect(navClearanceFor(AppSection.settings, 0), 84);
  });

  testWidgets(
    'sin pista se ve el reproductor y sus controles, sin estado vacío',
    (WidgetTester tester) async {
      await _pumpPlayer(tester, snapshot: const PlaybackSnapshot());

      expect(find.text('Nada en reproducción'), findsNothing);
      expect(find.text('—'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('player')), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('player-controls')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      expect(find.byTooltip('Anterior'), findsOneWidget);
      expect(find.byTooltip('Siguiente'), findsOneWidget);
      expect(find.byTooltip('Cola (0)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('⋮ queda arriba y cola/corazón comparten la fila inferior', (
    WidgetTester tester,
  ) async {
    await _pumpPlayer(tester);

    final Finder player = find.byKey(const ValueKey<String>('player'));
    final Finder bottomRow = find.byKey(
      const ValueKey<String>('player-bottom-row'),
    );
    final Finder heart = find.byTooltip('Quitar de favoritos');
    final Finder more = find.byTooltip('Más controles del reproductor');
    final Finder queue = find.byTooltip('Cola (1)');
    final Finder transport = find.byKey(
      const ValueKey<String>('player-transport'),
    );
    final Finder close = find.byKey(
      const ValueKey<String>('player-more-from-artist'),
    );

    expect(player, findsOneWidget);
    expect(bottomRow, findsOneWidget);
    expect(heart, findsOneWidget);
    expect(more, findsOneWidget);
    expect(queue, findsOneWidget);
    expect(close, findsOneWidget);
    expect(
      find.descendant(of: player, matching: more),
      findsOneWidget,
      reason: 'el ⋮ debe vivir dentro del reproductor',
    );
    expect(
      find.descendant(of: bottomRow, matching: queue),
      findsOneWidget,
      reason: 'la cola va a la izquierda de la fila baja',
    );
    expect(
      find.descendant(of: bottomRow, matching: heart),
      findsOneWidget,
      reason: 'el favorito va a la derecha de la fila baja',
    );
    expect(tester.getCenter(queue).dx, lessThan(tester.getCenter(heart).dx));
    expect(
      tester.getCenter(queue).dy,
      closeTo(tester.getCenter(heart).dy, 2),
      reason: 'cola y favorito no forman franjas separadas',
    );
    expect(
      tester.getCenter(queue).dy,
      greaterThan(tester.getCenter(transport).dy),
      reason: 'la fila baja queda debajo de los cinco controles',
    );
    expect(
      tester.getCenter(close).dy,
      greaterThan(tester.getCenter(heart).dy),
      reason: 'el cierre centrado va debajo de la fila baja',
    );
    expect(tester.getCenter(close).dx, closeTo(tester.getCenter(player).dx, 2));
    expect(
      tester.getCenter(more).dy,
      lessThan(tester.getCenter(heart).dy),
      reason: 'el corazón ya no compite con el ⋮ en la cabecera',
    );

    expect(
      find.ancestor(
        of: queue,
        matching: find.byKey(const ValueKey<String>('player-controls')),
      ),
      findsOneWidget,
      reason: 'la cola sigue dentro del cuerpo del reproductor',
    );
    expect(
      find.ancestor(of: queue, matching: find.byType(PolarisSurface)),
      findsNothing,
      reason: 'los controles ya no llevan superficie ni recuadro',
    );
    expect(find.textContaining('Cola / Lista de reproducción'), findsNothing);
    expect(find.byIcon(Icons.graphic_eq_rounded), findsNothing);
    expect(find.byIcon(Icons.speaker_outlined), findsNothing);
    expect(find.byIcon(Icons.filter_alt_outlined), findsNothing);

    await tester.ensureVisible(close);
    await tester.pump();
    await tester.tap(close);
    await tester.pumpAndSettle();
    final Finder sheet = find.byKey(
      const ValueKey<String>('player-more-sheet'),
    );
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.text('Más del artista')),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.graphic_eq_rounded), findsOneWidget);
    expect(find.byIcon(Icons.speaker_outlined), findsOneWidget);
    expect(find.byIcon(Icons.filter_alt_outlined), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('la vista es una sola columna centrada, sin caja de controles', (
    WidgetTester tester,
  ) async {
    await _pumpPlayer(tester);

    final Finder player = find.byKey(const ValueKey<String>('player'));
    final Finder title = find.text('Canción de prueba');
    expect(title, findsOneWidget);
    expect(
      tester.getCenter(title).dx,
      closeTo(tester.getCenter(player).dx, 2),
      reason: 'título y artista van centrados bajo la carátula',
    );
    expect(
      find.descendant(of: player, matching: find.byType(PolarisSurface)),
      findsNothing,
      reason: 'no queda franja lateral ni superficie flotante',
    );
    final Finder album = find.text('Álbum');
    expect(album, findsOneWidget);
    expect(
      tester.getCenter(album).dx,
      closeTo(tester.getCenter(player).dx, 2),
      reason: 'el álbum va centrado en la cabecera superior',
    );
    expect(find.text('Letras'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('el ⋮ del reproductor conserva la navegación', (
    WidgetTester tester,
  ) async {
    await _pumpPlayer(tester);
    expect(find.text('section:player'), findsOneWidget);

    await tester.tap(find.byTooltip('Más controles del reproductor'));
    await tester.pumpAndSettle();
    expect(find.text('Biblioteca'), findsOneWidget);
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Ajustes'), findsOneWidget);
    expect(find.text('Ecualizador'), findsNothing);
    expect(find.text('Salida'), findsNothing);
    expect(find.text('Modo puro'), findsNothing);

    await tester.tap(find.text('Biblioteca'));
    await tester.pumpAndSettle();
    expect(find.text('section:library'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('la carátula cambia sin transición pero conserva los gestos', (
    WidgetTester tester,
  ) async {
    await _pumpPlayer(tester);

    final Finder artwork = find.byKey(
      const ValueKey<String>('artwork-7-squareRounded'),
    );
    expect(artwork, findsOneWidget);
    expect(
      find.ancestor(of: artwork, matching: find.byType(AnimatedSwitcher)),
      findsNothing,
      reason: 'el fundido/deslizamiento al cambiar de pista se quitó',
    );
    expect(
      find.descendant(of: artwork, matching: find.byType(ArtworkGestures)),
      findsOneWidget,
      reason: 'el preview y el aura al arrastrar siguen activos',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('barra y cinco controles conservan su sitio en todos los temas', (
    WidgetTester tester,
  ) async {
    Future<Map<String, Offset>> positionsFor(AppThemeConfig config) async {
      await _pumpPlayer(tester, config: config);
      final Map<String, Offset> positions = <String, Offset>{
        'actual': tester.getCenter(find.text('00:12')),
        'total': tester.getCenter(find.text('01:00')),
        'aleatorio': tester.getCenter(find.byTooltip('Aleatorio')),
        'anterior': tester.getCenter(find.byTooltip('Anterior')),
        'play': tester.getCenter(find.byIcon(Icons.play_arrow_rounded)),
        'siguiente': tester.getCenter(find.byTooltip('Siguiente')),
        'repetir': tester.getCenter(find.byTooltip('Repetir: desactivado')),
        'cola': tester.getCenter(find.byTooltip('Cola (1)')),
        'corazon': tester.getCenter(find.byTooltip('Quitar de favoritos')),
        'cierre': tester.getCenter(
          find.byKey(const ValueKey<String>('player-more-from-artist')),
        ),
      };
      expect(
        positions['actual']!.dx,
        lessThan(positions['total']!.dx),
        reason: 'tiempo actual a la izquierda, duración a la derecha',
      );
      final Finder transport = find.byKey(
        const ValueKey<String>('player-transport'),
      );
      expect(transport, findsOneWidget);
      expect(
        find.ancestor(
          of: find.byTooltip('Aleatorio'),
          matching: find.byType(Wrap),
        ),
        findsNothing,
        reason: 'los cinco controles comparten una sola fila fija',
      );
      expect(tester.takeException(), isNull);
      // Cada configuración usa su propio ProviderScope: desmontarlo evita
      // dejar timers del controlador pendientes al final del test.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      return positions;
    }

    final Map<String, Offset> base = await positionsFor(
      AppThemeConfig.defaults,
    );
    expect(base['cola']!.dx, lessThan(base['corazon']!.dx));
    expect(
      base['cola']!.dy,
      closeTo(base['corazon']!.dy, 2),
      reason: 'fila inferior alineada',
    );
    expect(
      base['cierre']!.dy,
      greaterThan(base['corazon']!.dy),
      reason: 'cierre debajo de la fila inferior',
    );
    expect(
      base['cierre']!.dx,
      closeTo(base['play']!.dx, 2),
      reason: 'cierre centrado',
    );

    for (final ProgressBarType type in ProgressBarType.values) {
      final Map<String, Offset> positions = await positionsFor(
        AppThemeConfig.defaults.copyWith(progressBarType: type),
      );
      for (final String key in base.keys) {
        expect(
          positions[key]!.dx,
          closeTo(base[key]!.dx, 0.5),
          reason: '$key se mueve en horizontal con $type',
        );
        expect(
          positions[key]!.dy,
          closeTo(base[key]!.dy, 0.5),
          reason: '$key se mueve en vertical con $type',
        );
      }
    }
  });

  testWidgets('las letras se muestran dentro del reproductor sin recuadro', (
    WidgetTester tester,
  ) async {
    await _pumpPlayer(tester);
    final TestGesture swipe = await tester.startGesture(
      tester.getCenter(find.byType(ArtworkGestures)),
    );
    await swipe.moveBy(const Offset(0, -60));
    await swipe.up();
    await tester.pumpAndSettle();

    final Finder lyrics = find.byType(ExpandedLyricsView);
    expect(lyrics, findsOneWidget);
    expect(
      find.descendant(of: lyrics, matching: find.byType(PolarisSurface)),
      findsNothing,
      reason: 'la letra no debe tener superficie, borde ni sombra propios',
    );
    expect(
      find.descendant(of: lyrics, matching: find.byType(Divider)),
      findsNothing,
      reason: 'el panel no debe quedar separado del reproductor',
    );
    expect(
      find.text('Toca una línea para saltar a ese instante'),
      findsNothing,
    );
    expect(find.text('Primera línea'), findsOneWidget);
    expect(find.byTooltip('Opciones de letra'), findsOneWidget);
    expect(find.byTooltip('Volver a la carátula'), findsOneWidget);

    await tester.tap(find.byTooltip('Volver a la carátula'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('artwork-7-squareRounded')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
