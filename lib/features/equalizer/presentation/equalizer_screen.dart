import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/models/equalizer_config.dart';
import '../../../core/models/equalizer_preset.dart';
import '../../../core/theme/motion_config.dart';
import '../../../core/theme/theme_tokens.dart';
import '../../../shared/widgets/motion_scope_context.dart';
import '../domain/equalizer_controller.dart';
import 'eq_curve_painter.dart';
import 'equalizer_providers.dart';
import 'parametric_eq_view.dart';
import 'precision_controls.dart';
import 'subharmonic_control.dart';

/// Ecualizador gráfico configurable + paramétrico + sub-armónico.
///
/// Los ajustes se aplican al audio mediante los filtros `lavfi` de libmpv
/// (Windows y Android). En plataformas sin DSP la pantalla lo indica y los
/// valores se siguen guardando como perfil.
class EqualizerScreen extends ConsumerWidget {
  const EqualizerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final EqualizerState state = ref.watch(equalizerControllerProvider);
    final EqualizerController controller = ref.read(
      equalizerControllerProvider.notifier,
    );
    final bool backend = ref.watch(equalizerBackendAvailableProvider);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // En ventanas amplias la columna se centra con un ancho legible; en
        // pantallas estrechas conserva 24 px de margen y desplazamiento
        // horizontal donde hace falta (bandas, chips y curva).
        final double horizontal = constraints.maxWidth > 1128
            ? (constraints.maxWidth - 1080) / 2
            : 24;
        return ListView(
          padding: EdgeInsets.fromLTRB(horizontal, 20, horizontal, 120),
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Ecualizador',
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(fontSize: 30),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${state.config.frequencies.length} bandas · '
                        '${state.mode.label} · '
                        '${state.sub.enabled ? 'sub' : 'sin sub'}',
                        style: TextStyle(color: context.inkAlpha(0.54)),
                      ),
                    ],
                  ),
                ),
                Switch(value: state.enabled, onChanged: controller.setEnabled),
              ],
            ),
            const SizedBox(height: 14),
            if (backend)
              _DspStatus(
                enabled: state.enabled,
                mode: state.mode,
                subEnabled: state.sub.enabled,
                pure: state.pure,
                degraded: state.dspDegraded,
              )
            else
              const _DspNotice(),
            const SizedBox(height: 10),
            _DeviceProfileCard(state: state, controller: controller),
            const SizedBox(height: 10),
            _PresetSelector(state: state, controller: controller),
            const SizedBox(height: 16),
            // En pantallas muy estrechas el selector puede desplazarse en
            // horizontal en vez de desbordar la fila.
            Align(
              alignment: Alignment.centerLeft,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SegmentedButton<EqMode>(
                  segments: const <ButtonSegment<EqMode>>[
                    ButtonSegment<EqMode>(
                      value: EqMode.graphic,
                      label: Text('Gráfico'),
                      icon: Icon(Icons.bar_chart_rounded, size: 16),
                    ),
                    ButtonSegment<EqMode>(
                      value: EqMode.parametric,
                      label: Text('Paramétrico'),
                      icon: Icon(Icons.tune_rounded, size: 16),
                    ),
                  ],
                  selected: <EqMode>{state.mode},
                  onSelectionChanged: (Set<EqMode> selection) {
                    if (selection.isEmpty) return;
                    controller.setMode(selection.first);
                  },
                ),
              ),
            ),
            const SizedBox(height: 14),
            EqCurveView(
              config: state.config,
              active: state.enabled && !state.pure,
            ),
            const SizedBox(height: 14),
            if (state.mode == EqMode.graphic)
              _GraphicPanel(state: state, controller: controller)
            else
              ParametricEqView(
                filters: state.filters,
                onFilterChanged: controller.setParametricFilter,
                onAdd: controller.addParametricFilter,
                onRemove: controller.removeParametricFilter,
              ),
            const SizedBox(height: 14),
            // El preamp es independiente del modo: debe estar también al
            // ajustar filtros paramétricos, no solo en el ecualizador gráfico.
            Container(
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
              decoration: context.tokens.panelDecoration(
                radius: context.tokens.tileRadius + 4,
                elevated: false,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _PreampControl(
                    value: state.preampDb,
                    onChanged: controller.setPreamp,
                  ),
                  const SizedBox(height: 8),
                  const _ProtectionNote(),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SubharmonicControl(
              settings: state.sub,
              onChanged: (SubHarmonicSettings value) => controller.setSub(
                enabled: value.enabled,
                mix: value.mix,
                crossoverHz: value.crossoverHz,
              ),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: () => _saveAs(context, controller),
                  icon: const Icon(Icons.save_outlined, size: 18),
                  label: const Text('Guardar perfil'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _managePresets(context, controller),
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('Gestionar perfiles'),
                ),
                TextButton.icon(
                  onPressed: controller.resetBands,
                  icon: const Icon(Icons.compress_rounded, size: 18),
                  label: const Text('Restablecer bandas'),
                ),
                TextButton.icon(
                  onPressed: controller.reset,
                  icon: const Icon(Icons.restart_alt_rounded, size: 18),
                  label: const Text('Restablecer todo'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Los presets de fábrica no se modifican: al editar una curva se '
              'crea una copia personalizada. Usa «Gestionar perfiles» para '
              'renombrar, duplicar o eliminar los tuyos.',
              style: TextStyle(fontSize: 11, color: context.inkAlpha(0.45)),
            ),
          ],
        );
      },
    );
  }

  Future<void> _saveAs(
    BuildContext context,
    EqualizerController controller,
  ) async {
    final String? raw = await _promptName(
      context,
      title: 'Guardar perfil',
      confirmLabel: 'Guardar',
    );
    final String name = (raw ?? '').trim();
    if (name.isEmpty) return;

    PresetSaveResult result = await controller.saveAs(name);
    if (result == PresetSaveResult.conflict && context.mounted) {
      final bool overwrite = await _confirmOverwrite(context, name);
      if (overwrite) {
        result = await controller.saveAs(name, overwrite: true);
      } else {
        return;
      }
    }
    if (!context.mounted) return;
    final String message = switch (result) {
      PresetSaveResult.saved => 'Perfil “$name” guardado',
      PresetSaveResult.overwritten => 'Perfil “$name” actualizado',
      PresetSaveResult.conflict => 'Ya existe un perfil con ese nombre',
      PresetSaveResult.reservedName =>
        'Ese nombre está reservado. Elige otro para tu perfil',
      PresetSaveResult.emptyName => 'El nombre no puede estar vacío',
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _managePresets(
    BuildContext context,
    EqualizerController controller,
  ) async {
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(
      context,
    );
    final Color surface = context.tokens.panelOverlay;
    final Color border = context.tokens.panelBorder;
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => Dialog(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: border),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 620),
          child: Consumer(
            builder: (BuildContext context, WidgetRef ref, Widget? _) {
              final EqualizerState state = ref.watch(
                equalizerControllerProvider,
              );
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 8, 8),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              const Text(
                                'Perfiles de ecualización',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${state.presets.length} perfiles · toca ⋮ para '
                                'aplicar, renombrar, duplicar o eliminar',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: context.inkAlpha(0.54),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Cerrar',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: state.presets.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: context.inkAlpha(0.06)),
                      itemBuilder: (BuildContext context, int index) {
                        final EqualizerPreset preset = state.presets[index];
                        final bool selected =
                            preset.name == state.selectedPreset;
                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.only(
                            left: 16,
                            right: 4,
                          ),
                          leading: Icon(
                            preset.isBuiltIn
                                ? Icons.lock_outline_rounded
                                : Icons.tune_rounded,
                            size: 18,
                            color: selected
                                ? context.tokens.accent
                                : context.inkAlpha(0.54),
                          ),
                          title: Text(
                            preset.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: selected || preset.isBuiltIn
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                          subtitle: Text(
                            preset.isBuiltIn
                                ? 'Fábrica'
                                : selected
                                ? 'Personalizado · en uso'
                                : 'Personalizado',
                            style: TextStyle(
                              fontSize: 11,
                              color: context.inkAlpha(0.54),
                            ),
                          ),
                          trailing: PopupMenuButton<String>(
                            tooltip: 'Opciones de ${preset.name}',
                            color: surface,
                            icon: Icon(
                              Icons.more_vert_rounded,
                              color: context.inkAlpha(0.62),
                            ),
                            onSelected: (String action) async {
                              switch (action) {
                                case 'apply':
                                  Navigator.of(context).pop();
                                  await controller.applyPreset(preset.name);
                                case 'rename':
                                  final String? name = await _promptName(
                                    context,
                                    title: 'Renombrar perfil',
                                    initial: preset.name,
                                    confirmLabel: 'Renombrar',
                                  );
                                  if (name == null) return;
                                  final PresetActionResult result =
                                      await controller.renamePreset(
                                        preset,
                                        name,
                                      );
                                  if (result != PresetActionResult.ok) {
                                    messenger?.showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          _presetActionMessage(result),
                                        ),
                                      ),
                                    );
                                  }
                                case 'duplicate':
                                  final String? name = await controller
                                      .duplicatePreset(preset);
                                  if (!context.mounted) return;
                                  Navigator.of(context).pop();
                                  if (name != null) {
                                    messenger?.showSnackBar(
                                      SnackBar(
                                        content: Text('Perfil “$name” creado'),
                                      ),
                                    );
                                  }
                                case 'delete':
                                  final bool confirmed =
                                      await _confirmDeletePreset(
                                        context,
                                        preset,
                                      ) ??
                                      false;
                                  if (confirmed) {
                                    await controller.deletePreset(preset);
                                  }
                              }
                            },
                            itemBuilder: (BuildContext context) =>
                                <PopupMenuEntry<String>>[
                                  const PopupMenuItem<String>(
                                    value: 'apply',
                                    child: _PresetMenuRow(
                                      icon: Icons.play_arrow_rounded,
                                      label: 'Aplicar',
                                    ),
                                  ),
                                  if (!preset.isBuiltIn)
                                    const PopupMenuItem<String>(
                                      value: 'rename',
                                      child: _PresetMenuRow(
                                        icon: Icons.edit_outlined,
                                        label: 'Renombrar',
                                      ),
                                    ),
                                  const PopupMenuItem<String>(
                                    value: 'duplicate',
                                    child: _PresetMenuRow(
                                      icon: Icons.copy_rounded,
                                      label: 'Duplicar',
                                    ),
                                  ),
                                  if (!preset.isBuiltIn)
                                    const PopupMenuItem<String>(
                                      value: 'delete',
                                      child: _PresetMenuRow(
                                        icon: Icons.delete_outline_rounded,
                                        label: 'Eliminar',
                                      ),
                                    ),
                                ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<bool> _confirmOverwrite(BuildContext context, String name) async {
    return await showDialog<bool>(
          context: context,
          builder: (BuildContext context) => AlertDialog(
            title: const Text('Sobrescribir perfil'),
            content: Text(
              'Ya tienes un perfil llamado “$name”. ¿Quieres reemplazar su '
              'curva por la actual?',
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Sobrescribir'),
              ),
            ],
          ),
        ) ??
        false;
  }
}

Future<String?> _promptName(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String initial = '',
}) {
  return showDialog<String>(
    context: context,
    builder: (BuildContext context) => _NamePromptDialog(
      title: title,
      confirmLabel: confirmLabel,
      initial: initial,
    ),
  );
}

/// Diálogo con su propio controlador de texto.
///
/// El controlador se libera en [dispose], cuando la ruta ya terminó su
/// animación de cierre; liberarlo justo al completar el `Future` de
/// `showDialog` dejaba el `TextField` usando un controlador ya destruido.
class _NamePromptDialog extends StatefulWidget {
  const _NamePromptDialog({
    required this.title,
    required this.confirmLabel,
    required this.initial,
  });

  final String title;
  final String confirmLabel;
  final String initial;

  @override
  State<_NamePromptDialog> createState() => _NamePromptDialogState();
}

class _NamePromptDialogState extends State<_NamePromptDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _name,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Nombre del perfil',
          hintText: 'Mi firma sonora',
        ),
        onSubmitted: (String value) => Navigator.pop(context, value),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _name.text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

Future<bool?> _confirmDeletePreset(
  BuildContext context,
  EqualizerPreset preset,
) {
  return showDialog<bool>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: const Text('Eliminar perfil'),
      content: Text('¿Eliminar el perfil “${preset.name}”?'),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Eliminar'),
        ),
      ],
    ),
  );
}

