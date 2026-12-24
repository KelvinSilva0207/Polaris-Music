import 'package:flutter/material.dart';

import '../../../core/studio/now_playing_component_catalog.dart';
import '../../../core/studio/studio_component_config.dart';
import '../../../core/studio/studio_component_editor_service.dart';
import '../../../core/studio/studio_property.dart';
import '../../../core/theme/theme_tokens.dart';
import '../../../shared/widgets/polaris_surface.dart';
import '../../../shared/widgets/section_header.dart';
import 'studio_property_controls.dart';

/// Editor de componentes del catálogo: nunca inventa propiedades ni valores.
class StudioComponentEditor extends StatelessWidget {
  const StudioComponentEditor({
    super.key,
    required this.scope,
    required this.selectedId,
    required this.onSelect,
    required this.onScopeChanged,
  });

  static const StudioComponentEditorService _editor =
      StudioComponentEditorService();

  final StudioComponentScopeConfig scope;
  final String selectedId;
  final ValueChanged<String> onSelect;
  final ValueChanged<StudioComponentScopeConfig> onScopeChanged;

  @override
  Widget build(BuildContext context) {
    final StudioComponentDefinition selected =
        _editor.getComponent(selectedId) ??
        NowPlayingComponentCatalog.components.first;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool wide = constraints.maxWidth >= 900;
        final Widget list = _ComponentList(
          scope: scope,
          selectedId: selected.id,
          onSelect: onSelect,
        );
        final Widget detail = _ComponentDetail(
          definition: selected,
          scope: scope,
          onScopeChanged: onScopeChanged,
        );
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(width: 280, child: list),
              const SizedBox(width: 16),
              Expanded(child: detail),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[list, const SizedBox(height: 12), detail],
        );
      },
    );
  }
}

class _ComponentList extends StatelessWidget {
  const _ComponentList({
    required this.scope,
    required this.selectedId,
    required this.onSelect,
  });

  final StudioComponentScopeConfig scope;
  final String selectedId;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final List<Widget> children = <Widget>[
      const SectionHeader(
        title: 'Componentes',
        subtitle: 'Agrupados por categoría · 16 disponibles',
        padding: EdgeInsets.zero,
      ),
      const SizedBox(height: 10),
    ];
    for (final StudioComponentCategory category
        in StudioComponentCategory.values) {
      final List<StudioComponentDefinition> definitions =
          NowPlayingComponentCatalog.all()
              .where((StudioComponentDefinition d) => d.category == category)
              .toList(growable: false);
      if (definitions.isEmpty) continue;
      children.addAll(<Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
          child: Text(
            category.label.toUpperCase(),
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: context.inkAlpha(0.52), letterSpacing: 1.1),
          ),
        ),
        PolarisSurface(
          padding: const EdgeInsets.all(6),
          child: Column(
            children: <Widget>[
              for (final StudioComponentDefinition definition in definitions)
                ListTile(
                  key: ValueKey<String>('studio-component-${definition.id}'),
                  selected: definition.id == selectedId,
                  dense: true,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  leading: Icon(
                    _iconFor(definition),
                    size: 18,
                    color: definition.id == selectedId
                        ? context.accent
                        : context.inkAlpha(0.64),
                  ),
                  title: Text(definition.label),
                  subtitle: definition.essential
                      ? Text(
                          'Esencial',
                          style: TextStyle(fontSize: 11, color: context.accent),
                        )
                      : null,
                  onTap: () => onSelect(definition.id),
                ),
            ],
          ),
        ),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  IconData _iconFor(StudioComponentDefinition definition) =>
      switch (definition.category) {
        StudioComponentCategory.artwork => Icons.image_outlined,
        StudioComponentCategory.info => Icons.text_fields_rounded,
        StudioComponentCategory.playback => Icons.play_circle_outline_rounded,
        StudioComponentCategory.actions => Icons.touch_app_outlined,
        StudioComponentCategory.secondary => Icons.tune_rounded,
      };
}

class _ComponentDetail extends StatelessWidget {
  const _ComponentDetail({
    required this.definition,
    required this.scope,
    required this.onScopeChanged,
  });

  static const StudioComponentEditorService _editor =
      StudioComponentEditorService();

  final StudioComponentDefinition definition;
  final StudioComponentScopeConfig scope;
  final ValueChanged<StudioComponentScopeConfig> onScopeChanged;

  @override
  Widget build(BuildContext context) {
    final StudioComponentConfig config = scope.configFor(definition.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SectionHeader(
          title: definition.label,
          subtitle: definition.description,
          padding: EdgeInsets.zero,
          trailing: OutlinedButton.icon(
            key: const ValueKey<String>('studio-restore-component'),
            onPressed: () => onScopeChanged(
              scope.withComponentConfig(
                StudioComponentConfig.defaultsFor(definition.id),
              ),
            ),
            icon: const Icon(Icons.restore_rounded, size: 16),
            label: const Text('Restaurar componente'),
          ),
        ),
        if (definition.essential || !definition.canHide)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _InfoChip(
              icon: Icons.lock_outline_rounded,
              text: 'Componente esencial: siempre visible',
            ),
          ),
        for (final StudioPropertyDefinition<Object?> property
            in definition.properties)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: StudioPropertyControls(
              key: ValueKey<String>(
                'studio-property-${definition.id}-${property.key}',
              ),
              definition: property,
              value: config[property.key] ?? property.defaultValue,
              onChanged: (Object? value) => onScopeChanged(
                _editor.updateScopeProperty(
                  scope: scope,
                  componentId: definition.id,
                  propertyKey: property.key,
                  value: value,
                ),
              ),
              onRestore: () => onScopeChanged(
                _editor.updateScopeProperty(
                  scope: scope,
                  componentId: definition.id,
                  propertyKey: property.key,
                  value: property.defaultValue,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    children: <Widget>[
      Icon(icon, size: 16, color: context.accent),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: context.accent),
        ),
      ),
    ],
  );
}
