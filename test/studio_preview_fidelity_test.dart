import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:polaris_music/core/providers/app_providers.dart';
import 'package:polaris_music/core/studio/now_playing_component_catalog.dart';
import 'package:polaris_music/core/studio/now_playing_component_ids.dart';
import 'package:polaris_music/core/studio/now_playing_layout.dart';
import 'package:polaris_music/core/studio/now_playing_studio_resolver.dart';
import 'package:polaris_music/core/studio/studio_component_config.dart';
import 'package:polaris_music/core/studio/studio_personalization.dart';
import 'package:polaris_music/core/studio/studio_personalization_service.dart';
import 'package:polaris_music/core/studio/studio_platform.dart';
import 'package:polaris_music/core/theme/app_theme.dart';
import 'package:polaris_music/core/theme/app_theme_config.dart';
import 'package:polaris_music/core/theme/theme_tokens.dart';
import 'package:polaris_music/features/studio/presentation/studio_preview.dart';
import 'package:polaris_music/features/studio/presentation/studio_screen.dart';

import 'support/fake_settings_service.dart';

const Key _frameKey = ValueKey<String>('studio-preview-frame');
const Key _layoutKey = ValueKey<String>('studio-preview-layout');
const Key _playDiscKey = ValueKey<String>('studio-preview-play-disc');
const Key _playOpacityKey = ValueKey<String>('studio-preview-play-opacity');
const Key _playIconKey = ValueKey<String>('studio-preview-play-icon');
const Key _progressScaleKey = ValueKey<String>('studio-preview-progress-scale');
const Key _progressTimesKey = ValueKey<String>('studio-preview-progress-times');
const Key _progressFillKey = ValueKey<String>('studio-preview-progress-fill');
const Key _volumeScaleKey = ValueKey<String>('studio-preview-volume-scale');
const Key _volumeOpacityKey = ValueKey<String>('studio-preview-volume-opacity');
const Key _volumeRailKey = ValueKey<String>('studio-preview-volume-rail');
const Key _queueKey = ValueKey<String>('studio-preview-queue');
const Key _favoriteKey = ValueKey<String>('studio-preview-favorite');
const Key _originOpacityKey = ValueKey<String>('studio-preview-origin-opacity');
const Key _originScaleKey = ValueKey<String>('studio-preview-origin-scale');
const Key _originBadgeKey = ValueKey<String>('studio-preview-origin-badge');
const Key _classicKey = ValueKey<String>('studio-preview-classic');
const Key _customKey = ValueKey<String>('studio-preview-custom');
const Key _transportRowKey = ValueKey<String>('studio-preview-transport-row');
const Key _bottomRowKey = ValueKey<String>('studio-preview-bottom-row');
const Key _controlPanelKey = ValueKey<String>('studio-preview-controls-panel');

const String _longTitle =
    'Una canción con un título extremadamente largo que debe truncarse sin '
    'desbordar la vista previa';
const String _longArtist =
    'Artista con un nombre igualmente extenso para comprobar el límite';

Finder _componentKey(String id) =>
    find.byKey(ValueKey<String>('studio-preview-$id'));

Finder _groupKey(String id) =>
    find.byKey(ValueKey<String>('studio-preview-group-$id'));

StudioComponentScopeConfig _scope({
  NowPlayingLayoutConfig layout = NowPlayingLayoutConfig.defaults,
  Map<String, Map<String, Object?>> props =
      const <String, Map<String, Object?>>{},
}) {
  StudioComponentScopeConfig scope = const StudioComponentScopeConfig()
      .copyWith(layout: layout.sanitized);
  for (final MapEntry<String, Map<String, Object?>> entry in props.entries) {
    StudioComponentConfig config = StudioComponentConfig.defaultsFor(entry.key);
    for (final MapEntry<String, Object?> property in entry.value.entries) {
      config = config.withProperty(property.key, property.value);
    }
    scope = scope.withComponentConfig(config);
  }
  return scope;
}

NowPlayingLayoutConfig _layout({
  StudioLayoutAxis axis = StudioLayoutAxis.vertical,
  StudioLayoutAlignment h = StudioLayoutAlignment.center,
  StudioLayoutAlignment v = StudioLayoutAlignment.start,
  double spacing = 1.0,
  List<String>? order,
  List<NowPlayingLayoutGroupConfig>? groups,
}) => NowPlayingLayoutConfig(
  axis: axis,
  horizontalAlignment: h,
  verticalAlignment: v,
  spacingScale: spacing,
  order: order ?? NowPlayingComponentId.all,
  groups: groups ?? NowPlayingLayoutGroupConfig.defaultGroups,
).sanitized;

List<NowPlayingLayoutGroupConfig> _groupsWith({
  required String id,
  StudioLayoutAxis? axis,
  StudioLayoutAlignment? h,
  StudioLayoutAlignment? v,
  double? spacing,
}) => <NowPlayingLayoutGroupConfig>[
  for (final NowPlayingLayoutGroupConfig group
      in NowPlayingLayoutGroupConfig.defaultGroups)
    group.id == id
        ? group.copyWith(
            axis: axis,
            horizontalAlignment: h,
            verticalAlignment: v,
            spacingScale: spacing,
          )
        : group,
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
  required StudioComponentScopeConfig scope,
  required StudioPlatform platform,
  bool playing = false,
  String title = 'Ecos del Polaris',
  String artist = 'Luna Estelar',
}) => MaterialApp(
  theme: AppTheme.fromConfig(AppThemeConfig.defaults),
  home: Scaffold(
    body: SingleChildScrollView(
      child: StudioPreview(
        scope: scope,
        platform: platform,
        playing: playing,
        sampleTitle: title,
        sampleArtist: artist,
      ),
    ),
  ),
);

