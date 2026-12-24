import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/models/track.dart';
import '../../../core/theme/theme_tokens.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/polaris_surface.dart';
import '../../../shared/widgets/track_artwork.dart';
import '../../player/presentation/player_providers.dart';
import '../data/playlist_service.dart';
import '../domain/playlist_entry.dart';
import '../domain/smart_playlist.dart';
import 'library_providers.dart';
import 'playlist_name_dialog.dart';

/// Contenido de una lista.
///
/// Las listas normales permiten reproducir, añadir canciones, quitar entradas
/// y reordenar con arrastre; el orden se guarda en Drift. Las inteligentes se
/// muestran en solo lectura y se recalculan desde la biblioteca.
class PlaylistDetailScreen extends ConsumerStatefulWidget {
  const PlaylistDetailScreen({super.key, required this.playlist});

  final PlaylistRow playlist;

  @override
  ConsumerState<PlaylistDetailScreen> createState() =>
      _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends ConsumerState<PlaylistDetailScreen> {
  late PlaylistRow _playlist = widget.playlist;

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _rename() async {
    final List<PlaylistRow> rows =
        ref.read(playlistsProvider).valueOrNull ?? const <PlaylistRow>[];
    final List<PlaylistRow> existing =
        rows.any((PlaylistRow row) => row.id == _playlist.id)
        ? rows
        : <PlaylistRow>[...rows, _playlist];
    final String? name = await showPlaylistNameDialog(
      context,
      title: 'Renombrar lista',
      actionLabel: 'Guardar',
      initialName: _playlist.name,
      existing: existing,
      excludeId: _playlist.id,
    );
    if (name == null || !mounted) return;
    try {
      await ref.read(playlistServiceProvider).rename(_playlist.id, name);
      if (!mounted) return;
      setState(() {
        _playlist = _playlist.copyWith(name: name, updatedAt: DateTime.now());
      });
      _snack('Lista renombrada');
    } on PlaylistValidationException catch (error) {
      _snack(error.message);
    } catch (error) {
      _snack('No se pudo renombrar la lista: $error');
    }
  }

  Future<void> _openAddTracks(List<PlaylistEntry> entries) async {
    final int? added = await showDialog<int>(
      context: context,
      builder: (BuildContext dialogContext) => _AddTracksDialog(
        playlistId: _playlist.id,
        existingTrackIds: entries
            .map((PlaylistEntry entry) => entry.track.id)
            .toSet(),
      ),
    );
    if (!mounted || added == null || added <= 0) return;
    _snack(
      added == 1
          ? 'Se añadió 1 canción a la lista'
          : 'Se añadieron $added canciones a la lista',
    );
  }

  Future<void> _removeEntry(PlaylistEntry entry) async {
    try {
      final bool removed = await ref
          .read(playlistServiceProvider)
          .removeEntry(_playlist.id, entry.entryId);
      if (!mounted) return;
      if (removed) {
        _snack('“${entry.track.title}” quitada de la lista');
      } else {
        _snack('Esa entrada ya no estaba en la lista');
      }
    } catch (error) {
      _snack('No se pudo quitar la canción: $error');
    }
  }

  Future<void> _reorder(int from, int to, List<PlaylistEntry> entries) async {
    if (from < 0 || from >= entries.length) return;
    final List<PlaylistEntry> reordered = <PlaylistEntry>[...entries];
    final PlaylistEntry moved = reordered.removeAt(from);
    reordered.insert(to.clamp(0, reordered.length), moved);
    try {
      await ref
          .read(playlistServiceProvider)
          .reorderEntries(
            _playlist.id,
            reordered
                .map((PlaylistEntry entry) => entry.entryId)
                .toList(growable: false),
          );
    } catch (error) {
      _snack('No se pudo guardar el nuevo orden: $error');
    }
  }

  void _playFrom(List<Track> tracks, int index) {
    if (tracks.isEmpty) return;
    ref
        .read(playerControllerProvider.notifier)
        .playQueue(tracks, startIndex: index.clamp(0, tracks.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final bool smart = _playlist.isSmart;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _playlist.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Renombrar',
            icon: const Icon(Icons.edit_outlined),
            onPressed: _rename,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: smart ? _buildSmart(context) : _buildNormal(context),
    );
  }

  Widget _buildNormal(BuildContext context) {
    final AsyncValue<List<PlaylistEntry>> async = ref.watch(
      playlistEntriesProvider(_playlist.id),
    );
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (Object error, StackTrace stack) => _ErrorState(
        message: 'No se pudieron cargar las canciones de la lista.',
        detail: '$error',
        onRetry: () => ref.invalidate(playlistEntriesProvider(_playlist.id)),
      ),
      data: (List<PlaylistEntry> entries) {
        final List<Track> tracks = entries
            .map((PlaylistEntry entry) => entry.track)
            .toList(growable: false);
        if (entries.isEmpty) {
          return Column(
            children: <Widget>[
              _header(
                context,
                count: 0,
                tracks: tracks,
                onAdd: () => _openAddTracks(entries),
              ),
              Expanded(
                child: EmptyState(
                  icon: Icons.playlist_add_rounded,
                  title: 'Esta lista está vacía',
                  message:
                      'Añade canciones desde tu biblioteca para empezar a '
                      'construir la lista.',
                  action: FilledButton.icon(
                    onPressed: () => _openAddTracks(entries),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Añadir canciones'),
                  ),
                ),
              ),
            ],
          );
        }
        return Column(
          children: <Widget>[
            _header(
              context,
              count: entries.length,
              tracks: tracks,
              onAdd: () => _openAddTracks(entries),
            ),
            Expanded(
              child: ReorderableListView.builder(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 24),
                buildDefaultDragHandles: false,
                itemCount: entries.length,
                onReorderItem: (int from, int to) =>
                    _reorder(from, to, entries),
                proxyDecorator:
                    (Widget child, int index, Animation<double> animation) {
                      return AnimatedBuilder(
                        animation: animation,
                        builder: (BuildContext context, Widget? widget) =>
                            Material(
                              elevation: 4,
                              borderRadius: BorderRadius.circular(12),
                              color: context.tokens.panelOverlay.withValues(
                                alpha: 0.96,
                              ),
                              child: widget,
                            ),
                        child: child,
                      );
                    },
                itemBuilder: (BuildContext context, int index) {
                  final PlaylistEntry entry = entries[index];
                  return _EntryTile(
                    key: ValueKey<int>(entry.entryId),
                    entry: entry,
                    index: index,
                    onPlay: () => _playFrom(tracks, index),
                    onRemove: () => _removeEntry(entry),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSmart(BuildContext context) {
    final SmartPlaylistRule? rule = SmartPlaylistRule.fromName(
      _playlist.description ?? '',
    );
    final AsyncValue<List<Track>> async = ref.watch(libraryAllTracksProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (Object error, StackTrace stack) => _ErrorState(
        message: 'No se pudieron cargar las canciones de la lista inteligente.',
        detail: '$error',
        onRetry: () => ref.invalidate(libraryAllTracksProvider),
      ),
      data: (List<Track> library) {
        final List<Track> tracks = rule?.apply(library) ?? const <Track>[];
        final Widget header = _header(
          context,
          count: tracks.length,
          tracks: tracks,
          smartHint: rule?.description ?? 'Regla no reconocida',
        );
        if (tracks.isEmpty) {
          return Column(
            children: <Widget>[
              header,
              const Expanded(
                child: EmptyState(
                  icon: Icons.auto_awesome_rounded,
                  title: 'Sin canciones por ahora',
                  message:
                      'Esta lista inteligente se actualiza sola cuando la '
                      'biblioteca tenga pistas que cumplan la regla.',
                ),
              ),
            ],
          );
        }
        return Column(
          children: <Widget>[
            header,
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 24),
                itemCount: tracks.length,
                itemBuilder: (BuildContext context, int index) {
                  final Track track = tracks[index];
                  return _SmartTrackTile(
                    key: ValueKey<String>('smart-track-${track.id}'),
                    track: track,
                    index: index,
                    onPlay: () => _playFrom(tracks, index),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _header(
    BuildContext context, {
    required int count,
    required List<Track> tracks,
    VoidCallback? onAdd,
    String? smartHint,
  }) {
    final PolarisTokens tokens = context.tokens;
    final bool smart = _playlist.isSmart;
    final String? artwork = tracks.isEmpty ? null : tracks.first.artworkPath;
    final String countLabel =
        '${Formatters.count(count)} ${count == 1 ? 'pista' : 'pistas'}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      child: PolarisSurface(
        padding: const EdgeInsets.all(16),
        borderRadius: tokens.tileRadius + 8,
        glowColor: tokens.accent,
        child: Row(
          children: <Widget>[
            TrackArtwork(
              path: artwork,
              size: 72,
              radius: 16,
              icon: smart
                  ? Icons.auto_awesome_rounded
                  : Icons.queue_music_rounded,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _playlist.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    smart
                        ? 'Lista inteligente · $countLabel'
                        : 'Lista personalizada · $countLabel',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: context.inkAlpha(0.62)),
                  ),
                  if (smartHint != null) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      smartHint,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: context.inkAlpha(0.52)),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: <Widget>[
                      FilledButton.icon(
                        onPressed: tracks.isEmpty
                            ? null
                            : () => _playFrom(tracks, 0),
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('Reproducir todo'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                        ),
                      ),
                      if (onAdd != null)
                        OutlinedButton.icon(
                          onPressed: onAdd,
                          icon: const Icon(
                            Icons.playlist_add_rounded,
                            size: 18,
                          ),
                          label: const Text('Añadir canciones'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({
    super.key,
    required this.entry,
    required this.index,
    required this.onPlay,
    required this.onRemove,
  });

  final PlaylistEntry entry;
  final int index;
  final VoidCallback onPlay;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final Track track = entry.track;
    final Color accent = context.accent;
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: 24,
                child: Text(
                  '${index + 1}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: context.inkAlpha(0.42),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              TrackArtwork(path: track.artworkPath, size: 42, radius: 10),
            ],
          ),
          title: Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: context.inkAlpha(0.92),
            ),
          ),
          subtitle: Text(
            track.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: context.inkAlpha(0.56),
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                Formatters.duration(track.duration),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: context.inkAlpha(0.55),
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              IconButton(
                key: ValueKey<String>('remove-entry-${entry.entryId}'),
                tooltip: 'Quitar de la lista',
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: accent.withValues(alpha: 0.86),
                ),
                onPressed: onRemove,
              ),
              Semantics(
                label: 'Arrastrar para reordenar ${track.title}',
                child: ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      size: 20,
                      color: context.inkAlpha(0.45),
                    ),
                  ),
                ),
              ),
            ],
          ),
          onTap: onPlay,
        ),
      ),
    );
  }
}

class _SmartTrackTile extends StatelessWidget {
  const _SmartTrackTile({
    super.key,
    required this.track,
    required this.index,
    required this.onPlay,
  });

  final Track track;
  final int index;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: 24,
                child: Text(
                  '${index + 1}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: context.inkAlpha(0.42),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              TrackArtwork(path: track.artworkPath, size: 42, radius: 10),
            ],
          ),
          title: Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: context.inkAlpha(0.92),
            ),
          ),
          subtitle: Text(
            track.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: context.inkAlpha(0.56),
            ),
          ),
          trailing: Text(
            Formatters.duration(track.duration),
            style: theme.textTheme.bodySmall?.copyWith(
              color: context.inkAlpha(0.55),
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
          onTap: onPlay,
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({
    required this.message,
    required this.detail,
    required this.onRetry,
  });

  final String message;
  final String detail;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.error_outline_rounded,
              size: 42,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: context.inkAlpha(0.56)),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Selector de canciones de la biblioteca para añadir varias a la lista.
///
/// Las pistas que ya están en la lista aparecen deshabilitadas y no se envían.
/// El orden de inserción sigue el orden visible de la biblioteca.
class _AddTracksDialog extends ConsumerStatefulWidget {
  const _AddTracksDialog({
    required this.playlistId,
    required this.existingTrackIds,
  });

  final int playlistId;
  final Set<int> existingTrackIds;

  @override
  ConsumerState<_AddTracksDialog> createState() => _AddTracksDialogState();
}

class _AddTracksDialogState extends ConsumerState<_AddTracksDialog> {
  final TextEditingController _search = TextEditingController();
  final Set<int> _selected = <int>{};
  String _query = '';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggle(int trackId) {
    if (_saving || widget.existingTrackIds.contains(trackId)) return;
    setState(() {
      if (!_selected.add(trackId)) _selected.remove(trackId);
      _error = null;
    });
  }

  Future<void> _submit() async {
    if (_saving || _selected.isEmpty) return;
    final List<Track> all =
        ref.read(libraryAllTracksProvider).valueOrNull ?? const <Track>[];
    final List<int> ordered = all
        .where((Track track) => _selected.contains(track.id))
        .map((Track track) => track.id)
        .toList(growable: false);
    if (ordered.isEmpty) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final int added = await ref
          .read(playlistServiceProvider)
          .addTracks(widget.playlistId, ordered);
      if (!mounted) return;
      Navigator.pop(context, added);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'No se pudieron añadir las canciones: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<Track>> library = ref.watch(libraryAllTracksProvider);
    final Size screen = MediaQuery.sizeOf(context);
    final double width = (screen.width - 80).clamp(240.0, 520.0);
    final double height = (screen.height * 0.62).clamp(240.0, 460.0);
    final int count = _selected.length;
    return AlertDialog(
      title: Row(
        children: <Widget>[
          Icon(Icons.playlist_add_rounded, color: context.accent, size: 22),
          const SizedBox(width: 10),
          const Expanded(child: Text('Añadir canciones')),
        ],
      ),
      content: SizedBox(
        width: width,
        height: height,
        child: Column(
          children: <Widget>[
            TextField(
              controller: _search,
              onChanged: (String value) =>
                  setState(() => _query = value.trim().toLowerCase()),
              decoration: InputDecoration(
                hintText: 'Buscar en la biblioteca…',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Limpiar búsqueda',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                      ),
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 12,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Expanded(
              child: library.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (Object error, StackTrace stack) => Center(
                  child: Text(
                    'No se pudo cargar la biblioteca: $error',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
                data: (List<Track> tracks) {
                  if (tracks.isEmpty) {
                    return Center(
                      child: Text(
                        'Todavía no hay canciones en la biblioteca.',
                        style: TextStyle(color: context.inkAlpha(0.58)),
                      ),
                    );
                  }
                  final List<Track> filtered = _query.isEmpty
                      ? tracks
                      : tracks
                            .where(
                              (Track track) =>
                                  track.title.toLowerCase().contains(_query) ||
                                  track.artist.toLowerCase().contains(_query) ||
                                  track.album.toLowerCase().contains(_query),
                            )
                            .toList(growable: false);
                  if (filtered.isEmpty) {
                    return Center(
                      child: Text(
                        'Sin coincidencias para la búsqueda.',
                        style: TextStyle(color: context.inkAlpha(0.58)),
                      ),
                    );
                  }
                  return ListView.builder(
                    key: const PageStorageKey<String>('playlist-add-tracks'),
                    itemCount: filtered.length,
                    itemBuilder: (BuildContext context, int index) {
                      final Track track = filtered[index];
                      final bool exists = widget.existingTrackIds.contains(
                        track.id,
                      );
                      final bool selected = _selected.contains(track.id);
                      return ListTile(
                        key: ValueKey<String>('add-track-${track.id}'),
                        dense: true,
                        enabled: !exists && !_saving,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                        ),
                        leading: TrackArtwork(
                          path: track.artworkPath,
                          size: 40,
                          radius: 8,
                        ),
                        title: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          exists ? 'Ya está en la lista' : track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: exists
                            ? Icon(
                                Icons.check_circle_outline_rounded,
                                size: 20,
                                color: context.inkAlpha(0.45),
                              )
                            : Checkbox(
                                value: selected,
                                onChanged: (_) => _toggle(track.id),
                              ),
                        onTap: exists ? null : () => _toggle(track.id),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: count == 0 || _saving ? null : _submit,
          child: Text(count == 0 ? 'Añadir' : 'Añadir ($count)'),
        ),
      ],
    );
  }
}
