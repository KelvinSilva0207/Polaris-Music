import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../constants/app_constants.dart';
import '../services/settings_service.dart';
import '../theme/app_theme_config.dart';
import '../theme/compact_style_config.dart';
import '../theme/typography_config.dart';
import '../utils/logger.dart';
import 'studio_component_editor_service.dart';
import 'studio_component_config.dart';
import 'studio_personalization.dart';
import 'studio_platform.dart';

/// Central persistence for Polaris Studio personalization.
///
/// - Stores a single versioned JSON blob in [SettingsService] (no parallel
///   preference infrastructure).
/// - Keeps one isolated [StudioPlatformProfile] per [StudioPlatform].
/// - Migrates legacy unassigned theme/typography/compact keys to the current
///   platform only, preserving existing visuals.
/// - Tolerates missing/invalid/corrupt JSON by falling back to defaults.
class StudioPersonalizationService {
  StudioPersonalizationService(this._settings);

  static const String _tag = 'Studio';

  final SettingsService _settings;
  StudioPersonalization _state = StudioPersonalization.defaults();
  bool _loaded = false;

  bool get isLoaded => _loaded;
  StudioPersonalization get state => _state;

  /// Resolves the runtime platform to a supported Studio platform.
  /// Returns null on unsupported platforms (no ambiguous "active" fallback).
  StudioPlatform? resolveCurrentPlatform() {
    if (kIsWeb) return null;
    if (Platform.isAndroid) return StudioPlatform.android;
    if (Platform.isWindows) return StudioPlatform.windows;
    return null;
  }

  /// Current platform profile, or defaults when the platform is unsupported.
  StudioPlatformProfile currentProfileOrDefaults() {
    final StudioPlatform? platform = resolveCurrentPlatform();
    if (platform == null) return StudioPlatformProfile.defaults();
    return profileFor(platform);
  }

  StudioPlatformProfile profileFor(StudioPlatform platform) {
    _ensureLoaded();
    return _state.profileFor(platform);
  }

  /// Loads personalization, migrating legacy keys when needed.
  ///
  /// Safe to call multiple times; subsequent calls are cheap.
  Future<void> load() async {
    if (_loaded) return;
    _ensureSettingsLoaded();

    final String? raw = _settings.getString(
      AppConstants.keyStudioPersonalization,
    );
    if (raw != null && raw.trim().isNotEmpty) {
      _state = _decodeOrRecover(raw);
      _state = _adoptLegacyUnassignedForCurrentPlatform(_state);
      _loaded = true;
      await _persistIfNeeded(raw);
      return;
    }

    // No studio blob: build from legacy keys (unassigned legacy migration).
    final StudioPlatformProfile legacy = _readLegacyProfile();
    final StudioPlatform? current = resolveCurrentPlatform();
    if (current == null) {
      // Unsupported platform: keep legacy as unassigned only, do not guess.
      _state = StudioPersonalization(
        profiles: const <StudioPlatform, StudioPlatformProfile>{},
        legacyUnassigned: legacy,
      );
    } else {
      _state = StudioPersonalization(
        profiles: <StudioPlatform, StudioPlatformProfile>{current: legacy},
      );
    }
    _loaded = true;
    await _persist(force: true);
  }

  Future<void> saveProfile(
    StudioPlatform platform,
    StudioPlatformProfile profile,
  ) async {
    _ensureLoaded();
    final StudioPlatformProfile previous = _state.profileFor(platform);
    if (previous == profile && _state.hasExplicitProfile(platform)) {
      return;
    }
    _state = _state.withProfile(platform, profile);
    await _persist();
  }

  // ---- Studio 06: perfiles con nombre por plataforma ----

  /// Guarda el scope editado en el perfil activo (o en [profileId]).
  Future<void> saveNowPlayingScope(
    StudioPlatform platform,
    StudioComponentScopeConfig scope, {
    String profileId = StudioNamedProfile.defaultId,
  }) async {
    _ensureLoaded();
    final StudioPlatformProfile current = _state.profileFor(platform);
    final StudioComponentScopeConfig normalized = _normalizeScope(scope);
    await saveProfile(
      platform,
      current.withActiveScope(normalized, profileId: profileId),
    );
  }

  Future<StudioNamedProfile> createNowPlayingProfile(
    StudioPlatform platform,
    String name, {
    StudioComponentScopeConfig? scope,
  }) async {
    _ensureLoaded();
    final StudioPlatformProfile current = _state.profileFor(platform);
    final StudioNamedProfile created = StudioNamedProfile(
      id: 'profile_${DateTime.now().microsecondsSinceEpoch}',
      name: _uniqueProfileName(current, name),
      scope: _normalizeScope(scope ?? current.activeNowPlayingComponents),
    );
    await _commitProfiles(platform, <StudioNamedProfile>[
      ...current.namedProfiles,
      created,
    ], activeId: created.id);
    return created;
  }

