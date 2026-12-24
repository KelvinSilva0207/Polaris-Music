import 'package:flutter/foundation.dart';

import 'now_playing_component_catalog.dart';
import 'now_playing_layout.dart';
import 'studio_property.dart';

Map<String, Object?> _asObjectMap(Object? raw) {
  if (raw is Map<String, Object?>) return Map<String, Object?>.from(raw);
  if (raw is Map) {
    return raw.map((Object? k, Object? v) => MapEntry('$k', v));
  }
  return <String, Object?>{};
}

/// Per-component customization state.
///
/// Stores only admitted properties (validated/sanitized against the catalog)
/// plus unknown fields/properties for forward compatibility.
@immutable
class StudioComponentConfig {
  const StudioComponentConfig({
    required this.componentId,
    this.properties = const <String, Object?>{},
    this.extra = const <String, Object?>{},
  });

  final String componentId;

  /// Validated values for properties declared by the catalog.
  final Map<String, Object?> properties;

  /// Unknown top-level fields preserved for migration/forward compat.
  final Map<String, Object?> extra;

  Object? operator [](String key) => properties[key];

  StudioComponentConfig copyWith({
    String? componentId,
    Map<String, Object?>? properties,
    Map<String, Object?>? extra,
  }) {
    return StudioComponentConfig(
      componentId: componentId ?? this.componentId,
      properties: properties ?? this.properties,
      extra: extra ?? this.extra,
    );
  }

  StudioComponentConfig withProperty(String key, Object? value) {
    return copyWith(properties: <String, Object?>{...properties, key: value});
  }

  Map<String, Object?> toJson() => <String, Object?>{
    ...extra,
    'properties': <String, Object?>{...properties},
  };

  static StudioComponentConfig fromJson(String componentId, Object? raw) {
    final StudioComponentDefinition? def = NowPlayingComponentCatalog.byId(
      componentId,
    );
    if (raw is! Map) {
      return StudioComponentConfig(
        componentId: componentId,
        properties: def?.defaultValues() ?? const <String, Object?>{},
      );
    }
    final Map<String, Object?> json = _asObjectMap(raw);
    final Object? propsRaw = json['properties'];
    final Map<String, Object?> propsMap = _asObjectMap(propsRaw);

    final Map<String, Object?> sanitized = <String, Object?>{};
    if (def != null) {
      for (final StudioPropertyDefinition<Object?> prop in def.properties) {
        final Object? rawValue = propsMap.containsKey(prop.key)
            ? propsMap[prop.key]
            : json[prop.key];
        sanitized[prop.key] = prop.sanitize(rawValue);
      }
      // Essential components cannot be hidden even if serialized as false.
      if (def.essential) {
        if (sanitized.containsKey('visible')) sanitized['visible'] = true;
      } else if (!def.canHide && sanitized.containsKey('visible')) {
        sanitized['visible'] = true;
      }
    } else {
      // Unknown component: preserve properties as-is.
      sanitized.addAll(propsMap);
      if (sanitized.isEmpty) {
        // Legacy/simple shape: keep primitive fields except reserved ones.
        for (final MapEntry<String, Object?> entry in json.entries) {
          if (entry.key == 'properties' || entry.key == 'extra') continue;
          sanitized[entry.key] = entry.value;
        }
      }
    }

    final Map<String, Object?> extra = Map<String, Object?>.from(json)
      ..remove('properties');

    // Preserve unknown properties inside properties map for known components.
    if (def != null) {
      for (final MapEntry<String, Object?> entry in propsMap.entries) {
        if (def.property(entry.key) == null) {
          // Never allow unknown 'visible' to hide essential/non-hideable components.
          if (entry.key == 'visible' && (def.essential || !def.canHide)) {
            sanitized[entry.key] = true;
            continue;
          }
          sanitized[entry.key] = entry.value;
        }
      }
    }

    return StudioComponentConfig(
      componentId: componentId,
      properties: Map<String, Object?>.unmodifiable(sanitized),
      extra: Map<String, Object?>.unmodifiable(extra),
    );
  }