String _presetActionMessage(PresetActionResult result) => switch (result) {
  PresetActionResult.emptyName => 'El nombre no puede estar vacío',
  PresetActionResult.reservedName =>
    'Ese nombre está reservado o pertenece a un preset de fábrica',
  PresetActionResult.duplicateName => 'Ya existe un perfil con ese nombre',
  PresetActionResult.builtIn =>
    'Los presets de fábrica no se pueden renombrar ni eliminar',
  PresetActionResult.notFound => 'El perfil ya no existe',
  PresetActionResult.ok => '',
};

class _PresetMenuRow extends StatelessWidget {
  const _PresetMenuRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Icon(icon, size: 18),
      const SizedBox(width: 12),
      Text(label),
    ],
  );
}

class _GraphicPanel extends StatelessWidget {
  const _GraphicPanel({required this.state, required this.controller});

  final EqualizerState state;
  final EqualizerController controller;

  @override
  Widget build(BuildContext context) {
    final String layoutId = state.config.layoutId;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
      decoration: context.tokens.panelDecoration(
        radius: context.tokens.tileRadius + 4,
        elevated: false,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                for (final MapEntry<String, List<double>> entry
                    in AppConstants.eqBandLayouts.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('${entry.key} bandas'),
                      selected: layoutId == entry.key,
                      onSelected: (bool value) {
                        if (value) controller.setBandLayout(entry.key);
                      },
                    ),
                  ),
                // Indicador de estado, no un botón: no hay ninguna acción
                // asociada a "Personalizada" y antes parecía pulsable.
                ChoiceChip(
                  label: const Text('Personalizada'),
                  selected: layoutId == AppConstants.eqCustomLayout,
                  onSelected: null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 230,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: List<Widget>.generate(
                  state.frequencies.length,
                  (int index) => _BandSlider(
                    frequency: state.frequencies[index],
                    gain: index < state.bands.length ? state.bands[index] : 0,
                    onChanged: (double value) =>
                        controller.setBand(index, value),
                    onRemove: state.frequencies.length > 2
                        ? () => controller.removeBand(index)
                        : null,
                  ),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: controller.addBand,
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('Añadir banda'),
            ),
          ),
        ],
      ),
    );
  }
}