  Future<StudioNamedProfile> duplicateNowPlayingProfile(
    StudioPlatform platform,
    String profileId,
  ) async {
    _ensureLoaded();
    final StudioPlatformProfile current = _state.profileFor(platform);
    final StudioComponentScopeConfig source =
        profileId == StudioNamedProfile.defaultId
        ? current.nowPlayingComponents
        : current.namedProfile(profileId)?.scope ??
              current.nowPlayingComponents;
    final String baseName = current.profileName(profileId);
    final StudioNamedProfile copy = StudioNamedProfile(
      id: 'profile_${DateTime.now().microsecondsSinceEpoch}',
      name: _uniqueProfileName(current, '$baseName (copia)'),
      scope: _normalizeScope(source),
    );
    await _commitProfiles(platform, <StudioNamedProfile>[
      ...current.namedProfiles,
      copy,
    ], activeId: copy.id);
    return copy;
  }

  Future<void> renameNowPlayingProfile(
    StudioPlatform platform,
    String profileId,
    String name,
  ) async {
    _ensureLoaded();
    final StudioPlatformProfile current = _state.profileFor(platform);
    final String clean = name.trim();
    if (clean.isEmpty) return;
    if (profileId == StudioNamedProfile.defaultId) {
      await saveProfile(
        platform,
        current.copyWith(
          defaultProfileName: _uniqueProfileName(current, clean),
        ),
      );
      return;
    }
    if (current.namedProfile(profileId) == null) return;
    await _commitProfiles(platform, <StudioNamedProfile>[
      for (final StudioNamedProfile profile in current.namedProfiles)
        profile.id == profileId
            ? profile.copyWith(
                name: _uniqueProfileName(current, clean, exceptId: profileId),
              )
            : profile,
    ]);
  }

  Future<void> deleteNowPlayingProfile(
    StudioPlatform platform,
    String profileId,
  ) async {
    _ensureLoaded();
    final StudioPlatformProfile current = _state.profileFor(platform);
    if (profileId == StudioNamedProfile.defaultId) return;
    await _commitProfiles(
      platform,
      current.namedProfiles
          .where((StudioNamedProfile p) => p.id != profileId)
          .toList(growable: false),
      activeId: current.activeProfileId == profileId
          ? StudioNamedProfile.defaultId
          : null,
    );
  }

  Future<void> activateNowPlayingProfile(
    StudioPlatform platform,
    String profileId,
  ) async {
    _ensureLoaded();
    final StudioPlatformProfile current = _state.profileFor(platform);
    if (profileId != StudioNamedProfile.defaultId &&
        current.namedProfile(profileId) == null) {
      return;
    }
    if (current.activeProfileId == profileId) return;
    await saveProfile(platform, current.withActiveProfile(profileId));
  }

  Future<void> _commitProfiles(
    StudioPlatform platform,
    List<StudioNamedProfile> profiles, {
    String? activeId,
  }) async {
    final StudioPlatformProfile current = _state.profileFor(platform);
    final StudioPlatformProfile next = current
        .withNamedProfiles(profiles)
        .withActiveProfile(activeId ?? current.activeProfileId);
    await saveProfile(platform, next);
  }

  StudioComponentScopeConfig _normalizeScope(StudioComponentScopeConfig scope) {
    final StudioComponentScopeConfig normalized =
        const StudioComponentEditorService().normalizedScope(scope);
    return normalized.copyWith(layout: normalized.layout.sanitized);
  }

  String _uniqueProfileName(
    StudioPlatformProfile profile,
    String raw, {
    String? exceptId,
  }) {
    final String base = raw.trim().isEmpty ? 'Mi perfil' : raw.trim();
    final Set<String> used = <String>{
      profile.defaultProfileName,
      for (final StudioNamedProfile p in profile.namedProfiles)
        if (p.id != exceptId) p.name,
    };
    if (!used.contains(base)) return base;
    int suffix = 2;
    while (used.contains('$base ($suffix)')) {
      suffix++;
    }
    return '$base ($suffix)';
  }

