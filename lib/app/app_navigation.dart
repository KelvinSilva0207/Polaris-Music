import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme_config.dart';
import '../core/theme/theme_tokens.dart';

/// Secciones de la navegación principal, en el orden solicitado:
/// 1. Reproductor, 2. Biblioteca, 3. Online, 4. Ajustes.
///
/// El ecualizador queda fuera: se abre desde los controles del reproductor y
/// desde Ajustes, sin ocupar un hueco en la barra superior.
enum AppSection { player, library, online, settings }

extension AppSectionX on AppSection {
  String get label => switch (this) {
    AppSection.player => 'Reproductor',
    AppSection.library => 'Biblioteca',
    AppSection.online => 'Online',
    AppSection.settings => 'Ajustes',
  };

  IconData get icon => switch (this) {
    AppSection.player => Icons.play_circle_outline_rounded,
    AppSection.library => Icons.library_music_outlined,
    AppSection.online => Icons.cloud_outlined,
    AppSection.settings => Icons.settings_outlined,
  };

  IconData get activeIcon => switch (this) {
    AppSection.player => Icons.play_circle_rounded,
    AppSection.library => Icons.library_music_rounded,
    AppSection.online => Icons.cloud_rounded,
    AppSection.settings => Icons.settings_rounded,
  };
}

/// Sección activa. La app arranca siempre en el reproductor.
final StateProvider<AppSection> appSectionProvider = StateProvider<AppSection>(
  (_) => AppSection.player,
);

/// Menú de navegación compacto.
///
/// Vive dentro de la barra inferior (mini reproductor) en las secciones que no
/// son el reproductor: así el ⋮ deja de flotar suelto sobre la Biblioteca y
/// comparte el mismo panel que la cola y los controles. En la pantalla completa
/// del reproductor los controles ya incluyen su propio ⋮ bajo el corazón.
class NavigationOverflowMenu extends ConsumerWidget {
  const NavigationOverflowMenu({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppSection selected = ref.watch(appSectionProvider);
    final DesignLanguage language = context.tokens.designLanguage;

    return PopupMenuButton<AppSection>(
      tooltip: 'Navegación',
      color: context.tokens.panelOverlay,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(language.navRadius),
        side: language.borderWidth == 0
            ? BorderSide.none
            : BorderSide(
                color: context.tokens.panelBorder,
                width: language.borderWidth,
              ),
      ),
      offset: const Offset(0, -208),
      icon: SizedBox(
        width: 36,
        height: 36,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.tokens.panelOverlay.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(language.navRadius),
            border: language.borderWidth == 0
                ? null
                : Border.all(
                    color: context.tokens.panelBorder,
                    width: language.borderWidth,
                  ),
          ),
          child: Icon(
            Icons.more_vert_rounded,
            size: 20,
            color: context.inkAlpha(0.78),
          ),
        ),
      ),
      onSelected: (AppSection section) =>
          ref.read(appSectionProvider.notifier).state = section,
      itemBuilder: (BuildContext context) => AppSection.values
          .map(
            (AppSection section) => PopupMenuItem<AppSection>(
              value: section,
              child: Row(
                children: <Widget>[
                  Icon(
                    section == selected ? section.activeIcon : section.icon,
                    size: 20,
                    color: section == selected
                        ? context.accent
                        : context.inkAlpha(0.70),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    language.uppercaseLabels
                        ? section.label.toUpperCase()
                        : section.label,
                    style: TextStyle(
                      fontWeight: section == selected
                          ? FontWeight.w800
                          : FontWeight.w500,
                      color: context.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
    );
  }
}
