import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/core/constants/app_constants.dart';
import 'package:polaris_music/core/providers/app_providers.dart';
import 'package:polaris_music/core/studio/now_playing_component_ids.dart';
import 'package:polaris_music/core/studio/now_playing_layout.dart';
import 'package:polaris_music/core/studio/studio_personalization.dart';
import 'package:polaris_music/core/studio/studio_personalization_service.dart';
import 'package:polaris_music/core/studio/studio_platform.dart';
import 'package:polaris_music/core/theme/app_theme.dart';
import 'package:polaris_music/core/theme/app_theme_config.dart';
import 'package:polaris_music/features/studio/presentation/studio_screen.dart';

import 'support/fake_settings_service.dart';

void _useSize(WidgetTester tester, Size size, {double textScale = 1.0}) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  if (textScale != 1.0) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
}

class _Harness {
  _Harness(this.settings, this.studio, this.changes);

  final FakeSettingsService settings;
  final StudioPersonalizationService studio;
  final StreamController<Map<String, String>> changes;

  Future<void> emit() async {
    changes.add(<String, String>{
      AppConstants.keyStudioPersonalization:
          settings.getString(AppConstants.keyStudioPersonalization) ?? '',
    });
  }

  Future<void> dispose() async {
    await changes.close();
    await settings.dispose();
  }
}

Future<_Harness> _createHarness() async {
  final FakeSettingsService settings = FakeSettingsService();
  final StudioPersonalizationService studio = StudioPersonalizationService(
    settings,
  );
  await studio.load();
  final StreamController<Map<String, String>> changes =
      StreamController<Map<String, String>>.broadcast();
  return _Harness(settings, studio, changes);
}

Widget _buildApp(_Harness harness, StudioPlatform platform) {
  return ProviderScope(
    overrides: <Override>[
      settingsServiceProvider.overrideWithValue(harness.settings),
      studioPersonalizationServiceProvider.overrideWithValue(harness.studio),
      studioCurrentPlatformProvider.overrideWithValue(platform),
      settingsValuesProvider.overrideWith((Ref ref) => harness.changes.stream),
    ],
    child: MaterialApp(
      theme: AppTheme.fromConfig(AppThemeConfig.defaults),
      home: const StudioScreen(),
    ),
  );
}

