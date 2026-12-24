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
    return scope.withComponentConfig(updated);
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
