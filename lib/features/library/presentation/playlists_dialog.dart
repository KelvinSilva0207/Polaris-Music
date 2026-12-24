import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/di/service_locator.dart';
import '../../../core/models/track.dart';
import '../../../core/services/storage_paths_service.dart';
import '../../../core/theme/theme_tokens.dart';
import '../../player/presentation/player_providers.dart';
import '../data/playlist_service.dart';
import '../domain/smart_playlist.dart';
import 'library_providers.dart';
import 'playlist_detail_screen.dart';
import 'playlist_name_dialog.dart';

/// Abre el selector para añadir una pista de la biblioteca a una lista normal.
Future<void> showAddToPlaylistDialog(BuildContext context, Track track) async {
  if (!track.isPersisted) return;
  await showDialog<void>(
    context: context,
    builder: (BuildContext context) => _AddToPlaylistDialog(track: track),
  );
}

/// Gestión de listas: crear, abrir, reproducir, renombrar, exportar y borrar.
///
/// Las inteligentes se evalúan contra la biblioteca al abrirlas; las normales
/// guardan sus pistas en la base de datos y se editan en [PlaylistDetailScreen].
class PlaylistsDialog extends ConsumerWidget {
  const PlaylistsDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<PlaylistRow>> playlists = ref.watch(
      playlistsProvider,
    );
    final double width = (MediaQuery.sizeOf(context).width - 80).clamp(
      260.0,
      520.0,
    );

    return AlertDialog(
      title: const Text('Listas de reproducción'),
      content: SizedBox(
        width: width,
        child: playlists.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (Object error, StackTrace stack) =>
              Text('No se pudieron cargar las listas: $error'),
          data: (List<PlaylistRow> rows) => Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Text(
                    'Todavía no hay listas. Crea una para reunir tus canciones.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.inkAlpha(0.58)),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 380),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: rows.length,
                    itemBuilder: (BuildContext context, int i) =>
                        _PlaylistTile(playlist: rows[i]),
                  ),
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  OutlinedButton.icon(
                    onPressed: () => _create(context, ref, smart: false),
                    icon: const Icon(Icons.playlist_add_rounded, size: 18),
                    label: const Text('Nueva'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _create(context, ref, smart: true),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: const Text('Inteligente'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }

  Future<void> _create(
    BuildContext context,
    WidgetRef ref, {
    required bool smart,
  }) async {
    final List<PlaylistRow> existing =
        ref.read(playlistsProvider).valueOrNull ?? const <PlaylistRow>[];
    final String? name = await showPlaylistNameDialog(
      context,
      title: smart ? 'Nueva lista inteligente' : 'Nueva lista',
      actionLabel: 'Crear',
      existing: existing,
    );
    if (name == null || name.trim().isEmpty || !context.mounted) return;
    final PlaylistService service = ref.read(playlistServiceProvider);
    try {
      if (smart) {
        final SmartPlaylistRule? rule = await showDialog<SmartPlaylistRule>(
          context: context,
          builder: (BuildContext context) => const _RuleDialog(),
        );
        if (rule == null || !context.mounted) return;
        await service.createSmart(name, rule);
      } else {
        await service.create(name);
      }
    } on PlaylistValidationException catch (error) {
      if (context.mounted) _snack(context, error.message);
    } catch (error) {
      if (context.mounted) {
        _snack(context, 'No se pudo crear la lista: $error');
      }
    }
  }

  static void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _PlaylistTile extends ConsumerWidget {
  const _PlaylistTile({required this.playlist});

  final PlaylistRow playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SmartPlaylistRule? rule = SmartPlaylistRule.fromName(
      playlist.description ?? '',
    );
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: Icon(
        playlist.isSmart
            ? Icons.auto_awesome_rounded
            : Icons.queue_music_rounded,
        size: 20,
      ),
      title: Text(playlist.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        playlist.isSmart
            ? (rule?.description ?? 'Regla no reconocida')
            : 'Lista personalizada',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            tooltip: 'Reproducir',
            icon: const Icon(Icons.play_arrow_rounded, size: 20),
            onPressed: () => _play(context, ref),
          ),
          PopupMenuButton<String>(
            tooltip: 'Más acciones',
            icon: const Icon(Icons.more_vert_rounded, size: 20),
            onSelected: (String action) => _onAction(context, ref, action),
            itemBuilder: (BuildContext context) =>
                const <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(
                    value: 'rename',
                    child: Text('Renombrar'),
                  ),
                  PopupMenuItem<String>(
                    value: 'export',
                    child: Text('Exportar M3U'),
                  ),
                  PopupMenuDivider(),
                  PopupMenuItem<String>(
                    value: 'delete',
                    child: Text('Eliminar'),
                  ),
                ],
          ),
        ],
      ),
      onTap: () => _open(context),
    );
  }

