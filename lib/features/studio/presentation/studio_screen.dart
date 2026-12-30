import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/studio/now_playing_component_catalog.dart';
import '../../../core/studio/studio_component_config.dart';
import '../../../core/studio/studio_component_editor_service.dart';
import '../../../core/studio/studio_personalization.dart';
import '../../../core/studio/studio_personalization_service.dart';
import '../../../core/studio/studio_platform.dart';
import '../../../core/theme/theme_tokens.dart';
import '../../../shared/widgets/polaris_surface.dart';
import '../../../shared/widgets/section_header.dart';
import 'studio_component_editor.dart';
import 'studio_layout_editor.dart';
import 'studio_preview.dart';

/// Editor visual de Polaris Studio (Now Playing).
///
/// El borrador vive solo en memoria hasta que el usuario guarda. Así los
/// sliders no escriben a disco en cada movimiento y se puede cancelar.
class StudioScreen extends ConsumerStatefulWidget {
  const StudioScreen({super.key});

  @override
  ConsumerState<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends ConsumerState<StudioScreen> {
  String? _profileId;
  StudioComponentScopeConfig? _draft;
  StudioComponentScopeConfig? _saved;
  String _selectedComponentId = NowPlayingComponentCatalog.components.first.id;
  bool _showLayout = false;

  StudioPersonalizationService get _service =>
      ref.read(studioPersonalizationServiceProvider);

  StudioPlatform? get _platform => ref.read(studioCurrentPlatformProvider);

  StudioPlatformProfile _profile() {
    final StudioPlatform? platform = _platform;
    final StudioPersonalization personalization = ref.read(
      studioPersonalizationProvider,
    );
    if (platform == null) return StudioPlatformProfile.defaults();
    return personalization.profileFor(platform);
  }

  void _syncFromStore({bool force = false}) {
    final StudioPlatformProfile profile = _profile();
    final String activeId = profile.activeProfileId;
    final StudioComponentScopeConfig saved = profile.activeNowPlayingComponents;
    final bool profileChanged = _profileId != activeId;
    if (!force && !profileChanged && _draft != null && _draft != _saved) {
      // Hay edición local pendiente: no pisar el borrador.
      _saved = saved;
      return;
    }
    _profileId = activeId;
    _saved = saved;
    _draft = saved;
  }

  bool get _dirty => _draft != null && _saved != null && _draft != _saved;

  void _setDraft(StudioComponentScopeConfig next) {
    setState(() {
      _draft = _sanitized(next);
      _saved ??= _profile().activeNowPlayingComponents;
      _profileId ??= _profile().activeProfileId;
    });
  }

  StudioComponentScopeConfig _sanitized(StudioComponentScopeConfig scope) {
    final StudioComponentScopeConfig normalized =
        const StudioComponentEditorService().normalizedScope(scope);
    return normalized.copyWith(layout: normalized.layout.sanitized);
  }

  Future<void> _save() async {
    final StudioPlatform? platform = _platform;
    final StudioComponentScopeConfig? draft = _draft;
    final String? profileId = _profileId;
    if (platform == null || draft == null || profileId == null) return;
    await _service.saveNowPlayingScope(platform, draft, profileId: profileId);
    if (!mounted) return;
    setState(() {
      _saved = _sanitized(draft);
      _draft = _saved;
    });
    _toast('Cambios guardados');
  }

  void _cancel() {
    final StudioComponentScopeConfig? saved = _saved;
    if (saved == null) return;
    setState(() => _draft = saved);
    _toast('Cambios descartados');
  }

  void _restoreProfile() {
    setState(() {
      _draft = const StudioComponentScopeConfig();
    });
    _toast('Perfil restaurado al diseño base. Guarda para aplicar.');
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _confirmDiscardIfDirty() async {
    if (!_dirty) return true;
    final bool? discard = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Descartar cambios'),
        content: const Text(
          'Tienes cambios sin guardar en este perfil. ¿Quieres descartarlos?',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Seguir editando'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Descartar'),
          ),
        ],
      ),
    );
    return discard == true;
  }

  Future<void> _selectProfile(String id) async {
    final StudioPlatform? platform = _platform;
    if (platform == null || id == _profileId) return;
    if (!await _confirmDiscardIfDirty()) return;
    await _service.activateNowPlayingProfile(platform, id);
    if (!mounted) return;
    setState(() {
      _profileId = id;
      _saved = _profile().activeNowPlayingComponents;
      _draft = _saved;
    });
  }

  Future<void> _createProfile() async {
    final StudioPlatform? platform = _platform;
    if (platform == null) return;
    final String? name = await _nameDialog(
      title: 'Nuevo perfil',
      action: 'Crear',
    );
    if (name == null) return;
    await _service.createNowPlayingProfile(
      platform,
      name,
      scope: _draft ?? _profile().activeNowPlayingComponents,
    );
    if (!mounted) return;
    _syncFromStore(force: true);
    setState(() {});
  }

  Future<void> _duplicateProfile() async {
    final StudioPlatform? platform = _platform;
    final String? profileId = _profileId;
    if (platform == null || profileId == null) return;
    await _service.duplicateNowPlayingProfile(platform, profileId);
    if (!mounted) return;
    _syncFromStore(force: true);
    setState(() {});
  }

  Future<void> _renameProfile() async {
    final StudioPlatform? platform = _platform;
    final String? profileId = _profileId;
    if (platform == null || profileId == null) return;
    final String currentName = _profile().profileName(profileId);
    final String? name = await _nameDialog(
      title: 'Renombrar perfil',
      action: 'Guardar',
      initial: currentName,
    );
    if (name == null) return;
    await _service.renameNowPlayingProfile(platform, profileId, name);
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _deleteProfile() async {
    final StudioPlatform? platform = _platform;
    final String? profileId = _profileId;
    if (platform == null || profileId == null) return;
    if (profileId == StudioNamedProfile.defaultId) {
      _toast('El perfil predeterminado no se puede eliminar.');
      return;
    }
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Eliminar perfil'),
        content: Text('¿Eliminar "${_profile().profileName(profileId)}"?'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await _service.deleteNowPlayingProfile(platform, profileId);
    if (!mounted) return;
    _syncFromStore(force: true);
    setState(() {});
  }

  Future<String?> _nameDialog({
    required String title,
    required String action,
    String initial = '',
  }) async {
    final TextEditingController controller = TextEditingController(
      text: initial,
    );
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Nombre',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (String value) => Navigator.of(context).pop(value),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: Text(action),
          ),
        ],
      ),
    );
    controller.dispose();
    final String? clean = result?.trim();
    if (clean == null || clean.isEmpty) return null;
    return clean;
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(studioPersonalizationProvider); // reactivo a cambios externos
    final StudioPlatform? platform = ref.watch(studioCurrentPlatformProvider);
    _syncFromStore();

    final StudioPlatformProfile profile = _profile();
    final StudioComponentScopeConfig draft =
        _draft ?? profile.activeNowPlayingComponents;
    final String activeId = _profileId ?? profile.activeProfileId;

    if (platform == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Polaris Studio')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Polaris Studio está disponible en Android y Windows.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Polaris Studio'),
        actions: <Widget>[
          if (_dirty)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Center(
                child: Text(
                  'Sin guardar',
                  style: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(color: context.accent),
                ),
              ),
            ),
          TextButton(
            key: const ValueKey<String>('studio-cancel'),
            onPressed: _dirty ? _cancel : null,
            child: const Text('Cancelar'),
          ),
          const SizedBox(width: 4),
          FilledButton.icon(
            key: const ValueKey<String>('studio-save'),
            onPressed: _dirty ? _save : null,
            icon: const Icon(Icons.save_outlined, size: 18),
            label: const Text('Guardar'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final bool wide = constraints.maxWidth >= 1180;
          final Widget editor = _buildEditor(context, profile, draft, activeId);
          final Widget preview = StudioPreview(
            scope: draft,
            platform: platform,
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: <Widget>[
              _buildHeader(context, platform, profile, activeId),
              const SizedBox(height: 14),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(flex: 7, child: editor),
                    const SizedBox(width: 16),
                    Expanded(flex: 5, child: StickyTop(child: preview)),
                  ],
                )
              else ...<Widget>[preview, const SizedBox(height: 16), editor],
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    StudioPlatform platform,
    StudioPlatformProfile profile,
    String activeId,
  ) {
    final List<DropdownMenuItem<String>> items = <DropdownMenuItem<String>>[
      DropdownMenuItem<String>(
        value: StudioNamedProfile.defaultId,
        child: Text(
          profile.defaultProfileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      for (final StudioNamedProfile named in profile.namedProfiles)
        DropdownMenuItem<String>(
          value: named.id,
          child: Text(named.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
    ];
    return PolarisSurface(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const SectionHeader(
            title: 'Now Playing Studio',
            subtitle: 'Edita el perfil activo y revisa el resultado en la vista previa.',
            padding: EdgeInsets.zero,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              _MetaPill(
                icon: platform == StudioPlatform.windows
                    ? Icons.desktop_windows_rounded
                    : Icons.phone_android_rounded,
                label: platform == StudioPlatform.windows
                    ? 'Windows'
                    : 'Android',
              ),
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final double available = constraints.maxWidth;
                  return SizedBox(
                    width: available.isFinite
                        ? math.min<double>(260, available)
                        : 260,
                    child: DropdownButtonFormField<String>(
                      key: const ValueKey<String>('studio-profile-select'),
                      initialValue: activeId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Perfil',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: items,
                      onChanged: (String? value) {
                        if (value != null) unawaited(_selectProfile(value));
                      },
                    ),
                  );
                },
              ),
              OutlinedButton.icon(
                key: const ValueKey<String>('studio-profile-create'),
                onPressed: _createProfile,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Nuevo'),
              ),
              OutlinedButton.icon(
                key: const ValueKey<String>('studio-profile-duplicate'),
                onPressed: _duplicateProfile,
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('Duplicar'),
              ),
              OutlinedButton.icon(
                key: const ValueKey<String>('studio-profile-rename'),
                onPressed: _renameProfile,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Renombrar'),
              ),
              OutlinedButton.icon(
                key: const ValueKey<String>('studio-profile-delete'),
                onPressed: activeId == StudioNamedProfile.defaultId
                    ? null
                    : _deleteProfile,
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Eliminar'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEditor(
    BuildContext context,
    StudioPlatformProfile profile,
    StudioComponentScopeConfig draft,
    String activeId,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        PolarisSurface(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  _showLayout
                      ? 'Edita la distribución real de Now Playing.'
                      : 'Edita propiedades reales del componente seleccionado.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              SegmentedButton<bool>(
                key: const ValueKey<String>('studio-mode'),
                segments: const <ButtonSegment<bool>>[
                  ButtonSegment<bool>(
                    value: false,
                    label: Text('Componentes'),
                    icon: Icon(Icons.tune_rounded, size: 18),
                  ),
                  ButtonSegment<bool>(
                    value: true,
                    label: Text('Layout'),
                    icon: Icon(Icons.view_quilt_outlined, size: 18),
                  ),
                ],
                selected: <bool>{_showLayout},
                onSelectionChanged: (Set<bool> value) =>
                    setState(() => _showLayout = value.first),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (_showLayout)
          StudioLayoutEditor(scope: draft, onScopeChanged: _setDraft)
        else
          StudioComponentEditor(
            scope: draft,
            selectedId: _selectedComponentId,
            onSelect: (String id) => setState(() => _selectedComponentId = id),
            onScopeChanged: _setDraft,
          ),
        const SizedBox(height: 14),
        PolarisSurface(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: <Widget>[
              OutlinedButton.icon(
                key: const ValueKey<String>('studio-restore-profile'),
                onPressed: _restoreProfile,
                icon: const Icon(
                  Icons.settings_backup_restore_rounded,
                  size: 18,
                ),
                label: const Text('Restaurar perfil'),
              ),
              Text(
                'La restauración afecta al borrador; usa Guardar para aplicarla.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: context.inkAlpha(0.56)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: context.tokens.panelOverlay.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: context.tokens.panelBorder),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 16, color: context.accent),
        const SizedBox(width: 8),
        Text(label),
      ],
    ),
  );
}

/// Small helper to keep preview visible in wide layouts without extra deps.
class StickyTop extends StatelessWidget {
  const StickyTop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Align(alignment: Alignment.topCenter, child: child);
}
