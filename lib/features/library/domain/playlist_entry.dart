import '../../../core/models/track.dart';

/// Entrada de una lista normal: identificador propio + pista de la biblioteca.
///
/// [entryId] es la clave estable para quitar o reordenar. Dos entradas pueden
/// apuntar a la misma [Track] sin confundirse entre sí.
class PlaylistEntry {
  const PlaylistEntry({required this.entryId, required this.track});

  final int entryId;
  final Track track;
}
