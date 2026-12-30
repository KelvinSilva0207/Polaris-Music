import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/core/providers/app_providers.dart';
import 'package:polaris_music/core/studio/studio_component_config.dart';
import 'package:polaris_music/core/studio/studio_personalization_service.dart';
import 'package:polaris_music/core/studio/studio_platform.dart';
import 'package:polaris_music/core/theme/app_theme.dart';
import 'package:polaris_music/core/theme/app_theme_config.dart';
import 'package:polaris_music/features/studio/presentation/studio_preview.dart';
import 'package:polaris_music/features/studio/presentation/studio_screen.dart';

import 'support/fake_settings_service.dart';

const Key _frameKey = ValueKey<String>('studio-preview-frame');
const Key _artworkKey = ValueKey<String>('studio-preview-artwork-square');
const String _longTitle =
    'Una canción con un título extremadamente largo que debe truncarse sin '
    'desbordar la vista previa';
const String _longArtist =
    'Artista con un nombre igualmente extenso para comprobar el límite';

const List<(String, Size)> _resolutions = <(String, Size)>[
  ('android 320x568', Size(320, 568)),
  ('android 360x640', Size(360, 640)),
  ('android 393x852', Size(393, 852)),
  ('android 432x960', Size(432, 960)),
  ('windows 800x420', Size(800, 420)),
  ('windows 800x600', Size(800, 600)),
  ('windows 1024x768', Size(1024, 768)),
  ('windows 1280x720', Size(1280, 720)),
];

void _setView(WidgetTester tester, Size size, {double textScale = 1.0}) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
}

void _resetView(WidgetTester tester) {
  tester.view.resetPhysicalSize();
  tester.view.resetDevicePixelRatio();
  tester.platformDispatcher.clearTextScaleFactorTestValue();
}

Widget _previewApp({
  required StudioPlatform platform,
  String title = 'Ecos del Polaris',
  String artist = 'Luna Estelar',
}) {
  return MaterialApp(
    theme: AppTheme.fromConfig(AppThemeConfig.defaults),
    home: Scaffold(
      // En la app el preview vive dentro de un ListView; el scroll de fuera
      // permite que el encabezado crezca con el escalado de texto.
      body: SingleChildScrollView(
        child: StudioPreview(
          scope: const StudioComponentScopeConfig(),
          platform: platform,
          sampleTitle: title,
          sampleArtist: artist,
        ),
      ),
    ),
  );
}

Finder _scrollableFinder() => find
    .descendant(of: find.byKey(_frameKey), matching: find.byType(Scrollable))
    .first;

Finder _previewComponents() => find.byWidgetPredicate((Widget widget) {
  if (widget is! KeyedSubtree) return false;
  final Key? key = widget.key;
  return key is ValueKey<String> && key.value.startsWith('studio-preview-');
});

Future<void> _expectArtworkSquare(WidgetTester tester) async {
  final Finder artwork = find.byKey(_artworkKey);
  expect(artwork, findsOneWidget);
  final Size size = tester.getSize(artwork);
  expect(size.width, greaterThan(0));
  expect(size.width, closeTo(size.height, 0.01));
}

Future<void> _expectAllContentAccessible(WidgetTester tester) async {
  final Finder frame = find.byKey(_frameKey);
  await tester.ensureVisible(frame);
  await tester.pumpAndSettle();
  final Rect frameRect = tester.getRect(frame);
  final ScrollPosition position = tester
      .state<ScrollableState>(_scrollableFinder())
      .position;
  final Finder components = _previewComponents();
  expect(components, findsWidgets);
  final Element lastElement = components.evaluate().last;
  final Finder lastComponent = find.byElementPredicate(
    (Element element) => identical(element, lastElement),
  );

  if (position.maxScrollExtent > 0) {
    await tester.drag(
      _scrollableFinder(),
      Offset(0, -(position.maxScrollExtent + 120)),
    );
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(position.maxScrollExtent, 1));
  }

  final Rect lastRect = tester.getRect(lastComponent);
  expect(lastRect.top, greaterThanOrEqualTo(frameRect.top - 0.5));
  expect(lastRect.bottom, lessThanOrEqualTo(frameRect.bottom + 0.5));
}

