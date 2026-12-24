import 'package:flutter/material.dart';

import '../../../core/studio/studio_property.dart';
import '../../../core/theme/color_math.dart';
import '../../../core/theme/theme_tokens.dart';
import '../../../shared/widgets/polaris_surface.dart';
import '../../../shared/widgets/tactile_icon_button.dart';

/// Control editor para una propiedad declarada por el catálogo de Studio.
///
/// No interpreta valores: solo presenta el tipo declarado y delega el saneado
/// al servicio existente a través de [onChanged].
class StudioPropertyControls extends StatelessWidget {
  const StudioPropertyControls({
    super.key,
    required this.definition,
    required this.value,
    required this.onChanged,
    required this.onRestore,
  });

  final StudioPropertyDefinition<Object?> definition;
  final Object? value;
  final ValueChanged<Object?> onChanged;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    return PolarisSurface(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      definition.label,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    if (definition.description != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          definition.description!,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: context.inkAlpha(0.58)),
                        ),
                      ),
                  ],
                ),
              ),
              TactileIconButton(
                tooltip: 'Restaurar ${definition.label}',
                icon: Icons.restart_alt_rounded,
                iconSize: 18,
                onPressed: onRestore,
              ),
            ],
          ),
          const SizedBox(height: 10),
          _control(context),
          const SizedBox(height: 6),
          Text(
            '$_limits · Actual: ${_format(value)}',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: context.inkAlpha(0.48)),
          ),
        ],
      ),
    );
  }

  Widget _control(BuildContext context) {
    switch (definition.kind) {
      case StudioPropertyKind.boolean:
        final Object? safe = definition.sanitize(value);
        final bool boolValue = safe is bool ? safe : false;
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(boolValue ? 'Activado' : 'Desactivado'),
          value: boolValue,
          onChanged: onChanged,
        );
      case StudioPropertyKind.integer:
        return _NumberControl(
          definition: definition,
          value: value,
          isInteger: true,
          onChanged: onChanged,
        );
      case StudioPropertyKind.number:
        return _NumberControl(
          definition: definition,
          value: value,
          isInteger: false,
          onChanged: onChanged,
        );
      case StudioPropertyKind.string:
        final Object? safe = definition.sanitize(value);
        return _TextControl(
          key: ValueKey<String>('text-${definition.key}'),
          value: safe is String ? safe : '',
          onChanged: onChanged,
        );
      case StudioPropertyKind.colorArgb:
        final Object? safe = definition.sanitize(value);
        return _ColorControl(
          value: safe is int ? safe : null,
          onChanged: onChanged,
        );
      case StudioPropertyKind.enumValue:
        final List<String> allowed = definition.enumValues ?? const <String>[];
        final Object? safe = definition.sanitize(value);
        final String? selected = safe is String && allowed.contains(safe)
            ? safe
            : (allowed.isNotEmpty ? allowed.first : null);
        return DropdownButtonFormField<String>(
          key: ValueKey<String>('enum-${definition.key}'),
          initialValue: selected,
          decoration: const InputDecoration(
            labelText: 'Valor',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: allowed
              .map(
                (String item) => DropdownMenuItem<String>(
                  value: item,
                  child: Text(_labelFor(item)),
                ),
              )
              .toList(),
          onChanged: (String? next) {
            if (next != null) onChanged(next);
          },
        );
    }
  }

  String get _limits {
    if (definition.min == null && definition.max == null) {
      return definition.kind == StudioPropertyKind.enumValue
          ? 'Opciones: ${(definition.enumValues ?? const <String>[]).join(', ')}'
          : 'Sin límites';
    }
    return 'Límites: ${_format(definition.min)} – ${_format(definition.max)}';
  }

  String _format(Object? raw) {
    if (raw == null) return 'Por defecto';
    if (raw is bool) return raw ? 'sí' : 'no';
    if (raw is double) {
      return raw.toStringAsFixed(raw == raw.roundToDouble() ? 0 : 2);
    }
    return '$raw';
  }

  String _labelFor(String value) => switch (value) {
    'left' => 'Izquierda',
    'center' => 'Centro',
    'right' => 'Derecha',
    'start' => 'Inicio',
    'end' => 'Fin',
    'stretch' => 'Estirar',
    'spaceBetween' => 'Espacio entre',
    'spaceEvenly' => 'Espacio uniforme',
    'vertical' => 'Vertical',
    'horizontal' => 'Horizontal',
    _ => value,
  };
}

class _NumberControl extends StatefulWidget {
  const _NumberControl({
    required this.definition,
    required this.value,
    required this.isInteger,
    required this.onChanged,
  });

  final StudioPropertyDefinition<Object?> definition;
  final Object? value;
  final bool isInteger;
  final ValueChanged<Object?> onChanged;

  @override
  State<_NumberControl> createState() => _NumberControlState();
}

class _NumberControlState extends State<_NumberControl> {
  late final TextEditingController _field;

  @override
  void initState() {
    super.initState();
    _field = TextEditingController(text: _text(widget.value));
  }

  @override
  void didUpdateWidget(covariant _NumberControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && _field.text != _text(widget.value)) {
      _field.text = _text(widget.value);
    }
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  String _text(Object? raw) {
    final double value = raw is num
        ? raw.toDouble()
        : (widget.definition.defaultValue as num).toDouble();
    return widget.isInteger
        ? '${value.round()}'
        : value.toStringAsFixed(value == value.roundToDouble() ? 0 : 2);
  }

