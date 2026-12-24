import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/app_constants.dart';
import '../di/service_locator.dart';
import '../services/font_service.dart';
import '../services/settings_service.dart';
import '../studio/studio_personalization_service.dart';
import '../studio/studio_platform.dart';
import '../theme/font_catalog.dart';
import '../theme/typography_config.dart';
import 'app_providers.dart';

/// Servicio de fuentes importadas (el registro real en el motor).
final fontServiceProvider = Provider<FontService>((ref) => sl<FontService>());

/// Fuentes importadas por el usuario. Reconstruye la tema al cambiar.
final fontLibraryProvider =
    StateNotifierProvider<FontLibraryController, List<ImportedFont>>((ref) {
      return FontLibraryController(ref.read(fontServiceProvider));
    });

class FontLibraryController extends StateNotifier<List<ImportedFont>> {
  FontLibraryController(this._service) : super(_service.fonts);

  final FontService _service;

  Future<ImportedFont> importFont(String path) async {
    final ImportedFont font = await _service.importFont(path);
    state = _service.fonts;
    return font;
  }

  Future<void> removeFont(String id) async {
    await _service.removeFont(id);
    state = _service.fonts;
  }
}

/// Tipografía global persistida (Polaris Studio: por plataforma).
final typographyProvider =
    StateNotifierProvider<TypographyController, TypographyConfig>((ref) {
      return TypographyController(
        ref.watch(settingsServiceProvider),
        ref.watch(studioPersonalizationServiceProvider),
      );
    });

class TypographyController extends StateNotifier<TypographyConfig> {
  TypographyController(this._settings, this._studio)
    : super(_studio.currentProfileOrDefaults().typography);

  final SettingsService _settings;
  final StudioPersonalizationService _studio;

  Future<void> setFamily(String familyId) =>
      _update(state.copyWith(familyId: familyId));

  Future<void> setScale(double scale) => _update(state.copyWith(scale: scale));

  Future<void> setHeadlineWeight(int weight) =>
      _update(state.copyWith(headlineWeight: weight));

  Future<void> setMetadataWeight(int weight) =>
      _update(state.copyWith(metadataWeight: weight));

  Future<void> setLyricsWeight(int weight) =>
      _update(state.copyWith(lyricsWeight: weight));

  Future<void> reset() => _update(TypographyConfig.defaults);

  Future<void> _update(TypographyConfig next) async {
    if (state == next) return;
    state = next;
    final StudioPlatform? platform = _studio.resolveCurrentPlatform();
    if (platform != null) {
      final profile = _studio.profileFor(platform);
      await _studio.saveProfile(platform, profile.copyWith(typography: next));
    }
    // Legacy key for compatibility/backup fallback.
    await _settings.setString(
      AppConstants.keyTypography,
      jsonEncode(next.toJson()),
    );
  }
}