  Future<void> resetPlatform(StudioPlatform platform) async {
    _ensureLoaded();
    final StudioPlatformProfile current = _state.profileFor(platform);
    // Preserve saved theme profiles (same semantics as legacy reset, which
    // kept keyThemeProfiles). Reset active visual config only.
    final StudioPlatformProfile reset = StudioPlatformProfile.defaults()
        .copyWith(themeProfiles: current.themeProfiles, extra: current.extra);
    if (current == reset && _state.hasExplicitProfile(platform)) {
      return;
    }
    _state = _state.withProfile(platform, reset);
    await _persist();

    // Keep legacy keys in sync for the current platform so older code paths
    // and backups see the reset state.
    final StudioPlatform? currentPlatform = resolveCurrentPlatform();
    if (currentPlatform == platform) {
      await _settings.setString(
        AppConstants.keyThemeConfig,
        jsonEncode(reset.theme.toJson()),
      );
      await _settings.setString(
        AppConstants.keyAccentColor,
        _hex(reset.theme.accent),
      );
      await _settings.setString(
        AppConstants.keyTypography,
        jsonEncode(reset.typography.toJson()),
      );
      await _settings.setString(
        AppConstants.keyCompactIslandStyle,
        jsonEncode(reset.compactStyleFor(CompactSurface.island).toJson()),
      );
      await _settings.setString(
        AppConstants.keyCompactMiniStyle,
        jsonEncode(reset.compactStyleFor(CompactSurface.mini).toJson()),
      );
      await _settings.setString(
        AppConstants.keyCompactPhoneStyle,
        jsonEncode(reset.compactStyleFor(CompactSurface.phone).toJson()),
      );
      await _settings.setString(
        AppConstants.keyCompactPlayerStyle,
        jsonEncode(reset.compactStyleFor(CompactSurface.player).toJson()),
      );
      // themeProfiles intentionally preserved (not reset).
    }
  }

  Future<void> resetAll() async {
    _ensureLoaded();
    final StudioPersonalization defaults = StudioPersonalization.defaults();
    if (_state == defaults) return;
    _state = defaults;
    await _persist(force: true);
  }

  /// Re-reads from settings (used after external settings mutations/imports).
  Future<void> reload() async {
    _loaded = false;
    await load();
  }

  /// After importing legacy-only backups, adopt legacy keys into the current
  /// platform profile so Studio stays the source of truth.
  Future<void> syncCurrentPlatformFromLegacySettings() async {
    _ensureLoaded();
    final StudioPlatform? platform = resolveCurrentPlatform();
    if (platform == null) return;
    final StudioPlatformProfile legacy = _readLegacyProfile();
    _state = _state
        .withProfile(platform, legacy)
        .copyWith(clearLegacyUnassigned: true);
    await _persist(force: true);
  }

  StudioPersonalization _decodeOrRecover(String raw) {
    try {
      final Object? decoded = jsonDecode(raw);
      return StudioPersonalization.fromJson(decoded);
    } catch (error) {
      AppLog.w(
        _tag,
        'Personalización Studio inválida; se usan valores base',
        error,
      );
      return StudioPersonalization.defaults();
    }
  }

  StudioPersonalization _adoptLegacyUnassignedForCurrentPlatform(
    StudioPersonalization value,
  ) {
    final StudioPlatformProfile? legacy = value.legacyUnassigned;
    if (legacy == null) return value;
    final StudioPlatform? current = resolveCurrentPlatform();
    if (current == null) return value;
    if (value.hasExplicitProfile(current)) {
      // Current platform already has explicit config; discard unassigned marker.
      return value.copyWith(clearLegacyUnassigned: true);
    }
    return value.copyWith(
      profiles: <StudioPlatform, StudioPlatformProfile>{
        ...value.profiles,
        current: legacy,
      },
      clearLegacyUnassigned: true,
    );
  }

  StudioPlatformProfile _readLegacyProfile() {
    final AppThemeConfig theme = _readLegacyTheme();
    final List<CustomThemeProfile> profiles = _readLegacyThemeProfiles();
    final TypographyConfig typography = _readLegacyTypography();
    final Map<CompactSurface, CompactStyleConfig> compact =
        <CompactSurface, CompactStyleConfig>{
          for (final CompactSurface surface in CompactSurface.values)
            surface: _readLegacyCompact(surface),
        };
    return StudioPlatformProfile(
      theme: theme,
      themeProfiles: profiles,
      typography: typography,
      compactStyles: compact,
    );
  }

