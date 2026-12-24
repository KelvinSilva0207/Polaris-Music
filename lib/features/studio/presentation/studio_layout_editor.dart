import 'package:flutter/material.dart';

import '../../../core/studio/now_playing_component_catalog.dart';
import '../../../core/studio/now_playing_component_ids.dart';
import '../../../core/studio/now_playing_layout.dart';
import '../../../core/studio/studio_component_config.dart';
import '../../../core/studio/studio_property.dart';
import '../../../core/theme/theme_tokens.dart';
import '../../../shared/widgets/polaris_surface.dart';
import '../../../shared/widgets/section_header.dart';

/// Editor del layout de Studio 05. Usa el saneado del motor: ninguna acción
/// puede duplicar componentes, perder esenciales ni escribir espaciado negativo.
class StudioLayoutEditor extends StatelessWidget {
  const StudioLayoutEditor({
    super.key,
    required this.scope,
    required this.onScopeChanged,
  });

  final StudioComponentScopeConfig scope;
  final ValueChanged<StudioComponentScopeConfig> onScopeChanged;

  @override
  Widget build(BuildContext context) {
    final NowPlayingLayoutConfig layout = scope.layout;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SectionHeader(
          title: 'Distribución',
          subtitle: 'Orden, alineación y espaciado aplicados por el motor',
          padding: EdgeInsets.zero,
        ),
        const SizedBox(height: 10),
        PolarisSurface(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Eje principal',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              SegmentedButton<StudioLayoutAxis>(
                key: const ValueKey<String>('studio-layout-axis'),
                segments: const <ButtonSegment<StudioLayoutAxis>>[
                  ButtonSegment(
                    value: StudioLayoutAxis.vertical,
                    label: Text('Vertical'),
                    icon: Icon(Icons.view_stream_rounded, size: 18),
                  ),
                  ButtonSegment(
                    value: StudioLayoutAxis.horizontal,
                    label: Text('Horizontal'),
                    icon: Icon(Icons.view_column_rounded, size: 18),
                  ),
                ],
                selected: <StudioLayoutAxis>{layout.axis},
                onSelectionChanged: (Set<StudioLayoutAxis> next) =>
                    _updateLayout(layout.copyWith(axis: next.first)),
              ),
              const SizedBox(height: 14),
              _AlignmentSelector(
                label: 'Alineación horizontal',
                value: layout.horizontalAlignment,
                onChanged: (StudioLayoutAlignment next) =>
                    _updateLayout(layout.copyWith(horizontalAlignment: next)),
              ),
              const SizedBox(height: 10),
              _AlignmentSelector(
                label: 'Alineación vertical',
                value: layout.verticalAlignment,
                vertical: true,
                onChanged: (StudioLayoutAlignment next) =>
                    _updateLayout(layout.copyWith(verticalAlignment: next)),
              ),
              const SizedBox(height: 6),
              _SpacingSlider(
                label: 'Espaciado general',
                value: layout.spacingScale,
                onChanged: (double next) =>
                    _updateLayout(layout.copyWith(spacingScale: next)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        for (final NowPlayingLayoutGroupConfig group in layout.groups)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _GroupCard(
              group: group,
              allGroups: layout.groups,
              onChanged: (NowPlayingLayoutGroupConfig next) => _updateLayout(
                layout.copyWith(
                  groups: <NowPlayingLayoutGroupConfig>[
                    for (final NowPlayingLayoutGroupConfig current
                        in layout.groups)
                      current.id == next.id ? next : current,
                  ],
                ),
              ),
              onMove: (String componentId, int delta) =>
                  _move(group.id, componentId, delta),
              onRegroup: (String componentId, String targetId) =>
                  _regroup(componentId, targetId),
            ),
          ),
      ],
    );
  }

  void _updateLayout(NowPlayingLayoutConfig layout) =>
      onScopeChanged(scope.withLayout(layout));

  void _move(String groupId, String componentId, int delta) {
    final NowPlayingLayoutConfig layout = scope.layout;
    _updateLayout(
      layout.copyWith(
        groups: <NowPlayingLayoutGroupConfig>[
          for (final NowPlayingLayoutGroupConfig group in layout.groups)
            group.id == groupId
                ? _moveInGroup(group, componentId, delta)
                : group,
        ],
      ),
    );
  }

  NowPlayingLayoutGroupConfig _moveInGroup(
    NowPlayingLayoutGroupConfig group,
    String componentId,
    int delta,
  ) {
    final List<String> ids = List<String>.from(group.componentIds);
    final int from = ids.indexOf(componentId);
    final int to = from + delta;
    if (from < 0 || to < 0 || to >= ids.length) return group;
    final String moved = ids.removeAt(from);
    ids.insert(to, moved);
    return group.copyWith(componentIds: ids);
  }

  void _regroup(String componentId, String targetId) {
    if (NowPlayingComponentId.essentials.contains(componentId)) return;
    final NowPlayingLayoutConfig layout = scope.layout;
    final List<NowPlayingLayoutGroupConfig> groups =
        <NowPlayingLayoutGroupConfig>[];
    for (final NowPlayingLayoutGroupConfig group in layout.groups) {
      final List<String> ids = List<String>.from(group.componentIds)
        ..remove(componentId);
      if (group.id == targetId && !ids.contains(componentId)) {
        ids.add(componentId);
      }
      groups.add(group.copyWith(componentIds: ids));
    }
    _updateLayout(layout.copyWith(groups: groups));
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.group,
    required this.allGroups,
    required this.onChanged,
    required this.onMove,
    required this.onRegroup,
  });

  final NowPlayingLayoutGroupConfig group;
  final List<NowPlayingLayoutGroupConfig> allGroups;
  final ValueChanged<NowPlayingLayoutGroupConfig> onChanged;
  final void Function(String componentId, int delta) onMove;
  final void Function(String componentId, String targetId) onRegroup;

  @override
  Widget build(BuildContext context) {
    return PolarisSurface(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  _groupLabel(group.id),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              Text(
                '${group.componentIds.length} componentes',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: context.inkAlpha(0.52)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final String id in group.componentIds)
                _ComponentChip(
                  componentId: id,
                  group: group,
                  allGroups: allGroups,
                  onMove: onMove,
                  onRegroup: onRegroup,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: _AlignmentSelector(
                  label: 'Alineación',
                  value: group.horizontalAlignment,
                  compact: true,
                  onChanged: (StudioLayoutAlignment next) =>
                      onChanged(group.copyWith(horizontalAlignment: next)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _SpacingSlider(
            label: 'Espaciado del grupo',
            value: group.spacingScale,
            onChanged: (double next) =>
                onChanged(group.copyWith(spacingScale: next)),
          ),
        ],
      ),
    );
  }

  String _groupLabel(String id) => switch (id) {
    NowPlayingLayoutGroupId.artwork => 'Carátula',
    NowPlayingLayoutGroupId.info => 'Información',
    NowPlayingLayoutGroupId.playback => 'Reproducción',
    NowPlayingLayoutGroupId.actions => 'Acciones',
    NowPlayingLayoutGroupId.secondary => 'Secundario',
    _ => id,
  };
}

