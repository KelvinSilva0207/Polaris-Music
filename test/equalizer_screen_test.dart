import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:polaris_music/core/database/app_database.dart';
import 'package:polaris_music/core/models/equalizer_config.dart';
import 'package:polaris_music/core/services/audio_engine_service.dart';
import 'package:polaris_music/core/theme/app_theme.dart';
import 'package:polaris_music/core/theme/app_theme_config.dart';
import 'package:polaris_music/features/equalizer/domain/equalizer_controller.dart';
import 'package:polaris_music/features/equalizer/presentation/eq_curve_painter.dart';
import 'package:polaris_music/features/equalizer/presentation/equalizer_providers.dart';
import 'package:polaris_music/features/equalizer/presentation/equalizer_screen.dart';
import 'package:polaris_music/features/equalizer/presentation/parametric_eq_view.dart';

import 'support/fake_settings_service.dart';

class _SilentPlatformPlayer extends PlatformPlayer {
  _SilentPlatformPlayer() : super(configuration: const PlayerConfiguration());
}

class _RecordingEngine extends AudioEngineService {
  _RecordingEngine()
    : super(player: Player(platformPlayer: _SilentPlatformPlayer()));

  final List<String> filters = <String>[];
  final ValueNotifier<bool> degraded = ValueNotifier<bool>(false);

  @override
  bool get dspAvailable => true;

  @override
  ValueListenable<bool> get audioFilterDegraded => degraded;

  @override
  Future<void> setAudioFilter(
    String filter, {
    List<String> fallbacks = const <String>[],
  }) async {
    filters.add(filter);
  }
}

Future<EqualizerController> _controller() async {
  final AppDatabase db = AppDatabase.forTesting(NativeDatabase.memory());
  final EqualizerController controller = EqualizerController(
    db.eqDao,
    FakeSettingsService(),
    _RecordingEngine(),
  );
  addTearDown(db.close);
  await controller.load();
  return controller;
}

Widget _app(EqualizerController controller, {required Brightness brightness}) {
  final AppThemeConfig config = brightness == Brightness.dark
      ? AppThemeConfig.dark
      : AppThemeConfig.light;
  return ProviderScope(
    overrides: <Override>[
      equalizerControllerProvider.overrideWith((Ref ref) => controller),
      equalizerBackendAvailableProvider.overrideWithValue(true),
    ],
    child: MaterialApp(
      theme: AppTheme.fromConfig(config),
      home: Scaffold(
        body: EqualizerScreen(
          key: ValueKey<String>(
            '${brightness.name}-${controller.state.mode.name}',
          ),
        ),
      ),
    ),
  );
}

