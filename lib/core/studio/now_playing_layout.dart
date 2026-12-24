import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'now_playing_component_catalog.dart';
import 'now_playing_component_ids.dart';

/// Eje de distribución de un bloque del layout de Now Playing.
///
/// El eje horizontal solo se aplica cuando hay espacio suficiente; en ventanas
/// compactas el resolvedor fuerza el eje vertical para no perder controles.
enum StudioLayoutAxis {
  vertical('vertical'),
  horizontal('horizontal');

  const StudioLayoutAxis(this.id);

  final String id;

  static StudioLayoutAxis fromId(Object? raw) {
    for (final StudioLayoutAxis value in StudioLayoutAxis.values) {
      if (value.id == raw) return value;
    }
    return StudioLayoutAxis.vertical;
  }
}

/// Alineación admitida en cada eje.
///
/// `stretch` solo tiene sentido como alineación transversal; `spaceBetween` y
/// `spaceEvenly` solo como alineación principal. El resolvedor las degrada a
/// valores seguros cuando la combinación no es válida.
enum StudioLayoutAlignment {
  start('start'),
  center('center'),
  end('end'),
  stretch('stretch'),
  spaceBetween('spaceBetween'),
  spaceEvenly('spaceEvenly');

  const StudioLayoutAlignment(this.id);

  final String id;

  static StudioLayoutAlignment fromId(Object? raw) {
    for (final StudioLayoutAlignment value in StudioLayoutAlignment.values) {
      if (value.id == raw) return value;
    }
    return StudioLayoutAlignment.center;
  }
}

/// IDs estables de los grupos del layout.
///
/// No duplican el catálogo: solo agrupan IDs ya declarados en
/// [NowPlayingComponentCatalog].
class NowPlayingLayoutGroupId {
  const NowPlayingLayoutGroupId._();

  static const String artwork = 'layout.artwork';
  static const String info = 'layout.info';
  static const String playback = 'layout.playback';
  static const String actions = 'layout.actions';
  static const String secondary = 'layout.secondary';

  static const List<String> all = <String>[
    artwork,
    info,
    playback,
    actions,
    secondary,
  ];
}

Map<String, Object?> _asObjectMap(Object? raw) {
  if (raw is Map<String, Object?>) return Map<String, Object?>.from(raw);
  if (raw is Map) {
    return raw.map((Object? key, Object? value) => MapEntry('$key', value));
  }
  return <String, Object?>{};
}

double _finiteClampedDouble(
  Object? raw,
  double fallback,
  double min,
  double max,
) {
  final double value = raw is num ? raw.toDouble() : fallback;
  if (value.isNaN || value.isInfinite) return fallback;
  return value.clamp(min, max).toDouble();
}

/// Configuración de un grupo de componentes relacionados.
@immutable
class NowPlayingLayoutGroupConfig {
  const NowPlayingLayoutGroupConfig({
    required this.id,
    required this.componentIds,
    this.axis = StudioLayoutAxis.vertical,
    this.horizontalAlignment = StudioLayoutAlignment.center,
    this.verticalAlignment = StudioLayoutAlignment.start,
    this.spacingScale = 1.0,
    this.extra = const <String, Object?>{},
  });

  /// Versión del contrato de grupos; se hereda de [NowPlayingLayoutConfig].
  static const int schemaVersion = 1;

  static const NowPlayingLayoutGroupConfig artwork =
      NowPlayingLayoutGroupConfig(
        id: NowPlayingLayoutGroupId.artwork,
        componentIds: <String>[NowPlayingComponentId.artwork],
      );

  static const NowPlayingLayoutGroupConfig info = NowPlayingLayoutGroupConfig(
    id: NowPlayingLayoutGroupId.info,
    componentIds: <String>[
      NowPlayingComponentId.title,
      NowPlayingComponentId.artist,
      NowPlayingComponentId.metadata,
      NowPlayingComponentId.originBadge,
      NowPlayingComponentId.lyricsPeek,
    ],
  );