Future<void> _scrollUntilFound(WidgetTester tester, Finder finder) async {
  final Finder scrollable = find
      .descendant(
        of: find.byType(StudioScreen),
        matching: find.byType(ListView),
      )
      .first;
  for (int i = 0; i < 12 && finder.evaluate().isEmpty; i++) {
    await tester.drag(scrollable, const Offset(0, -500));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

bool _isDropdownError(String message) =>
    message.contains('studio-profile-select') ||
    message.contains('DropdownButtonFormField') ||
    message.contains('DropdownButton') ||
    message.contains('_DropdownMenu');

// El SDK inserta todos los items en el IndexedStack interletrado del botón
// cerrado; solo los items sin antecesor DropdownButton pertenecen al menú abierto.
bool _insideButton(Element element) {
  bool inside = false;
  element.visitAncestorElements((Element ancestor) {
    final Widget widget = ancestor.widget;
    if (widget is DropdownButton || widget is DropdownButtonFormField) {
      inside = true;
      return false;
    }
    return true;
  });
  return inside;
}

List<Element> _menuItemElements(WidgetTester tester) => find
    .bySubtype<DropdownMenuItem>()
    .evaluate()
    .where((Element element) => !_insideButton(element))
    .toList(growable: false);

Future<void> _closeMenu(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
  if (_menuItemElements(tester).isNotEmpty) {
    await tester.tapAt(
      Offset(
        1,
        tester.view.physicalSize.height / tester.view.devicePixelRatio - 1,
      ),
    );
    await tester.pumpAndSettle();
  }
  expect(_menuItemElements(tester), isEmpty);
}

List<Rect> _menuItemRects(WidgetTester tester) => <Rect>[
  for (final Element element in _menuItemElements(tester))
    tester.getRect(
      find.byElementPredicate((Element e) => identical(e, element)),
    ),
];

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  late _Harness harness;

  setUp(() async {
    harness = await _createHarness();
  });

  tearDown(() async {
    await harness.dispose();
  });

  testWidgets('selector de perfil abre, selecciona, cierra y sincroniza '
      'cambios externos manteniendo Android y Windows aislados', (
    WidgetTester tester,
  ) async {
    _useSize(tester, const Size(360, 720));
    await tester.pumpWidget(_buildApp(harness, StudioPlatform.android));
    await tester.pumpAndSettle();

    final Finder selector = find.byKey(
      const ValueKey<String>('studio-profile-select'),
    );
    expect(selector, findsOneWidget);
    // El contenedor dispone de 360 - 40 (lista) - 36 (superficie) = 284 px.
    expect(tester.getSize(selector).width, 260);
    expect(
      tester.widget<DropdownButtonFormField<String>>(selector).initialValue,
      StudioNamedProfile.defaultId,
    );

    // Apertura y cierre sin seleccionar.
    await tester.tap(selector);
    await tester.pumpAndSettle();
    expect(_menuItemRects(tester), isNotEmpty);
    await _closeMenu(tester);
    expect(_menuItemRects(tester), isEmpty);

    // Cambio externo: crear perfil en Android.
    final StudioNamedProfile androidProfile = await harness.studio
        .createNowPlayingProfile(StudioPlatform.android, 'Perfil móvil');
    // Cambio externo en la otra plataforma: no debe afectar al selector.
    await harness.studio.createNowPlayingProfile(
      StudioPlatform.windows,
      'Perfil escritorio',
    );
    await harness.emit();
    await tester.pumpAndSettle();

    expect(
      tester.widget<DropdownButtonFormField<String>>(selector).initialValue,
      androidProfile.id,
    );
    expect(find.text('Perfil móvil'), findsWidgets);
    expect(find.text('Perfil escritorio'), findsNothing);

    // Selección desde el menú.
    final StudioNamedProfile second = await harness.studio
        .createNowPlayingProfile(StudioPlatform.android, 'Perfil alterno');
    await harness.emit();
    await tester.pumpAndSettle();
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Perfil alterno').last);
    await tester.pumpAndSettle();
    expect(
      harness.studio.profileFor(StudioPlatform.android).activeProfileId,
      second.id,
    );
    expect(
      harness.studio
          .profileFor(StudioPlatform.windows)
          .namedProfiles
          .first
          .name,
      'Perfil escritorio',
    );

    // Eliminación externa del perfil activo vuelve al predeterminado.
    await harness.studio.deleteNowPlayingProfile(
      StudioPlatform.android,
      second.id,
    );
    await harness.emit();
    await tester.pumpAndSettle();
    expect(
      tester.widget<DropdownButtonFormField<String>>(selector).initialValue,
      StudioNamedProfile.defaultId,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'selector de perfil en móvil estrecho 320x640: sin desbordamiento '
    'y opciones dentro de pantalla',
    (WidgetTester tester) async {
      _useSize(tester, const Size(320, 640));
      await tester.pumpWidget(_buildApp(harness, StudioPlatform.android));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final Finder selector = find.byKey(
        const ValueKey<String>('studio-profile-select'),
      );
      final Rect buttonRect = tester.getRect(selector);
      expect(buttonRect.left, greaterThanOrEqualTo(0));
      expect(buttonRect.right, lessThanOrEqualTo(320));

      final StudioNamedProfile longProfile = await harness.studio
          .createNowPlayingProfile(
            StudioPlatform.android,
            'Perfil con nombre largo para comprobar el límite del menú',
          );
      // La creación activa el perfil nuevo; se crea otro después para que el
      // perfil de nombre largo quede como opción no activa del menú.
      final StudioNamedProfile shortProfile = await harness.studio
          .createNowPlayingProfile(StudioPlatform.android, 'Perfil móvil');
      await harness.emit();
      await tester.pumpAndSettle();

      expect(tester.getSize(selector).width, lessThan(260));
      expect(
        tester.widget<DropdownButtonFormField<String>>(selector).initialValue,
        shortProfile.id,
      );
      await tester.tap(selector);
      await tester.pumpAndSettle();
      for (final Rect rect in _menuItemRects(tester)) {
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(320));
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.bottom, lessThanOrEqualTo(640));
      }
      expect(tester.takeException(), isNull);

      // La opción de nombre largo se puede seleccionar en pantalla estrecha.
      await tester.tap(
        find
            .text('Perfil con nombre largo para comprobar el límite del menú')
            .last,
      );
      await tester.pumpAndSettle();
      await harness.emit();
      await tester.pumpAndSettle();
      expect(
        harness.studio.profileFor(StudioPlatform.android).activeProfileId,
        longProfile.id,
      );
      expect(
        tester.widget<DropdownButtonFormField<String>>(selector).initialValue,
        longProfile.id,
      );
      expect(_menuItemRects(tester), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('selector de perfil conserva 260 px exactos en contenedor amplio '
      'y el menú queda dentro de pantalla', (WidgetTester tester) async {
    _useSize(tester, const Size(800, 600));
    await tester.pumpWidget(_buildApp(harness, StudioPlatform.windows));
    await tester.pumpAndSettle();

    final Finder selector = find.byKey(
      const ValueKey<String>('studio-profile-select'),
    );
    expect(tester.getSize(selector).width, 260);
    expect(tester.takeException(), isNull);

    await tester.tap(selector);
    await tester.pumpAndSettle();
    expect(_menuItemRects(tester), isNotEmpty);
    for (final Rect rect in _menuItemRects(tester)) {
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(800));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(600));
    }
    expect(tester.takeException(), isNull);
    await _closeMenu(tester);
    expect(tester.getSize(selector).width, 260);
  });

  testWidgets('selector de perfil con escalado de texto 1.4 en 320x640: '
      'sin desbordamiento propio', (WidgetTester tester) async {
    // El AppBar de Studio presenta un overflow preexistente a textScale 1.4
    // (fuera de V24); se filtran solo los errores del desplegable.
    final List<String> errors = <String>[];
    Object? exception;
    void drain() {
      while ((exception = tester.takeException()) != null) {
        errors.add(exception.toString());
      }
    }

    _useSize(tester, const Size(320, 640), textScale: 1.4);
    await tester.pumpWidget(_buildApp(harness, StudioPlatform.android));
    await tester.pumpAndSettle();
    drain();
    expect(errors.where(_isDropdownError), isEmpty);

    final Finder selector = find.byKey(
      const ValueKey<String>('studio-profile-select'),
    );
    final Rect buttonRect = tester.getRect(selector);
    expect(buttonRect.left, greaterThanOrEqualTo(0));
    expect(buttonRect.right, lessThanOrEqualTo(320));

    await tester.tap(selector);
    await tester.pumpAndSettle();
    drain();
    expect(_menuItemRects(tester), isNotEmpty);
    for (final Rect rect in _menuItemRects(tester)) {
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(320));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(640));
    }
    expect(errors.where(_isDropdownError), isEmpty);
    await _closeMenu(tester);
    drain();
    expect(errors.where(_isDropdownError), isEmpty);
  });

  testWidgets('selector de perfil en ventana de escritorio baja 800x420: '
      'opciones visibles y dentro de pantalla', (WidgetTester tester) async {
    final StudioNamedProfile first = await harness.studio
        .createNowPlayingProfile(StudioPlatform.windows, 'Perfil escritorio A');
    final StudioNamedProfile second = await harness.studio
        .createNowPlayingProfile(
          StudioPlatform.windows,
          'Perfil escritorio con nombre largo B',
        );
    _useSize(tester, const Size(800, 420));
    await tester.pumpWidget(_buildApp(harness, StudioPlatform.windows));
    await tester.pumpAndSettle();

    final Finder selector = find.byKey(
      const ValueKey<String>('studio-profile-select'),
    );
    expect(tester.getSize(selector).width, 260);
    await tester.tap(selector);
    await tester.pumpAndSettle();
    expect(_menuItemRects(tester).length, 3);
    for (final Rect rect in _menuItemRects(tester)) {
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(800));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(420));
    }
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Perfil escritorio A').last);
    await tester.pumpAndSettle();
    await harness.emit();
    await tester.pumpAndSettle();
    expect(
      harness.studio.profileFor(StudioPlatform.windows).activeProfileId,
      first.id,
    );
    expect(
      tester.widget<DropdownButtonFormField<String>>(selector).initialValue,
      first.id,
    );
    expect(_menuItemRects(tester), isEmpty);

    // La opción de nombre largo también se puede abrir y seleccionar.
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Perfil escritorio con nombre largo B').last);
    await tester.pumpAndSettle();
    await harness.emit();
    await tester.pumpAndSettle();
    expect(
      harness.studio.profileFor(StudioPlatform.windows).activeProfileId,
      second.id,
    );
    expect(
      tester.widget<DropdownButtonFormField<String>>(selector).initialValue,
      second.id,
    );
    expect(_menuItemRects(tester), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selectores de alineación y propiedad enum: apertura, selección, '
      'restauración y sincronización', (WidgetTester tester) async {
    _useSize(tester, const Size(600, 900));
    await tester.pumpWidget(_buildApp(harness, StudioPlatform.windows));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Selector de propiedad enum (componente Título).
    final Finder titleComponent = find.byKey(
      ValueKey<String>('studio-component-${NowPlayingComponentId.title}'),
    );
    await _scrollUntilFound(tester, titleComponent);
    await tester.tap(titleComponent);
    await tester.pumpAndSettle();
    final Finder enumDropdown = find.byKey(
      const ValueKey<String>('enum-alignment'),
    );
    await _scrollUntilFound(tester, enumDropdown);
    await tester.tap(enumDropdown);
    await tester.pumpAndSettle();
    expect(_menuItemRects(tester).length, 3);
    await tester.tap(find.text('Derecha').last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<DropdownButtonFormField<String>>(enumDropdown).initialValue,
      'right',
    );
    // Restauración externa del componente resincroniza el enum.
    final Finder restoreComponent = find.byKey(
      const ValueKey<String>('studio-restore-component'),
    );
    await _scrollUntilFound(tester, restoreComponent);
    await tester.tap(restoreComponent);
    await tester.pumpAndSettle();
    expect(
      tester.widget<DropdownButtonFormField<String>>(enumDropdown).initialValue,
      'center',
    );

    // Selector de alineación del layout.
    final Finder mode = find.byKey(const ValueKey<String>('studio-mode'));
    await _scrollUntilFound(tester, mode);
    final Rect modeRect = tester.getRect(mode);
    await tester.tapAt(
      modeRect.topLeft + Offset(modeRect.width * 0.75, modeRect.height / 2),
    );
    await tester.pumpAndSettle();
    final Finder alignment = find.byKey(
      const ValueKey<String>('studio-alignment-global-h'),
    );
    await _scrollUntilFound(tester, alignment);
    await tester.tap(alignment);
    await tester.pumpAndSettle();
    expect(_menuItemRects(tester).length, 4);
    await tester.tap(find.text('end').last);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DropdownButtonFormField<StudioLayoutAlignment>>(alignment)
          .initialValue,
      StudioLayoutAlignment.end,
    );

    // Restauración externa desde el botón existente.
    final Finder restore = find.byKey(
      const ValueKey<String>('studio-restore-profile'),
    );
    await _scrollUntilFound(tester, restore);
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DropdownButtonFormField<StudioLayoutAlignment>>(alignment)
          .initialValue,
      StudioLayoutAlignment.center,
    );
    expect(tester.takeException(), isNull);
  });
}
