import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'now_playing_component_catalog.dart';
import 'now_playing_component_ids.dart';
import 'now_playing_layout.dart';
import 'studio_component_config.dart';
import 'studio_property.dart';
import 'studio_personalization.dart';
import 'studio_platform.dart';

/// Resuelve los valores efectivos de Now Playing para renderizar.
///
/// - Puro/solo lectura: no persiste y no construye UI.
/// - Toma defaults y límites del catálogo, nunca de literales duplicados.
/// - Aplica seguridad de componentes esenciales y del layout (Studio 05).
class NowPlayingStudioResolver {
  const NowPlayingStudioResolver(this._scope);

  final StudioComponentScopeConfig _scope;

  factory NowPlayingStudioResolver.fromProfile(StudioPlatformProfile profile) {
    return NowPlayingStudioResolver(profile.activeNowPlayingComponents);
  }

  static const NowPlayingStudioResolver defaults = NowPlayingStudioResolver(
    StudioComponentScopeConfig(),
  );

  StudioComponentConfig _cfg(String id) => _scope.configFor(id);

  StudioPropertyDefinition<Object?>? _prop(String id, String key) =>
      NowPlayingComponentCatalog.byId(id)?.property(key);

  Object? _value(String id, String key) {
    final Object? stored = _cfg(id)[key];
    if (stored != null) return stored;
    return _prop(id, key)?.defaultValue;
  }

  double _num(String id, String key) {
    final StudioPropertyDefinition<Object?>? prop = _prop(id, key);
    final Object? fallbackRaw = prop?.defaultValue;
    final double fallback = fallbackRaw is num ? fallbackRaw.toDouble() : 0;
    final Object? raw = _value(id, key);
    final double value = raw is num ? raw.toDouble() : fallback;
    if (value.isNaN || value.isInfinite) return fallback;
    final double min = prop?.min?.toDouble() ?? value;
    final double max = prop?.max?.toDouble() ?? value;
    return value.clamp(min, max).toDouble();
  }

  int _integer(String id, String key) {
    final StudioPropertyDefinition<Object?>? prop = _prop(id, key);
    final Object? fallbackRaw = prop?.defaultValue;
    final int fallback = fallbackRaw is num ? fallbackRaw.toInt() : 0;
    final Object? raw = _value(id, key);
    final int value = raw is num ? raw.toInt() : fallback;
    final int min = prop?.min?.toInt() ?? value;
    final int max = prop?.max?.toInt() ?? value;
    return value.clamp(min, max);
  }

  bool _bool(String id, String key) {
    final Object? fallback = _prop(id, key)?.defaultValue;
    final Object? raw = _value(id, key);
    return raw is bool ? raw : (fallback is bool ? fallback : false);
  }

  String _enum(String id, String key) {
    final StudioPropertyDefinition<Object?>? prop = _prop(id, key);
    final String fallback = prop?.defaultValue is String
        ? prop!.defaultValue! as String
        : '';
    final Object? raw = _value(id, key);
    if (raw is String && (prop?.enumValues ?? const <String>[]).contains(raw)) {
      return raw;
    }
    return fallback;
  }

  Color? _color(String id, String key) {
    final Object? raw = _value(id, key);
    if (raw is num) return Color(raw.toInt() & 0xFFFFFFFF);
    return null;
  }

  bool _visible(String id) {
    final StudioComponentDefinition? def = NowPlayingComponentCatalog.byId(id);
    if (def == null || def.essential || !def.canHide) return true;
    return _bool(id, 'visible');
  }

  /// Returns true when a property was customized relative to the catalog default.
  ///
  /// normalizedScope persists every property with its default value, so mere
  /// key presence cannot distinguish a user edit from an untouched default.
  /// This keeps explicit Studio alignments without changing Windows defaults.
  bool hasExplicitProperty(String componentId, String key) {
    final StudioComponentConfig? config = _scope.components[componentId];
    final Object? stored = config?.properties[key];
    if (stored == null || config == null) return false;
    final Object? rawExplicit = config.extra['explicitProperties'];
    if (rawExplicit is List<Object?>) {
      return rawExplicit.contains(key);
    }
    // Perfiles persistidos antes del marcador: solo difieren del default
    // cuando el valor guardado es distinto al del catalogo.
    return stored != _prop(componentId, key)?.defaultValue;
  }

  // ---- Layout (Studio 05) ----
  NowPlayingLayoutConfig get layout => _scope.layout;
  bool get hasLayoutOverrides => !layout.isDefault;