  AppThemeConfig _readLegacyTheme() {
    final String? raw = _settings.getString(AppConstants.keyThemeConfig);
    if (raw != null && raw.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is Map<Object?, Object?>) {
          return AppThemeConfig.fromJson(decoded.cast<String, Object?>());
        }
      } catch (error) {
        AppLog.w(_tag, 'Tema legacy inválido; se usa base', error);
      }
    }
    // Legacy accent migration (kept from ThemeController behavior).
    final int? accentValue = _parseAccent(
      _settings.getString(AppConstants.keyAccentColor),
    );
    if (accentValue != null) {
      try {
        return AppThemeConfig.defaults.copyWith(accent: Color(accentValue));
      } catch (_) {}
    }
    return AppThemeConfig.defaults;
  }

  List<CustomThemeProfile> _readLegacyThemeProfiles() {
    final String? raw = _settings.getString(AppConstants.keyThemeProfiles);
    if (raw == null || raw.isEmpty) return const <CustomThemeProfile>[];
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return const <CustomThemeProfile>[];
      return decoded
          .whereType<Map<Object?, Object?>>()
          .map(
            (Map<Object?, Object?> e) =>
                CustomThemeProfile.fromJson(e.cast<String, Object?>()),
          )
          .toList(growable: false);
    } catch (error) {
      AppLog.w(_tag, 'Perfiles de tema legacy inválidos; se omiten', error);
      return const <CustomThemeProfile>[];
    }
  }

  TypographyConfig _readLegacyTypography() {
    final String? raw = _settings.getString(AppConstants.keyTypography);
    if (raw == null || raw.isEmpty) return TypographyConfig.defaults;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<Object?, Object?>) {
        return TypographyConfig.fromJson(decoded.cast<String, Object?>());
      }
    } catch (error) {
      AppLog.w(_tag, 'Tipografía legacy inválida; se usa base', error);
    }
    return TypographyConfig.defaults;
  }

  CompactStyleConfig _readLegacyCompact(CompactSurface surface) {
    final String key = switch (surface) {
      CompactSurface.island => AppConstants.keyCompactIslandStyle,
      CompactSurface.mini => AppConstants.keyCompactMiniStyle,
      CompactSurface.phone => AppConstants.keyCompactPhoneStyle,
      CompactSurface.player => AppConstants.keyCompactPlayerStyle,
    };
    final String? raw = _settings.getString(key);
    if (raw == null || raw.isEmpty) {
      return CompactStyleConfig.defaultsFor(surface);
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map<Object?, Object?>) {
        return CompactStyleConfig.fromJson(
          decoded.cast<String, Object?>(),
          surface: surface,
        );
      }
    } catch (error) {
      AppLog.w(
        _tag,
        'Estilo compacto legacy inválido (${surface.name})',
        error,
      );
    }
    return CompactStyleConfig.defaultsFor(surface);
  }

  Future<void> _persistIfNeeded(String originalRaw) async {
    final String normalized = StudioPersonalization.encode(_state);
    if (normalized == originalRaw) return;
    await _settings.setString(
      AppConstants.keyStudioPersonalization,
      normalized,
    );
  }

  static int? _parseAccent(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final String digits = raw.startsWith('0x') ? raw.substring(2) : raw;
    return int.tryParse(digits, radix: 16);
  }

  static String _hex(Color color) =>
      '0x${color.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';

  Future<void> _persist({bool force = false}) async {
    final String encoded = StudioPersonalization.encode(_state);
    final String? existing = _settings.getString(
      AppConstants.keyStudioPersonalization,
    );
    if (!force && existing == encoded) return;
    await _settings.setString(AppConstants.keyStudioPersonalization, encoded);
  }

  void _ensureSettingsLoaded() {
    if (_settings.isLoaded) return;
    // SettingsService.load() is called during DI bootstrap; if this happens
    // earlier in tests, callers should await load() on settings first.
    // We still read synchronously from cache/dao-backed service contract.
  }

  void _ensureLoaded() {
    if (_loaded) return;
    // Synchronous fallback for provider construction after bootstrap.
    // It performs migration in-memory; persistence will occur on next async op.
    _ensureSettingsLoaded();
    final String? raw = _settings.getString(
      AppConstants.keyStudioPersonalization,
    );
    if (raw != null && raw.trim().isNotEmpty) {
      _state = _adoptLegacyUnassignedForCurrentPlatform(_decodeOrRecover(raw));
      _loaded = true;
      return;
    }
    final StudioPlatform? current = resolveCurrentPlatform();
    final StudioPlatformProfile legacy = _readLegacyProfile();
    _state = current == null
        ? StudioPersonalization(
            profiles: const <StudioPlatform, StudioPlatformProfile>{},
            legacyUnassigned: legacy,
          )
        : StudioPersonalization(
            profiles: <StudioPlatform, StudioPlatformProfile>{current: legacy},
          );
    _loaded = true;
  }
}
