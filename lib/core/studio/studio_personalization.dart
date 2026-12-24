import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../theme/app_theme_config.dart';
import '../theme/compact_style_config.dart';
import '../theme/typography_config.dart';
import 'now_playing_component_catalog.dart';
import 'studio_component_config.dart';
import 'studio_platform.dart';

Map<String, Object?> _asObjectMap(Object? raw) {
  if (raw is Map<String, Object?>) return Map<String, Object?>.from(raw);
  if (raw is Map) {
    return raw.map((Object? k, Object? v) => MapEntry('$k', v));
  }
  return <String, Object?>{};
}

/// Nombre estable de un perfil de edición de Studio dentro de una plataforma.
///
/// El perfil `default` no se almacena dos veces: su configuración es siempre
/// el scope canónico `now_playing`, por lo que las personalizaciones antiguas
/// siguen siendo el perfil base sin migración destructiva.
@immutable
class StudioNamedProfile {
  const StudioNamedProfile({
    required this.id,
    required this.name,
    required this.scope,
  });

  static const String defaultId = 'default';
  static const String defaultName = 'Predeterminado';

  final String id;
  final String name;
  final StudioComponentScopeConfig scope;

  StudioNamedProfile copyWith({
    String? id,
    String? name,
    StudioComponentScopeConfig? scope,
  }) => StudioNamedProfile(
    id: id ?? this.id,
    name: name ?? this.name,
    scope: scope ?? this.scope,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'scope': scope.toJson(),
  };

