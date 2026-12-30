import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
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
import 'package:polaris_music/core/studio/now_playing_layout.dart';
import 'package:polaris_music/core/studio/now_playing_component_ids.dart';
import 'package:polaris_music/core/studio/now_playing_component_catalog.dart';
import 'package:polaris_music/core/studio/studio_component_editor_service.dart';
import 'package:polaris_music/core/studio/now_playing_studio_resolver.dart';
import 'package:polaris_music/core/studio/studio_component_config.dart';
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
import 'package:polaris_music/features/lyrics/presentation/lyrics_panel.dart';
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
  _FakeLyricsService(super.dao, {this.lines});

  final List<LyricLine>? lines;

  @override
  Future<LyricsResult?> resolve(Track track, {bool allowOnline = true}) async {
    return LyricsResult(
      source: 'local',
      document: LrcDocument(
        synced: true,
        lines:
            lines ??
            <LyricLine>[
              const LyricLine(time: Duration.zero, text: 'Primera línea'),
              const LyricLine(
                time: Duration(seconds: 20),
                text: 'Segunda línea',
              ),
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
  Size size = const Size(420, 520),
  double textScale = 1.0,
  NowPlayingStudioResolver? studio,
  bool showProbe = true,
  bool expand = false,
  List<LyricLine>? lyricLines,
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
          _FakeLyricsService(db.lyricsDao, lines: lyricLines),
        ),
        if (studio != null)
          nowPlayingStudioResolverProvider.overrideWithValue(studio),
      ],
      child: MaterialApp(
        theme: AppTheme.fromConfig(theme),
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child ?? const SizedBox.shrink(),
        ),
        home: Scaffold(
          body: expand
              ? const NowPlayingScreen()
              : showProbe
              ? Column(
                  children: <Widget>[
                    const _SectionProbe(),
                    Expanded(
                      child: SizedBox(
                        width: size.width,
                        height: size.height,
                        child: NowPlayingScreen(),
                      ),
                    ),
                  ],
                )
              : SizedBox(
                  width: size.width,
                  height: size.height,
                  child: NowPlayingScreen(),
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

double _progressGapHeight(WidgetTester tester) => tester
    .getSize(find.byKey(const ValueKey<String>('player-progress-gap')))
    .height;

double _lyricsButtonAlpha(WidgetTester tester) {
  final Finder button = find.ancestor(
    of: find.text('Letras'),
    matching: find.byType(TextButton),
  );
  final TextButton widget = tester.widget<TextButton>(button);
  return widget.style!.foregroundColor!.resolve(<WidgetState>{})!.a;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    drift.driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  test('el shell conserva solo el inset inferior del sistema', () {
    expect(navClearanceFor(AppSection.player, 24), 24);
    expect(navClearanceFor(AppSection.library, 24), 24);
    expect(navClearanceFor(AppSection.settings, 0), 0);
  });

  testWidgets('la composición responsive separa compacta, Android y Windows', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 1000);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await _pumpPlayer(tester, size: const Size(1280, 800));
    expect(
      find.byKey(const ValueKey<String>('player-composition-android')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('player-controls')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await _pumpPlayer(tester, size: const Size(1280, 800));
    expect(
      find.byKey(const ValueKey<String>('player-composition-windows')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('player-controls')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await _pumpPlayer(tester, size: const Size(360, 520));
    expect(
      find.byKey(const ValueKey<String>('player-composition-compact')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('player-controls')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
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

  testWidgets(
    'Android Ambient Premium se adapta sin overflow y conserva los controles',
    (WidgetTester tester) async {
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.view.devicePixelRatio = 1.0;

      const List<({String name, Size size, double scale})> cases =
          <({String name, Size size, double scale})>[
            (name: 'compacto 320x568', size: Size(320, 568), scale: 1.0),
            (name: 'pequeño 360x640', size: Size(360, 640), scale: 1.0),
            (name: 'estándar 393x852', size: Size(393, 852), scale: 1.0),
            (name: 'pantalla baja 360x600', size: Size(360, 600), scale: 1.0),
            (
              name: 'texto ampliado 393x852 @1.4',
              size: Size(393, 852),
              scale: 1.4,
            ),
          ];

      for (final ({String name, Size size, double scale}) scenario in cases) {
        tester.view.physicalSize = scenario.size;
        await _pumpPlayer(
          tester,
          size: scenario.size,
          textScale: scenario.scale,
        );
        final bool compact =
            scenario.size.width < 380 || scenario.size.height < 640;
        expect(
          find.byKey(
            ValueKey<String>(
              'player-composition-${compact ? 'compact' : 'android'}',
            ),
          ),
          findsOneWidget,
          reason: '${scenario.name}: rama responsive esperada',
        );
        expect(
          find.byKey(const ValueKey<String>('player')),
          findsOneWidget,
          reason: scenario.name,
        );
        expect(
          find.byKey(const ValueKey<String>('player-top-bar')),
          findsOneWidget,
          reason: scenario.name,
        );
        expect(
          find.byKey(const ValueKey<String>('player-controls')),
          findsOneWidget,
          reason: scenario.name,
        );
        expect(
          find.byKey(const ValueKey<String>('player-transport')),
          findsOneWidget,
          reason: scenario.name,
        );
        expect(
          find.byKey(const ValueKey<String>('player-bottom-row')),
          findsOneWidget,
          reason: scenario.name,
        );
        expect(
          find.byKey(const ValueKey<String>('player-ambient-halo')),
          findsOneWidget,
          reason: '${scenario.name}: halo ambiental Android',
        );
        expect(find.byTooltip('Volver'), findsOneWidget);
        expect(find.byTooltip('Propiedades de la pista'), findsOneWidget);
        expect(find.byTooltip('Más controles del reproductor'), findsOneWidget);
        expect(find.byTooltip('Anterior'), findsOneWidget);
        expect(find.byTooltip('Siguiente'), findsOneWidget);
        expect(find.byTooltip('Aleatorio'), findsOneWidget);
        expect(find.byTooltip('Repetir: desactivado'), findsOneWidget);
        expect(find.byTooltip('Cola (1)'), findsOneWidget);
        expect(find.byTooltip('Quitar de favoritos'), findsOneWidget);
        expect(find.text('Letras'), findsOneWidget);
        expect(find.text('Canción de prueba'), findsOneWidget);
        expect(
          _progressGapHeight(tester),
          compact ? 4 : 6,
          reason: '${scenario.name}: gap Android entre progreso y transporte',
        );
        expect(
          _lyricsButtonAlpha(tester),
          closeTo(0.82, 0.001),
          reason: '${scenario.name}: opacidad Android del botón de letras',
        );
        expect(
          tester.takeException(),
          isNull,
          reason: '${scenario.name}: sin overflow ni recortes',
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets('Android permite títulos de dos líneas sin overflow', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(320, 568);
    final Track longTitle = Track(
      id: 8,
      path: '/music/larga.mp3',
      title: 'Un título realmente muy largo para comprobar dos líneas',
      artist: 'Artista con nombre largo',
      album: 'Álbum',
      durationMs: 60000,
      format: 'FLAC',
      bitrate: 920000,
      sampleRate: 44100,
      isFavorite: false,
    );
    await _pumpPlayer(
      tester,
      size: const Size(320, 568),
      snapshot: PlaybackSnapshot(
        currentTrack: longTitle,
        queue: <Track>[longTitle],
        index: 0,
        playing: false,
        position: const Duration(seconds: 12),
        duration: const Duration(seconds: 60),
      ),
    );
    expect(find.text(longTitle.title), findsOneWidget);
    expect(find.text('Letras'), findsOneWidget);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Windows conserva su composición y no recibe el halo Android', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 1000);

    await _pumpPlayer(tester, size: const Size(1280, 800));
    expect(
      find.byKey(const ValueKey<String>('player-composition-windows')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('player-ambient-halo')),
      findsNothing,
      reason: 'el halo es exclusivo de Android',
    );
    expect(
      find.byKey(const ValueKey<String>('player-controls')),
      findsOneWidget,
    );
    expect(find.byTooltip('Anterior'), findsOneWidget);
    expect(find.byTooltip('Siguiente'), findsOneWidget);
    expect(
      _progressGapHeight(tester),
      8,
      reason: 'Windows conserva el gap de 8 dp entre progreso y transporte',
    );
    expect(
      _lyricsButtonAlpha(tester),
      closeTo(0.72, 0.001),
      reason: 'Windows conserva la opacidad 0.72 del botón de letras',
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpPlayer(tester, size: const Size(360, 520));
    expect(
      find.byKey(const ValueKey<String>('player-composition-compact')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('player-ambient-halo')),
      findsNothing,
      reason: 'la ventana compacta de Windows tampoco recibe el halo',
    );
    expect(
      _progressGapHeight(tester),
      6,
      reason: 'Windows compacto conserva el gap de 6 dp',
    );
    expect(
      _lyricsButtonAlpha(tester),
      closeTo(0.72, 0.001),
      reason: 'Windows compacto conserva la opacidad 0.72',
    );
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
    'Android conserva las letras y oculta el halo mientras están visibles',
    (WidgetTester tester) async {
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(393, 852);
      await _pumpPlayer(tester, size: const Size(393, 852));
      expect(
        find.byKey(const ValueKey<String>('player-ambient-halo')),
        findsOneWidget,
      );
      final TestGesture swipe = await tester.startGesture(
        tester.getCenter(find.byType(ArtworkGestures)),
      );
      await swipe.moveBy(const Offset(0, -60));
      await swipe.up();
      await tester.pumpAndSettle();
      expect(find.byType(ExpandedLyricsView), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('player-ambient-halo')),
        findsNothing,
        reason: 'el halo no se pinta detrás de las letras',
      );
      expect(
        find.byKey(const ValueKey<String>('player-controls')),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Volver a la carátula'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('artwork-7-squareRounded')),
        findsOneWidget,
        reason: 'cerrar letras devuelve la carátula en Android',
      );
      expect(
        find.byKey(const ValueKey<String>('player-ambient-halo')),
        findsOneWidget,
        reason: 'el halo reaparece al cerrar las letras',
      );
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'Windows Ambient Premium usa dos zonas adaptativas y fallback sin overflow',
    (WidgetTester tester) async {
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      tester.view.devicePixelRatio = 1.0;

      const List<({String name, Size size, bool expectTwoZone})> cases =
          <({String name, Size size, bool expectTwoZone})>[
            (
              name: 'estrés 800x500',
              size: Size(800, 500),
              expectTwoZone: false,
            ),
            (name: 'estrés 960x600', size: Size(960, 600), expectTwoZone: true),
            (
              name: 'escritorio 1280x800',
              size: Size(1280, 800),
              expectTwoZone: true,
            ),
            (
              name: 'panorámico 1600x900',
              size: Size(1600, 900),
              expectTwoZone: true,
            ),
            (
              name: 'full hd 1920x1080',
              size: Size(1920, 1080),
              expectTwoZone: true,
            ),
          ];

      for (final ({String name, Size size, bool expectTwoZone}) scenario
          in cases) {
        tester.view.physicalSize = scenario.size;
        await _pumpPlayer(tester, size: scenario.size, showProbe: false);

        final Finder twoZone = find.byKey(
          const ValueKey<String>('player-windows-two-zone'),
        );
        final Finder leftZone = find.byKey(
          const ValueKey<String>('player-windows-left-zone'),
        );
        final Finder rightZone = find.byKey(
          const ValueKey<String>('player-windows-right-zone'),
        );
        final Finder windowsHalo = find.byKey(
          const ValueKey<String>('player-windows-ambient-halo'),
        );
        final Finder androidHalo = find.byKey(
          const ValueKey<String>('player-ambient-halo'),
        );

        expect(
          androidHalo,
          findsNothing,
          reason: '${scenario.name}: sin halo Android',
        );
        expect(
          find.byTooltip('Anterior'),
          findsOneWidget,
          reason: scenario.name,
        );
        expect(
          find.byTooltip('Siguiente'),
          findsOneWidget,
          reason: scenario.name,
        );
        expect(
          find.byTooltip('Aleatorio'),
          findsOneWidget,
          reason: scenario.name,
        );
        expect(
          find.byTooltip('Repetir: desactivado'),
          findsOneWidget,
          reason: scenario.name,
        );
        expect(
          find.byTooltip('Cola (1)'),
          findsOneWidget,
          reason: scenario.name,
        );
        expect(
          find.byTooltip('Quitar de favoritos'),
          findsOneWidget,
          reason: scenario.name,
        );
        expect(find.text('Letras'), findsOneWidget, reason: scenario.name);
        expect(
          find.text('Canción de prueba'),
          findsOneWidget,
          reason: scenario.name,
        );

        if (scenario.expectTwoZone) {
          expect(twoZone, findsOneWidget, reason: scenario.name);
          expect(leftZone, findsOneWidget, reason: scenario.name);
          expect(rightZone, findsOneWidget, reason: scenario.name);
          expect(windowsHalo, findsOneWidget, reason: scenario.name);

          final Rect leftRect = tester.getRect(leftZone);
          final Rect rightRect = tester.getRect(rightZone);
          expect(
            leftRect.right,
            lessThanOrEqualTo(rightRect.left),
            reason: '${scenario.name}: zona izquierda antes que derecha',
          );
          expect(
            rightRect.width,
            lessThanOrEqualTo(560.5),
            reason: '${scenario.name}: la zona derecha no se estira sin límite',
          );
          expect(
            rightRect.right - leftRect.left,
            lessThanOrEqualTo(1180.5),
            reason: '${scenario.name}: el conjunto se centra dentro de 1180 dp',
          );

          final Finder artwork = find.byKey(
            const ValueKey<String>('artwork-7-squareRounded'),
          );
          expect(artwork, findsOneWidget, reason: scenario.name);
          final Size artSize = tester.getSize(artwork);
          expect(
            artSize.width,
            closeTo(artSize.height, 0.5),
            reason: '${scenario.name}: carátula cuadrada',
          );
          expect(
            artSize.width,
            lessThanOrEqualTo(leftRect.width + 0.5),
            reason: '${scenario.name}: la carátula cabe en su zona',
          );
          expect(
            artSize.height,
            lessThanOrEqualTo(scenario.size.height - 58),
            reason:
                '${scenario.name}: la carátula respeta la altura disponible',
          );
          expect(
            find.descendant(
              of: rightZone,
              matching: find.byKey(
                const ValueKey<String>('player-windows-album'),
              ),
            ),
            findsOneWidget,
            reason: '${scenario.name}: álbum secundario en zona derecha',
          );
          expect(
            find.descendant(
              of: rightZone,
              matching: find.byKey(const ValueKey<String>('player-controls')),
            ),
            findsOneWidget,
            reason: '${scenario.name}: controles dentro de zona derecha',
          );
        } else {
          expect(
            twoZone,
            findsNothing,
            reason: '${scenario.name}: fallback una columna',
          );
          expect(
            windowsHalo,
            findsNothing,
            reason: '${scenario.name}: sin halo dos zonas',
          );
          expect(
            find.byKey(const ValueKey<String>('player-composition-compact')),
            findsOneWidget,
            reason: scenario.name,
          );
        }

        expect(
          tester.takeException(),
          isNull,
          reason: '${scenario.name}: sin overflow',
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets('Windows cambia de breakpoint al redimensionar sin excepciones', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    tester.view.devicePixelRatio = 1.0;

    const List<({Size size, bool twoZone})> steps =
        <({Size size, bool twoZone})>[
          (size: Size(1920, 1080), twoZone: true),
          (size: Size(1280, 800), twoZone: true),
          (size: Size(960, 600), twoZone: true),
          (size: Size(800, 500), twoZone: false),
          (size: Size(1280, 440), twoZone: false),
          (size: Size(1280, 800), twoZone: true),
        ];

    // Primera composición: crea la instancia real de NowPlayingScreen sin
    // desmontar en los pasos siguientes; solo cambian las dimensiones de view.
    await tester.binding.setSurfaceSize(steps.first.size);
    tester.view.physicalSize = steps.first.size;
    await _pumpPlayer(tester, size: steps.first.size, expand: true);
    final State<dynamic> initialState = tester.state(
      find.byType(NowPlayingScreen),
    );

    for (final ({Size size, bool twoZone}) step in steps) {
      tester.view.physicalSize = step.size;
      await tester.binding.setSurfaceSize(step.size);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        find.byType(NowPlayingScreen),
        findsOneWidget,
        reason: 'la pantalla sigue montada en x',
      );
      expect(
        identical(tester.state(find.byType(NowPlayingScreen)), initialState),
        isTrue,
        reason: 'misma instancia State en x',
      );
      expect(
        find.byKey(const ValueKey<String>('player-windows-two-zone')),
        step.twoZone ? findsOneWidget : findsNothing,
        reason: 'size x',
      );
      expect(tester.takeException(), isNull, reason: 'x');
    }

    await tester.binding.setSurfaceSize(null);
    debugDefaultTargetPlatformOverride = null;
  });
  testWidgets(
    'Windows tolera título/artista largos, texto ampliado y letras en dos zonas',
    (WidgetTester tester) async {
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(960, 620);

      final Track longTrack = Track(
        id: 9,
        path: '/music/larga_desktop.flac',
        title: 'Un título extremadamente largo pensado para verificar el truncado en escritorio',
        artist:
            'Artista colaborativo con un nombre igualmente extenso en Windows',
        album: 'Álbum de larga duración para pruebas de escritorio',
        durationMs: 60000,
        format: 'FLAC',
        bitrate: 920000,
        sampleRate: 44100,
        isFavorite: true,
      );

      await _pumpPlayer(
        tester,
        size: const Size(960, 600),
        textScale: 1.5,
        snapshot: PlaybackSnapshot(
          currentTrack: longTrack,
          queue: <Track>[longTrack],
          index: 0,
          playing: false,
          position: const Duration(seconds: 12),
          duration: const Duration(seconds: 60),
        ),
      );
      expect(
        find.byKey(const ValueKey<String>('player-windows-two-zone')),
        findsOneWidget,
      );
      expect(find.text(longTrack.title), findsOneWidget);
      expect(find.text(longTrack.artist), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Abrir letras en escritorio: escenario izquierdo pasa a ExpandedLyricsView
      // y el halo se oculta mientras la zona derecha mantiene controles.
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.physicalSize = const Size(1280, 820);
      await _pumpPlayer(tester, size: const Size(1280, 800));
      expect(
        find.byKey(const ValueKey<String>('player-windows-ambient-halo')),
        findsOneWidget,
      );
      await tester.tap(find.text('Letras'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('player-windows-left-zone')),
          matching: find.byType(ExpandedLyricsView),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('player-windows-right-zone')),
          matching: find.byKey(const ValueKey<String>('player-controls')),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('player-windows-ambient-halo')),
        findsNothing,
      );
      await tester.tap(find.byTooltip('Volver a la carátula'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('player-windows-ambient-halo')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'Android en pantalla ancha y Studio con overrides mantienen su aislamiento',
    (WidgetTester tester) async {
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 820);

      // Android en 1280x800 NUNCA activa dos zonas de Windows ni su halo.
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await _pumpPlayer(tester, size: const Size(1280, 800));
      expect(
        find.byKey(const ValueKey<String>('player-composition-android')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('player-windows-two-zone')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('player-windows-ambient-halo')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('player-ambient-halo')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      // Windows con overrides de Studio: manda _StudioLayout, no dos zonas.
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final NowPlayingStudioResolver studioWithOverrides =
          NowPlayingStudioResolver(
            StudioComponentScopeConfig(
              layout: NowPlayingLayoutConfig.defaults.copyWith(
                spacingScale: 1.4,
              ),
            ),
          );
      expect(studioWithOverrides.hasLayoutOverrides, isTrue);
      await _pumpPlayer(
        tester,
        size: const Size(1280, 800),
        studio: studioWithOverrides,
      );
      expect(
        find.byKey(const ValueKey<String>('player-windows-two-zone')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('player-windows-ambient-halo')),
        findsNothing,
      );
      expect(
        find.byKey(
          const ValueKey<String>('studio-layout-group-layout.artwork'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  NowPlayingStudioResolver studioAlignmentFor(String value) {
    const StudioComponentEditorService editor = StudioComponentEditorService();
    StudioComponentScopeConfig scope = const StudioComponentScopeConfig();
    for (final String id in <String>[
      NowPlayingComponentId.title,
      NowPlayingComponentId.artist,
      NowPlayingComponentId.metadata,
    ]) {
      scope = editor.updateScopeProperty(
        scope: scope,
        componentId: id,
        propertyKey: 'alignment',
        value: value,
      );
    }
    return NowPlayingStudioResolver(scope);
  }

  NowPlayingStudioResolver studioRestoredAlignment() {
    const StudioComponentEditorService editor = StudioComponentEditorService();
    StudioComponentScopeConfig scope = const StudioComponentScopeConfig();
    for (final String id in <String>[
      NowPlayingComponentId.title,
      NowPlayingComponentId.artist,
      NowPlayingComponentId.metadata,
    ]) {
      scope = editor.updateScopeProperty(
        scope: scope,
        componentId: id,
        propertyKey: 'alignment',
        value: 'right',
      );
    }
    for (final String id in <String>[
      NowPlayingComponentId.title,
      NowPlayingComponentId.artist,
      NowPlayingComponentId.metadata,
    ]) {
      scope = editor.restoreScopeProperty(
        scope: scope,
        componentId: id,
        propertyKey: 'alignment',
      );
    }
    return NowPlayingStudioResolver(scope);
  }

  testWidgets(
    'Windows dos zonas da prioridad a alineacion explicita de Studio',
    (WidgetTester tester) async {
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 800);

      const StudioComponentEditorService editor =
          StudioComponentEditorService();
      final List<
        ({
          String name,
          NowPlayingStudioResolver studio,
          TextAlign align,
          CrossAxisAlignment cross,
        })
      >
      cases =
          <
            ({
              String name,
              NowPlayingStudioResolver studio,
              TextAlign align,
              CrossAxisAlignment cross,
            })
          >[
            (
              name: 'default sin personalizar',
              studio: NowPlayingStudioResolver.defaults,
              align: TextAlign.left,
              cross: CrossAxisAlignment.start,
            ),
            (
              name: 'default tras normalizedScope',
              studio: NowPlayingStudioResolver(
                editor.normalizedScope(const StudioComponentScopeConfig()),
              ),
              align: TextAlign.left,
              cross: CrossAxisAlignment.start,
            ),
            (
              name: 'izquierda explicita',
              studio: studioAlignmentFor('left'),
              align: TextAlign.left,
              cross: CrossAxisAlignment.start,
            ),
            (
              name: 'centro explicito',
              studio: studioAlignmentFor('center'),
              align: TextAlign.center,
              cross: CrossAxisAlignment.center,
            ),
            (
              name: 'derecha explicita',
              studio: studioAlignmentFor('right'),
              align: TextAlign.right,
              cross: CrossAxisAlignment.end,
            ),
            (
              name: 'restaurar alineacion',
              studio: studioRestoredAlignment(),
              align: TextAlign.left,
              cross: CrossAxisAlignment.start,
            ),
          ];

      for (final scenario in cases) {
        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpPlayer(
          tester,
          size: const Size(1280, 800),
          studio: scenario.studio,
          showProbe: false,
        );
        expect(
          tester.widget<Text>(find.text(_track.title)).textAlign,
          scenario.align,
          reason: scenario.name,
        );
        expect(
          tester.widget<Text>(find.text(_track.artist)).textAlign,
          scenario.align,
          reason: scenario.name,
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey<String>('player-windows-album')),
              )
              .textAlign,
          scenario.align,
          reason: scenario.name,
        );
        expect(
          tester
              .widgetList<Column>(
                find.ancestor(
                  of: find.text(_track.title),
                  matching: find.byType(Column),
                ),
              )
              .first
              .crossAxisAlignment,
          scenario.cross,
          reason: scenario.name,
        );
        expect(tester.takeException(), isNull, reason: scenario.name);
      }
      debugDefaultTargetPlatformOverride = null;
    },
  );
  Finder windowsSideGlow() => find.byWidgetPredicate((Widget widget) {
    if (widget is! DecoratedBox) return false;
    final BoxDecoration? dec = widget.decoration as BoxDecoration?;
    return dec?.gradient is RadialGradient &&
        (dec!.gradient! as RadialGradient).center ==
            const Alignment(-0.52, -0.04);
  });

  testWidgets('Windows iluminacion lateral depende de composicion activa', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1.0;

    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    tester.view.physicalSize = const Size(1280, 800);
    await _pumpPlayer(tester, size: const Size(1280, 800), showProbe: false);
    expect(windowsSideGlow(), findsOneWidget, reason: 'dos zonas');

    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.physicalSize = const Size(800, 500);
    await _pumpPlayer(tester, size: const Size(800, 500), showProbe: false);
    expect(windowsSideGlow(), findsNothing, reason: 'Windows compacto');

    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.physicalSize = const Size(1280, 440);
    await _pumpPlayer(tester, size: const Size(1280, 440), showProbe: false);
    expect(windowsSideGlow(), findsNothing, reason: 'Windows vertical');

    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    tester.view.physicalSize = const Size(1280, 800);
    await _pumpPlayer(tester, size: const Size(1280, 800), showProbe: false);
    expect(windowsSideGlow(), findsNothing, reason: 'Android 04C-R intacto');
    expect(
      find.byKey(const ValueKey<String>('player-ambient-halo')),
      findsOneWidget,
      reason: 'halo Android intacto',
    );
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('960x600 mantiene accesibles controles esenciales y letras', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(960, 600);

    for (final double scale in <double>[1.0, 1.5]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpPlayer(
        tester,
        size: const Size(960, 600),
        textScale: scale,
        showProbe: false,
      );
      expect(
        find.byKey(const ValueKey<String>('player-windows-two-zone')),
        findsOneWidget,
        reason: 'textScale $scale',
      );
      for (final Finder essential in <Finder>[
        find.text(_track.title),
        find.text(_track.artist),
        find.text('00:12'),
        find.text('01:00'),
        find.byTooltip('Anterior'),
        find.byIcon(Icons.play_arrow_rounded),
        find.byTooltip('Siguiente'),
        find.text('Letras'),
        find.byKey(const ValueKey<String>('player-bottom-row')),
      ]) {
        expect(essential, findsOneWidget, reason: 'textScale $scale');
      }
      final Rect rightRect = tester.getRect(
        find.byKey(const ValueKey<String>('player-windows-right-zone')),
      );
      expect(
        rightRect.bottom,
        lessThanOrEqualTo(600.5),
        reason: 'zona derecha dentro de la ventana a textScale $scale',
      );
      final Rect transportRect = tester.getRect(
        find.byKey(const ValueKey<String>('player-transport')),
      );
      final Rect bottomRowRect = tester.getRect(
        find.byKey(const ValueKey<String>('player-bottom-row')),
      );
      expect(
        transportRect.bottom,
        lessThanOrEqualTo(600.5),
        reason:
            'transporte visible sin scroll a textScale $scale: ${transportRect.bottom}',
      );
      expect(
        bottomRowRect.bottom,
        lessThanOrEqualTo(600.5),
        reason:
            'fila inferior visible sin scroll a textScale $scale: ${bottomRowRect.bottom}',
      );
      await tester.ensureVisible(find.byTooltip('Siguiente'));
      await tester.pumpAndSettle();
      expect(
        tester.takeException(),
        isNull,
        reason: 'scroll a textScale $scale',
      );
    }
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('topBar se alinea al bloque de dos zonas en 1280x800', (
    WidgetTester tester,
  ) async {
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1280, 800);
    await _pumpPlayer(tester, size: const Size(1280, 800), showProbe: false);
    final Rect topBarRect = tester.getRect(
      find.byKey(const ValueKey<String>('player-top-bar')),
    );
    final Rect leftRect = tester.getRect(
      find.byKey(const ValueKey<String>('player-windows-left-zone')),
    );
    final Rect rightRect = tester.getRect(
      find.byKey(const ValueKey<String>('player-windows-right-zone')),
    );
    expect(
      topBarRect.left,
      closeTo(leftRect.left, 8.0),
      reason:
          'borde izquierdo topBar=${topBarRect.left}, zona=${leftRect.left}',
    );
    expect(
      topBarRect.right,
      closeTo(rightRect.right, 8.0),
      reason:
          'borde derecho topBar=${topBarRect.right}, zona=${rightRect.right}',
    );
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  NowPlayingStudioResolver studioArtworkScaleFor(double scale) {
    const StudioComponentEditorService editor = StudioComponentEditorService();
    StudioComponentScopeConfig scope = const StudioComponentScopeConfig();
    scope = editor.updateScopeProperty(
      scope: scope,
      componentId: NowPlayingComponentId.artwork,
      propertyKey: 'scale',
      value: scale,
    );
    return NowPlayingStudioResolver(scope);
  }

  const ValueKey<String> kArtworkKey7 = ValueKey<String>(
    'artwork-7-squareRounded',
  );

  Finder artworkImageBoxFinder(Finder art) => find
      .descendant(
        of: art,
        matching: find.byWidgetPredicate(
          (Widget w) => w.runtimeType.toString() == '_ArtworkImage',
          description: 'caja de imagen de carátula',
        ),
      )
      .first;

  void expectNoRightZoneInvasion(
    WidgetTester tester, {
    required Finder art,
    required String reason,
  }) {
    final Rect leftRect = tester.getRect(
      find.byKey(const ValueKey<String>('player-windows-left-zone')),
    );
    final Rect rightRect = tester.getRect(
      find.byKey(const ValueKey<String>('player-windows-right-zone')),
    );
    final Rect artRect = tester.getRect(art);
    expect(
      artRect.left,
      greaterThanOrEqualTo(leftRect.left - 0.5),
      reason: 'borde izquierdo carátula dentro de zona izquierda: $reason',
    );
    expect(
      artRect.right,
      lessThanOrEqualTo(leftRect.right + 0.5),
      reason: 'borde derecho carátula dentro de zona izquierda: $reason',
    );
    expect(
      artRect.top,
      greaterThanOrEqualTo(leftRect.top - 0.5),
      reason: 'borde superior carátula dentro de zona izquierda: $reason',
    );
    expect(
      artRect.bottom,
      lessThanOrEqualTo(leftRect.bottom + 0.5),
      reason: 'borde inferior carátula dentro de zona izquierda: $reason',
    );
    expect(
      leftRect.right,
      lessThanOrEqualTo(rightRect.left + 0.5),
      reason: 'zona izquierda no invade zona derecha: $reason',
    );
    expect(
      artRect.right,
      lessThanOrEqualTo(rightRect.left + 0.5),
      reason: 'carátula no invade zona derecha: $reason',
    );
    expect(
      rightRect.right - leftRect.left,
      lessThanOrEqualTo(1180.5),
      reason: 'bloque total respeta maxContentWidth=1180: $reason',
    );
  }

  testWidgets(
    'Windows dos zonas aplica artwork.scale (min/default/max) sin desbordes',
    (WidgetTester tester) async {
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.binding.setSurfaceSize(null);
      });
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      tester.view.devicePixelRatio = 1.0;

      // Límites y valores admitidos provienen del catálogo real (no literales).
      final prop = NowPlayingComponentCatalog.byId(
        NowPlayingComponentId.artwork,
      )?.property('scale');
      expect(prop, isNotNull);
      final double minScale = prop!.min!.toDouble();
      final double defaultScale = (prop.defaultValue as num).toDouble();
      final double maxScale = prop.max!.toDouble();
      expect(
        <double>[minScale, defaultScale, maxScale],
        <double>[0.7, 1.0, 1.2],
      );

      const StudioComponentEditorService editor =
          StudioComponentEditorService();
      for (final double scale in <double>[minScale, defaultScale, maxScale]) {
        expect(
          editor.isValidValue(NowPlayingComponentId.artwork, 'scale', scale),
          isTrue,
          reason: '$scale admitido por catálogo',
        );
        final NowPlayingStudioResolver studio = studioArtworkScaleFor(scale);
        expect(studio.artworkScale, scale);
        expect(
          studio.hasExplicitProperty(NowPlayingComponentId.artwork, 'scale'),
          isTrue,
        );
        // artwork.scale es propiedad visual: no activa _StudioLayout.
        expect(studio.hasLayoutOverrides, isFalse);

        StudioComponentScopeConfig restoredScope =
            const StudioComponentScopeConfig();
        restoredScope = editor.updateScopeProperty(
          scope: restoredScope,
          componentId: NowPlayingComponentId.artwork,
          propertyKey: 'scale',
          value: scale,
        );
        restoredScope = editor.restoreScopeProperty(
          scope: restoredScope,
          componentId: NowPlayingComponentId.artwork,
          propertyKey: 'scale',
        );
        final NowPlayingStudioResolver restored = NowPlayingStudioResolver(
          restoredScope,
        );
        expect(restored.artworkScale, defaultScale);
        expect(
          restored.hasExplicitProperty(NowPlayingComponentId.artwork, 'scale'),
          isFalse,
        );
      }

      // Viewports dos zonas: compactos (960x600, 900x500, 1200x620) y full
      // (1280x800, 1920x1080), incluyendo bases limitadas por ancho y por alto.
      const List<Size> viewports = <Size>[
        Size(960, 600),
        Size(900, 500),
        Size(1200, 620),
        Size(1280, 800),
        Size(1920, 1080),
      ];
      const List<double> scales = <double>[0.7, 1.0, 1.2];

      for (final Size size in viewports) {
        // Tamaño base efectivo con perfil sin override (studio nulo: ruta
        // normal de la app, escala por defecto del catálogo). Se desmonta
        // antes de cada _pumpPlayer para no cambiar el número de overrides
        // de ProviderScope sobre el mismo árbol montado.

        await tester.pumpWidget(const SizedBox.shrink());
        tester.view.physicalSize = size;
        await tester.binding.setSurfaceSize(size);
        await _pumpPlayer(tester, size: size, showProbe: false);
        final Finder baseArt = find.byKey(kArtworkKey7);
        expect(baseArt, findsOneWidget, reason: 'carátula default en $size');
        final double base = tester.getSize(baseArt).width;
        expect(
          tester.getSize(baseArt).height,
          closeTo(base, 0.5),
          reason: 'carátula default cuadrada en $size',
        );
        expect(base, lessThanOrEqualTo(430.0), reason: 'base <= 430 en $size');

        for (final double scale in scales) {
          await tester.pumpWidget(const SizedBox.shrink());
          tester.view.physicalSize = size;
          await tester.binding.setSurfaceSize(size);
          await _pumpPlayer(
            tester,
            size: size,
            showProbe: false,
            studio: studioArtworkScaleFor(scale),
          );

          final String tag = '$size escala $scale';
          expect(
            find.byKey(const ValueKey<String>('player-windows-two-zone')),
            findsOneWidget,
            reason: 'sigue en dos zonas con artwork.scale: $tag',
          );
          final Finder art = find.byKey(kArtworkKey7);
          expect(art, findsOneWidget, reason: 'carátula visible: $tag');
          expect(
            find.byKey(const ValueKey<String>('player-windows-ambient-halo')),
            findsOneWidget,
            reason: 'halo Windows presente: $tag',
          );
          expect(
            find.byKey(const ValueKey<String>('player-ambient-halo')),
            findsNothing,
            reason: 'sin halo Android en Windows: $tag',
          );

          final double leftWidth = tester
              .getRect(
                find.byKey(const ValueKey<String>('player-windows-left-zone')),
              )
              .width;
          final double maxAllowed = leftWidth < 430.0 ? leftWidth : 430.0;
          final double expected = (base * scale)
              .clamp(120.0, maxAllowed)
              .toDouble();
          final Size stageSize = tester.getSize(art);
          expect(
            stageSize.width,
            closeTo(expected, 1.0),
            reason: 'escala aplicada al ancho: $tag',
          );
          expect(
            stageSize.height,
            closeTo(expected, 1.0),
            reason: 'escala aplicada al alto: $tag',
          );
          expect(
            stageSize.width,
            closeTo(stageSize.height, 0.5),
            reason: 'carátula mantiene proporción cuadrada: $tag',
          );

          // Caja interior de _SquareArtwork descuenta padding de 5 dp por lado
          // (polarisVioletGlass usa barra lineal, sin anillo circular).
          final Size imageSize = tester.getSize(artworkImageBoxFinder(art));
          expect(
            imageSize.width,
            closeTo(expected - 10.0, 1.0),
            reason: 'imagen escala con carátula: $tag',
          );
          expect(
            imageSize.width,
            closeTo(imageSize.height, 0.5),
            reason: 'caja de imagen cuadrada: $tag',
          );

          if (scale == minScale) {
            expect(
              stageSize.width,
              lessThan(base - 1.0),
              reason: 'escala mínima reduce carátula respecto a base: $tag',
            );
          }
          if (scale == defaultScale) {
            expect(
              stageSize.width,
              closeTo(base, 0.5),
              reason: 'escala default coincide con perfil sin override: $tag',
            );
          }

          expectNoRightZoneInvasion(tester, art: art, reason: tag);
          expect(find.byTooltip('Anterior'), findsOneWidget);
          expect(find.byTooltip('Siguiente'), findsOneWidget);
          expect(tester.takeException(), isNull, reason: 'sin overflow: $tag');
        }
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.binding.setSurfaceSize(null);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'Windows dos zonas conserva artwork.scale al redimensionar en caliente',
    (WidgetTester tester) async {
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.binding.setSurfaceSize(null);
      });
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      tester.view.devicePixelRatio = 1.0;

      // 0.8 está dentro de [0.7, 1.2] y no coincide con los extremos.
      const double scale = 0.8;
      const Size initial = Size(1200, 620);
      await tester.binding.setSurfaceSize(initial);
      tester.view.physicalSize = initial;
      await _pumpPlayer(
        tester,
        size: initial,
        expand: true,
        studio: studioArtworkScaleFor(scale),
      );
      expect(
        find.byKey(const ValueKey<String>('player-windows-two-zone')),
        findsOneWidget,
      );
      final State<dynamic> screenState = tester.state(
        find.byType(NowPlayingScreen),
      );
      final State<dynamic> gestureState0 = tester.state(
        find.byType(ArtworkGestures),
      );

      // Bases medidas de _WindowsDesktopMetrics: 1200x620 y 1100x600 y 960x600
      // tienen altura < 640 (misma composición .compact dentro de dos zonas).
      const List<({Size size, double base})> compactSteps =
          <({Size size, double base})>[
            (size: Size(1200, 620), base: 409.344),
            (size: Size(1100, 600), base: 394.68),
            (size: Size(960, 600), base: 340.824064),
          ];
      for (final ({Size size, double base}) step in compactSteps) {
        tester.view.physicalSize = step.size;
        await tester.binding.setSurfaceSize(step.size);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final String tag = 'compacto ${step.size}';
        expect(
          identical(tester.state(find.byType(NowPlayingScreen)), screenState),
          isTrue,
          reason: 'misma instancia State en $tag',
        );
        expect(
          identical(tester.state(find.byType(ArtworkGestures)), gestureState0),
          isTrue,
          reason:
              'State de carátula preservado sin cambio de composición: $tag',
        );
        final Finder art = find.byKey(kArtworkKey7);
        expect(art, findsOneWidget, reason: 'identidad de carátula en $tag');
        final Size sz = tester.getSize(art);
        expect(
          sz.width,
          closeTo(step.base * scale, 0.5),
          reason: 'artwork.scale 0.8 aplicado tras resize en $tag',
        );
        expect(
          sz.height,
          closeTo(step.base * scale, 0.5),
          reason: 'altura escala igual que ancho en $tag',
        );
        expect(
          sz.width,
          closeTo(sz.height, 0.5),
          reason: 'proporción cuadrada en $tag',
        );
        expectNoRightZoneInvasion(tester, art: art, reason: tag);
        expect(find.text('00:12'), findsOneWidget);
        expect(find.text('01:00'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'sin overflow en $tag');
      }

      // Cruzar umbral de composición (altura >= 640 -> .windows) mantiene dos
      // zonas, State de pantalla, clave de carátula y artwork.scale; el State
      // interno de ArtworkGestures se recrea por la clave existente
      // player-composition-<name> y vuelve a conservarse dentro de la nueva
      // composición.
      final List<({Size size, double base})> fullSteps =
          <({Size size, double base})>[
            (size: Size(1280, 800), base: 430.0),
            (size: Size(1920, 1080), base: 430.0),
          ];
      State<dynamic>? fullGestureState;
      for (final ({Size size, double base}) step in fullSteps) {
        tester.view.physicalSize = step.size;
        await tester.binding.setSurfaceSize(step.size);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final String tag = 'full ${step.size}';
        expect(
          identical(tester.state(find.byType(NowPlayingScreen)), screenState),
          isTrue,
          reason: 'misma State de pantalla cruzando umbral: $tag',
        );
        final Finder art = find.byKey(kArtworkKey7);
        expect(art, findsOneWidget, reason: 'misma clave de carátula en $tag');
        final State<dynamic> gs = tester.state(find.byType(ArtworkGestures));
        if (fullGestureState == null) {
          expect(identical(gs, gestureState0), isFalse);
          fullGestureState = gs;
        } else {
          expect(identical(gs, fullGestureState), isTrue);
        }
        final Size sz = tester.getSize(art);
        expect(
          sz.width,
          closeTo(step.base * scale, 0.5),
          reason: 'artwork.scale sigue aplicado tras cruzar umbral: $tag',
        );
        expect(
          sz.width,
          closeTo(sz.height, 0.5),
          reason: 'carátula cuadrada en $tag',
        );
        expectNoRightZoneInvasion(tester, art: art, reason: tag);
        expect(find.text('00:12'), findsOneWidget);
        expect(find.text('01:00'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'sin overflow en $tag');
      }

      // Salida temporal a composición no dos-zonas y regreso a dos zonas.
      tester.view.physicalSize = const Size(800, 500);
      await tester.binding.setSurfaceSize(const Size(800, 500));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.byKey(const ValueKey<String>('player-windows-two-zone')),
        findsNothing,
      );
      final Finder compactArt = find.byKey(kArtworkKey7);
      expect(compactArt, findsOneWidget);
      final Size compactSz = tester.getSize(compactArt);
      expect(compactSz.width, closeTo(144.0, 1.0)); // 180 (base compacta) * 0.8
      expect(compactSz.height, closeTo(144.0, 1.0));
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(1280, 800);
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.byKey(const ValueKey<String>('player-windows-two-zone')),
        findsOneWidget,
      );
      expect(
        tester.getSize(find.byKey(kArtworkKey7)).width,
        closeTo(430.0 * scale, 0.5),
        reason: 'artwork.scale 0.8 se conserva al volver a dos zonas',
      );
      expect(
        identical(tester.state(find.byType(NowPlayingScreen)), screenState),
        isTrue,
      );
      expect(find.text('00:12'), findsOneWidget);
      expect(find.text('01:00'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.binding.setSurfaceSize(null);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'Windows dos zonas conserva letras, progreso y scroll al redimensionar',
    (WidgetTester tester) async {
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.binding.setSurfaceSize(null);
      });
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      tester.view.devicePixelRatio = 1.0;

      // LRC sincronizado de 40 líneas para que exista scroll real (> 0 px).
      final List<LyricLine> lines = <LyricLine>[
        for (int i = 0; i < 40; i++)
          LyricLine(
            time: Duration(seconds: i * 2),
            text: 'Línea de letra número $i',
          ),
      ];
      const Size initial = Size(1280, 800);
      await tester.binding.setSurfaceSize(initial);
      tester.view.physicalSize = initial;
      await _pumpPlayer(
        tester,
        size: initial,
        expand: true,
        studio: studioArtworkScaleFor(0.85),
        lyricLines: lines,
      );
      final State<dynamic> screenState = tester.state(
        find.byType(NowPlayingScreen),
      );

      await tester.tap(find.text('Letras'));
      await tester.pumpAndSettle();

      final Finder leftZone = find.byKey(
        const ValueKey<String>('player-windows-left-zone'),
      );
      final Finder rightZone = find.byKey(
        const ValueKey<String>('player-windows-right-zone'),
      );
      expect(
        find.descendant(
          of: leftZone,
          matching: find.byType(ExpandedLyricsView),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: rightZone,
          matching: find.byKey(const ValueKey<String>('player-controls')),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('artwork-lyrics-7')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('player-windows-ambient-halo')),
        findsNothing,
      );

      Finder lyricsScrollable() => find
          .descendant(
            of: find.byType(LyricsPanel),
            matching: find.byType(Scrollable),
          )
          .first;
      final ScrollPosition initialPos = tester
          .state<ScrollableState>(lyricsScrollable())
          .position;
      expect(initialPos.maxScrollExtent, greaterThan(150));
      initialPos.jumpTo(150);
      await tester.pump();
      expect(initialPos.pixels, closeTo(150.0, 0.01));

      final State<dynamic> lyricsViewState0 = tester.state(
        find.byType(ExpandedLyricsView),
      );
      final State<dynamic> lyricsPanelState0 = tester.state(
        find.byType(LyricsPanel),
      );

      // 1) Resize en caliente dentro de la misma composición (.windows):
      //    conserva State de pantalla, letras, panel, instancia de
      //    ScrollPosition y offset de scroll distinto de cero.
      for (final Size size in <Size>[
        const Size(1920, 1080),
        const Size(1600, 900),
        const Size(1280, 800),
      ]) {
        tester.view.physicalSize = size;
        await tester.binding.setSurfaceSize(size);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        final String tag = 'misma composición $size';
        expect(
          identical(tester.state(find.byType(NowPlayingScreen)), screenState),
          isTrue,
          reason: tag,
        );
        expect(
          identical(
            tester.state(find.byType(ExpandedLyricsView)),
            lyricsViewState0,
          ),
          isTrue,
          reason: 'State de ExpandedLyricsView conservado: $tag',
        );
        expect(
          identical(tester.state(find.byType(LyricsPanel)), lyricsPanelState0),
          isTrue,
          reason: 'State de LyricsPanel conservado: $tag',
        );
        final ScrollPosition pos = tester
            .state<ScrollableState>(lyricsScrollable())
            .position;
        expect(
          identical(pos, initialPos),
          isTrue,
          reason: 'misma ScrollPosition en $tag',
        );
        expect(
          pos.pixels,
          closeTo(150.0, 0.5),
          reason: 'offset de scroll conservado en $tag',
        );
        expect(
          find.byKey(const ValueKey<String>('artwork-lyrics-7')),
          findsOneWidget,
          reason: 'letras siguen abiertas: $tag',
        );
        expect(find.text('00:12'), findsOneWidget, reason: tag);
        expect(find.text('01:00'), findsOneWidget, reason: tag);
        expect(find.byTooltip('Anterior'), findsOneWidget);
        expect(find.byTooltip('Siguiente'), findsOneWidget);
        expect(
          tester.getRect(leftZone).right,
          lessThanOrEqualTo(tester.getRect(rightZone).left + 0.5),
          reason: 'zonas no se solapan: $tag',
        );
        expect(tester.takeException(), isNull, reason: tag);
      }

      // 2) Cruzar umbral de composición (altura < 640 -> .compact) cambia la
      //    clave existente player-composition-<name> y recrea los State
      //    internos de la composición (limitación documentada), pero el flag
      //    de letras abierto, la clave artwork-lyrics-7 y el progreso se
      //    conservan. Al recrearse LyricsPanel, su comportamiento normal de
      //    apertura recentra la línea activa (_lastActive inicia en null y
      //    ejecuta Scrollable.ensureVisible de 420 ms), por lo que tras la
      //    animación la línea activa a los 12 s queda visible en pantalla.
      final int? activeIndex = LrcDocument(
        synced: true,
        lines: lines,
      ).activeIndexAt(const Duration(seconds: 12));
      expect(activeIndex, isNotNull);
      final String activeText = lines[activeIndex!].text;

      for (final Size size in <Size>[
        const Size(1200, 620),
        const Size(960, 600),
        const Size(1280, 800),
      ]) {
        tester.view.physicalSize = size;
        await tester.binding.setSurfaceSize(size);
        await tester.pump();
        // Completa la animación de 420 ms de ensureVisible si hubo remontaje.
        await tester.pump(const Duration(milliseconds: 500));

        final String tag = 'cruce de composición $size';
        expect(
          identical(tester.state(find.byType(NowPlayingScreen)), screenState),
          isTrue,
          reason: 'State de pantalla conservado: $tag',
        );
        expect(
          find.byKey(const ValueKey<String>('artwork-lyrics-7')),
          findsOneWidget,
          reason: 'letras siguen abiertas: $tag',
        );
        expect(
          find.descendant(
            of: leftZone,
            matching: find.byType(ExpandedLyricsView),
          ),
          findsOneWidget,
          reason: 'letras siguen en zona izquierda: $tag',
        );
        final Finder panelFinder = find.byType(LyricsPanel);
        final Rect panelRect = tester.getRect(panelFinder);
        final Finder activeLine = find.descendant(
          of: panelFinder,
          matching: find.text(activeText),
        );
        expect(
          activeLine,
          findsWidgets,
          reason: 'línea activa ($activeIndex) montada: $tag',
        );
        final bool activeVisible = activeLine.evaluate().any((Element e) {
          final RenderObject? ro = e.renderObject;
          if (ro is! RenderBox || !ro.attached || !ro.hasSize) return false;
          final Rect r = ro.localToGlobal(Offset.zero) & ro.size;
          return r.overlaps(panelRect);
        });
        expect(
          activeVisible,
          isTrue,
          reason: 'línea activa visible tras cruce de composición: $tag',
        );
        final ScrollPosition pos = tester
            .state<ScrollableState>(lyricsScrollable())
            .position;
        expect(pos.pixels, greaterThanOrEqualTo(0.0), reason: tag);
        expect(pos.pixels, lessThanOrEqualTo(pos.maxScrollExtent), reason: tag);
        expect(find.text('00:12'), findsOneWidget, reason: tag);
        expect(find.text('01:00'), findsOneWidget, reason: tag);
        expect(
          tester.getRect(leftZone).right,
          lessThanOrEqualTo(tester.getRect(rightZone).left + 0.5),
          reason: 'zonas no se solapan: $tag',
        );
        expect(tester.takeException(), isNull, reason: tag);
      }

      // 3) Cerrar letras devuelve carátula del mismo track (clave estable) con
      //    artwork.scale intacto; redimensionar después conserva su State.
      await tester.tap(find.byTooltip('Volver a la carátula'));
      await tester.pumpAndSettle();
      expect(find.byType(ExpandedLyricsView), findsNothing);
      final Finder art = find.byKey(kArtworkKey7);
      expect(art, findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('player-windows-ambient-halo')),
        findsOneWidget,
      );
      expect(tester.getSize(art).width, closeTo(430.0 * 0.85, 0.5));
      expect(tester.getSize(art).height, closeTo(430.0 * 0.85, 0.5));
      expectNoRightZoneInvasion(tester, art: art, reason: 'tras cerrar letras');

      final State<dynamic> gestureAfterClose = tester.state(
        find.byType(ArtworkGestures),
      );
      tester.view.physicalSize = const Size(1920, 1080);
      await tester.binding.setSurfaceSize(const Size(1920, 1080));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        identical(
          tester.state(find.byType(ArtworkGestures)),
          gestureAfterClose,
        ),
        isTrue,
        reason: 'State de carátula conservado tras resize con letras cerradas',
      );
      expect(
        tester.getSize(art).width,
        closeTo(430.0 * 0.85, 0.5),
        reason: 'artwork.scale 0.85 conservado tras letras y resize',
      );
      expect(find.text('00:12'), findsOneWidget);
      expect(find.text('01:00'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.binding.setSurfaceSize(null);
      debugDefaultTargetPlatformOverride = null;
    },
  );
}