  double get _min => (widget.definition.min ?? 0).toDouble();
  double get _max => (widget.definition.max ?? 1).toDouble();

  @override
  Widget build(BuildContext context) {
    final double current =
        (widget.value is num
                ? widget.value! as num
                : widget.definition.defaultValue as num)
            .toDouble()
            .clamp(_min, _max)
            .toDouble();
    return Column(
      children: <Widget>[
        Slider(
          key: ValueKey<String>('slider-${widget.definition.key}'),
          value: current,
          min: _min,
          max: _max == _min ? _min + 1 : _max,
          divisions: widget.isInteger ? (_max - _min).round() : null,
          label: _text(widget.value),
          onChanged: (double next) {
            widget.onChanged(widget.isInteger ? next.round() : next);
          },
        ),
        Row(
          children: <Widget>[
            SizedBox(
              width: 88,
              child: TextField(
                key: ValueKey<String>('field-${widget.definition.key}'),
                controller: _field,
                keyboardType: widget.isInteger
                    ? TextInputType.number
                    : const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Valor',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (String raw) => _submit(raw),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                widget.isInteger ? 'Entero' : 'Decimal',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: context.inkAlpha(0.48)),
              ),
            ),
          ],
        ),
      ],
    );
  }

  void _submit(String raw) {
    final num? parsed = widget.isInteger
        ? int.tryParse(raw.trim())
        : double.tryParse(raw.trim().replaceAll(',', '.'));
    if (parsed == null) {
      _field.text = _text(widget.value);
      return;
    }
    widget.onChanged(parsed);
  }
}

class _TextControl extends StatefulWidget {
  const _TextControl({required this.value, required this.onChanged, super.key});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  State<_TextControl> createState() => _TextControlState();
}

class _TextControlState extends State<_TextControl> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(covariant _TextControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _controller.text) _controller.text = widget.value;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    decoration: const InputDecoration(
      labelText: 'Valor',
      border: OutlineInputBorder(),
      isDense: true,
    ),
    onChanged: widget.onChanged,
  );
}

class _ColorControl extends StatelessWidget {
  const _ColorControl({required this.value, required this.onChanged});

  final int? value;
  final ValueChanged<Object?> onChanged;

  @override
  Widget build(BuildContext context) {
    final Color? color = value == null ? null : Color(value!);
    return Row(
      children: <Widget>[
        GestureDetector(
          onTap: () => _pick(context, color),
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: color ?? context.tokens.panelColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.tokens.panelBorder),
            ),
            child: Icon(
              color == null
                  ? Icons.invert_colors_off_rounded
                  : Icons.color_lens,
              size: 18,
              color: color == null
                  ? context.inkAlpha(0.5)
                  : ColorMath.onColor(color),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _pick(context, color),
            icon: const Icon(Icons.palette_outlined, size: 18),
            label: Text(color == null ? 'Usar tema' : ColorMath.toHex(color)),
          ),
        ),
        if (color != null)
          IconButton(
            tooltip: 'Usar color del tema',
            icon: const Icon(Icons.restore_rounded, size: 18),
            onPressed: () => onChanged(null),
          ),
      ],
    );
  }

  Future<void> _pick(BuildContext context, Color? current) async {
    final Color? picked = await showDialog<Color>(
      context: context,
      builder: (BuildContext context) => _ColorDialog(initial: current),
    );
    if (picked != null) onChanged(picked.toARGB32());
  }
}

class _ColorDialog extends StatefulWidget {
  const _ColorDialog({this.initial});

  final Color? initial;

  @override
  State<_ColorDialog> createState() => _ColorDialogState();
}

class _ColorDialogState extends State<_ColorDialog> {
  late final TextEditingController _hex;
  Color? _color;
  String? _error;

  @override
  void initState() {
    super.initState();
    _color = widget.initial;
    _hex = TextEditingController(
      text: _color == null ? '' : ColorMath.toHex(_color!),
    );
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  static const List<Color> _palette = <Color>[
    Color(0xFF8B5CF6),
    Color(0xFF6366F1),
    Color(0xFF22D3EE),
    Color(0xFF34D399),
    Color(0xFFFBBF24),
    Color(0xFFF472B6),
    Color(0xFFF8FAFC),
    Color(0xFF0B0B12),
  ];

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Color del componente'),
    content: SizedBox(
      width: 320,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final Color color in _palette)
                GestureDetector(
                  onTap: () => setState(() {
                    _color = color;
                    _hex.text = ColorMath.toHex(color);
                    _error = null;
                  }),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _color == color
                            ? context.accent
                            : context.tokens.panelBorder,
                        width: _color == color ? 2 : 1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _hex,
            decoration: InputDecoration(
              labelText: 'HEX',
              hintText: '#8B5CF6',
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
            onChanged: (String raw) => setState(() {
              _color = ColorMath.tryParseHex(raw);
              _error = _color == null && raw.trim().isNotEmpty
                  ? 'HEX no válido'
                  : null;
            }),
          ),
        ],
      ),
    ),
    actions: <Widget>[
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: _color == null
            ? null
            : () => Navigator.of(context).pop(_color),
        child: const Text('Aplicar'),
      ),
    ],
  );
}
