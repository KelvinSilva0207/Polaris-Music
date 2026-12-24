import 'package:flutter/material.dart';

import '../../../core/database/app_database.dart';
import '../data/playlist_service.dart';

/// Diálogo para crear o renombrar una lista con la validación común.
///
/// Devuelve el nombre limpio o `null` si se cancela. La validación usa la
/// misma regla que [PlaylistService]: sin vacíos ni duplicados (sin distinguir
/// mayúsculas) dentro de [existing], excluyendo [excludeId] al renombrar.
Future<String?> showPlaylistNameDialog(
  BuildContext context, {
  required String title,
  required String actionLabel,
  required List<PlaylistRow> existing,
  String? initialName,
  int? excludeId,
}) {
  return showDialog<String>(
    context: context,
    builder: (BuildContext context) => _PlaylistNameDialog(
      title: title,
      actionLabel: actionLabel,
      existing: existing,
      initialName: initialName,
      excludeId: excludeId,
    ),
  );
}

class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog({
    required this.title,
    required this.actionLabel,
    required this.existing,
    this.initialName,
    this.excludeId,
  });

  final String title;
  final String actionLabel;
  final List<PlaylistRow> existing;
  final String? initialName;
  final int? excludeId;

  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  late final TextEditingController _name =
      TextEditingController(text: widget.initialName ?? '')
        ..selection = TextSelection(
          baseOffset: 0,
          extentOffset: (widget.initialName ?? '').length,
        );
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final String? error = PlaylistService.validateName(
      _name.text,
      widget.existing,
      excludeId: widget.excludeId,
    );
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, _name.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: TextField(
          controller: _name,
          autofocus: true,
          maxLength: 80,
          textInputAction: TextInputAction.done,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: 'Nombre',
            counterText: '',
            errorText: _error,
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.actionLabel)),
      ],
    );
  }
}
