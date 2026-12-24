/// Stable platform IDs for Polaris Studio personalization.
/// Never invent other platform IDs; unsupported platforms resolve to null.
enum StudioPlatform {
  android('android'),
  windows('windows');

  const StudioPlatform(this.id);
  final String id;

  static StudioPlatform? fromId(String? raw) {
    for (final StudioPlatform value in StudioPlatform.values) {
      if (value.id == raw) return value;
    }
    return null;
  }
}
