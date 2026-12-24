/// Cheap, session-local change detection, not a cryptographic file identity.
class LocalVideoStamp {
  const LocalVideoStamp({
    required this.resolvedPath,
    required this.size,
    required this.modifiedUs,
    required this.changedUs,
  });

  final String resolvedPath;
  final int size;
  final int modifiedUs;
  final int changedUs;

  @override
  bool operator ==(Object other) =>
      other is LocalVideoStamp &&
      resolvedPath == other.resolvedPath &&
      size == other.size &&
      modifiedUs == other.modifiedUs &&
      changedUs == other.changedUs;

  @override
  int get hashCode => Object.hash(resolvedPath, size, modifiedUs, changedUs);
}

typedef LocalVideoStampReader = Future<LocalVideoStamp> Function(Uri uri);

class LocalVideoSourceException implements Exception {
  const LocalVideoSourceException();

  @override
  String toString() => 'Local video changed or is unavailable. Reimport the video.';
}