  static const NowPlayingLayoutGroupConfig playback =
      NowPlayingLayoutGroupConfig(
        id: NowPlayingLayoutGroupId.playback,
        componentIds: <String>[
          NowPlayingComponentId.progress,
          NowPlayingComponentId.transportPrevious,
          NowPlayingComponentId.transportPlayPause,
          NowPlayingComponentId.transportNext,
          NowPlayingComponentId.transportShuffle,
          NowPlayingComponentId.transportRepeat,
        ],
      );

  static const NowPlayingLayoutGroupConfig actions =
      NowPlayingLayoutGroupConfig(
        id: NowPlayingLayoutGroupId.actions,
        componentIds: <String>[
          NowPlayingComponentId.queueButton,
          NowPlayingComponentId.favoriteButton,
        ],
        horizontalAlignment: StudioLayoutAlignment.start,
      );

  static const NowPlayingLayoutGroupConfig secondary =
      NowPlayingLayoutGroupConfig(
        id: NowPlayingLayoutGroupId.secondary,
        componentIds: <String>[
          NowPlayingComponentId.volume,
          NowPlayingComponentId.secondaryInfo,
        ],
      );

  /// Orden actual de la pantalla: equivale a no tener overrides.
  static const List<NowPlayingLayoutGroupConfig> defaultGroups =
      <NowPlayingLayoutGroupConfig>[
        artwork,
        info,
        playback,
        actions,
        secondary,
      ];

  final String id;
  final List<String> componentIds;
  final StudioLayoutAxis axis;
  final StudioLayoutAlignment horizontalAlignment;
  final StudioLayoutAlignment verticalAlignment;

  /// Multiplicador del espacio entre componentes. Nunca negativo.
  final double spacingScale;

  /// Campos futuros no interpretados, preservados para migraciones.
  final Map<String, Object?> extra;

  NowPlayingLayoutGroupConfig copyWith({
    String? id,
    List<String>? componentIds,
    StudioLayoutAxis? axis,
    StudioLayoutAlignment? horizontalAlignment,
    StudioLayoutAlignment? verticalAlignment,
    double? spacingScale,
    Map<String, Object?>? extra,
  }) => NowPlayingLayoutGroupConfig(
    id: id ?? this.id,
    componentIds: componentIds ?? this.componentIds,
    axis: axis ?? this.axis,
    horizontalAlignment: horizontalAlignment ?? this.horizontalAlignment,
    verticalAlignment: verticalAlignment ?? this.verticalAlignment,
    spacingScale: spacingScale ?? this.spacingScale,
    extra: extra ?? this.extra,
  );

