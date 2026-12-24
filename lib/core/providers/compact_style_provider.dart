import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/app_constants.dart';
import '../services/settings_service.dart';
import '../studio/studio_personalization_service.dart';
import '../studio/studio_platform.dart';
import '../theme/compact_style_config.dart';
import 'app_providers.dart';

/// Persiste y expone un diseño distinto para cada superficie compacta.
/// Polaris Studio: aislado por plataforma (android/windows).
class CompactStyleController
    extends StateNotifier<Map<CompactSurface, CompactStyleConfig>> {
  CompactStyleController(this._settings, this._studio)
    : super(_readAll(_studio));

  final SettingsService _settings;
  final StudioPersonalizationService _studio;

  static Map<CompactSurface, CompactStyleConfig> _readAll(
    StudioPersonalizationService studio,
  ) {
    final profile = studio.currentProfileOrDefaults();
    return <CompactSurface, CompactStyleConfig>{
      for (final CompactSurface surface in CompactSurface.values)
        surface: profile.compactStyleFor(surface),
    };
  }

  String keyFor(CompactSurface surface) => switch (surface) {
    CompactSurface.island => AppConstants.keyCompactIslandStyle,
    CompactSurface.mini => AppConstants.keyCompactMiniStyle,
    CompactSurface.phone => AppConstants.keyCompactPhoneStyle,
    CompactSurface.player => AppConstants.keyCompactPlayerStyle,
  };

  CompactStyleConfig styleOf(CompactSurface surface) =>
      state[surface] ?? CompactStyleConfig.defaultsFor(surface);

  Future<void> update(CompactSurface surface, CompactStyleConfig style) async {
    if (styleOf(surface) == style) return;
    state = <CompactSurface, CompactStyleConfig>{...state, surface: style};

    final StudioPlatform? platform = _studio.resolveCurrentPlatform();
    if (platform != null) {
      final profile = _studio.profileFor(platform);
      final Map<CompactSurface, CompactStyleConfig> compact =
          <CompactSurface, CompactStyleConfig>{
            ...profile.compactStyles,
            surface: style,
          };
      await _studio.saveProfile(
        platform,
        profile.copyWith(compactStyles: compact),
      );
    }
    // Clave legacy por superficie: la conservan backups y código anterior.
    await _settings.setString(keyFor(surface), jsonEncode(style.toJson()));
  }

  Future<void> updateWith(
    CompactSurface surface,
    CompactStyleConfig Function(CompactStyleConfig current) transform,
  ) => update(surface, transform(styleOf(surface)));

  Future<void> reset(CompactSurface surface) =>
      update(surface, CompactStyleConfig.defaultsFor(surface));

  Future<void> setAccent(CompactSurface surface, Color? color) =>
      updateWith(surface, (s) => s.copyWith(accent: color));

  Future<void> setBackground(CompactSurface surface, Color? color) =>
      updateWith(surface, (s) => s.copyWith(background: color));

  /// `null` vuelve a usar el acento de esta superficie.
  Future<void> setProgressColor(CompactSurface surface, Color? color) =>
      updateWith(surface, (s) => s.copyWith(progressColor: color));

  Future<void> setVolumeColor(CompactSurface surface, Color? color) =>
      updateWith(surface, (s) => s.copyWith(volumeColor: color));

  Future<void> setCardStyle(CompactSurface surface, CardStyle style) =>
      updateWith(surface, (s) => s.copyWith(cardStyle: style));

  /// `null` vuelve a usar la forma de carátula global.
  Future<void> setArtworkShape(CompactSurface surface, ArtworkShape? shape) =>
      updateWith(surface, (s) => s.copyWith(artworkShape: shape));

  Future<void> setCornerRadius(CompactSurface surface, double value) =>
      updateWith(surface, (s) => s.copyWith(cornerRadius: value.clamp(8, 56)));

  Future<void> setOpacity(CompactSurface surface, double value) =>
      updateWith(surface, (s) => s.copyWith(opacity: value.clamp(0.35, 1.0)));

  Future<void> setBlur(CompactSurface surface, double value) =>
      updateWith(surface, (s) => s.copyWith(blur: value.clamp(0, 32)));

  Future<void> setGlow(CompactSurface surface, bool value) =>
      updateWith(surface, (s) => s.copyWith(glow: value));

  /// `null` vuelve a heredar la tipografía global.
  Future<void> setFontFamily(CompactSurface surface, String? familyId) =>
      updateWith(surface, (s) => s.copyWith(fontFamilyId: familyId));

  /// `null` vuelve a heredar la escala global.
  Future<void> setFontScale(CompactSurface surface, double? scale) =>
      updateWith(
        surface,
        (s) => s.copyWith(fontScale: scale?.clamp(0.8, 1.4).toDouble()),
      );

  Future<void> setAutoHide(CompactSurface surface, bool value) =>
      updateWith(surface, (s) => s.copyWith(autoHide: value));

  Future<void> setAutoHideSeconds(CompactSurface surface, int value) =>
      updateWith(
        surface,
        (s) => s.copyWith(autoHideSeconds: value.clamp(2, 60)),
      );

  Future<void> setIslandPeekEdge(CompactSurface surface, IslandPeekEdge edge) =>
      updateWith(surface, (s) => s.copyWith(islandPeekEdge: edge));
}

final StateNotifierProvider<
  CompactStyleController,
  Map<CompactSurface, CompactStyleConfig>
>
compactStylesProvider =
    StateNotifierProvider<
      CompactStyleController,
      Map<CompactSurface, CompactStyleConfig>
    >((Ref ref) {
      return CompactStyleController(
        ref.watch(settingsServiceProvider),
        ref.watch(studioPersonalizationServiceProvider),
      );
    });

/// Atajo usado por las vistas y el editor de ajustes.
final ProviderFamily<CompactStyleConfig, CompactSurface> compactStyleProvider =
    Provider.family<CompactStyleConfig, CompactSurface>((
      Ref ref,
      CompactSurface surface,
    ) {
      return ref.watch(compactStylesProvider)[surface] ??
          CompactStyleConfig.defaultsFor(surface);
    });
