import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/models/equalizer_config.dart';
import '../../../core/theme/theme_tokens.dart';
import 'precision_controls.dart';

/// Editor de filtros paramétricos (frecuencia, ganancia y Q).
class ParametricEqView extends StatelessWidget {
  const ParametricEqView({
    super.key,
    required this.filters,
    required this.onFilterChanged,
    required this.onAdd,
    required this.onRemove,
  });

  final List<ParametricFilter> filters;
  final Function(int index, ParametricFilter value) onFilterChanged;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (int i = 0; i < filters.length; i++)
          _FilterCard(
            index: i,
            filter: filters[i],
            onChanged: onFilterChanged,
            onRemove: onRemove,
          ),
        if (filters.length < AppConstants.eqMaxParametricFilters)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Añadir filtro'),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Máximo: 8 filtros',
              style: TextStyle(fontSize: 12, color: context.inkAlpha(0.38)),
            ),
          ),
      ],
    );
  }
}

class _FilterCard extends StatelessWidget {
  const _FilterCard({
    required this.index,
    required this.filter,
    required this.onChanged,
    required this.onRemove,
  });

  final int index;
  final ParametricFilter filter;
  final Function(int index, ParametricFilter value) onChanged;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    final Color accent = context.tokens.accent;
    final bool active = filter.enabled;
    // `lowpass`/`highpass` no tienen ganancia en la cadena lavfi: mostrar el
    // control hacía creer que un cambio se aplicaba cuando no era así.
    final bool hasGain = switch (filter.type) {
      ParametricFilterType.lowpass => false,
      ParametricFilterType.highpass => false,
      _ => true,
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
      decoration: BoxDecoration(
        color: active ? accent.withValues(alpha: 0.07) : context.inkAlpha(0.03),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: active
              ? accent.withValues(alpha: 0.45)
              : context.inkAlpha(0.08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final Widget stateIcon = Icon(
                active ? Icons.check_circle_rounded : Icons.circle_outlined,
                size: 14,
                color: active ? accent : context.inkAlpha(0.38),
              );
              final Widget title = Text(
                'F${index + 1} · ${_summary(filter)}',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: active ? context.onPanel : context.inkAlpha(0.54),
                ),
              );
              final Widget typePicker = DropdownButton<ParametricFilterType>(
                value: filter.type,
                dropdownColor: context.tokens.panelOverlay,
                style: TextStyle(color: context.onPanel, fontSize: 12),
                underline: const SizedBox.shrink(),
                items: <DropdownMenuItem<ParametricFilterType>>[
                  for (final ParametricFilterType type
                      in ParametricFilterType.values)
                    DropdownMenuItem<ParametricFilterType>(
                      value: type,
                      child: Text(type.label),
                    ),
                ],
                onChanged: (ParametricFilterType? type) {
                  if (type != null) {
                    onChanged(index, filter.copyWith(type: type));
                  }
                },
              );
              final Widget removeButton = IconButton(
                tooltip: 'Eliminar filtro',
                icon: const Icon(Icons.close_rounded, size: 18),
                color: context.inkAlpha(0.38),
                onPressed: () => onRemove(index),
              );
              // En tarjetas estrechas el selector de tipo y el resumen no
              // caben en una sola fila: se colocan en dos filas sin recortar
              // ningún control.
              if (constraints.maxWidth < 420) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Switch(
                          value: filter.enabled,
                          onChanged: (bool value) =>
                              onChanged(index, filter.copyWith(enabled: value)),
                        ),
                        stateIcon,
                        const SizedBox(width: 6),
                        Expanded(child: title),
                        removeButton,
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 8, bottom: 4),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: typePicker,
                      ),
                    ),
                  ],
                );
              }
              return Row(
                children: <Widget>[
                  Switch(
                    value: filter.enabled,
                    onChanged: (bool value) =>
                        onChanged(index, filter.copyWith(enabled: value)),
                  ),
                  stateIcon,
                  const SizedBox(width: 6),
                  Expanded(child: title),
                  const SizedBox(width: 6),
                  typePicker,
                  removeButton,
                ],
              );
            },
          ),
          Opacity(
            opacity: active ? 1 : 0.55,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                PrecisionSliderRow(
                  label: 'Frecuencia',
                  value: filter.frequencyHz,
                  min: AppConstants.eqMinFrequency,
                  max: AppConstants.eqMaxFrequency,
                  step: 1,
                  decimals: 0,
                  unit: 'Hz',
                  onChanged: (double value) =>
                      onChanged(index, filter.copyWith(frequencyHz: value)),
                  formatter: _formatFrequency,
                  sliderValue: _toSlider(filter.frequencyHz),
                  sliderMin: 0,
                  sliderMax: 1000,
                  divisions: 1000,
                  onSliderChanged: (double value) => onChanged(
                    index,
                    filter.copyWith(frequencyHz: _fromSlider(value)),
                  ),
                ),
                if (hasGain)
                  PrecisionSliderRow(
                    label: 'Ganancia',
                    value: filter.gainDb,
                    min: AppConstants.eqMinGain,
                    max: AppConstants.eqMaxGain,
                    step: 1,
                    decimals: 1,
                    unit: 'dB',
                    onChanged: (double value) =>
                        onChanged(index, filter.copyWith(gainDb: value)),
                    formatter: (double v) =>
                        '${v >= 0 ? '+' : ''}${v.toStringAsFixed(1)} dB',
                  ),
                PrecisionSliderRow(
                  label: 'Ancho / Q',
                  value: filter.q,
                  min: AppConstants.eqMinQ,
                  max: AppConstants.eqMaxQ,
                  step: 0.1,
                  decimals: 2,
                  unit: '',
                  onChanged: (double value) =>
                      onChanged(index, filter.copyWith(q: value)),
                  formatter: (double v) => v.toStringAsFixed(2),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Resumen compacto con los valores que realmente se envían al DSP.
  static String _summary(ParametricFilter filter) {
    final String hz = filter.frequencyHz >= 1000
        ? '${(filter.frequencyHz / 1000).toStringAsFixed(1)}k'
        : filter.frequencyHz.toStringAsFixed(0);
    final bool hasGain = switch (filter.type) {
      ParametricFilterType.lowpass => false,
      ParametricFilterType.highpass => false,
      _ => true,
    };
    if (!hasGain) return '$hz Hz';
    final String gain = filter.gainDb >= 0
        ? '+${filter.gainDb.toStringAsFixed(1)}'
        : filter.gainDb.toStringAsFixed(1);
    return '$hz Hz · $gain dB';
  }

  static double _toSlider(double hz) {
    final double clamped = hz.clamp(
      AppConstants.eqMinFrequency,
      AppConstants.eqMaxFrequency,
    );
    return 1000 *
        math.log(clamped / AppConstants.eqMinFrequency) /
        math.log(AppConstants.eqMaxFrequency / AppConstants.eqMinFrequency);
  }

  static double _fromSlider(double value) {
    final double hz =
        AppConstants.eqMinFrequency *
        math.pow(
          AppConstants.eqMaxFrequency / AppConstants.eqMinFrequency,
          value / 1000,
        );
    return hz.clamp(AppConstants.eqMinFrequency, AppConstants.eqMaxFrequency);
  }

  static String _formatFrequency(double hz) {
    if (hz >= 1000) {
      final double k = hz / 1000;
      return '${k.toStringAsFixed(k < 10 ? 2 : 1)} kHz';
    }
    return '${hz.toStringAsFixed(0)} Hz';
  }
}