class _DspStatus extends StatelessWidget {
  const _DspStatus({
    required this.enabled,
    required this.mode,
    required this.subEnabled,
    required this.pure,
    required this.degraded,
  });

  final bool enabled;
  final EqMode mode;
  final bool subEnabled;
  final bool pure;
  final bool degraded;

  @override
  Widget build(BuildContext context) {
    final Color accent = context.tokens.accent;
    final bool limited = enabled && !pure && degraded;
    final Color color = limited
        ? Colors.orange.shade300
        : pure
        ? Colors.amber.shade300
        : enabled
        ? accent
        : context.inkAlpha(0.54);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            limited
                ? Icons.warning_amber_rounded
                : pure
                ? Icons.filter_alt_off
                : enabled
                ? Icons.graphic_eq_rounded
                : Icons.power_settings_new_rounded,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              limited
                  ? 'DSP limitado · cadena segura'
                  : pure
                  ? 'Puro · curva conservada'
                  : enabled
                  ? 'DSP activo · ${mode.label}${subEnabled ? ' · sub' : ''}'
                  : 'DSP en espera',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DspNotice extends StatelessWidget {
  const _DspNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF59E0B).withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFF59E0B).withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Icon(
            Icons.info_outline_rounded,
            size: 20,
            color: Color(0xFFF59E0B),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'DSP no disponible · ajustes guardados',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

/// Perfiles de ecualizador por dispositivo de salida (altavoces vs. BT).
class _DeviceProfileCard extends StatefulWidget {
  const _DeviceProfileCard({required this.state, required this.controller});

  final EqualizerState state;
  final EqualizerController controller;

  @override
  State<_DeviceProfileCard> createState() => _DeviceProfileCardState();
}

class _DeviceProfileCardState extends State<_DeviceProfileCard> {
  Future<bool>? _hasProfile;

  @override
  void initState() {
    super.initState();
    _reloadProfile();
  }

  @override
  void didUpdateWidget(covariant _DeviceProfileCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.state.activeDeviceName != oldWidget.state.activeDeviceName ||
        widget.state.perDeviceProfiles != oldWidget.state.perDeviceProfiles) {
      _reloadProfile();
    }
  }

  void _reloadProfile() {
    _hasProfile = widget.controller.hasProfileForCurrentDevice();
  }

  Future<void> _save() async {
    await widget.controller.saveProfileForCurrentDevice();
    if (mounted) setState(_reloadProfile);
  }

  Future<void> _delete() async {
    await widget.controller.deleteProfileForCurrentDevice();
    if (mounted) setState(_reloadProfile);
  }

  @override
  Widget build(BuildContext context) {
    final EqualizerState state = widget.state;
    final EqualizerController controller = widget.controller;
    final bool enabled = state.perDeviceProfiles;
    final Color accent = context.tokens.accent;
    final String? deviceName = state.activeDeviceName;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: enabled
            ? accent.withValues(alpha: 0.08)
            : context.inkAlpha(0.03),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: enabled
              ? accent.withValues(alpha: 0.24)
              : context.inkAlpha(0.08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.headphones_rounded,
                size: 18,
                color: enabled ? accent : context.inkAlpha(0.54),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'Perfil por salida',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      deviceName ?? 'Sin salida detectada',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.inkAlpha(0.54),
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: enabled,
                onChanged: controller.setPerDeviceProfiles,
              ),
            ],
          ),
          if (enabled && deviceName != null) ...<Widget>[
            const SizedBox(height: 8),
            if (state.usingDeviceProfile)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.check_circle_rounded, size: 14, color: accent),
                    const SizedBox(width: 6),
                    Text(
                      'Perfil activo: $deviceName',
                      style: TextStyle(fontSize: 11, color: accent),
                    ),
                  ],
                ),
              ),
            FutureBuilder<bool>(
              future: _hasProfile!,
              builder: (BuildContext context, AsyncSnapshot<bool> snapshot) {
                final bool hasProfile = snapshot.data ?? false;
                return Wrap(
                  spacing: 8,
                  children: <Widget>[
                    OutlinedButton.icon(
                      onPressed: _save,
                      icon: const Icon(Icons.bookmark_add_rounded, size: 16),
                      label: const Text('Guardar aquí'),
                    ),
                    if (hasProfile)
                      TextButton.icon(
                        onPressed: _delete,
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 16,
                        ),
                        label: const Text('Borrar perfil'),
                      ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _PresetSelector extends StatelessWidget {
  const _PresetSelector({required this.state, required this.controller});

  final EqualizerState state;
  final EqualizerController controller;

  @override
  Widget build(BuildContext context) {
    if (state.presets.isEmpty) {
      return Text(
        'Cargando perfiles…',
        style: TextStyle(color: context.inkAlpha(0.54)),
      );
    }
    final bool customSelected = !state.presets.any(
      (EqualizerPreset preset) => preset.name == state.selectedPreset,
    );
    return SizedBox(
      height: 42,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: state.presets.length + (customSelected ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int index) {
          if (customSelected && index == state.presets.length) {
            return Tooltip(
              message: 'Curva editada sin guardar: el preset original no ha cambiado',
              child: ChoiceChip(
                label: const Text('Personalizado'),
                selected: true,
                onSelected: null,
                selectedColor: context.tokens.accent.withValues(alpha: 0.24),
                labelStyle: TextStyle(
                  color: context.tokens.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            );
          }
          final EqualizerPreset preset = state.presets[index];
          final bool selected = preset.name == state.selectedPreset;
          return GestureDetector(
            onLongPress: preset.isBuiltIn
                ? null
                : () => _confirmDelete(context, preset),
            // Respuesta elástica al elegir un perfil: el chip "rebota" con
            // easeOutBack en lugar de cambiar de color sin movimiento.
            child: AnimatedScale(
              scale: selected ? 1.06 : 1,
              duration: context.motion.duration(
                const Duration(milliseconds: 280),
                category: MotionCategory.gestures,
              ),
              curve: Curves.easeOutBack,
              child: ChoiceChip(
                label: Text(preset.name),
                selected: selected,
                onSelected: (bool value) {
                  if (value) controller.applyPreset(preset.name);
                },
                selectedColor: context.tokens.accent.withValues(alpha: 0.24),
                labelStyle: TextStyle(
                  color: selected
                      ? context.tokens.accent
                      : context.inkAlpha(0.70),
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    EqualizerPreset preset,
  ) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Eliminar perfil'),
        content: Text('¿Eliminar el perfil “${preset.name}”?'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed == true) await controller.deletePreset(preset);
  }
}

class _BandSlider extends StatelessWidget {
  const _BandSlider({
    required this.frequency,
    required this.gain,
    required this.onChanged,
    required this.onRemove,
  });

  final double frequency;
  final double gain;
  final ValueChanged<double> onChanged;
  final VoidCallback? onRemove;

  /// Frecuencia con unidad correcta: `1k Hz` era ambiguo (k ya es kilo).
  String get _frequencyLabel {
    if (frequency >= 1000) {
      final double k = frequency / 1000;
      final String value = k == k.roundToDouble()
          ? k.toStringAsFixed(0)
          : k.toStringAsFixed(1);
      return '$value kHz';
    }
    return '${frequency.toStringAsFixed(0)} Hz';
  }

  String get _gainLabel {
    final String value = gain.abs() < 0.05
        ? '0'
        : gain == gain.roundToDouble()
        ? gain.toStringAsFixed(0)
        : gain.toStringAsFixed(1);
    return '$value dB';
  }

  @override
  Widget build(BuildContext context) {
    final Color accent = context.tokens.accent;
    const double min = AppConstants.eqMinGain;
    const double max = AppConstants.eqMaxGain;
    const double step = 1;
    final double meter = (gain.abs() / max).clamp(0.0, 1.0);
    final String bandLabel = 'Banda $_frequencyLabel';
    const String hint = 'Doble toque: valor exacto';

    return SizedBox(
      width: 64,
      height: 230,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _gainLabel,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: gain == 0 ? context.inkAlpha(0.54) : accent,
                    ),
                  ),
                ),
              ),
              if (onRemove != null)
                InkWell(
                  onTap: onRemove,
                  child: Icon(
                    Icons.close_rounded,
                    size: 11,
                    color: context.inkAlpha(0.30),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              PrecisionStepButtons(
                value: gain,
                min: min,
                max: max,
                step: step,
                onChanged: onChanged,
                label: bandLabel,
                stepLabel: 'dB',
                axis: Axis.vertical,
                size: 24,
              ),
              const SizedBox(width: 2),
              SizedBox(
                width: 32,
                height: 166,
                child: Tooltip(
                  message: hint,
                  child: GestureDetector(
                    onDoubleTap: () => showPrecisionValueDialog(
                      context: context,
                      title: bandLabel,
                      label: 'Ganancia',
                      current: gain,
                      min: min,
                      max: max,
                      decimals: 1,
                      unit: 'dB',
                      onPreview: onChanged,
                    ),
                    child: RotatedBox(
                      quarterTurns: 3,
                      child: Slider(
                        value: gain.clamp(min, max).toDouble(),
                        min: min,
                        max: max,
                        divisions: 24,
                        label: _gainLabel,
                        onChanged: onChanged,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: 58,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                _frequencyLabel,
                maxLines: 1,
                style: TextStyle(fontSize: 10, color: context.inkAlpha(0.54)),
              ),
            ),
          ),
          const SizedBox(height: 4),
          // Medidor centrado en 0 dB: refuerzo a la derecha, recorte a la
          // izquierda. Hace visible de un vistazo qué bandas están activas.
          SizedBox(
            width: 52,
            height: 3,
            child: Stack(
              children: <Widget>[
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      color: context.inkAlpha(0.08),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                if (meter > 0.01)
                  Positioned(
                    left: gain >= 0 ? 26 : 26 - 26 * meter,
                    width: 26 * meter,
                    top: 0,
                    bottom: 0,
                    child: Container(
                      decoration: BoxDecoration(
                        color: gain >= 0 ? accent : Colors.teal.shade300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PreampControl extends StatelessWidget {
  const _PreampControl({required this.value, required this.onChanged});

  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: PrecisionSliderRow(
        label: 'Preamp',
        value: value,
        min: AppConstants.eqMinGain,
        max: AppConstants.eqMaxGain,
        step: 1,
        decimals: 1,
        unit: 'dB',
        onChanged: onChanged,
        formatter: (double v) =>
            '${v > 0 ? '+' : ''}${v.toStringAsFixed(1)} dB',
      ),
    );
  }
}

/// Límites reales del anti-clip, visibles para el usuario.
class _ProtectionNote extends StatelessWidget {
  const _ProtectionNote();

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(Icons.shield_outlined, size: 14, color: context.inkAlpha(0.45)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Anti-clip: margen de 1 dB y limitador final (techo 0,89) cuando hay '
            'filtros, sub o preamp positivo; el preamp negativo no lo necesita. '
            'ReplayGain y volumen de la app se aplican aparte y se limitan al '
            '100 %. Tope de atenuación automática: 24 dB; no mide picos entre '
            'muestras.',
            style: TextStyle(
              fontSize: 10.5,
              height: 1.35,
              color: context.inkAlpha(0.52),
            ),
          ),
        ),
      ],
    );
  }
}
