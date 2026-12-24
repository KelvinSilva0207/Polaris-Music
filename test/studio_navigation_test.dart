import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:polaris_music/app/app_navigation.dart';
import 'package:polaris_music/core/database/app_database.dart';
import 'package:polaris_music/core/di/service_locator.dart';
import 'package:polaris_music/core/providers/app_providers.dart';
import 'package:polaris_music/core/services/audio_engine_service.dart';
import 'package:polaris_music/core/services/playback_session_service.dart';
import 'package:polaris_music/core/services/settings_service.dart';
import 'package:polaris_music/core/services/window_service.dart';
import 'package:polaris_music/core/studio/studio_personalization.dart';
import 'package:polaris_music/core/studio/studio_personalization_service.dart';
import 'package:polaris_music/core/studio/studio_platform.dart';
import 'package:polaris_music/core/theme/app_theme.dart';
import 'package:polaris_music/core/theme/app_theme_config.dart';
import 'package:polaris_music/features/equalizer/domain/equalizer_controller.dart';
import 'package:polaris_music/features/equalizer/presentation/equalizer_providers.dart';
import 'package:polaris_music/features/player/domain/player_controller.dart';
import 'package:polaris_music/features/player/presentation/player_providers.dart';
import 'package:polaris_music/features/settings/presentation/settings_screen.dart';
import 'package:polaris_music/features/studio/presentation/studio_screen.dart';

import 'support/fake_settings_service.dart';

class _SilentPlatformPlayer extends PlatformPlayer {
  _SilentPlatformPlayer() : super(configuration: const PlayerConfiguration());
}

class _StubAudioEngine extends AudioEngineService {
  _StubAudioEngine()
    : super(player: Player(platformPlayer: _SilentPlatformPlayer()));
}

class _StubEqualizerController extends EqualizerController {
  _StubEqualizerController(
    AppDatabase db,
    FakeSettingsService settings,
    AudioEngineService engine,
  ) : super(db.eqDao, settings, engine);
}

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

void main() {
  setUp(() async {
    await sl.reset();
  });

  tearDown(() async {
    await sl.reset();
  });

  Widget buildApp({
    required FakeSettingsService settings,
    required StudioPersonalizationService studio,
    required ValueChanged<AppSection> onNavigate,
    StudioPlatform platform = StudioPlatform.windows,
  }) {
    sl.registerSingleton<SettingsService>(settings);
    final AudioEngineService engine = _StubAudioEngine();
    sl.registerSingleton<AudioEngineService>(engine);
    sl.registerSingleton<WindowService>(WindowService());
    final AppDatabase db = AppDatabase.forTesting(_InertExecutor());
    final PlayerController player = PlayerController(
      engine: engine,
      settings: settings,
      session: PlaybackSessionService(settings),
    );
    return ProviderScope(
      overrides: <Override>[
        audioEngineProvider.overrideWithValue(engine),
        playerControllerProvider.overrideWith((Ref ref) => player),
        equalizerControllerProvider.overrideWith(
          (Ref ref) => _StubEqualizerController(db, settings, engine),
        ),
        settingsServiceProvider.overrideWithValue(settings),
        studioPersonalizationServiceProvider.overrideWithValue(studio),
        studioCurrentPlatformProvider.overrideWithValue(platform),
        studioPersonalizationProvider.overrideWithValue(
          StudioPersonalization.defaults(),
        ),
        settingsValuesProvider.overrideWith(
          (Ref ref) => const Stream<Map<String, String>>.empty(),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.fromConfig(AppThemeConfig.defaults),
        home: Scaffold(body: SettingsScreen(onNavigate: onNavigate)),
      ),
    );
  }

  testWidgets('Ajustes muestra Polaris Studio, navega y permite regresar', (
    WidgetTester tester,
  ) async {
    final FakeSettingsService settings = FakeSettingsService();
    final StudioPersonalizationService studio = StudioPersonalizationService(
      settings,
    );
    await studio.load();
    final List<AppSection> navigated = <AppSection>[];

    await tester.pumpWidget(
      buildApp(settings: settings, studio: studio, onNavigate: navigated.add),
    );
    await tester.pumpAndSettle();

    final Finder entry = find.byKey(
      const ValueKey<String>('settings-polaris-studio'),
    );
    expect(entry, findsOneWidget);
    expect(find.text('Polaris Studio'), findsOneWidget);
    expect(
      find.text('Personaliza la apariencia y distribución del reproductor'),
      findsOneWidget,
    );

    await tester.tap(entry);
    await tester.pumpAndSettle();

    expect(find.byType(StudioScreen), findsOneWidget);
    expect(find.text('Now Playing Studio'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(StudioScreen), findsNothing);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(navigated, isEmpty);
  });

  testWidgets('otras acciones de navegación en Ajustes no se alteran', (
    WidgetTester tester,
  ) async {
    final FakeSettingsService settings = FakeSettingsService();
    final StudioPersonalizationService studio = StudioPersonalizationService(
      settings,
    );
    await studio.load();

    final List<AppSection> navigated = <AppSection>[];
    await tester.pumpWidget(
      buildApp(settings: settings, studio: studio, onNavigate: navigated.add),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Biblioteca').first);
    await tester.pumpAndSettle();

    // Ajustes delega la navegación en onNavigate; no muta el proveedor global
    // por su cuenta (eso lo hace NavigationOverflowMenu desde la mini barra).
    expect(navigated, <AppSection>[AppSection.library]);
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsScreen)),
    );
    expect(container.read(appSectionProvider), AppSection.player);
  });
}
