import 'package:flutter/foundation.dart';

/// Category used by a future editor to group components.
enum StudioComponentCategory {
  artwork('Artwork'),
  info('Información'),
  playback('Reproducción'),
  actions('Acciones'),
  secondary('Secundario');

  const StudioComponentCategory(this.label);
  final String label;
}

/// Supported property value kinds for editor controls/validation.
enum StudioPropertyKind {
  boolean,
  integer,
  number,
  string,
  colorArgb,
  enumValue,
}

/// Declarative property contract for a component.
@immutable
class StudioPropertyDefinition<T> {
  const StudioPropertyDefinition._({
    required this.key,
    required this.kind,
    required this.label,
    required this.defaultValue,
    this.description,
    this.min,
    this.max,
    this.enumValues,
    this.nullable = false,
  });

  final String key;
  final StudioPropertyKind kind;
  final String label;
  final T defaultValue;
  final String? description;
  final num? min;
  final num? max;
  final List<String>? enumValues;
  final bool nullable;

  const StudioPropertyDefinition.boolean({
    required String key,
    required String label,
    required bool defaultValue,
    String? description,
  }) : this._(
         key: key,
         kind: StudioPropertyKind.boolean,
         label: label,
         defaultValue: defaultValue as T,
         description: description,
       );

  const StudioPropertyDefinition.integer({
    required String key,
    required String label,
    required int defaultValue,
    String? description,
    int? min,
    int? max,
  }) : this._(
         key: key,
         kind: StudioPropertyKind.integer,
         label: label,
         defaultValue: defaultValue as T,
         description: description,
         min: min,
         max: max,
       );

  const StudioPropertyDefinition.number({
    required String key,
    required String label,
    required double defaultValue,
    String? description,
    double? min,
    double? max,
  }) : this._(
         key: key,
         kind: StudioPropertyKind.number,
         label: label,
         defaultValue: defaultValue as T,
         description: description,
         min: min,
         max: max,
       );

  const StudioPropertyDefinition.string({
    required String key,
    required String label,
    required String defaultValue,
    String? description,
  }) : this._(
         key: key,
         kind: StudioPropertyKind.string,
         label: label,
         defaultValue: defaultValue as T,
         description: description,
       );

  const StudioPropertyDefinition.colorArgb({
    required String key,
    required String label,
    required int? defaultValue,
    String? description,
  }) : this._(
         key: key,
         kind: StudioPropertyKind.colorArgb,
         label: label,
         defaultValue: defaultValue as T,
         description: description,
         nullable: true,
       );

  const StudioPropertyDefinition.enumValue({
    required String key,
    required String label,
    required String defaultValue,
    required List<String> enumValues,
    String? description,
  }) : this._(
         key: key,
         kind: StudioPropertyKind.enumValue,
         label: label,
         defaultValue: defaultValue as T,
         description: description,
         enumValues: enumValues,
       );

  Object? sanitize(Object? value) {
    if (value == null) return nullable ? null : defaultValue;
    switch (kind) {
      case StudioPropertyKind.boolean:
        return value is bool ? value : defaultValue;
      case StudioPropertyKind.integer:
        final int? parsed = value is int
            ? value
            : value is num
            ? value.toInt()
            : null;
        if (parsed == null) return defaultValue;
        final int lo = (min ?? parsed).toInt();
        final int hi = (max ?? parsed).toInt();
        return parsed.clamp(lo, hi);
      case StudioPropertyKind.number:
        final double? parsed = value is num ? value.toDouble() : null;
        if (parsed == null || parsed.isNaN || parsed.isInfinite) {
          return defaultValue;
        }
        final double lo = (min ?? parsed).toDouble();
        final double hi = (max ?? parsed).toDouble();
        return parsed.clamp(lo, hi);
      case StudioPropertyKind.string:
        return value is String ? value : defaultValue;
      case StudioPropertyKind.colorArgb:
        final int? parsed = value is int
            ? value
            : value is num
            ? value.toInt()
            : null;
        if (parsed == null) return nullable ? null : defaultValue;
        return parsed & 0xFFFFFFFF;
      case StudioPropertyKind.enumValue:
        if (value is! String) return defaultValue;
        final List<String> allowed = enumValues ?? const <String>[];
        return allowed.contains(value) ? value : defaultValue;
    }
  }

  bool isValid(Object? value) {
    if (value == null) return nullable;
    switch (kind) {
      case StudioPropertyKind.boolean:
        return value is bool;
      case StudioPropertyKind.integer:
        final int? parsed = value is int
            ? value
            : (value is num ? value.toInt() : null);
        if (parsed == null) return false;
        if (min != null && parsed < min!.toInt()) return false;
        if (max != null && parsed > max!.toInt()) return false;
        return true;
      case StudioPropertyKind.number:
        final double? parsed = value is num ? value.toDouble() : null;
        if (parsed == null || parsed.isNaN || parsed.isInfinite) return false;
        if (min != null && parsed < min!.toDouble()) return false;
        if (max != null && parsed > max!.toDouble()) return false;
        return true;
      case StudioPropertyKind.string:
        return value is String;
      case StudioPropertyKind.colorArgb:
        return value is int || value is num;
      case StudioPropertyKind.enumValue:
        return value is String &&
            (enumValues ?? const <String>[]).contains(value);
    }
  }
}

/// Catalog definition for a customizable component.
@immutable
class StudioComponentDefinition {
  const StudioComponentDefinition({
    required this.id,
    required this.label,
    required this.description,
    required this.category,
    required this.essential,
    required this.canHide,
    required this.properties,
    this.platforms = const <String>{'android', 'windows'},
  });

  final String id;
  final String label;
  final String description;
  final StudioComponentCategory category;
  final bool essential;
  final bool canHide;
  final List<StudioPropertyDefinition<Object?>> properties;
  final Set<String> platforms;

  StudioPropertyDefinition<Object?>? property(String key) {
    for (final StudioPropertyDefinition<Object?> p in properties) {
      if (p.key == key) return p;
    }
    return null;
  }

  Map<String, Object?> defaultValues() => <String, Object?>{
    for (final StudioPropertyDefinition<Object?> p in properties)
      p.key: p.defaultValue,
  };
}