Future<void> _pumpStudioScreen(
  WidgetTester tester, {
  required Size size,
  StudioPlatform platform = StudioPlatform.windows,
  double textScale = 1.0,
}) async {
  _setView(tester, size, textScale: textScale);
  final FakeSettingsService settings = FakeSettingsService();
  final StudioPersonalizationService studio = StudioPersonalizationService(
    settings,
  );
  await studio.load();
  addTearDown(settings.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        settingsServiceProvider.overrideWithValue(settings),
        studioPersonalizationServiceProvider.overrideWithValue(studio),
        studioCurrentPlatformProvider.overrideWithValue(platform),
        settingsValuesProvider.overrideWith(
          (Ref ref) => const Stream<Map<String, String>>.empty(),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.fromConfig(AppThemeConfig.defaults),
        home: const StudioScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('geometría del marco y carátula', () {
    for (final (String label, Size size) in _resolutions) {
      testWidgets('$label: carátula cuadrada y contenido accesible', (
        WidgetTester tester,
      ) async {
        addTearDown(() => _resetView(tester));
        _setView(tester, size);
        final StudioPlatform platform = label.startsWith('android')
            ? StudioPlatform.android
            : StudioPlatform.windows;
        await tester.pumpWidget(_previewApp(platform: platform));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final Rect frameRect = tester.getRect(find.byKey(_frameKey));
        expect(frameRect.width, greaterThan(0));
        expect(frameRect.height, greaterThan(0));
        expect(frameRect.left, greaterThanOrEqualTo(0));
        expect(frameRect.right, lessThanOrEqualTo(size.width));
        // Ventana baja: el marco respeta el alto útil.
        expect(
          frameRect.height,
          lessThanOrEqualTo(size.height - kToolbarHeight - 24 + 0.5),
        );

        await _expectArtworkSquare(tester);
        await _expectAllContentAccessible(tester);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('redimensionado y ventana baja: sin overflow y con scroll', (
      WidgetTester tester,
    ) async {
      addTearDown(() => _resetView(tester));
      _setView(tester, const Size(1280, 720));
      await tester.pumpWidget(_previewApp(platform: StudioPlatform.windows));
      await tester.pumpAndSettle();
      await _expectArtworkSquare(tester);
      await _expectAllContentAccessible(tester);

      tester.view.physicalSize = const Size(800, 420);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final Rect lowFrame = tester.getRect(find.byKey(_frameKey));
      expect(
        lowFrame.height,
        lessThanOrEqualTo(420 - kToolbarHeight - 24 + 0.5),
      );
      expect(lowFrame.right, lessThanOrEqualTo(800));
      await _expectArtworkSquare(tester);
      await _expectAllContentAccessible(tester);

      tester.view.physicalSize = const Size(800, 600);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _expectArtworkSquare(tester);
      await _expectAllContentAccessible(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('scroll con ratón y con gesto táctil', (
      WidgetTester tester,
    ) async {
      addTearDown(() => _resetView(tester));
      _setView(tester, const Size(320, 568));
      await tester.pumpWidget(
        _previewApp(
          platform: StudioPlatform.android,
          title: _longTitle,
          artist: _longArtist,
        ),
      );
      await tester.pumpAndSettle();
      final ScrollPosition position = tester
          .state<ScrollableState>(_scrollableFinder())
          .position;
      expect(position.maxScrollExtent, greaterThan(0));

      // Arrastre con ratón.
      final TestGesture mouse = await tester.startGesture(
        tester.getCenter(_scrollableFinder()),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(0, -80));
      await tester.pump();
      await mouse.up();
      await tester.pumpAndSettle();
      final double afterMouse = position.pixels;
      expect(afterMouse, greaterThan(0));

      // Arrastre táctil hasta el final.
      await tester.drag(
        _scrollableFinder(),
        Offset(0, -(position.maxScrollExtent + 120)),
      );
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(afterMouse));
      expect(position.pixels, closeTo(position.maxScrollExtent, 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('sin salto brusco al cruzar de una a dos columnas '
        '(1179 → 1180 px)', (WidgetTester tester) async {
      addTearDown(() => _resetView(tester));
      await _pumpStudioScreen(tester, size: const Size(1179, 800));
      expect(tester.takeException(), isNull);
      final double narrowWidth = tester.getSize(find.byKey(_frameKey)).width;

      tester.view.physicalSize = const Size(1180, 800);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final double wideWidth = tester.getSize(find.byKey(_frameKey)).width;

      expect(wideWidth, greaterThan(0));
      // El cambio de una a dos columnas conserva un ancho casi idéntico
      // (diferencia de pocos píxeles por el redondeo del layout).
      expect((wideWidth - narrowWidth).abs(), lessThan(4));
    });

    testWidgets('Studio en ventana baja 800x420: el marco no supera el alto '
        'útil y el scroll interno es posible', (WidgetTester tester) async {
      addTearDown(() => _resetView(tester));
      await _pumpStudioScreen(tester, size: const Size(800, 420));
      expect(tester.takeException(), isNull);
      final Rect frame = tester.getRect(find.byKey(_frameKey));
      expect(frame.height, lessThanOrEqualTo(420 - kToolbarHeight - 24 + 0.5));
      await _expectArtworkSquare(tester);
      await _expectAllContentAccessible(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('texto largo y escalado', () {
    for (final double textScale in <double>[1.0, 1.4, 2.0]) {
      for (final (String label, Size size) in _resolutions) {
        testWidgets('$label · texto x$textScale: títulos y artistas largos '
            'sin overflow', (WidgetTester tester) async {
          addTearDown(() => _resetView(tester));
          _setView(tester, size, textScale: textScale);
          final StudioPlatform platform = label.startsWith('android')
              ? StudioPlatform.android
              : StudioPlatform.windows;
          await tester.pumpWidget(
            _previewApp(
              platform: platform,
              title: _longTitle,
              artist: _longArtist,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await _expectArtworkSquare(tester);
          final Finder title = find.byKey(
            const ValueKey<String>('studio-preview-title'),
          );
          final Finder artist = find.byKey(
            const ValueKey<String>('studio-preview-artist'),
          );
          expect(title, findsOneWidget);
          expect(artist, findsOneWidget);
          expect(tester.widget<Text>(title).overflow, TextOverflow.ellipsis);
          expect(tester.widget<Text>(artist).overflow, TextOverflow.ellipsis);
          expect(
            tester.getSize(title).width,
            lessThanOrEqualTo(tester.getSize(find.byKey(_frameKey)).width),
          );
          expect(
            tester.getSize(artist).width,
            lessThanOrEqualTo(tester.getSize(find.byKey(_frameKey)).width),
          );

          await _expectAllContentAccessible(tester);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