  /// Devuelve un grupo con solo IDs conocidos, sin duplicados y con límites.
  NowPlayingLayoutGroupConfig get sanitized {
    final List<String> ids = <String>[];
    for (final String componentId in componentIds) {
      if (!NowPlayingComponentCatalog.isKnownId(componentId)) continue;
      if (ids.contains(componentId)) continue;
      ids.add(componentId);
    }
    return copyWith(
      componentIds: List<String>.unmodifiable(ids),
      spacingScale: _finiteClampedDouble(spacingScale, 1.0, 0, 2),
      extra: Map<String, Object?>.unmodifiable(extra),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    ...extra,
    'schemaVersion': schemaVersion,
    'id': id,
    'componentIds': List<Object?>.from(componentIds),
    'axis': axis.id,
    'horizontalAlignment': horizontalAlignment.id,
    'verticalAlignment': verticalAlignment.id,
    'spacingScale': spacingScale,
  };

  static NowPlayingLayoutGroupConfig fromJson(Object? raw) {
    if (raw is! Map) {
      return NowPlayingLayoutGroupConfig(
        id: '',
        componentIds: const <String>[],
      );
    }
    final Map<String, Object?> json = _asObjectMap(raw);
    final Object? idsRaw = json['componentIds'];
    final List<String> ids = idsRaw is List
        ? idsRaw.whereType<Object?>().map((Object? e) => '$e').toList()
        : const <String>[];
    return NowPlayingLayoutGroupConfig(
      id: '${json['id'] ?? ''}',
      componentIds: List<String>.unmodifiable(ids),
      axis: StudioLayoutAxis.fromId(json['axis']),
      horizontalAlignment: StudioLayoutAlignment.fromId(
        json['horizontalAlignment'],
      ),
      verticalAlignment: StudioLayoutAlignment.fromId(
        json['verticalAlignment'],
      ),
      spacingScale: _finiteClampedDouble(json['spacingScale'], 1.0, 0, 2),
      extra: Map<String, Object?>.unmodifiable(
        Map<String, Object?>.from(json)
          ..remove('schemaVersion')
          ..remove('id')
          ..remove('componentIds')
          ..remove('axis')
          ..remove('horizontalAlignment')
          ..remove('verticalAlignment')
          ..remove('spacingScale'),
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NowPlayingLayoutGroupConfig &&
      other.id == id &&
      other.axis == axis &&
      other.horizontalAlignment == horizontalAlignment &&
      other.verticalAlignment == verticalAlignment &&
      other.spacingScale == spacingScale &&
      listEquals(other.componentIds, componentIds) &&
      mapEquals(other.extra, extra);

  @override
  int get hashCode => Object.hash(
    id,
    axis,
    horizontalAlignment,
    verticalAlignment,
    spacingScale,
    Object.hashAll(componentIds),
    Object.hashAll(extra.keys),
  );
}

/// Configuración de layout persistida en el scope `now_playing`.
///
/// Los valores por defecto son los de la composición actual de Now Playing:
/// columna vertical, centrada horizontalmente, grupos en el orden actual y
/// espaciado estándar. Sin overrides, la pantalla conserva su composición.
@immutable
class NowPlayingLayoutConfig {
  const NowPlayingLayoutConfig({
    this.axis = StudioLayoutAxis.vertical,
    this.horizontalAlignment = StudioLayoutAlignment.center,
    this.verticalAlignment = StudioLayoutAlignment.start,
    this.spacingScale = 1.0,
    this.order = NowPlayingComponentId.all,
    this.groups = NowPlayingLayoutGroupConfig.defaultGroups,
    this.extra = const <String, Object?>{},
  });

  static const int schemaVersion = 1;

  static const NowPlayingLayoutConfig defaults = NowPlayingLayoutConfig();

  final StudioLayoutAxis axis;
  final StudioLayoutAlignment horizontalAlignment;
  final StudioLayoutAlignment verticalAlignment;
  final double spacingScale;
  final List<String> order;
  final List<NowPlayingLayoutGroupConfig> groups;
  final Map<String, Object?> extra;

  bool get isDefault => this == defaults;

  String? defaultGroupFor(String componentId) {
    for (final NowPlayingLayoutGroupConfig group
        in NowPlayingLayoutGroupConfig.defaultGroups) {
      if (group.componentIds.contains(componentId)) return group.id;
    }
    return null;
  }

  NowPlayingLayoutConfig copyWith({
    StudioLayoutAxis? axis,
    StudioLayoutAlignment? horizontalAlignment,
    StudioLayoutAlignment? verticalAlignment,
    double? spacingScale,
    List<String>? order,
    List<NowPlayingLayoutGroupConfig>? groups,
    Map<String, Object?>? extra,
  }) => NowPlayingLayoutConfig(
    axis: axis ?? this.axis,
    horizontalAlignment: horizontalAlignment ?? this.horizontalAlignment,
    verticalAlignment: verticalAlignment ?? this.verticalAlignment,
    spacingScale: spacingScale ?? this.spacingScale,
    order: order ?? this.order,
    groups: groups ?? this.groups,
    extra: extra ?? this.extra,
  );

  /// Normaliza el layout: elimina duplicados, restituye esenciales, asigna
  /// cada componente a un solo grupo y aplica límites no negativos.
  NowPlayingLayoutConfig get sanitized {
    final List<String> knownOrder = <String>[];
    for (final String id in order) {
      if (!NowPlayingComponentCatalog.isKnownId(id)) continue;
      if (knownOrder.contains(id)) continue;
      knownOrder.add(id);
    }
    for (final String id in NowPlayingComponentId.all) {
      if (!knownOrder.contains(id)) knownOrder.add(id);
    }

    final Map<String, NowPlayingLayoutGroupConfig> incoming =
        <String, NowPlayingLayoutGroupConfig>{};
    final Map<String, Object?> unknownGroups = <String, Object?>{};
    for (final NowPlayingLayoutGroupConfig group in groups) {
      final NowPlayingLayoutGroupConfig clean = group.sanitized;
      if (!NowPlayingLayoutGroupId.all.contains(clean.id)) {
        unknownGroups['group.${clean.id}'] = clean.toJson();
        continue;
      }
      incoming.putIfAbsent(clean.id, () => clean);
    }
    for (final NowPlayingLayoutGroupConfig fallback
        in NowPlayingLayoutGroupConfig.defaultGroups) {
      incoming.putIfAbsent(fallback.id, () => fallback);
    }

    final Map<String, String> assigned = <String, String>{};
    final List<NowPlayingLayoutGroupConfig> cleanGroups =
        <NowPlayingLayoutGroupConfig>[];
    for (final String groupId in NowPlayingLayoutGroupId.all) {
      final NowPlayingLayoutGroupConfig group = incoming[groupId]!;
      final List<String> ids = <String>[];
      for (final String id in group.componentIds) {
        if (!knownOrder.contains(id)) continue;
        if (assigned.containsKey(id)) continue;
        ids.add(id);
        assigned[id] = groupId;
      }
      // Los componentes que nadie reclamó vuelven a su grupo original.
      for (final String id in knownOrder) {
        if (assigned.containsKey(id)) continue;
        if (defaultGroupFor(id) != groupId) continue;
        ids.add(id);
        assigned[id] = groupId;
      }
      ids.sort(
        (String a, String b) =>
            knownOrder.indexOf(a).compareTo(knownOrder.indexOf(b)),
      );
      cleanGroups.add(
        group.copyWith(componentIds: List<String>.unmodifiable(ids)),
      );
    }

    for (final String id in knownOrder) {
      if (assigned.containsKey(id)) continue;
      final String groupId =
          defaultGroupFor(id) ?? NowPlayingLayoutGroupId.info;
      final int index = cleanGroups.indexWhere((g) => g.id == groupId);
      if (index < 0) continue;
      final NowPlayingLayoutGroupConfig group = cleanGroups[index];
      cleanGroups[index] = group.copyWith(
        componentIds: <String>[...group.componentIds, id],
      );
    }

    final Map<String, Object?> cleanExtra = Map<String, Object?>.from(extra);
    if (unknownGroups.isNotEmpty) {
      cleanExtra['unknownGroups'] = Map<String, Object?>.unmodifiable(
        unknownGroups,
      );
    }

    return copyWith(
      axis: axis,
      horizontalAlignment: horizontalAlignment,
      verticalAlignment: verticalAlignment,
      spacingScale: _finiteClampedDouble(spacingScale, 1.0, 0, 2),
      order: List<String>.unmodifiable(knownOrder),
      groups: List<NowPlayingLayoutGroupConfig>.unmodifiable(cleanGroups),
      extra: Map<String, Object?>.unmodifiable(cleanExtra),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    ...extra,
    'schemaVersion': schemaVersion,
    'axis': axis.id,
    'horizontalAlignment': horizontalAlignment.id,
    'verticalAlignment': verticalAlignment.id,
    'spacingScale': spacingScale,
    'order': List<Object?>.from(order),
    'groups': <Object?>[
      for (final NowPlayingLayoutGroupConfig group in groups) group.toJson(),
    ],
  };

  static NowPlayingLayoutConfig fromJson(Object? raw) {
    if (raw is! Map) return defaults;
    final Map<String, Object?> json = _asObjectMap(raw);
    final Object? orderRaw = json['order'];
    final List<String> order = orderRaw is List
        ? orderRaw.whereType<Object?>().map((Object? e) => '$e').toList()
        : NowPlayingComponentId.all;
    final Object? groupsRaw = json['groups'];
    final List<NowPlayingLayoutGroupConfig> groups = groupsRaw is List
        ? groupsRaw
              .map((Object? e) => NowPlayingLayoutGroupConfig.fromJson(e))
              .toList()
        : NowPlayingLayoutGroupConfig.defaultGroups;

    try {
      return NowPlayingLayoutConfig(
        axis: StudioLayoutAxis.fromId(json['axis']),
        horizontalAlignment: StudioLayoutAlignment.fromId(
          json['horizontalAlignment'],
        ),
        verticalAlignment: StudioLayoutAlignment.fromId(
          json['verticalAlignment'],
        ),
        spacingScale: _finiteClampedDouble(json['spacingScale'], 1.0, 0, 2),
        order: order,
        groups: groups,
        extra: Map<String, Object?>.unmodifiable(
          Map<String, Object?>.from(json)
            ..remove('schemaVersion')
            ..remove('axis')
            ..remove('horizontalAlignment')
            ..remove('verticalAlignment')
            ..remove('spacingScale')
            ..remove('order')
            ..remove('groups'),
        ),
      ).sanitized;
    } catch (_) {
      return defaults;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is NowPlayingLayoutConfig &&
      other.axis == axis &&
      other.horizontalAlignment == horizontalAlignment &&
      other.verticalAlignment == verticalAlignment &&
      other.spacingScale == spacingScale &&
      listEquals(other.order, order) &&
      listEquals(other.groups, groups) &&
      mapEquals(other.extra, extra);

  @override
  int get hashCode => Object.hash(
    axis,
    horizontalAlignment,
    verticalAlignment,
    spacingScale,
    Object.hashAll(order),
    Object.hashAll(groups),
    Object.hashAll(extra.keys),
  );
}

/// Un grupo ya resuelto para unas constraints concretas.
@immutable
class ResolvedNowPlayingLayoutGroup {
  const ResolvedNowPlayingLayoutGroup({
    required this.id,
    required this.componentIds,
    required this.axis,
    required this.horizontalAlignment,
    required this.verticalAlignment,
    required this.spacing,
  });

  final String id;
  final List<String> componentIds;
  final StudioLayoutAxis axis;
  final StudioLayoutAlignment horizontalAlignment;
  final StudioLayoutAlignment verticalAlignment;
  final double spacing;
}

/// Resultado puro y seguro de aplicar un layout a un tamaño concreto.
@immutable
class ResolvedNowPlayingLayout {
  const ResolvedNowPlayingLayout({
    required this.axis,
    required this.horizontalAlignment,
    required this.verticalAlignment,
    required this.spacing,
    required this.groups,
    required this.compact,
    required this.textScale,
    required this.isDefault,
  });

  final StudioLayoutAxis axis;
  final StudioLayoutAlignment horizontalAlignment;
  final StudioLayoutAlignment verticalAlignment;
  final double spacing;
  final List<ResolvedNowPlayingLayoutGroup> groups;
  final bool compact;
  final double textScale;
  final bool isDefault;

  List<String> get visibleComponentIds => <String>[
    for (final ResolvedNowPlayingLayoutGroup group in groups)
      ...group.componentIds,
  ];
}

/// Resuelve el layout para el espacio real disponible.
///
/// No persiste, no construye widgets y no duplica el catálogo: solo aplica
/// límites, visibilidad y reglas de seguridad sobre la configuración ya
/// saneada.
class NowPlayingLayoutResolver {
  const NowPlayingLayoutResolver._();

  static ResolvedNowPlayingLayout resolve(
    NowPlayingLayoutConfig config, {
    required double width,
    required double height,
    required double textScale,
    required Set<String> hiddenIds,
  }) {
    final ResolvedNowPlayingLayout result = _resolveUnsafe(
      config,
      width: width,
      height: height,
      textScale: textScale,
      hiddenIds: hiddenIds,
    );

    final bool essentialsPresent = NowPlayingComponentId.essentials.every(
      (String id) => result.visibleComponentIds.contains(id),
    );
    if (result.groups.isEmpty || !essentialsPresent) {
      return _resolveUnsafe(
        NowPlayingLayoutConfig.defaults,
        width: width,
        height: height,
        textScale: textScale,
        hiddenIds: const <String>{},
      );
    }
    return result;
  }

  static ResolvedNowPlayingLayout _resolveUnsafe(
    NowPlayingLayoutConfig config, {
    required double width,
    required double height,
    required double textScale,
    required Set<String> hiddenIds,
  }) {
    final double safeWidth = width.isFinite && width > 0 ? width : 320;
    final double safeHeight = height.isFinite && height > 0 ? height : 480;
    final double safeScale = textScale.isFinite && textScale > 0
        ? textScale.clamp(1.0, 3.0)
        : 1.0;
    final bool compact =
        safeWidth < 380 || safeHeight < 640 || safeScale >= 1.8;

    // El eje horizontal necesita ancho real; en móvil o con texto grande se
    // degrada a columna sin perder ningún control esencial.
    final StudioLayoutAxis axis =
        config.axis == StudioLayoutAxis.horizontal &&
            !compact &&
            safeWidth >= 720 &&
            safeHeight >= 480
        ? StudioLayoutAxis.horizontal
        : StudioLayoutAxis.vertical;

    final Set<String> hidden = <String>{
      ...hiddenIds.where(
        (String id) => !NowPlayingComponentCatalog.isEssentialId(id),
      ),
    };
    final List<String> visibleOrder = <String>[
      for (final String id in config.order)
        if (!hidden.contains(id)) id,
    ];
    for (final String id in NowPlayingComponentId.essentials) {
      if (!visibleOrder.contains(id)) visibleOrder.add(id);
    }

    final double baseSpacing = compact ? 4.0 : 8.0;
    final double scale =
        config.spacingScale.isFinite && config.spacingScale >= 0
        ? config.spacingScale
        : 1.0;
    final double extent = axis == StudioLayoutAxis.horizontal
        ? safeWidth
        : safeHeight;
    final double maxByExtent = visibleOrder.length > 1
        ? extent / (visibleOrder.length + 1)
        : baseSpacing * 2;
    final double maxSpacing = math.min(compact ? 8.0 : 18.0, maxByExtent);
    final double spacing = _finiteClampedDouble(
      baseSpacing * scale / (safeScale >= 1.8 ? safeScale : 1.0),
      baseSpacing,
      0,
      math.max(0, maxSpacing),
    );

    final List<ResolvedNowPlayingLayoutGroup> groups =
        <ResolvedNowPlayingLayoutGroup>[];
    for (final NowPlayingLayoutGroupConfig group in config.groups) {
      final List<String> ids = <String>[
        for (final String id in group.componentIds)
          if (visibleOrder.contains(id)) id,
      ];
      if (ids.isEmpty) continue;
      groups.add(
        ResolvedNowPlayingLayoutGroup(
          id: group.id,
          componentIds: List<String>.unmodifiable(ids),
          axis:
              group.axis == StudioLayoutAxis.horizontal &&
                  !compact &&
                  safeWidth >= 720
              ? StudioLayoutAxis.horizontal
              : StudioLayoutAxis.vertical,
          horizontalAlignment: group.horizontalAlignment,
          verticalAlignment: group.verticalAlignment,
          spacing: _finiteClampedDouble(
            spacing * group.spacingScale,
            spacing,
            0,
            math.max(0, maxSpacing),
          ),
        ),
      );
    }

    return ResolvedNowPlayingLayout(
      axis: axis,
      horizontalAlignment: config.horizontalAlignment,
      verticalAlignment: config.verticalAlignment,
      spacing: spacing,
      groups: List<ResolvedNowPlayingLayoutGroup>.unmodifiable(groups),
      compact: compact,
      textScale: safeScale,
      isDefault: config.isDefault,
    );
  }
}
