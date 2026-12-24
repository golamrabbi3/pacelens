/// Reported width/height of one decoded sample, normalized for comparison.
/// These are metadata values, not a physical optical calibration.
class PreviewPixelAspect {
  const PreviewPixelAspect._(this.width, this.height);

  final int width;
  final int height;

  double get widthOverHeight => width / height;

  static PreviewPixelAspect? parse(Object? value) {
    if (value == null) return null;
    if (value is! Map<Object?, Object?>) {
      throw const FormatException('Invalid pixel aspect ratio.');
    }
    final width = _positiveInt(value['width']);
    final height = _positiveInt(value['height']);
    final divisor = width.gcd(height);
    return PreviewPixelAspect._(width ~/ divisor, height ~/ divisor);
  }

  static int _positiveInt(Object? value) {
    if (value is! int || value <= 0 || value > 0x7fffffff) {
      throw const FormatException('Invalid pixel aspect ratio dimension.');
    }
    return value;
  }

  @override
  bool operator ==(Object other) =>
      other is PreviewPixelAspect && width == other.width && height == other.height;

  @override
  int get hashCode => Object.hash(width, height);
}

enum PreviewAspectStatus { unknown, trackOnly, decoderOnly, agreement, conflict }

/// Keep the extractor and decoder reports separate. Agreement is not proof
/// of the real sample shape, and absence is never interpreted as 1:1.
class PreviewAspectEvidence {
  const PreviewAspectEvidence._(this.track, this.decoder);
  const PreviewAspectEvidence.unknown() : this._(null, null);

  final PreviewPixelAspect? track;
  final PreviewPixelAspect? decoder;

  static PreviewAspectEvidence parse(Object? value) {
    if (value == null) return const PreviewAspectEvidence.unknown();
    if (value is! Map<Object?, Object?> ||
        !value.containsKey('track') || !value.containsKey('decoder')) {
      throw const FormatException('Invalid pixel aspect evidence.');
    }
    return PreviewAspectEvidence._(
      PreviewPixelAspect.parse(value['track']),
      PreviewPixelAspect.parse(value['decoder']),
    );
  }

  PreviewAspectStatus get status {
    if (track == null && decoder == null) return PreviewAspectStatus.unknown;
    if (track == null) return PreviewAspectStatus.decoderOnly;
    if (decoder == null) return PreviewAspectStatus.trackOnly;
    return track == decoder ? PreviewAspectStatus.agreement : PreviewAspectStatus.conflict;
  }

  PreviewPixelAspect? get agreedRatio => status == PreviewAspectStatus.agreement ? track : null;

  @override
  bool operator ==(Object other) =>
      other is PreviewAspectEvidence && track == other.track && decoder == other.decoder;

  @override
  int get hashCode => Object.hash(track, decoder);
}