Future<void> _pumpPreview(
  WidgetTester tester, {
  required StudioComponentScopeConfig scope,
  required StudioPlatform platform,
  required Size size,
  double textScale = 1.0,
  bool playing = false,
  String title = 'Ecos del Polaris',
  String artist = 'Luna Estelar',
}) async {
  _setView(tester, size, textScale: textScale);
  await tester.pumpWidget(
    _previewApp(
      scope: scope,
      platform: platform,
      playing: playing,
      title: title,
      artist: artist,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollUntilFound(WidgetTester tester, Finder finder) async {
  final Finder list = find
      .descendant(
        of: find.byType(StudioScreen),
        matching: find.byType(ListView),
      )
      .first;
  for (int i = 0; i < 15 && finder.evaluate().isEmpty; i++) {
    await tester.drag(list, const Offset(0, -300));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> _pumpStudioScreen(
  WidgetTester tester, {
  required Size size,
  StudioPlatform platform = StudioPlatform.windows,
}) async {
  _setView(tester, size);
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
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  group('distribución y alineación', () {
    testWidgets('eje horizontal en Windows: raíz y grupo en Wrap, controles '
        'en fila', (WidgetTester tester) async {
      addTearDown(() => _resetView(tester));
      final StudioComponentScopeConfig scope = _scope(
        layout: _layout(
          axis: StudioLayoutAxis.horizontal,
          h: StudioLayoutAlignment.end,
          v: StudioLayoutAlignment.center,
          groups: _groupsWith(
            id: NowPlayingLayoutGroupId.playback,
            axis: StudioLayoutAxis.horizontal,
            h: StudioLayoutAlignment.start,
            v: StudioLayoutAlignment.center,
          ),
        ),
      );
      await _pumpPreview(
        tester,
        scope: scope,
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);

      final Wrap root = tester.widget<Wrap>(find.byKey(_layoutKey));
      expect(root.alignment, WrapAlignment.end);
      expect(root.crossAxisAlignment, WrapCrossAlignment.center);

      final Wrap playback = tester.widget<Wrap>(
        _groupKey(NowPlayingLayoutGroupId.playback),
      );
      expect(playback.alignment, WrapAlignment.start);
      expect(playback.crossAxisAlignment, WrapCrossAlignment.center);

      final Rect prev = tester.getRect(
        _componentKey(NowPlayingComponentId.transportPrevious),
      );
      final Rect play = tester.getRect(
        _componentKey(NowPlayingComponentId.transportPlayPause),
      );
      final Rect next = tester.getRect(
        _componentKey(NowPlayingComponentId.transportNext),
      );
      expect(play.left, greaterThanOrEqualTo(prev.right - 0.5));
      expect(next.left, greaterThanOrEqualTo(play.right - 0.5));
      expect((play.center.dy - prev.center.dy).abs(), lessThan(2));
      expect((next.center.dy - prev.center.dy).abs(), lessThan(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('eje vertical: Column con alineación horizontal y vertical '
        'resueltas', (WidgetTester tester) async {
      addTearDown(() => _resetView(tester));
      final StudioComponentScopeConfig scope = _scope(
        layout: _layout(
          axis: StudioLayoutAxis.vertical,
          h: StudioLayoutAlignment.end,
          v: StudioLayoutAlignment.end,
        ),
      );
      await _pumpPreview(
        tester,
        scope: scope,
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);
      final Column root = tester.widget<Column>(find.byKey(_layoutKey));
      expect(root.mainAxisAlignment, MainAxisAlignment.end);
      expect(root.crossAxisAlignment, CrossAxisAlignment.end);
    });

    testWidgets('alineación vertical coloca el contenido arriba o abajo '
        'cuando cabe en el marco', (WidgetTester tester) async {
      addTearDown(() => _resetView(tester));
      const Map<String, Map<String, Object?>>
      hidden = <String, Map<String, Object?>>{
        NowPlayingComponentId.metadata: <String, Object?>{'visible': false},
        NowPlayingComponentId.originBadge: <String, Object?>{'visible': false},
        NowPlayingComponentId.lyricsPeek: <String, Object?>{'visible': false},
        NowPlayingComponentId.transportShuffle: <String, Object?>{
          'visible': false,
        },
        NowPlayingComponentId.transportRepeat: <String, Object?>{
          'visible': false,
        },
        NowPlayingComponentId.queueButton: <String, Object?>{'visible': false},
        NowPlayingComponentId.favoriteButton: <String, Object?>{
          'visible': false,
        },
        NowPlayingComponentId.volume: <String, Object?>{'visible': false},
        NowPlayingComponentId.secondaryInfo: <String, Object?>{
          'visible': false,
        },
      };
      final Finder artwork = _componentKey(NowPlayingComponentId.artwork);

      await _pumpPreview(
        tester,
        scope: _scope(
          layout: _layout(v: StudioLayoutAlignment.start),
          props: hidden,
        ),
        platform: StudioPlatform.android,
        size: const Size(432, 960),
      );
      expect(tester.takeException(), isNull);
      final double startTop = tester.getRect(artwork).top;

      await _pumpPreview(
        tester,
        scope: _scope(
          layout: _layout(v: StudioLayoutAlignment.end),
          props: hidden,
        ),
        platform: StudioPlatform.android,
        size: const Size(432, 960),
      );
      expect(tester.takeException(), isNull);
      final Rect endRect = tester.getRect(artwork);
      expect(endRect.top, greaterThan(startTop + 20));
      final Rect frame = tester.getRect(find.byKey(_frameKey));
      expect(endRect.bottom, lessThanOrEqualTo(frame.bottom + 0.5));
    });

    testWidgets('alineación de grupo horizontal mueve su contenido', (
      WidgetTester tester,
    ) async {
      addTearDown(() => _resetView(tester));
      final Finder artist = find.byKey(
        const ValueKey<String>('studio-preview-artist'),
      );

      await _pumpPreview(
        tester,
        scope: _scope(
          layout: _layout(
            h: StudioLayoutAlignment.stretch,
            groups: _groupsWith(
              id: NowPlayingLayoutGroupId.info,
              h: StudioLayoutAlignment.start,
            ),
          ),
        ),
        platform: StudioPlatform.android,
        size: const Size(393, 852),
      );
      expect(tester.takeException(), isNull);
      final double startX = tester.getRect(artist).center.dx;

      await _pumpPreview(
        tester,
        scope: _scope(
          layout: _layout(
            h: StudioLayoutAlignment.stretch,
            groups: _groupsWith(
              id: NowPlayingLayoutGroupId.info,
              h: StudioLayoutAlignment.end,
            ),
          ),
        ),
        platform: StudioPlatform.android,
        size: const Size(393, 852),
      );
      expect(tester.takeException(), isNull);
      final double endX = tester.getRect(artist).center.dx;
      expect(endX, greaterThan(startX + 20));
    });

    testWidgets('espaciado general y de grupo usa los valores resueltos', (
      WidgetTester tester,
    ) async {
      addTearDown(() => _resetView(tester));
      final StudioComponentScopeConfig scope = _scope(
        layout: _layout(
          spacing: 2.0,
          groups: _groupsWith(id: NowPlayingLayoutGroupId.info, spacing: 1.5),
        ),
      );
      final ResolvedNowPlayingLayout resolved = NowPlayingStudioResolver(scope)
          .resolveLayout(width: 1280, height: 720, textScale: 1.0);
      final ResolvedNowPlayingLayoutGroup infoGroup = resolved.groups
          .firstWhere(
            (ResolvedNowPlayingLayoutGroup g) =>
                g.id == NowPlayingLayoutGroupId.info,
          );
      expect(resolved.spacing, greaterThan(0));
      expect(infoGroup.spacing, greaterThan(resolved.spacing));

      await _pumpPreview(
        tester,
        scope: scope,
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);

      final Column root = tester.widget<Column>(find.byKey(_layoutKey));
      final List<double> rootGaps = root.children
          .whereType<SizedBox>()
          .map((SizedBox box) => box.height ?? -1)
          .toList(growable: false);
      expect(rootGaps, isNotEmpty);
      for (final double gap in rootGaps) {
        expect(gap, closeTo(resolved.spacing, 0.01));
      }

      final Column info = tester.widget<Column>(
        _groupKey(NowPlayingLayoutGroupId.info),
      );
      final List<double> groupGaps = info.children
          .whereType<SizedBox>()
          .map((SizedBox box) => box.height ?? -1)
          .toList(growable: false);
      expect(groupGaps, isNotEmpty);
      for (final double gap in groupGaps) {
        expect(gap, closeTo(infoGroup.spacing, 0.01));
      }

      // Espaciado cero: sin huecos añadidos.
      final StudioComponentScopeConfig zeroScope = _scope(
        layout: _layout(
          spacing: 0,
          groups: _groupsWith(id: NowPlayingLayoutGroupId.info, spacing: 1.0),
        ),
      );
      await _pumpPreview(
        tester,
        scope: zeroScope,
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);
      final Column zeroRoot = tester.widget<Column>(find.byKey(_layoutKey));
      for (final SizedBox gap in zeroRoot.children.whereType<SizedBox>()) {
        expect(gap.height, 0);
      }
    });

    testWidgets('orden de componentes y de grupos se refleja en el preview', (
      WidgetTester tester,
    ) async {
      addTearDown(() => _resetView(tester));
      final List<String> order = <String>[
        NowPlayingComponentId.artwork,
        NowPlayingComponentId.artist,
        NowPlayingComponentId.title,
        NowPlayingComponentId.metadata,
        NowPlayingComponentId.originBadge,
        NowPlayingComponentId.lyricsPeek,
        NowPlayingComponentId.transportPrevious,
        NowPlayingComponentId.transportPlayPause,
        NowPlayingComponentId.transportNext,
        NowPlayingComponentId.progress,
        NowPlayingComponentId.transportShuffle,
        NowPlayingComponentId.transportRepeat,
        NowPlayingComponentId.queueButton,
        NowPlayingComponentId.favoriteButton,
        NowPlayingComponentId.volume,
        NowPlayingComponentId.secondaryInfo,
      ];
      await _pumpPreview(
        tester,
        scope: _scope(layout: _layout(order: order)),
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);

      final double artistTop = tester
          .getRect(_componentKey(NowPlayingComponentId.artist))
          .top;
      final double titleTop = tester
          .getRect(_componentKey(NowPlayingComponentId.title))
          .top;
      expect(artistTop, lessThan(titleTop));

      final double prevTop = tester
          .getRect(_componentKey(NowPlayingComponentId.transportPrevious))
          .top;
      final double playTop = tester
          .getRect(_componentKey(NowPlayingComponentId.transportPlayPause))
          .top;
      final double nextTop = tester
          .getRect(_componentKey(NowPlayingComponentId.transportNext))
          .top;
      final double progressTop = tester
          .getRect(_componentKey(NowPlayingComponentId.progress))
          .top;
      expect(prevTop, lessThan(playTop));
      expect(playTop, lessThan(nextTop));
      expect(nextTop, lessThan(progressTop));
    });

    testWidgets('visibilidad: oculta opcionales y protege esenciales', (
      WidgetTester tester,
    ) async {
      addTearDown(() => _resetView(tester));
      await _pumpPreview(
        tester,
        scope: _scope(),
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(_componentKey(NowPlayingComponentId.lyricsPeek), findsOneWidget);
      expect(_componentKey(NowPlayingComponentId.metadata), findsOneWidget);

      final Map<String, Map<String, Object?>> hidden =
          <String, Map<String, Object?>>{
            for (final String id in <String>[
              NowPlayingComponentId.metadata,
              NowPlayingComponentId.originBadge,
              NowPlayingComponentId.lyricsPeek,
              NowPlayingComponentId.transportShuffle,
              NowPlayingComponentId.transportRepeat,
              NowPlayingComponentId.queueButton,
              NowPlayingComponentId.favoriteButton,
              NowPlayingComponentId.volume,
              NowPlayingComponentId.secondaryInfo,
            ])
              id: <String, Object?>{'visible': false},
            // Intentos de ocultar esenciales: el catálogo lo impide.
            NowPlayingComponentId.artwork: <String, Object?>{'visible': false},
            NowPlayingComponentId.progress: <String, Object?>{'visible': false},
            NowPlayingComponentId.transportPlayPause: <String, Object?>{
              'visible': false,
            },
          };
      await _pumpPreview(
        tester,
        scope: _scope(props: hidden),
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);
      for (final String id in <String>[
        NowPlayingComponentId.metadata,
        NowPlayingComponentId.originBadge,
        NowPlayingComponentId.lyricsPeek,
        NowPlayingComponentId.transportShuffle,
        NowPlayingComponentId.transportRepeat,
        NowPlayingComponentId.queueButton,
        NowPlayingComponentId.favoriteButton,
        NowPlayingComponentId.volume,
        NowPlayingComponentId.secondaryInfo,
      ]) {
        expect(_componentKey(id), findsNothing, reason: id);
      }
      for (final String id in <String>[
        NowPlayingComponentId.artwork,
        NowPlayingComponentId.title,
        NowPlayingComponentId.artist,
        NowPlayingComponentId.progress,
        NowPlayingComponentId.transportPrevious,
        NowPlayingComponentId.transportPlayPause,
        NowPlayingComponentId.transportNext,
      ]) {
        expect(_componentKey(id), findsOneWidget, reason: id);
      }
    });
  });

  group('controles', () {
    testWidgets('transporte: play circular, tamaño, énfasis y escalas', (
      WidgetTester tester,
    ) async {
      addTearDown(() => _resetView(tester));
      final StudioComponentScopeConfig scope = _scope(
        props: <String, Map<String, Object?>>{
          NowPlayingComponentId.transportPlayPause: <String, Object?>{
            'sizeScale': 1.3,
            'emphasis': 0.6,
          },
          NowPlayingComponentId.transportPrevious: <String, Object?>{
            'sizeScale': 0.8,
            'opacity': 0.6,
          },
          NowPlayingComponentId.transportNext: <String, Object?>{
            'sizeScale': 1.4,
          },
          NowPlayingComponentId.transportShuffle: <String, Object?>{
            'sizeScale': 1.3,
            'opacity': 0.5,
          },
          NowPlayingComponentId.transportRepeat: <String, Object?>{
            'sizeScale': 1.1,
            'opacity': 0.7,
          },
        },
      );
      await _pumpPreview(
        tester,
        scope: scope,
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
        playing: true,
      );
      expect(tester.takeException(), isNull);

      final double expectedDiameter =
          NowPlayingStudioResolver.resolvePlayPauseDiameter(68, 1.3);
      expect(expectedDiameter, 76);
      final Size discSize = tester.getSize(find.byKey(_playDiscKey));
      expect(discSize.width, closeTo(expectedDiameter, 0.01));
      expect(discSize.height, closeTo(expectedDiameter, 0.01));
      final Container disc = tester.widget<Container>(find.byKey(_playDiscKey));
      expect((disc.decoration! as BoxDecoration).shape, BoxShape.circle);
      expect(
        tester.widget<Opacity>(find.byKey(_playOpacityKey)).opacity,
        closeTo(0.6, 0.001),
      );
      expect(
        tester.widget<Icon>(find.byKey(_playIconKey)).icon,
        Icons.pause_rounded,
      );

      double iconSize(String id) => tester
          .widget<Icon>(
            find.descendant(of: _componentKey(id), matching: find.byType(Icon)),
          )
          .size!;
      double iconOpacity(String id) => tester
          .widget<Opacity>(
            find.descendant(
              of: _componentKey(id),
              matching: find.byType(Opacity),
            ),
          )
          .opacity;
      expect(
        iconSize(NowPlayingComponentId.transportPrevious),
        closeTo(25.6, 0.01),
      );
      expect(
        iconOpacity(NowPlayingComponentId.transportPrevious),
        closeTo(0.6, 0.001),
      );
      expect(iconSize(NowPlayingComponentId.transportNext), closeTo(40, 0.01));
      expect(
        iconSize(NowPlayingComponentId.transportShuffle),
        closeTo(31.2, 0.01),
      );
      expect(
        iconOpacity(NowPlayingComponentId.transportShuffle),
        closeTo(0.5, 0.001),
      );
      expect(
        iconSize(NowPlayingComponentId.transportRepeat),
        closeTo(26.4, 0.01),
      );
      expect(
        iconOpacity(NowPlayingComponentId.transportRepeat),
        closeTo(0.7, 0.001),
      );

      await _pumpPreview(
        tester,
        scope: scope,
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
        playing: false,
      );
      expect(
        tester.widget<Icon>(find.byKey(_playIconKey)).icon,
        Icons.play_arrow_rounded,
      );
    });

    testWidgets('transporte compacto usa diámetro base 48', (
      WidgetTester tester,
    ) async {
      addTearDown(() => _resetView(tester));
      await _pumpPreview(
        tester,
        scope: _scope(),
        platform: StudioPlatform.android,
        size: const Size(320, 568),
        textScale: 2.0,
      );
      expect(tester.takeException(), isNull);
      final Size discSize = tester.getSize(find.byKey(_playDiscKey));
      expect(discSize.width, closeTo(48, 0.01));
      expect(discSize.height, closeTo(48, 0.01));
    });

    testWidgets('progreso: escala, opacidad, color y tiempos on/off', (
      WidgetTester tester,
    ) async {
      addTearDown(() => _resetView(tester));
      final StudioComponentScopeConfig withTimes = _scope(
        props: <String, Map<String, Object?>>{
          NowPlayingComponentId.progress: <String, Object?>{
            'scale': 1.2,
            'opacity': 0.7,
            'showTimes': true,
            'accentColorArgb': 0xFFFF3366,
          },
        },
      );
      await _pumpPreview(
        tester,
        scope: withTimes,
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);

      expect(
        tester
            .widget<Transform>(find.byKey(_progressScaleKey))
            .transform
            .getMaxScaleOnAxis(),
        closeTo(1.2, 0.001),
      );
      expect(
        tester
            .widget<Opacity>(
              find.descendant(
                of: _componentKey(NowPlayingComponentId.progress),
                matching: find.byType(Opacity),
              ),
            )
            .opacity,
        closeTo(0.7, 0.001),
      );
      final DecoratedBox fill = tester.widget<DecoratedBox>(
        find.byKey(_progressFillKey),
      );
      final LinearGradient gradient =
          (fill.decoration as BoxDecoration).gradient! as LinearGradient;
      expect(gradient.colors.first, const Color(0xFFFF3366));
      expect(find.byKey(_progressTimesKey), findsOneWidget);
      expect(find.text('2:34'), findsOneWidget);
      expect(find.text('7:12'), findsOneWidget);

      final StudioComponentScopeConfig withoutTimes = _scope(
        props: <String, Map<String, Object?>>{
          NowPlayingComponentId.progress: <String, Object?>{
            'scale': 1.0,
            'opacity': 1.0,
            'showTimes': false,
          },
        },
      );
      await _pumpPreview(
        tester,
        scope: withoutTimes,
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(_progressTimesKey), findsNothing);
      expect(find.text('2:34'), findsNothing);
      final BuildContext fillContext = tester.element(
        find.byKey(_progressFillKey),
      );
      final DecoratedBox defaultFill = tester.widget<DecoratedBox>(
        find.byKey(_progressFillKey),
      );
      final LinearGradient defaultGradient =
          (defaultFill.decoration as BoxDecoration).gradient! as LinearGradient;
      expect(defaultGradient.colors.first, fillContext.accent);
      expect(
        tester
            .widget<Transform>(find.byKey(_progressScaleKey))
            .transform
            .getMaxScaleOnAxis(),
        closeTo(1.0, 0.001),
      );
    });

    testWidgets('volumen, cola, favorito e información secundaria', (
      WidgetTester tester,
    ) async {
      addTearDown(() => _resetView(tester));
      final StudioComponentScopeConfig scope = _scope(
        layout: _layout(spacing: 1.1),
        props: <String, Map<String, Object?>>{
          NowPlayingComponentId.volume: <String, Object?>{
            'scale': 1.2,
            'opacity': 0.6,
          },
          NowPlayingComponentId.queueButton: <String, Object?>{'opacity': 0.5},
          NowPlayingComponentId.favoriteButton: <String, Object?>{
            'opacity': 0.8,
          },
        },
      );
      await _pumpPreview(
        tester,
        scope: scope,
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);

      expect(find.byKey(_volumeRailKey), findsOneWidget);
      expect(
        find.descendant(
          of: _componentKey(NowPlayingComponentId.volume),
          matching: find.byIcon(Icons.volume_up_rounded),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Transform>(find.byKey(_volumeScaleKey))
            .transform
            .getMaxScaleOnAxis(),
        closeTo(1.2, 0.001),
      );
      expect(
        tester.widget<Opacity>(find.byKey(_volumeOpacityKey)).opacity,
        closeTo(0.6, 0.001),
      );

      final Icon queueIcon = tester.widget<Icon>(
        find.descendant(of: find.byKey(_queueKey), matching: find.byType(Icon)),
      );
      expect(queueIcon.icon, Icons.queue_music_rounded);
      expect(queueIcon.size, 20);
      expect(
        tester
            .widget<Opacity>(
              find
                  .ancestor(
                    of: find.byKey(_queueKey),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity,
        closeTo(0.5, 0.001),
      );

      final Icon favoriteIcon = tester.widget<Icon>(
        find.descendant(
          of: find.byKey(_favoriteKey),
          matching: find.byType(Icon),
        ),
      );
      expect(favoriteIcon.icon, Icons.favorite_border_rounded);
      expect(favoriteIcon.size, 26);
      expect(
        tester
            .widget<Opacity>(
              find
                  .ancestor(
                    of: find.byKey(_favoriteKey),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity,
        closeTo(0.8, 0.001),
      );

      expect(find.text('Más del artista'), findsOneWidget);
      expect(
        find.descendant(
          of: _componentKey(NowPlayingComponentId.secondaryInfo),
          matching: find.byIcon(Icons.keyboard_arrow_down_rounded),
        ),
        findsOneWidget,
      );
    });

    testWidgets('origen: escala y opacidad aplicadas a la insignia', (
      WidgetTester tester,
    ) async {
      addTearDown(() => _resetView(tester));
      final StudioComponentScopeConfig scope = _scope(
        props: <String, Map<String, Object?>>{
          NowPlayingComponentId.originBadge: <String, Object?>{
            'scale': 1.15,
            'opacity': 0.6,
          },
        },
      );
      await _pumpPreview(
        tester,
        scope: scope,
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.widget<Opacity>(find.byKey(_originOpacityKey)).opacity,
        closeTo(0.6, 0.001),
      );
      expect(
        tester
            .widget<Transform>(find.byKey(_originScaleKey))
            .transform
            .getMaxScaleOnAxis(),
        closeTo(1.15, 0.001),
      );
      expect(find.byKey(_originBadgeKey), findsOneWidget);
      expect(find.text('Descargada'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_done_rounded), findsOneWidget);
      expect(
        tester.getRect(find.byKey(_originBadgeKey)).width,
        lessThanOrEqualTo(tester.getSize(find.byKey(_frameKey)).width),
      );
    });
  });

  group('tiempo real y perfiles', () {
    testWidgets('cambiar el layout en el editor actualiza el preview sin '
        'reiniciar Studio', (WidgetTester tester) async {
      addTearDown(() => _resetView(tester));
      await _pumpStudioScreen(tester, size: const Size(1280, 720));
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: find.byKey(_frameKey),
          matching: find.byKey(_layoutKey),
        ),
        findsOneWidget,
      );
      expect(tester.widget(find.byKey(_layoutKey)), isA<Column>());

      final Finder mode = find.byKey(const ValueKey<String>('studio-mode'));
      await _scrollUntilFound(tester, mode);
      final Rect modeRect = tester.getRect(mode);
      await tester.tapAt(
        modeRect.topLeft + Offset(modeRect.width * 0.75, modeRect.height / 2),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final Finder axis = find.byKey(
        const ValueKey<String>('studio-layout-axis'),
      );
      await _scrollUntilFound(tester, axis);
      final Finder horizontal = find.text('Horizontal').last;
      await tester.ensureVisible(horizontal);
      await tester.pumpAndSettle();
      await tester.tap(horizontal);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.widget(find.byKey(_layoutKey)), isA<Wrap>());

      final Finder vertical = find.text('Vertical').last;
      await tester.ensureVisible(vertical);
      await tester.pumpAndSettle();
      await tester.tap(vertical);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.widget(find.byKey(_layoutKey)), isA<Column>());
    });

    testWidgets('perfiles Android y Windows independientes en el preview', (
      WidgetTester tester,
    ) async {
      addTearDown(() => _resetView(tester));
      final StudioComponentScopeConfig androidScope = _scope(
        layout: _layout(axis: StudioLayoutAxis.vertical, spacing: 0.6),
        props: <String, Map<String, Object?>>{
          NowPlayingComponentId.metadata: <String, Object?>{'visible': false},
          NowPlayingComponentId.volume: <String, Object?>{'scale': 1.2},
          NowPlayingComponentId.queueButton: <String, Object?>{
            'visible': false,
          },
        },
      );
      final StudioComponentScopeConfig windowsScope = _scope(
        layout: _layout(
          axis: StudioLayoutAxis.horizontal,
          spacing: 1.4,
          groups: _groupsWith(
            id: NowPlayingLayoutGroupId.playback,
            axis: StudioLayoutAxis.horizontal,
          ),
        ),
        props: <String, Map<String, Object?>>{
          NowPlayingComponentId.metadata: <String, Object?>{'visible': true},
          NowPlayingComponentId.volume: <String, Object?>{'scale': 1.0},
          NowPlayingComponentId.queueButton: <String, Object?>{'visible': true},
        },
      );
      final StudioPersonalization personalization = StudioPersonalization(
        profiles: <StudioPlatform, StudioPlatformProfile>{
          StudioPlatform.android: StudioPlatformProfile.defaults().copyWith(
            componentScopes: <String, StudioComponentScopeConfig>{
              NowPlayingComponentCatalog.scopeId: androidScope,
            },
          ),
          StudioPlatform.windows: StudioPlatformProfile.defaults().copyWith(
            componentScopes: <String, StudioComponentScopeConfig>{
              NowPlayingComponentCatalog.scopeId: windowsScope,
            },
          ),
        },
      );

      final StudioComponentScopeConfig androidProfile = personalization
          .profileFor(StudioPlatform.android)
          .activeNowPlayingComponents;
      await _pumpPreview(
        tester,
        scope: androidProfile,
        platform: StudioPlatform.android,
        size: const Size(393, 852),
      );
      expect(tester.takeException(), isNull);
      expect(tester.widget(find.byKey(_layoutKey)), isA<Column>());
      expect(_componentKey(NowPlayingComponentId.metadata), findsNothing);
      expect(find.byKey(_queueKey), findsNothing);
      expect(
        tester
            .widget<Transform>(find.byKey(_volumeScaleKey))
            .transform
            .getMaxScaleOnAxis(),
        closeTo(1.2, 0.001),
      );

      final StudioComponentScopeConfig windowsProfile = personalization
          .profileFor(StudioPlatform.windows)
          .activeNowPlayingComponents;
      await _pumpPreview(
        tester,
        scope: windowsProfile,
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);
      expect(tester.widget(find.byKey(_layoutKey)), isA<Wrap>());
      expect(_componentKey(NowPlayingComponentId.metadata), findsOneWidget);
      expect(find.byKey(_queueKey), findsOneWidget);
      expect(
        tester
            .widget<Transform>(find.byKey(_volumeScaleKey))
            .transform
            .getMaxScaleOnAxis(),
        closeTo(1.0, 0.001),
      );
    });
  });

  group('layout predeterminado y personalizado (VISUAL-03D)', () {
    testWidgets('sin overrides usa la composición clásica con panel y sin '
        'volumen inline', (WidgetTester tester) async {
      addTearDown(() => _resetView(tester));
      await _pumpPreview(
        tester,
        scope: _scope(),
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);

      expect(find.byKey(_classicKey), findsOneWidget);
      expect(find.byKey(_customKey), findsNothing);
      expect(find.byKey(_layoutKey), findsOneWidget);
      expect(tester.widget(find.byKey(_layoutKey)), isA<Column>());
      expect(_groupKey(NowPlayingLayoutGroupId.playback), findsNothing);
      expect(find.byKey(_controlPanelKey), findsOneWidget);
      expect(find.byKey(_transportRowKey), findsOneWidget);
      expect(find.byKey(_bottomRowKey), findsOneWidget);
      expect(_componentKey(NowPlayingComponentId.volume), findsNothing);
      expect(find.byKey(_volumeRailKey), findsNothing);

      final Finder artwork = _componentKey(NowPlayingComponentId.artwork);
      final Finder title = _componentKey(NowPlayingComponentId.title);
      final Finder artist = _componentKey(NowPlayingComponentId.artist);
      final Finder metadata = _componentKey(NowPlayingComponentId.metadata);
      final Finder origin = _componentKey(NowPlayingComponentId.originBadge);
      final Finder lyrics = _componentKey(NowPlayingComponentId.lyricsPeek);
      final Finder progress = _componentKey(NowPlayingComponentId.progress);
      final Finder transport = find.byKey(_transportRowKey);
      final Finder secondary = _componentKey(
        NowPlayingComponentId.secondaryInfo,
      );

      final List<Finder> verticalOrder = <Finder>[
        artwork,
        title,
        artist,
        metadata,
        origin,
        lyrics,
        progress,
        transport,
        secondary,
      ];
      for (int i = 0; i < verticalOrder.length - 1; i++) {
        expect(
          tester.getRect(verticalOrder[i]).bottom,
          lessThanOrEqualTo(tester.getRect(verticalOrder[i + 1]).top + 0.5),
          reason: 'orden vertical entre $i y ${i + 1}',
        );
      }

      final Rect panel = tester.getRect(find.byKey(_controlPanelKey));
      for (final Finder child in <Finder>[
        progress,
        transport,
        find.byKey(_bottomRowKey),
      ]) {
        final Rect rect = tester.getRect(child);
        expect(rect.left, greaterThanOrEqualTo(panel.left - 0.5));
        expect(rect.right, lessThanOrEqualTo(panel.right + 0.5));
        expect(rect.top, greaterThanOrEqualTo(panel.top - 0.5));
        expect(rect.bottom, lessThanOrEqualTo(panel.bottom + 0.5));
      }
    });

    testWidgets('modo predeterminado: transporte en fila horizontal con '
        'orden real', (WidgetTester tester) async {
      addTearDown(() => _resetView(tester));
      await _pumpPreview(
        tester,
        scope: _scope(),
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);

      final Row row = tester.widget<Row>(find.byKey(_transportRowKey));
      expect(row.mainAxisAlignment, MainAxisAlignment.spaceEvenly);
      expect(row.crossAxisAlignment, CrossAxisAlignment.center);

      final Rect shuffle = tester.getRect(
        _componentKey(NowPlayingComponentId.transportShuffle),
      );
      final Rect previous = tester.getRect(
        _componentKey(NowPlayingComponentId.transportPrevious),
      );
      final Rect play = tester.getRect(
        _componentKey(NowPlayingComponentId.transportPlayPause),
      );
      final Rect next = tester.getRect(
        _componentKey(NowPlayingComponentId.transportNext),
      );
      final Rect repeat = tester.getRect(
        _componentKey(NowPlayingComponentId.transportRepeat),
      );

      expect(shuffle.left, lessThan(previous.left));
      expect(previous.left, lessThan(play.left));
      expect(play.left, lessThan(next.left));
      expect(next.left, lessThan(repeat.left));
      for (final Rect rect in <Rect>[shuffle, previous, next, repeat]) {
        expect((rect.center.dy - play.center.dy).abs(), lessThan(2));
      }
    });

    testWidgets('modo predeterminado: cola y favorito en fila spaceBetween', (
      WidgetTester tester,
    ) async {
      addTearDown(() => _resetView(tester));
      await _pumpPreview(
        tester,
        scope: _scope(),
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);

      final Row row = tester.widget<Row>(
        find
            .descendant(
              of: find.byKey(_bottomRowKey),
              matching: find.byType(Row),
            )
            .first,
      );
      expect(row.mainAxisAlignment, MainAxisAlignment.spaceBetween);
      expect(row.crossAxisAlignment, CrossAxisAlignment.center);

      final Rect queue = tester.getRect(
        _componentKey(NowPlayingComponentId.queueButton),
      );
      final Rect favorite = tester.getRect(
        _componentKey(NowPlayingComponentId.favoriteButton),
      );
      final Rect rowRect = tester.getRect(find.byKey(_bottomRowKey));
      expect((queue.center.dy - favorite.center.dy).abs(), lessThan(1));
      expect(queue.left, lessThan(favorite.left));
      expect(queue.center.dx, lessThan(rowRect.center.dx));
      expect(favorite.center.dx, greaterThan(rowRect.center.dx));
      expect((queue.left - rowRect.left).abs(), closeTo(4, 0.5));
      expect((rowRect.right - favorite.right).abs(), closeTo(4, 0.5));
    });

    testWidgets('modo predeterminado: el volumen no está en la pantalla '
        'principal', (WidgetTester tester) async {
      addTearDown(() => _resetView(tester));
      await _pumpPreview(
        tester,
        scope: _scope(),
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);

      expect(_componentKey(NowPlayingComponentId.volume), findsNothing);
      expect(find.byKey(_volumeRailKey), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(_frameKey),
          matching: find.byIcon(Icons.volume_up_rounded),
        ),
        findsNothing,
      );
      expect(
        _componentKey(NowPlayingComponentId.secondaryInfo),
        findsOneWidget,
      );
      expect(find.text('Más del artista'), findsOneWidget);
    });

    testWidgets('con overrides: layout por grupos y propiedades conservadas', (
      WidgetTester tester,
    ) async {
      addTearDown(() => _resetView(tester));
      final StudioComponentScopeConfig scope = _scope(
        layout: _layout(spacing: 1.4),
        props: <String, Map<String, Object?>>{
          NowPlayingComponentId.metadata: <String, Object?>{'visible': false},
          NowPlayingComponentId.volume: <String, Object?>{
            'scale': 1.2,
            'opacity': 0.6,
          },
        },
      );
      await _pumpPreview(
        tester,
        scope: scope,
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);

      expect(find.byKey(_customKey), findsOneWidget);
      expect(find.byKey(_classicKey), findsNothing);
      expect(_groupKey(NowPlayingLayoutGroupId.playback), findsOneWidget);
      expect(_groupKey(NowPlayingLayoutGroupId.actions), findsOneWidget);
      expect(_groupKey(NowPlayingLayoutGroupId.secondary), findsOneWidget);
      expect(tester.widget(find.byKey(_layoutKey)), isA<Column>());
      expect(find.byKey(_transportRowKey), findsNothing);
      expect(find.byKey(_bottomRowKey), findsNothing);
      expect(find.byKey(_controlPanelKey), findsNothing);
      expect(_componentKey(NowPlayingComponentId.metadata), findsNothing);

      expect(_componentKey(NowPlayingComponentId.volume), findsOneWidget);
      expect(find.byKey(_volumeRailKey), findsOneWidget);
      expect(
        tester
            .widget<Transform>(find.byKey(_volumeScaleKey))
            .transform
            .getMaxScaleOnAxis(),
        closeTo(1.2, 0.001),
      );
      expect(
        tester.widget<Opacity>(find.byKey(_volumeOpacityKey)).opacity,
        closeTo(0.6, 0.001),
      );
    });

    testWidgets('transporte vertical cuando el usuario configura overrides', (
      WidgetTester tester,
    ) async {
      addTearDown(() => _resetView(tester));
      await _pumpPreview(
        tester,
        scope: _scope(layout: _layout(spacing: 1.2)),
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);

      expect(find.byKey(_customKey), findsOneWidget);
      expect(find.byKey(_transportRowKey), findsNothing);
      expect(
        tester.widget(_groupKey(NowPlayingLayoutGroupId.playback)),
        isA<Column>(),
      );
      final Rect previous = tester.getRect(
        _componentKey(NowPlayingComponentId.transportPrevious),
      );
      final Rect play = tester.getRect(
        _componentKey(NowPlayingComponentId.transportPlayPause),
      );
      final Rect next = tester.getRect(
        _componentKey(NowPlayingComponentId.transportNext),
      );
      expect(previous.bottom, lessThanOrEqualTo(play.top + 0.5));
      expect(play.bottom, lessThanOrEqualTo(next.top + 0.5));
      expect((previous.center.dx - play.center.dx).abs(), lessThan(1.5));
      expect((next.center.dx - play.center.dx).abs(), lessThan(1.5));
    });

    testWidgets('cambio en vivo entre layout predeterminado y personalizado', (
      WidgetTester tester,
    ) async {
      addTearDown(() => _resetView(tester));
      await _pumpStudioScreen(tester, size: const Size(1280, 720));
      expect(tester.takeException(), isNull);
      expect(find.byKey(_classicKey), findsOneWidget);
      expect(find.byKey(_customKey), findsNothing);
      expect(tester.widget(find.byKey(_layoutKey)), isA<Column>());
      expect(find.byKey(_transportRowKey), findsOneWidget);
      expect(_componentKey(NowPlayingComponentId.volume), findsNothing);

      final Finder mode = find.byKey(const ValueKey<String>('studio-mode'));
      await _scrollUntilFound(tester, mode);
      final Rect modeRect = tester.getRect(mode);
      await tester.tapAt(
        modeRect.topLeft + Offset(modeRect.width * 0.75, modeRect.height / 2),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final Finder axis = find.byKey(
        const ValueKey<String>('studio-layout-axis'),
      );
      await _scrollUntilFound(tester, axis);
      final Finder horizontal = find.text('Horizontal').last;
      await tester.ensureVisible(horizontal);
      await tester.pumpAndSettle();
      await tester.tap(horizontal);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(_customKey), findsOneWidget);
      expect(find.byKey(_classicKey), findsNothing);
      expect(tester.widget(find.byKey(_layoutKey)), isA<Wrap>());
      expect(_componentKey(NowPlayingComponentId.volume), findsOneWidget);
      expect(find.byKey(_transportRowKey), findsNothing);

      final Finder vertical = find.text('Vertical').last;
      await tester.ensureVisible(vertical);
      await tester.pumpAndSettle();
      await tester.tap(vertical);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(_classicKey), findsOneWidget);
      expect(find.byKey(_customKey), findsNothing);
      expect(tester.widget(find.byKey(_layoutKey)), isA<Column>());
      expect(_componentKey(NowPlayingComponentId.volume), findsNothing);
      expect(find.byKey(_transportRowKey), findsOneWidget);
    });

    testWidgets('perfiles Android y Windows aislados entre modo clásico y '
        'personalizado', (WidgetTester tester) async {
      addTearDown(() => _resetView(tester));
      final StudioComponentScopeConfig androidScope = _scope();
      final StudioComponentScopeConfig windowsScope = _scope(
        layout: _layout(spacing: 1.4),
        props: <String, Map<String, Object?>>{
          NowPlayingComponentId.volume: <String, Object?>{'scale': 1.2},
        },
      );
      final StudioPersonalization personalization = StudioPersonalization(
        profiles: <StudioPlatform, StudioPlatformProfile>{
          StudioPlatform.android: StudioPlatformProfile.defaults().copyWith(
            componentScopes: <String, StudioComponentScopeConfig>{
              NowPlayingComponentCatalog.scopeId: androidScope,
            },
          ),
          StudioPlatform.windows: StudioPlatformProfile.defaults().copyWith(
            componentScopes: <String, StudioComponentScopeConfig>{
              NowPlayingComponentCatalog.scopeId: windowsScope,
            },
          ),
        },
      );

      final StudioComponentScopeConfig androidProfile = personalization
          .profileFor(StudioPlatform.android)
          .activeNowPlayingComponents;
      await _pumpPreview(
        tester,
        scope: androidProfile,
        platform: StudioPlatform.android,
        size: const Size(393, 852),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(_classicKey), findsOneWidget);
      expect(find.byKey(_customKey), findsNothing);
      expect(_groupKey(NowPlayingLayoutGroupId.playback), findsNothing);
      expect(find.byKey(_transportRowKey), findsOneWidget);
      expect(_componentKey(NowPlayingComponentId.volume), findsNothing);

      final StudioComponentScopeConfig windowsProfile = personalization
          .profileFor(StudioPlatform.windows)
          .activeNowPlayingComponents;
      await _pumpPreview(
        tester,
        scope: windowsProfile,
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(_customKey), findsOneWidget);
      expect(find.byKey(_classicKey), findsNothing);
      expect(_groupKey(NowPlayingLayoutGroupId.playback), findsOneWidget);
      expect(find.byKey(_transportRowKey), findsNothing);
      expect(_componentKey(NowPlayingComponentId.volume), findsOneWidget);
      expect(
        tester
            .widget<Transform>(find.byKey(_volumeScaleKey))
            .transform
            .getMaxScaleOnAxis(),
        closeTo(1.2, 0.001),
      );
    });

    testWidgets('modo clásico respeta visibilidad y orden de componentes', (
      WidgetTester tester,
    ) async {
      addTearDown(() => _resetView(tester));
      final Map<String, Map<String, Object?>> hidden =
          <String, Map<String, Object?>>{
            for (final String id in <String>[
              NowPlayingComponentId.metadata,
              NowPlayingComponentId.originBadge,
              NowPlayingComponentId.lyricsPeek,
              NowPlayingComponentId.transportShuffle,
              NowPlayingComponentId.transportRepeat,
              NowPlayingComponentId.queueButton,
              NowPlayingComponentId.favoriteButton,
              NowPlayingComponentId.volume,
              NowPlayingComponentId.secondaryInfo,
            ])
              id: <String, Object?>{'visible': false},
            NowPlayingComponentId.artwork: <String, Object?>{'visible': false},
            NowPlayingComponentId.progress: <String, Object?>{'visible': false},
            NowPlayingComponentId.transportPlayPause: <String, Object?>{
              'visible': false,
            },
          };
      await _pumpPreview(
        tester,
        scope: _scope(props: hidden),
        platform: StudioPlatform.windows,
        size: const Size(1280, 720),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(_classicKey), findsOneWidget);

      for (final String id in <String>[
        NowPlayingComponentId.metadata,
        NowPlayingComponentId.originBadge,
        NowPlayingComponentId.lyricsPeek,
        NowPlayingComponentId.transportShuffle,
        NowPlayingComponentId.transportRepeat,
        NowPlayingComponentId.queueButton,
        NowPlayingComponentId.favoriteButton,
        NowPlayingComponentId.volume,
        NowPlayingComponentId.secondaryInfo,
      ]) {
        expect(_componentKey(id), findsNothing, reason: id);
      }
      for (final String id in <String>[
        NowPlayingComponentId.artwork,
        NowPlayingComponentId.title,
        NowPlayingComponentId.artist,
        NowPlayingComponentId.progress,
        NowPlayingComponentId.transportPrevious,
        NowPlayingComponentId.transportPlayPause,
        NowPlayingComponentId.transportNext,
      ]) {
        expect(_componentKey(id), findsOneWidget, reason: id);
      }

      final Rect previous = tester.getRect(
        _componentKey(NowPlayingComponentId.transportPrevious),
      );
      final Rect play = tester.getRect(
        _componentKey(NowPlayingComponentId.transportPlayPause),
      );
      final Rect next = tester.getRect(
        _componentKey(NowPlayingComponentId.transportNext),
      );
      expect(previous.left, lessThan(play.left));
      expect(play.left, lessThan(next.left));

      final double artworkBottom = tester
          .getRect(_componentKey(NowPlayingComponentId.artwork))
          .bottom;
      final double titleTop = tester
          .getRect(_componentKey(NowPlayingComponentId.title))
          .top;
      final double artistTop = tester
          .getRect(_componentKey(NowPlayingComponentId.artist))
          .top;
      final double progressTop = tester
          .getRect(_componentKey(NowPlayingComponentId.progress))
          .top;
      final double transportTop = tester
          .getRect(find.byKey(_transportRowKey))
          .top;
      expect(artworkBottom, lessThanOrEqualTo(titleTop + 0.5));
      expect(titleTop, lessThan(artistTop));
      expect(artistTop, lessThan(progressTop));
      expect(progressTop, lessThan(transportTop));
    });

    const List<(String, Size, StudioPlatform)> resolutions =
        <(String, Size, StudioPlatform)>[
          ('android 320x568', Size(320, 568), StudioPlatform.android),
          ('android 360x640', Size(360, 640), StudioPlatform.android),
          ('android 393x852', Size(393, 852), StudioPlatform.android),
          ('android 432x960', Size(432, 960), StudioPlatform.android),
          ('windows 800x420', Size(800, 420), StudioPlatform.windows),
          ('windows 800x600', Size(800, 600), StudioPlatform.windows),
          ('windows 1024x768', Size(1024, 768), StudioPlatform.windows),
          ('windows 1280x720', Size(1280, 720), StudioPlatform.windows),
        ];

    for (final (String label, Size size, StudioPlatform platform)
        in resolutions) {
      testWidgets('$label: modo clásico sin RenderFlex ni overflows', (
        WidgetTester tester,
      ) async {
        addTearDown(() => _resetView(tester));
        await _pumpPreview(
          tester,
          scope: _scope(),
          platform: platform,
          size: size,
        );
        expect(tester.takeException(), isNull);
        expect(find.byKey(_classicKey), findsOneWidget);
        expect(find.byKey(_transportRowKey), findsOneWidget);
        expect(_componentKey(NowPlayingComponentId.volume), findsNothing);

        await _pumpPreview(
          tester,
          scope: _scope(),
          platform: platform,
          size: size,
          title: _longTitle,
          artist: _longArtist,
        );
        expect(tester.takeException(), isNull);
        expect(find.byKey(_classicKey), findsOneWidget);
        expect(find.byKey(_transportRowKey), findsOneWidget);
      });
    }
  });
}
