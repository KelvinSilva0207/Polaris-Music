import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/service_locator.dart';
import '../../../core/models/track.dart';
import '../../player/presentation/player_providers.dart';
import '../data/lyrics_service.dart';

final Provider<LyricsService> lyricsServiceProvider = Provider<LyricsService>(
  (Ref ref) => sl<LyricsService>(),
);

/// Letra de una pista (local, caché o LRCLIB).
final AutoDisposeFutureProviderFamily<LyricsResult?, Track>
lyricsForTrackProvider = FutureProvider.autoDispose
    .family<LyricsResult?, Track>((Ref ref, Track track) {
      final LyricsService service = ref.watch(lyricsServiceProvider);
      // Al cambiar de pista (o cerrar la vista) se descarta la busca anterior:
      // ni su respuesta tardía ni sus errores pueden afectar a la pista nueva.
      ref.onDispose(() => service.cancel(track.id));
      return service.resolve(track);
    });

/// Índice de la línea activa. Aunque la posición cambia ~5 veces/s, este
/// provider solo notifica cuando cambia el índice, así que el panel de letras
/// no reconstruye todas sus líneas en cada tick.
///
/// `autoDispose` es imprescindible: con un `Provider.family` normal quedaba un
/// listener de posición vivo por cada pista escuchada, aunque la vista de
/// letras ya no estuviera montada.
final AutoDisposeProviderFamily<int?, Track> lyricsActiveIndexProvider =
    Provider.autoDispose.family<int?, Track>((Ref ref, Track track) {
      final LyricsResult? result = ref
          .watch(lyricsForTrackProvider(track))
          .valueOrNull;
      if (result == null || !result.document.synced) return null;
      final int positionMs = ref.watch(
        playerControllerProvider.select(
          (s) => s.playback.position.inMilliseconds,
        ),
      );
      return result.document.activeIndexAt(Duration(milliseconds: positionMs));
    });