  ResolvedNowPlayingLayout resolveLayout({
    required double width,
    required double height,
    required double textScale,
  }) {
    final Set<String> hiddenIds = <String>{
      for (final StudioComponentDefinition def
          in NowPlayingComponentCatalog.all())
        if (!_visible(def.id)) def.id,
    };
    return NowPlayingLayoutResolver.resolve(
      layout,
      width: width,
      height: height,
      textScale: textScale,
      hiddenIds: hiddenIds,
    );
  }

  // ---- Artwork ----
  double get artworkScale => _num(NowPlayingComponentId.artwork, 'scale');
  double get artworkCornerRadiusScale =>
      _num(NowPlayingComponentId.artwork, 'cornerRadiusScale');
  double get artworkOpacity => _num(NowPlayingComponentId.artwork, 'opacity');
  bool get artworkShadowEnabled =>
      _bool(NowPlayingComponentId.artwork, 'shadowEnabled');

  /// Multiplicador sobre la sombra original (1.0 = aspecto actual).
  double get artworkShadowIntensity =>
      _num(NowPlayingComponentId.artwork, 'shadowIntensity');
  bool get artworkAnimationEnabled =>
      _bool(NowPlayingComponentId.artwork, 'animationEnabled');

  // ---- Título / artista ----
  double get titleScale => _num(NowPlayingComponentId.title, 'scale');
  double get titleOpacity => _num(NowPlayingComponentId.title, 'opacity');
  TextAlign get titleAlign =>
      _toAlign(_enum(NowPlayingComponentId.title, 'alignment'));
  int get titleMaxLines => _integer(NowPlayingComponentId.title, 'maxLines');
  Color? get titleColor => _color(NowPlayingComponentId.title, 'colorArgb');

  double get artistScale => _num(NowPlayingComponentId.artist, 'scale');
  double get artistOpacity => _num(NowPlayingComponentId.artist, 'opacity');
  TextAlign get artistAlign =>
      _toAlign(_enum(NowPlayingComponentId.artist, 'alignment'));
  int get artistMaxLines => _integer(NowPlayingComponentId.artist, 'maxLines');
  Color? get artistColor => _color(NowPlayingComponentId.artist, 'colorArgb');

  // ---- Metadatos / insignia / secundarios ----
  bool get metadataVisible => _visible(NowPlayingComponentId.metadata);
  double get metadataScale => _num(NowPlayingComponentId.metadata, 'scale');
  double get metadataOpacity => _num(NowPlayingComponentId.metadata, 'opacity');
  TextAlign get metadataAlign =>
      _toAlign(_enum(NowPlayingComponentId.metadata, 'alignment'));

  bool get originBadgeVisible => _visible(NowPlayingComponentId.originBadge);
  double get originBadgeScale =>
      _num(NowPlayingComponentId.originBadge, 'scale');
  double get originBadgeOpacity =>
      _num(NowPlayingComponentId.originBadge, 'opacity');

  bool get lyricsPeekVisible => _visible(NowPlayingComponentId.lyricsPeek);
  double get lyricsPeekOpacity =>
      _num(NowPlayingComponentId.lyricsPeek, 'opacity');

  bool get secondaryInfoVisible =>
      _visible(NowPlayingComponentId.secondaryInfo);
  double get secondaryInfoOpacity =>
      _num(NowPlayingComponentId.secondaryInfo, 'opacity');

  // ---- Progreso ----
  double get progressScale => _num(NowPlayingComponentId.progress, 'scale');
  double get progressOpacity => _num(NowPlayingComponentId.progress, 'opacity');
  bool get progressShowTimes =>
      _bool(NowPlayingComponentId.progress, 'showTimes');
  Color? get progressAccentColor =>
      _color(NowPlayingComponentId.progress, 'accentColorArgb');

  // ---- Transporte ----
  double get transportPreviousSizeScale =>
      _num(NowPlayingComponentId.transportPrevious, 'sizeScale');
  double get transportPreviousOpacity =>
      _num(NowPlayingComponentId.transportPrevious, 'opacity');

  double get transportPlayPauseSizeScale =>
      _num(NowPlayingComponentId.transportPlayPause, 'sizeScale');
  double get transportPlayPauseEmphasis =>
      _num(NowPlayingComponentId.transportPlayPause, 'emphasis');