  Future<void> _open(BuildContext context) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            PlaylistDetailScreen(playlist: playlist),
      ),
    );
  }

  Future<void> _onAction(
    BuildContext context,
    WidgetRef ref,
    String action,
  ) async {
    switch (action) {
      case 'rename':
        await _rename(context, ref);
      case 'export':
        await _export(context, ref);
      case 'delete':
        await _delete(context, ref);
    }
  }

  Future<void> _rename(BuildContext context, WidgetRef ref) async {
    final List<PlaylistRow> rows =
        ref.read(playlistsProvider).valueOrNull ?? const <PlaylistRow>[];
    final List<PlaylistRow> existing =
        rows.any((PlaylistRow row) => row.id == playlist.id)
        ? rows
        : <PlaylistRow>[...rows, playlist];
    final String? name = await showPlaylistNameDialog(
      context,
      title: 'Renombrar lista',
      actionLabel: 'Guardar',
      initialName: playlist.name,
      existing: existing,
      excludeId: playlist.id,
    );
    if (name == null || !context.mounted) return;
    try {
      await ref.read(playlistServiceProvider).rename(playlist.id, name);
      if (context.mounted) PlaylistsDialog._snack(context, 'Lista renombrada');
    } on PlaylistValidationException catch (error) {
      if (context.mounted) PlaylistsDialog._snack(context, error.message);
    } catch (error) {
      if (context.mounted) {
        PlaylistsDialog._snack(
          context,
          'No se pudo renombrar la lista: $error',
        );
      }
    }
  }

  Future<void> _play(BuildContext context, WidgetRef ref) async {
    final List<Track> tracks = await ref
        .read(playlistServiceProvider)
        .tracksOf(playlist);
    if (!context.mounted) return;
    if (tracks.isEmpty) {
      PlaylistsDialog._snack(context, 'Esta lista está vacía');
      return;
    }
    await ref.read(playerControllerProvider.notifier).playQueue(tracks);
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final List<Track> tracks = await ref
        .read(playlistServiceProvider)
        .tracksOf(playlist);
    if (!context.mounted) return;
    if (tracks.isEmpty) {
      PlaylistsDialog._snack(context, 'Esta lista está vacía');
      return;
    }
    final Directory documents = await sl<StoragePathsService>().documents();
    final String? folder = await FilePicker.getDirectoryPath(
      dialogTitle: 'Carpeta donde guardar el M3U',
      initialDirectory: documents.path,
    );
    if (folder == null || !context.mounted) return;
    final String safeName = playlist.name.replaceAll(
      RegExp(r'[<>:"/\\|?*]'),
      '_',
    );
    final String out =
        '$folder${Platform.pathSeparator}Polaris - $safeName.m3u8';
    try {
      await ref.read(playlistServiceProvider).exportM3u(out, tracks);
      if (context.mounted) {
        PlaylistsDialog._snack(context, 'Lista exportada');
      }
    } catch (error) {
      if (context.mounted) {
        PlaylistsDialog._snack(context, 'No se pudo exportar: $error');
      }
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final bool confirm =
        await showDialog<bool>(
          context: context,
          builder: (BuildContext context) => AlertDialog(
            title: const Text('Eliminar lista'),
            content: Text(
              '¿Eliminar «${playlist.name}»? Las canciones seguirán en tu '
              'biblioteca.',
            ),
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
        ) ??
        false;
    if (!confirm || !context.mounted) return;
    try {
      await ref.read(playlistServiceProvider).delete(playlist.id);
      if (context.mounted) PlaylistsDialog._snack(context, 'Lista eliminada');
    } catch (error) {
      if (context.mounted) {
        PlaylistsDialog._snack(context, 'No se pudo eliminar la lista: $error');
      }
    }
  }
}

class _AddToPlaylistDialog extends ConsumerStatefulWidget {
  const _AddToPlaylistDialog({required this.track});

  final Track track;

  @override
  ConsumerState<_AddToPlaylistDialog> createState() =>
      _AddToPlaylistDialogState();
}

class _AddToPlaylistDialogState extends ConsumerState<_AddToPlaylistDialog> {
  bool _busy = false;

  void _notify(ScaffoldMessengerState messenger, String message) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addTo(PlaylistRow playlist) async {
    if (_busy || playlist.isSmart) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final NavigatorState navigator = Navigator.of(context);
    setState(() => _busy = true);
    try {
      final int added = await ref.read(playlistServiceProvider).addTracks(
        playlist.id,
        <int>[widget.track.id],
      );
      if (!mounted) return;
      navigator.pop();
      _notify(
        messenger,
        added > 0
            ? '“${widget.track.title}” añadida a «${playlist.name}»'
            : '“${widget.track.title}” ya está en «${playlist.name}»',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _notify(messenger, 'No se pudo añadir a la lista: $error');
    }
  }

  Future<void> _createAndAdd() async {
    if (_busy) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final NavigatorState navigator = Navigator.of(context);
    final List<PlaylistRow> existing =
        ref.read(playlistsProvider).valueOrNull ?? const <PlaylistRow>[];
    final String? name = await showPlaylistNameDialog(
      context,
      title: 'Nueva lista',
      actionLabel: 'Crear y añadir',
      existing: existing,
    );
    if (name == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final PlaylistService service = ref.read(playlistServiceProvider);
      final int playlistId = await service.create(name);
      final int added = await service.addTracks(playlistId, <int>[
        widget.track.id,
      ]);
      if (!mounted) return;
      navigator.pop();
      _notify(
        messenger,
        added > 0
            ? '“${widget.track.title}” añadida a «${name.trim()}»'
            : 'La lista se creó, pero la canción ya estaba en ella',
      );
    } on PlaylistValidationException catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _notify(messenger, error.message);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      _notify(messenger, 'No se pudo crear la lista: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<PlaylistRow>> playlists = ref.watch(
      playlistsProvider,
    );
    final double width = (MediaQuery.sizeOf(context).width - 80).clamp(
      260.0,
      440.0,
    );
    return AlertDialog(
      title: Text(
        'Añadir “${widget.track.title}” a una lista',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      content: SizedBox(
        width: width,
        child: playlists.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (Object error, StackTrace stack) =>
              Text('No se pudieron cargar las listas: $error'),
          data: (List<PlaylistRow> rows) {
            if (rows.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Todavía no hay listas. Crea una para añadir esta canción.',
                  style: TextStyle(color: context.inkAlpha(0.58)),
                ),
              );
            }
            return ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 340),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: rows.length,
                itemBuilder: (BuildContext context, int index) {
                  final PlaylistRow playlist = rows[index];
                  return ListTile(
                    dense: true,
                    enabled: !_busy && !playlist.isSmart,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: Icon(
                      playlist.isSmart
                          ? Icons.auto_awesome_rounded
                          : Icons.queue_music_rounded,
                      size: 20,
                    ),
                    title: Text(
                      playlist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      playlist.isSmart
                          ? 'Lista inteligente (automática)'
                          : 'Lista personalizada',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => _addTo(playlist),
                  );
                },
              ),
            );
          },
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : _createAndAdd,
          child: const Text('Nueva lista'),
        ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}

class _RuleDialog extends StatelessWidget {
  const _RuleDialog();

  @override
  Widget build(BuildContext context) {
    return SimpleDialog(
      title: const Text('Regla de la lista'),
      children: <Widget>[
        for (final SmartPlaylistRule rule in SmartPlaylistRule.values)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, rule),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(rule.label),
                const SizedBox(height: 2),
                Text(
                  rule.description,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
      ],
    );
  }
}