Finder _verticalScroll() => find
    .descendant(
      of: find.byType(EqualizerScreen),
      matching: find.byWidgetPredicate(
        (Widget widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    )
    .first;

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  final Finder scroll = _verticalScroll();
  for (int i = 0; i < 30 && finder.evaluate().isEmpty; i++) {
    // Se arrastra desde el margen izquierdo para no activar sliders o chips
    // que estén bajo el centro del viewport.
    final double y = tester.getCenter(scroll).dy;
    await tester.dragFrom(Offset(8, y), const Offset(0, -240));
    await tester.pump(const Duration(milliseconds: 60));
  }
  expect(finder, findsOneWidget);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  for (final double width in <double>[320, 384, 760, 1280]) {
    testWidgets('la pantalla cabe y conserva controles a ${width.toInt()} px', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final EqualizerController controller = await _controller();

      for (final Brightness brightness in <Brightness>[
        Brightness.dark,
        Brightness.light,
      ]) {
        for (final EqMode mode in <EqMode>[EqMode.graphic, EqMode.parametric]) {
          if (controller.state.mode != mode) {
            await controller.setMode(mode);
          }
          await tester.pumpWidget(_app(controller, brightness: brightness));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          expect(find.text('Ecualizador'), findsOneWidget);
          await _scrollTo(tester, find.byType(EqCurveView));
          expect(find.byType(EqCurveView), findsOneWidget);
          expect(tester.takeException(), isNull);

          if (mode == EqMode.graphic) {
            await _scrollTo(tester, find.text('Añadir banda'));
            expect(find.text('Añadir banda'), findsOneWidget);
          } else {
            await _scrollTo(tester, find.text('Añadir filtro'));
            expect(find.byType(ParametricEqView), findsOneWidget);
            expect(find.text('Añadir filtro'), findsOneWidget);
          }
          expect(tester.takeException(), isNull);

          // El preamp debe seguir disponible en ambos modos.
          await _scrollTo(tester, find.text('Preamp'));
          expect(find.text('Preamp'), findsOneWidget);
          await _scrollTo(tester, find.text('Guardar perfil'));
          expect(find.text('Guardar perfil'), findsOneWidget);
          expect(find.text('Gestionar perfiles'), findsOneWidget);
          expect(find.text('Restablecer bandas'), findsOneWidget);
          expect(find.text('Restablecer todo'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }
    });
  }

  testWidgets('el diálogo de gestión funciona en ancho estrecho', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final EqualizerController controller = await _controller();

    await tester.pumpWidget(_app(controller, brightness: Brightness.dark));
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('Guardar perfil'));
    await tester.tap(find.text('Guardar perfil'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Firma de prueba');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(controller.state.selectedPreset, 'Firma de prueba');
    expect(tester.takeException(), isNull);

    await _scrollTo(tester, find.text('Gestionar perfiles'));
    await tester.tap(find.text('Gestionar perfiles'));
    await tester.pumpAndSettle();
    expect(find.text('Perfiles de ecualización'), findsOneWidget);
    expect(find.text('Fábrica'), findsWidgets);
    expect(tester.takeException(), isNull);

    final Finder dialogList = find
        .descendant(
          of: find.byType(Dialog),
          matching: find.byWidgetPredicate(
            (Widget widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Firma de prueba'),
      200,
      scrollable: dialogList,
    );
    await tester.pumpAndSettle();
    expect(find.text('Personalizado · en uso'), findsOneWidget);

    final Finder rowMenu = find.descendant(
      of: find.ancestor(
        of: find.text('Firma de prueba'),
        matching: find.byType(ListTile),
      ),
      matching: find.byType(PopupMenuButton<String>),
    );
    await tester.tap(rowMenu);
    await tester.pumpAndSettle();
    expect(find.text('Aplicar'), findsOneWidget);
    expect(find.text('Renombrar'), findsOneWidget);
    expect(find.text('Duplicar'), findsOneWidget);
    expect(find.text('Eliminar'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Renombrar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Firma renombrada');
    await tester.tap(find.text('Renombrar'));
    await tester.pumpAndSettle();
    expect(controller.state.selectedPreset, 'Firma renombrada');
    expect(tester.takeException(), isNull);
  });

  testWidgets('el selector de presets aplica sin alterar el original', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(760, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final EqualizerController controller = await _controller();

    await tester.pumpWidget(_app(controller, brightness: Brightness.dark));
    await tester.pumpAndSettle();

    // Desplaza el carrusel horizontal de presets hasta Rock y aplícalo.
    final Finder presetList = find
        .descendant(
          of: find.byWidgetPredicate(
            (Widget widget) =>
                widget is ListView && widget.scrollDirection == Axis.horizontal,
          ),
          matching: find.byWidgetPredicate(
            (Widget widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.right,
          ),
        )
        .first;
    await tester.scrollUntilVisible(
      find.widgetWithText(ChoiceChip, 'Rock'),
      180,
      scrollable: presetList,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Rock'));
    await tester.pumpAndSettle();
    expect(controller.state.selectedPreset, 'Rock');
    final preset = controller.state.presets.firstWhere((p) => p.name == 'Rock');
    expect(controller.state.bands, orderedEquals(preset.gains));
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Rock'))
          .selected,
      isTrue,
    );
    expect(tester.takeException(), isNull);

    // Editar una banda cambia la selección a Personalizado, no al preset.
    await controller.setBand(0, 9);
    await tester.pumpAndSettle();
    await _scrollTo(tester, find.byType(EqCurveView));
    expect(controller.state.selectedPreset, kEqualizerCustomPreset);
    expect(controller.state.bands.first, 9);
    expect(
      controller.state.presets.firstWhere((p) => p.name == 'Rock').gains,
      orderedEquals(preset.gains),
    );
    expect(tester.takeException(), isNull);
  });
}