  double get transportNextSizeScale =>
      _num(NowPlayingComponentId.transportNext, 'sizeScale');
  double get transportNextOpacity =>
      _num(NowPlayingComponentId.transportNext, 'opacity');

  bool get shuffleVisible => _visible(NowPlayingComponentId.transportShuffle);
  double get shuffleSizeScale =>
      _num(NowPlayingComponentId.transportShuffle, 'sizeScale');
  double get shuffleOpacity =>
      _num(NowPlayingComponentId.transportShuffle, 'opacity');

  bool get repeatVisible => _visible(NowPlayingComponentId.transportRepeat);
  double get repeatSizeScale =>
      _num(NowPlayingComponentId.transportRepeat, 'sizeScale');
  double get repeatOpacity =>
      _num(NowPlayingComponentId.transportRepeat, 'opacity');

  // ---- Acciones / controles secundarios ----
  bool get queueButtonVisible => _visible(NowPlayingComponentId.queueButton);
  double get queueButtonOpacity =>
      _num(NowPlayingComponentId.queueButton, 'opacity');

  bool get favoriteButtonVisible =>
      _visible(NowPlayingComponentId.favoriteButton);
  double get favoriteButtonOpacity =>
      _num(NowPlayingComponentId.favoriteButton, 'opacity');

  bool get volumeVisible => _visible(NowPlayingComponentId.volume);
  double get volumeScale => _num(NowPlayingComponentId.volume, 'scale');
  double get volumeOpacity => _num(NowPlayingComponentId.volume, 'opacity');

  static TextAlign _toAlign(String value) {
    switch (value) {
      case 'left':
        return TextAlign.left;
      case 'right':
        return TextAlign.right;
      case 'center':
      default:
        return TextAlign.center;
    }
  }

  /// Acota una opacidad de Studio a `[0.0, 1.0]`, tolerando `NaN`/`Infinity`.
  static double clampOpacity(double value) =>
      value.isFinite ? value.clamp(0.0, 1.0).toDouble() : 1.0;

  /// Escala un radio de esquina base según `artwork.cornerRadiusScale`.
  /// Con `scale == 1.0` devuelve exactamente [baseRadius].
  static double resolveArtworkRadius(double baseRadius, double scale) {
    final double safeScale = scale.isFinite
        ? scale.clamp(0.5, 1.5).toDouble()
        : 1.0;
    return math.max(0.0, baseRadius * safeScale);
  }

  /// Ajusta las sombras base según `artwork.shadowEnabled` y
  /// `artwork.shadowIntensity`. Con (`true`, `1.0`) devuelve [base] intacta.
  static List<BoxShadow>? resolveArtworkShadows(
    List<BoxShadow> base, {
    required bool enabled,
    required double intensity,
  }) {
    if (!enabled || !intensity.isFinite || intensity <= 0) return null;
    final double factor = intensity.clamp(0.0, 2.0).toDouble();
    if (factor == 1.0) return base;
    return base
        .map(
          (BoxShadow shadow) => shadow.copyWith(
            color: shadow.color.withValues(
              alpha: (shadow.color.a * factor).clamp(0.0, 1.0),
            ),
            blurRadius: shadow.blurRadius * factor,
          ),
        )
        .toList(growable: false);
  }

  /// Calcula el diámetro efectivo de Play/Pause según `sizeScale`.
  static double resolvePlayPauseDiameter(
    double baseDiameter,
    double sizeScale,
  ) {
    final double safeScale = sizeScale.isFinite
        ? sizeScale.clamp(0.8, 1.4).toDouble()
        : 1.0;
    return (baseDiameter * safeScale).clamp(44.0, 76.0).toDouble();
  }

  /// Aplica `opacity` de forma independiente tanto si hay `customColor` como
  /// si se usa `fallbackColor`.
  static Color resolveColorWithOpacity({
    required Color? customColor,
    required double opacity,
    required Color fallbackColor,
  }) {
    final double safeOpacity = clampOpacity(opacity);
    final Color base = customColor ?? fallbackColor;
    return base.withValues(alpha: (base.a * safeOpacity).clamp(0.0, 1.0));
  }
}

/// Conveniencia para seleccionar el perfil de plataforma de forma segura.
StudioPlatformProfile studioProfileForPlatform(
  StudioPersonalization personalization,
  StudioPlatform? platform,
) {
  if (platform == null) return StudioPlatformProfile.defaults();
  return personalization.profileFor(platform);
}