class _ComponentChip extends StatelessWidget {
  const _ComponentChip({
    required this.componentId,
    required this.group,
    required this.allGroups,
    required this.onMove,
    required this.onRegroup,
  });

  final String componentId;
  final NowPlayingLayoutGroupConfig group;
  final List<NowPlayingLayoutGroupConfig> allGroups;
  final void Function(String componentId, int delta) onMove;
  final void Function(String componentId, String targetId) onRegroup;

  @override
  Widget build(BuildContext context) {
    final StudioComponentDefinition? definition =
        NowPlayingComponentCatalog.byId(componentId);
    final bool essential = NowPlayingComponentId.essentials.contains(
      componentId,
    );
    final int index = group.componentIds.indexOf(componentId);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        InputChip(
          key: ValueKey<String>('studio-layout-chip-$componentId'),
          label: Text(definition?.label ?? componentId),
          avatar: essential
              ? Icon(
                  Icons.lock_outline_rounded,
                  size: 14,
                  color: context.accent,
                )
              : null,
          onPressed: essential ? null : () => _showGroupPicker(context),
        ),
        IconButton(
          key: ValueKey<String>('studio-layout-up-$componentId'),
          tooltip: 'Subir ${definition?.label ?? componentId}',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 18),
          onPressed: index <= 0 ? null : () => onMove(componentId, -1),
        ),
        IconButton(
          key: ValueKey<String>('studio-layout-down-$componentId'),
          tooltip: 'Bajar ${definition?.label ?? componentId}',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
          onPressed: index >= group.componentIds.length - 1
              ? null
              : () => onMove(componentId, 1),
        ),
      ],
    );
  }

  Future<void> _showGroupPicker(BuildContext context) async {
    final String? target = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: Text(
          'Mover ${NowPlayingComponentCatalog.byId(componentId)?.label ?? componentId}',
        ),
        children: <Widget>[
          for (final NowPlayingLayoutGroupConfig option in allGroups)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(option.id),
              child: Text(option.id),
            ),
        ],
      ),
    );
    if (target != null) onRegroup(componentId, target);
  }
}

class _AlignmentSelector extends StatelessWidget {
  const _AlignmentSelector({
    required this.label,
    required this.value,
    required this.onChanged,
    this.vertical = false,
    this.compact = false,
  });

  final String label;
  final StudioLayoutAlignment value;
  final ValueChanged<StudioLayoutAlignment> onChanged;
  final bool vertical;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final List<StudioLayoutAlignment> options = vertical
        ? const <StudioLayoutAlignment>[
            StudioLayoutAlignment.start,
            StudioLayoutAlignment.center,
            StudioLayoutAlignment.end,
            StudioLayoutAlignment.spaceBetween,
            StudioLayoutAlignment.spaceEvenly,
          ]
        : const <StudioLayoutAlignment>[
            StudioLayoutAlignment.start,
            StudioLayoutAlignment.center,
            StudioLayoutAlignment.end,
            StudioLayoutAlignment.stretch,
          ];
    return DropdownButtonFormField<StudioLayoutAlignment>(
      key: ValueKey<String>(
        'studio-alignment-${compact ? 'group' : 'global'}-${vertical ? 'v' : 'h'}',
      ),
      initialValue: options.contains(value) ? value : options.first,
      isDense: true,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      items: <DropdownMenuItem<StudioLayoutAlignment>>[
        for (final StudioLayoutAlignment option in options)
          DropdownMenuItem<StudioLayoutAlignment>(
            value: option,
            child: Text(option.id),
          ),
      ],
      onChanged: (StudioLayoutAlignment? next) {
        if (next != null) onChanged(next);
      },
    );
  }
}

class _SpacingSlider extends StatelessWidget {
  const _SpacingSlider({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final double safe = value.isFinite ? value.clamp(0, 2).toDouble() : 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: Text(label)),
            Text(
              safe.toStringAsFixed(2),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: context.inkAlpha(0.56)),
            ),
          ],
        ),
        Slider(
          key: ValueKey<String>('studio-spacing-${label.hashCode}'),
          value: safe,
          min: 0,
          max: 2,
          divisions: 20,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
