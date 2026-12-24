/// Stable component IDs for Now Playing customization.
///
/// IDs are persisted in Studio profiles; they must remain stable even if widget
/// class names change.
class NowPlayingComponentId {
  const NowPlayingComponentId._();

  static const String artwork = 'now_playing.artwork';
  static const String title = 'now_playing.title';
  static const String artist = 'now_playing.artist';
  static const String metadata = 'now_playing.metadata';
  static const String originBadge = 'now_playing.origin_badge';
  static const String lyricsPeek = 'now_playing.lyrics_peek';
  static const String progress = 'now_playing.progress';
  static const String transportPrevious = 'now_playing.transport.previous';
  static const String transportPlayPause = 'now_playing.transport.play_pause';
  static const String transportNext = 'now_playing.transport.next';
  static const String transportShuffle = 'now_playing.transport.shuffle';
  static const String transportRepeat = 'now_playing.transport.repeat';
  static const String queueButton = 'now_playing.queue_button';
  static const String favoriteButton = 'now_playing.favorite_button';
  static const String volume = 'now_playing.volume';
  static const String secondaryInfo = 'now_playing.secondary_info';

  static const List<String> all = <String>[
    artwork,
    title,
    artist,
    metadata,
    originBadge,
    lyricsPeek,
    progress,
    transportPrevious,
    transportPlayPause,
    transportNext,
    transportShuffle,
    transportRepeat,
    queueButton,
    favoriteButton,
    volume,
    secondaryInfo,
  ];

  static const Set<String> essentials = <String>{
    artwork,
    title,
    artist,
    progress,
    transportPlayPause,
    transportPrevious,
    transportNext,
  };
}