  static StudioComponentConfig defaultsFor(String componentId) {
    final StudioComponentDefinition? def = NowPlayingComponentCatalog.byId(
      componentId,
    );
    return StudioComponentConfig(
      componentId: componentId,
      properties: Map<String, Object?>.unmodifiable(
        def?.defaultValues() ?? const <String, Object?>{},
      ),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is StudioComponentConfig &&
        other.componentId == componentId &&
        mapEquals(other.properties, properties) &&
        mapEquals(other.extra, extra);
  }

  @override
  int get hashCode => Object.hash(
    componentId,
    Object.hashAll(properties.keys),
    Object.hashAll(properties.values),
    Object.hashAll(extra.keys),
  );
}

/// Component configurations for a screen/scope.
@immutable
class StudioComponentScopeConfig {
  const StudioComponentScopeConfig({
    this.components = const <String, StudioComponentConfig>{},
    this.layout = NowPlayingLayoutConfig.defaults,
    this.extra = const <String, Object?>{},
  });

  /// v1: componentes.
  /// v2: añade `layout` (Studio 05) con orden/alineación/espaciado/grupos.
  static const int schemaVersion = 2;

  final Map<String, StudioComponentConfig> components;

  /// Layout editable de este scope. Los valores por defecto son la composición
  /// actual de Now Playing, sin overrides.
  final NowPlayingLayoutConfig layout;

  final Map<String, Object?> extra;

  StudioComponentConfig configFor(String componentId) {
    return components[componentId] ??
        StudioComponentConfig.defaultsFor(componentId);
  }

  StudioComponentScopeConfig copyWith({
    Map<String, StudioComponentConfig>? components,
    NowPlayingLayoutConfig? layout,
    Map<String, Object?>? extra,
  }) {
    return StudioComponentScopeConfig(
      components: components ?? this.components,
      layout: layout ?? this.layout,
      extra: extra ?? this.extra,
    );
  }

  StudioComponentScopeConfig withComponentConfig(StudioComponentConfig config) {
    return copyWith(
      components: <String, StudioComponentConfig>{
        ...components,
        config.componentId: config,
      },
    );
  }

  StudioComponentScopeConfig withLayout(NowPlayingLayoutConfig value) =>
      copyWith(layout: value.sanitized);

  Map<String, Object?> toJson() => <String, Object?>{
    ...extra,
    'schemaVersion': schemaVersion,
    'layout': layout.toJson(),
    'components': <String, Object?>{
      for (final MapEntry<String, StudioComponentConfig> entry
          in components.entries)
        entry.key: entry.value.toJson(),
    },
  };

  static StudioComponentScopeConfig fromJson(Object? raw) {
    if (raw is! Map) return const StudioComponentScopeConfig();
    final Map<String, Object?> json = _asObjectMap(raw);
    final Object? componentsRaw = json['components'];
    final Map<String, Object?> componentsMap = _asObjectMap(componentsRaw);
    final Map<String, StudioComponentConfig> components =
        <String, StudioComponentConfig>{};
    for (final MapEntry<String, Object?> entry in componentsMap.entries) {
      components[entry.key] = StudioComponentConfig.fromJson(
        entry.key,
        entry.value,
      );
    }

    // Also accept flat shape where keys are component IDs directly.
    if (components.isEmpty) {
      for (final MapEntry<String, Object?> entry in json.entries) {
        if (entry.key == 'components' || entry.key == 'extra') continue;
        if (NowPlayingComponentCatalog.isKnownId(entry.key) ||
            entry.key.startsWith('now_playing.')) {
          components[entry.key] = StudioComponentConfig.fromJson(
            entry.key,
            entry.value,
          );
        }
      }
    }

    // Studio 01/02 scopes have no layout block: they keep the current UI.
    final int version = _readVersion(json['schemaVersion']);
    final NowPlayingLayoutConfig layout = version < 2
        ? NowPlayingLayoutConfig.defaults
        : NowPlayingLayoutConfig.fromJson(json['layout']);

    final Map<String, Object?> extra = Map<String, Object?>.from(json)
      ..remove('components')
      ..remove('schemaVersion')
      ..remove('layout');
    // Remove flat component IDs promoted above.
    for (final String id in components.keys) {
      extra.remove(id);
    }

    return StudioComponentScopeConfig(
      components: Map<String, StudioComponentConfig>.unmodifiable(components),
      layout: layout,
      extra: Map<String, Object?>.unmodifiable(extra),
    );
  }

  static int _readVersion(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return 1;
  }

  @override
  bool operator ==(Object other) {
    return other is StudioComponentScopeConfig &&
        mapEquals(other.components, components) &&
        other.layout == layout &&
        mapEquals(other.extra, extra);
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(components.keys),
    Object.hashAll(components.values),
    layout,
    Object.hashAll(extra.keys),
  );
}