  static StudioNamedProfile fromJson(Object? raw) {
    if (raw is! Map) {
      return StudioNamedProfile(
        id: defaultId,
        name: defaultName,
        scope: const StudioComponentScopeConfig(),
      );
    }
    final Map<String, Object?> json = _asObjectMap(raw);
    final String id = '${json['id'] ?? ''}';
    final String name = '${json['name'] ?? ''}';
    return StudioNamedProfile(
      id: id.isEmpty ? defaultId : id,
      name: name.trim().isEmpty ? defaultName : name.trim(),
      scope: StudioComponentScopeConfig.fromJson(json['scope']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is StudioNamedProfile &&
      other.id == id &&
      other.name == name &&
      other.scope == scope;

  @override
  int get hashCode => Object.hash(id, name, scope);
}

/// Versioned personalization schema for one platform profile.
///
/// Contains visual customization Studio edits. Unknown JSON fields are preserved
/// in [extra] so future/older payload fields survive round-trips.
@immutable
class StudioPlatformProfile {
  const StudioPlatformProfile({
    required this.theme,
    this.themeProfiles = const <CustomThemeProfile>[],
    this.typography = TypographyConfig.defaults,
    this.compactStyles = const <CompactSurface, CompactStyleConfig>{},
    this.componentScopes = const <String, StudioComponentScopeConfig>{},
    this.namedProfiles = const <StudioNamedProfile>[],
    this.activeProfileId = StudioNamedProfile.defaultId,
    this.defaultProfileName = StudioNamedProfile.defaultName,
    this.extra = const <String, Object?>{},
  });

  /// Schema version for this profile payload.
  /// v1: theme/themeProfiles/typography/compact
  /// v2: adds componentScopes (Now Playing component customization contracts)
  /// v3: scopes may include a versioned layout (Studio 05)
  /// v4: adds named editing profiles and the active profile selection (Studio 06)
  static const int schemaVersion = 4;

  final AppThemeConfig theme;
  final List<CustomThemeProfile> themeProfiles;
  final TypographyConfig typography;
  final Map<CompactSurface, CompactStyleConfig> compactStyles;

  /// Per-scope component customization (e.g. `now_playing`).
  final Map<String, StudioComponentScopeConfig> componentScopes;

  /// Per-platform named editing profiles. The default profile lives in
  /// [componentScopes], so older payloads need no duplication/migration.
  final List<StudioNamedProfile> namedProfiles;

  /// Selected editing profile. `default` means the canonical scope.
  final String activeProfileId;

  /// Editable display name of the canonical profile.
  final String defaultProfileName;

  /// Unknown fields preserved for forward/backward compatibility.
  final Map<String, Object?> extra;

  factory StudioPlatformProfile.defaults() =>
      StudioPlatformProfile(theme: AppThemeConfig.defaults);

  CompactStyleConfig compactStyleFor(CompactSurface surface) =>
      compactStyles[surface] ?? CompactStyleConfig.defaultsFor(surface);

  StudioComponentScopeConfig componentScope(String scopeId) =>
      componentScopes[scopeId] ?? const StudioComponentScopeConfig();

  StudioComponentScopeConfig get nowPlayingComponents =>
      componentScope(NowPlayingComponentCatalog.scopeId);

  StudioNamedProfile? namedProfile(String id) {
    for (final StudioNamedProfile profile in namedProfiles) {
      if (profile.id == id) return profile;
    }
    return null;
  }

  String profileName(String id) {
    if (id == StudioNamedProfile.defaultId) return defaultProfileName;
    return namedProfile(id)?.name ?? StudioNamedProfile.defaultName;
  }

  /// Scope used by the active editing profile and by Now Playing.
  StudioComponentScopeConfig get activeNowPlayingComponents {
    if (activeProfileId == StudioNamedProfile.defaultId) {
      return nowPlayingComponents;
    }
    return namedProfile(activeProfileId)?.scope ?? nowPlayingComponents;
  }

  /// Updates the scope of [profileId] without touching other profiles.
  StudioPlatformProfile withActiveScope(
    StudioComponentScopeConfig scope, {
    String? profileId,
  }) {
    final String id = profileId ?? activeProfileId;
    if (id == StudioNamedProfile.defaultId) {
      return copyWith(
        componentScopes: <String, StudioComponentScopeConfig>{
          ...componentScopes,
          NowPlayingComponentCatalog.scopeId: scope,
        },
      );
    }
    final StudioNamedProfile? current = namedProfile(id);
    if (current == null) return this;
    return copyWith(
      namedProfiles: <StudioNamedProfile>[
        for (final StudioNamedProfile profile in namedProfiles)
          profile.id == id ? profile.copyWith(scope: scope) : profile,
      ],
    );
  }

  StudioPlatformProfile withNamedProfiles(List<StudioNamedProfile> profiles) =>
      copyWith(namedProfiles: List<StudioNamedProfile>.unmodifiable(profiles));

  StudioPlatformProfile withActiveProfile(String id) =>
      copyWith(activeProfileId: id);

  StudioPlatformProfile copyWith({
    AppThemeConfig? theme,
    List<CustomThemeProfile>? themeProfiles,
    TypographyConfig? typography,
    Map<CompactSurface, CompactStyleConfig>? compactStyles,
    Map<String, StudioComponentScopeConfig>? componentScopes,
    List<StudioNamedProfile>? namedProfiles,
    String? activeProfileId,
    String? defaultProfileName,
    Map<String, Object?>? extra,
  }) => StudioPlatformProfile(
    theme: theme ?? this.theme,
    themeProfiles: themeProfiles ?? this.themeProfiles,
    typography: typography ?? this.typography,
    compactStyles: compactStyles ?? this.compactStyles,
    componentScopes: componentScopes ?? this.componentScopes,
    namedProfiles: namedProfiles ?? this.namedProfiles,
    activeProfileId: activeProfileId ?? this.activeProfileId,
    defaultProfileName: defaultProfileName ?? this.defaultProfileName,
    extra: extra ?? this.extra,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    ...extra,
    'schemaVersion': schemaVersion,
    'theme': theme.toJson(),
    'themeProfiles': themeProfiles
        .map((CustomThemeProfile profile) => profile.toJson())
        .toList(growable: false),
    'typography': typography.toJson(),
    'compact': <String, Object?>{
      ...?_compactExtra(),
      for (final CompactSurface surface in CompactSurface.values)
        surface.name: compactStyleFor(surface).toJson(),
    },
    'componentScopes': <String, Object?>{
      for (final MapEntry<String, StudioComponentScopeConfig> entry
          in componentScopes.entries)
        entry.key: entry.value.toJson(),
    },
    'namedProfiles': <Object?>[
      for (final StudioNamedProfile profile in namedProfiles) profile.toJson(),
    ],
    'activeProfile': activeProfileId,
    'defaultProfileName': defaultProfileName,
  };

  Map<String, Object?>? _compactExtra() {
    final Object? raw = extra['compact'];
    if (raw is! Map) return null;
    final Map<String, Object?> map = _asObjectMap(raw);
    for (final CompactSurface surface in CompactSurface.values) {
      map.remove(surface.name);
    }
    return map.isEmpty ? null : map;
  }

  static StudioPlatformProfile fromJson(Object? raw) {
    if (raw is! Map) return StudioPlatformProfile.defaults();
    final Map<String, Object?> json = _asObjectMap(raw);
    final int version = _readVersion(json['schemaVersion']);

    // v1 -> v2 migration: v1 had no componentScopes; default to empty (meaning
    // "use catalog defaults" / current UI).
    final Map<String, StudioComponentScopeConfig> componentScopes =
        _decodeComponentScopes(json['componentScopes'], version: version);

    // v1..v3 -> v4 migration: named profiles did not exist; the canonical
    // scope remains the default profile, so only selection metadata is added.
    final List<StudioNamedProfile> namedProfiles =
        version < 4 || json['namedProfiles'] is! List
        ? const <StudioNamedProfile>[]
        : _decodeNamedProfiles(json['namedProfiles']);
    final String activeProfileId = version < 4
        ? StudioNamedProfile.defaultId
        : '${json['activeProfile'] ?? StudioNamedProfile.defaultId}';
    final String? activeProfile =
        namedProfiles.any((StudioNamedProfile p) => p.id == activeProfileId)
        ? activeProfileId
        : null;
    final String defaultProfileName =
        '${json['defaultProfileName'] ?? StudioNamedProfile.defaultName}';

    final AppThemeConfig theme = _decodeTheme(json['theme']);
    final List<CustomThemeProfile> profiles = _decodeProfiles(
      json['themeProfiles'],
    );
    final TypographyConfig typography = _decodeTypography(json['typography']);
    final Map<CompactSurface, CompactStyleConfig> compact = _decodeCompact(
      json['compact'],
    );

    final Map<String, Object?> extra = Map<String, Object?>.from(json)
      ..remove('schemaVersion')
      ..remove('theme')
      ..remove('themeProfiles')
      ..remove('typography')
      ..remove('componentScopes')
      ..remove('namedProfiles')
      ..remove('activeProfile')
      ..remove('defaultProfileName');
    // Keep compact unknowns inside extra['compact'] by storing original compact
    // map minus known keys (handled in toJson via _compactExtra).
    final Object? compactRaw = json['compact'];
    if (compactRaw is Map) {
      extra['compact'] = _asObjectMap(compactRaw);
    } else {
      extra.remove('compact');
    }

    return StudioPlatformProfile(
      theme: theme,
      themeProfiles: profiles,
      typography: typography,
      compactStyles: compact,
      componentScopes: componentScopes,
      namedProfiles: namedProfiles,
      activeProfileId: activeProfile ?? StudioNamedProfile.defaultId,
      defaultProfileName: defaultProfileName.trim().isEmpty
          ? StudioNamedProfile.defaultName
          : defaultProfileName.trim(),
      extra: Map<String, Object?>.unmodifiable(extra),
    );
  }

  static int _readVersion(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return 1; // Studio 01 profiles may omit schemaVersion.
  }

  static Map<String, StudioComponentScopeConfig> _decodeComponentScopes(
    Object? raw, {
    required int version,
  }) {
    if (raw is! Map) {
      // v1 / missing: no component customizations.
      return const <String, StudioComponentScopeConfig>{};
    }
    final Map<String, Object?> map = _asObjectMap(raw);
    final Map<String, StudioComponentScopeConfig> result =
        <String, StudioComponentScopeConfig>{};
    for (final MapEntry<String, Object?> entry in map.entries) {
      try {
        result[entry.key] = StudioComponentScopeConfig.fromJson(entry.value);
      } catch (_) {
        // Keep going; bad scope should not break whole profile.
      }
    }
    return Map<String, StudioComponentScopeConfig>.unmodifiable(result);
  }

  static List<StudioNamedProfile> _decodeNamedProfiles(Object? raw) {
    if (raw is! List) return const <StudioNamedProfile>[];
    final List<StudioNamedProfile> result = <StudioNamedProfile>[];
    final Set<String> ids = <String>{StudioNamedProfile.defaultId};
    for (final Object? entry in raw) {
      try {
        final StudioNamedProfile profile = StudioNamedProfile.fromJson(entry);
        if (profile.id == StudioNamedProfile.defaultId) continue;
        if (ids.contains(profile.id)) continue;
        ids.add(profile.id);
        result.add(profile);
      } catch (_) {
        // Ignore malformed profile entries; keep the rest.
      }
    }
    return List<StudioNamedProfile>.unmodifiable(result);
  }

  static AppThemeConfig _decodeTheme(Object? raw) {
    if (raw is! Map) return AppThemeConfig.defaults;
    try {
      return AppThemeConfig.fromJson(_asObjectMap(raw));
    } catch (_) {
      return AppThemeConfig.defaults;
    }
  }

  static List<CustomThemeProfile> _decodeProfiles(Object? raw) {
    if (raw is! List) return const <CustomThemeProfile>[];
    final List<CustomThemeProfile> result = <CustomThemeProfile>[];
    for (final Object? entry in raw) {
      if (entry is! Map) continue;
      try {
        result.add(CustomThemeProfile.fromJson(_asObjectMap(entry)));
      } catch (_) {
        // Ignore malformed profile entries; keep the rest.
      }
    }
    return List<CustomThemeProfile>.unmodifiable(result);
  }

  static TypographyConfig _decodeTypography(Object? raw) {
    if (raw is! Map) return TypographyConfig.defaults;
    try {
      return TypographyConfig.fromJson(_asObjectMap(raw));
    } catch (_) {
      return TypographyConfig.defaults;
    }
  }

  static Map<CompactSurface, CompactStyleConfig> _decodeCompact(Object? raw) {
    if (raw is! Map) return const <CompactSurface, CompactStyleConfig>{};
    final Map<String, Object?> json = _asObjectMap(raw);
    final Map<CompactSurface, CompactStyleConfig> result =
        <CompactSurface, CompactStyleConfig>{};
    for (final CompactSurface surface in CompactSurface.values) {
      final Object? value = json[surface.name];
      if (value is! Map) continue;
      try {
        result[surface] = CompactStyleConfig.fromJson(
          _asObjectMap(value),
          surface: surface,
        );
      } catch (_) {
        // Missing/invalid surface falls back to defaults via compactStyleFor.
      }
    }
    return result;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is StudioPlatformProfile &&
        other.theme == theme &&
        listEquals(other.themeProfiles, themeProfiles) &&
        other.typography == typography &&
        mapEquals(other.compactStyles, compactStyles) &&
        mapEquals(other.componentScopes, componentScopes) &&
        listEquals(other.namedProfiles, namedProfiles) &&
        other.activeProfileId == activeProfileId &&
        other.defaultProfileName == defaultProfileName &&
        mapEquals(other.extra, extra);
  }

  @override
  int get hashCode => Object.hash(
    theme,
    Object.hashAll(themeProfiles),
    typography,
    Object.hashAll(
      CompactSurface.values.map((CompactSurface s) => compactStyles[s]),
    ),
    Object.hashAll(componentScopes.keys),
    Object.hashAll(componentScopes.values),
    Object.hashAll(namedProfiles),
    activeProfileId,
    defaultProfileName,
    Object.hashAll(extra.keys),
  );
}

/// Full Studio personalization payload containing isolated per-platform profiles.
@immutable
class StudioPersonalization {
  const StudioPersonalization({
    required this.profiles,
    this.legacyUnassigned,
    this.extra = const <String, Object?>{},
  });

  /// v1: platform profiles without componentScopes
  /// v2: platform profiles may contain componentScopes (Studio 02)
  /// v3: scopes may contain a versioned layout (Studio 05)
  /// v4: profiles may contain named editing profiles (Studio 06)
  static const int schemaVersion = 4;

  final Map<StudioPlatform, StudioPlatformProfile> profiles;

  /// Legacy config found without a platform assignment.
  /// Adopted by the first supported platform that still has no explicit saved
  /// profile.
  final StudioPlatformProfile? legacyUnassigned;

  /// Unknown top-level fields preserved for forward compatibility.
  final Map<String, Object?> extra;

  factory StudioPersonalization.defaults() => StudioPersonalization(
    profiles: <StudioPlatform, StudioPlatformProfile>{
      for (final StudioPlatform p in StudioPlatform.values)
        p: StudioPlatformProfile.defaults(),
    },
  );

  StudioPlatformProfile profileFor(StudioPlatform platform) =>
      profiles[platform] ?? StudioPlatformProfile.defaults();

  bool hasExplicitProfile(StudioPlatform platform) =>
      profiles.containsKey(platform);

  StudioPersonalization copyWith({
    Map<StudioPlatform, StudioPlatformProfile>? profiles,
    StudioPlatformProfile? legacyUnassigned,
    bool clearLegacyUnassigned = false,
    Map<String, Object?>? extra,
  }) => StudioPersonalization(
    profiles: profiles ?? this.profiles,
    legacyUnassigned: clearLegacyUnassigned
        ? null
        : (legacyUnassigned ?? this.legacyUnassigned),
    extra: extra ?? this.extra,
  );

  StudioPersonalization withProfile(
    StudioPlatform platform,
    StudioPlatformProfile profile,
  ) {
    final Map<StudioPlatform, StudioPlatformProfile> next =
        Map<StudioPlatform, StudioPlatformProfile>.from(profiles);
    next[platform] = profile;
    return StudioPersonalization(
      profiles: next,
      legacyUnassigned: legacyUnassigned,
      extra: extra,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    ...extra,
    'schemaVersion': schemaVersion,
    'platforms': <String, Object?>{
      for (final MapEntry<StudioPlatform, StudioPlatformProfile> entry
          in profiles.entries)
        entry.key.id: entry.value.toJson(),
    },
    if (legacyUnassigned != null)
      'legacyUnassigned': legacyUnassigned!.toJson(),
  };

  static StudioPersonalization fromJson(Object? raw) {
    if (raw is! Map) return StudioPersonalization.defaults();
    final Map<String, Object?> json = _asObjectMap(raw);
    // schemaVersion read for explicit migration path (v1 accepted).
    final int _ = _readVersion(json['schemaVersion']);

    final Map<StudioPlatform, StudioPlatformProfile> profiles =
        <StudioPlatform, StudioPlatformProfile>{};
    final Object? platformsRaw = json['platforms'];
    if (platformsRaw is Map) {
      for (final MapEntry<Object?, Object?> entry
          in platformsRaw.cast<Object?, Object?>().entries) {
        final StudioPlatform? platform = StudioPlatform.fromId(
          entry.key as String?,
        );
        if (platform == null) continue;
        profiles[platform] = StudioPlatformProfile.fromJson(entry.value);
      }
    }

    StudioPlatformProfile? legacy;
    final Object? legacyRaw = json['legacyUnassigned'];
    if (legacyRaw != null) {
      legacy = StudioPlatformProfile.fromJson(legacyRaw);
    }

    final Map<String, Object?> extra = Map<String, Object?>.from(json)
      ..remove('schemaVersion')
      ..remove('platforms')
      ..remove('legacyUnassigned');

    return StudioPersonalization(
      profiles: profiles,
      legacyUnassigned: legacy,
      extra: Map<String, Object?>.unmodifiable(extra),
    );
  }

  static int _readVersion(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return 1;
  }

  static String encode(StudioPersonalization value) =>
      jsonEncode(value.toJson());

  static StudioPersonalization decode(String? raw) {
    if (raw == null || raw.isEmpty) return StudioPersonalization.defaults();
    try {
      return fromJson(jsonDecode(raw));
    } catch (_) {
      return StudioPersonalization.defaults();
    }
  }
}
