import 'package:flutter/widgets.dart';

import '../../core/theme/motion_config.dart';

/// Configuración de movimiento publicada por `MotionScope`.
///
/// Vive en un archivo sin dependencias de Riverpod ni del localizador de
/// servicios para que widgets aislados (como el ecualizador) puedan leerla sin
/// arrastrar toda la capa de servicios.
class MotionScopeData extends InheritedWidget {
  const MotionScopeData({
    required this.config,
    required super.child,
    super.key,
  });

  final MotionConfig config;

  static MotionConfig of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MotionScopeData>()?.config ??
      MotionConfig.defaults;

  @override
  bool updateShouldNotify(MotionScopeData oldWidget) =>
      oldWidget.config != config;
}

/// Configuración de movimiento vigente en este contexto.
extension MotionContext on BuildContext {
  MotionConfig get motion => MotionScopeData.of(this);
}

/// Comprobación única para animaciones que deben detenerse en pausa,
/// minimizado, pestaña oculta o cuando el sistema pide reducir movimiento.
extension MotionGate on BuildContext {
  bool motionAllowed(MotionCategory category) =>
      motion.enabled(category) &&
      // ignore: deprecated_member_use
      TickerMode.of(this) &&
      !MediaQuery.of(this).disableAnimations;

  bool ambientMotionAllowed({required bool playing}) =>
      playing && motionAllowed(MotionCategory.ambient);
}
