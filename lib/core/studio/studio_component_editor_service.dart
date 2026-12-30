import 'now_playing_component_catalog.dart';
import 'studio_component_config.dart';
import 'studio_property.dart';

/// Editor-facing contract for querying/validating/updating component config.
///
/// No UI: this is a reusable service for future editor screens.
class StudioComponentEditorService {
  const StudioComponentEditorService();

  List<StudioComponentDefinition> listComponents() =>
      NowPlayingComponentCatalog.all();

  StudioComponentDefinition? getComponent(String componentId) =>
      NowPlayingComponentCatalog.byId(componentId);

  List<StudioPropertyDefinition<Object?>> propertiesFor(String componentId) {
    return getComponent(componentId)?.properties ??
        const <StudioPropertyDefinition<Object?>>[];
  }

  StudioComponentConfig defaultConfig(String componentId) =>
      StudioComponentConfig.defaultsFor(componentId);

  /// Returns a sanitized config (invalid values clamped/defaulted).
  StudioComponentConfig sanitize(
    String componentId,
    StudioComponentConfig config,
  ) {
    return StudioComponentConfig.fromJson(componentId, config.toJson());
  }

  /// Validates a single property value against the catalog.
  bool isValidValue(String componentId, String propertyKey, Object? value) {
    final StudioPropertyDefinition<Object?>? prop = getComponent(componentId)
        ?.property(propertyKey);
    if (prop == null) return false;
    return prop.isValid(value);
  }

  /// Applies a property change and returns sanitized config.
  ///
  /// Essential components cannot be hidden (`visible` forced true).
  StudioComponentConfig applyProperty(
    StudioComponentConfig config,
    String propertyKey,
    Object? value,
  ) {
    final StudioComponentDefinition? def = getComponent(config.componentId);
    final StudioPropertyDefinition<Object?>? prop = def?.property(propertyKey);
    if (def == null || prop == null) {
      return config; // unknown component/property: no-op, preserve config
    }
    Object? nextValue = prop.sanitize(value);
    if (prop.key == 'visible' && (def.essential || !def.canHide)) {
      nextValue = true;
    }
    final StudioComponentConfig updated = config.withProperty(
      propertyKey,
      nextValue,
    );
    return sanitize(config.componentId, updated);
  }

  /// Updates a component inside a scope config, creating defaults when missing.
  ///
  /// Edited property keys are tracked in the existing `extra` map so the UI can
  /// distinguish an explicit user choice from an untouched catalog default
  /// (normalizedScope persists defaults for every property).
  StudioComponentScopeConfig updateScopeProperty({
    required StudioComponentScopeConfig scope,
    required String componentId,
    required String propertyKey,
    required Object? value,
  }) {
    final StudioComponentConfig current = scope.configFor(componentId);
    final StudioComponentConfig updated = applyProperty(
      current,
      propertyKey,
      value,
    );
    return _withExplicit(scope, updated, propertyKey, markExplicit: true);
  }

  /// Restores one property to its catalog default and clears its explicit mark.
  StudioComponentScopeConfig restoreScopeProperty({
    required StudioComponentScopeConfig scope,
    required String componentId,
    required String propertyKey,
  }) {
    final StudioPropertyDefinition<Object?>? prop = getComponent(componentId)
        ?.property(propertyKey);
    if (prop == null) return scope;
    final StudioComponentConfig current = scope.configFor(componentId);
    final StudioComponentConfig updated = applyProperty(
      current,
      propertyKey,
      prop.defaultValue,
    );
    return _withExplicit(scope, updated, propertyKey, markExplicit: false);
  }

  StudioComponentScopeConfig _withExplicit(
    StudioComponentScopeConfig scope,
    StudioComponentConfig config,
    String propertyKey, {
    required bool markExplicit,
  }) {
    final Set<String> explicit = explicitProperties(config);
    if (markExplicit) {
      explicit.add(propertyKey);
    } else {
      explicit.remove(propertyKey);
    }
    final Map<String, Object?> extra = <String, Object?>{...config.extra};
    if (explicit.isEmpty) {
      extra.remove('explicitProperties');
    } else {
      extra['explicitProperties'] = explicit.toList(growable: false);
    }
    return scope.withComponentConfig(config.copyWith(extra: extra));
  }

  /// Returns property keys explicitly edited by the user on [config].
  Set<String> explicitProperties(StudioComponentConfig config) {
    final Object? raw = config.extra['explicitProperties'];
    if (raw is! List<Object?>) return <String>{};
    return <String>{
      for (final Object? item in raw)
        if (item is String) item,
    };
  }

  /// Ensures a scope has all known catalog components with sanitized values.
  StudioComponentScopeConfig normalizedScope(StudioComponentScopeConfig scope) {
    final Map<String, StudioComponentConfig> next =
        <String, StudioComponentConfig>{...scope.components};
    for (final StudioComponentDefinition def
        in NowPlayingComponentCatalog.all()) {
      final StudioComponentConfig current = scope.configFor(def.id);
      next[def.id] = sanitize(def.id, current);
    }
    // Keep unknown component IDs too (already in next).
    return scope.copyWith(components: next);
  }
}
