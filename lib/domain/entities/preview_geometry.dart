import 'dart:math' as math;
import 'dart:ui';

import 'preview_pixel_aspect.dart';

/// Decoder metadata only; unknown is not the renderer's chosen fallback.
enum PreviewDecoderColorRange { unknown, limited, full }

/// Mapping to decoded native luma pixel indices, not sensor/source-file
/// calibration. The raster writer crops, decimates and rotates this grid.
/// An absent mapping is unknown, never inferred from container dimensions.
class PreviewGeometry {
  const PreviewGeometry._(
    this.kind,
    this.decodedSize,
    this.crop,
    this.sampleSize,
    this.rotationDegrees,
    this.aspectEvidence,
    this.decoderColorRange,
  );

  static const maxDecodedDimension = 4096;
  static const maxSampleDimension = 640;
  static const _rotations = [0, 90, 180, 270];
  final String kind;
  final Size decodedSize;
  final Rect crop;
  final Size sampleSize;
  final int rotationDegrees;
  final PreviewAspectEvidence aspectEvidence;
  final PreviewDecoderColorRange? decoderColorRange;

  Size get uprightSize => rotationDegrees == 90 || rotationDegrees == 270
      ? Size(sampleSize.height, sampleSize.width)
      : sampleSize;

  static PreviewGeometry? parse(Object? value, Size previewSize) {
    if (value == null) return null;
    if (value is! Map<Object?, Object?>) {
      throw const FormatException('Unknown preview geometry.');
    }
    final kind = value['kind'];
    if (kind != 'androidDecodedLumaV1' && kind != 'iosDecodedLumaV1') {
      throw const FormatException('Unknown preview geometry.');
    }
    final geometry = _fromMap(value, kind as String);
    geometry._validate(previewSize);
    return geometry;
  }

  static PreviewGeometry _fromMap(Map<Object?, Object?> value, String kind) =>
    PreviewGeometry._(
      kind,
      _size(value, 'decodedWidth', 'decodedHeight'),
      _crop(value),
      _size(value, 'sampleWidth', 'sampleHeight'),
      _integer(value, 'rotationDegrees'),
      PreviewAspectEvidence.parse(value['pixelAspect']),
      _decoderRange(value['decoderColorRange']),
    );

  static PreviewDecoderColorRange? _decoderRange(Object? value) => switch (value) {
    null => null,
    'unknown' => PreviewDecoderColorRange.unknown,
    'limited' => PreviewDecoderColorRange.limited,
    'full' => PreviewDecoderColorRange.full,
    _ => throw const FormatException('Invalid decoder color range.'),
  };

  static int _integer(Map<Object?, Object?> map, String key) {
    final value = map[key];
    if (value is! int || value < 0 || value > maxDecodedDimension) {
      throw FormatException('Invalid preview geometry: $key');
    }
    return value;
  }

  static Size _size(Map<Object?, Object?> map, String width, String height) =>
      Size(_integer(map, width).toDouble(), _integer(map, height).toDouble());

  static Rect _crop(Map<Object?, Object?> map) => Rect.fromLTWH(
    _integer(map, 'cropLeft').toDouble(),
    _integer(map, 'cropTop').toDouble(),
    _integer(map, 'cropWidth').toDouble(),
    _integer(map, 'cropHeight').toDouble(),
  );

  void _validate(Size previewSize) {
    if (decodedSize.isEmpty ||
        crop.isEmpty ||
        crop.right > decodedSize.width ||
        crop.bottom > decodedSize.height ||
        !_validSample ||
        !_rotations.contains(rotationDegrees) ||
        uprightSize != previewSize ||
        !_validPlatformGeometry) {
      throw const FormatException('Inconsistent preview geometry.');
    }
  }

  bool get _validPlatformGeometry =>
      kind != 'iosDecodedLumaV1' ||
      (crop == (Offset.zero & decodedSize) &&
        (decoderColorRange == null || decoderColorRange == PreviewDecoderColorRange.limited));

  bool get _validSample {
    final scale = math.min(
      1.0,
      maxSampleDimension / math.max(crop.width, crop.height),
    );
    final expected = Size(
      math.max(1, (crop.width * scale).round()).toDouble(),
      math.max(1, (crop.height * scale).round()).toDouble(),
    );
    return sampleSize == expected;
  }

  /// Luma sample actually selected for the preview pixel containing [point].
  /// This is discrete nearest-bin decimation, not subpixel object localization.
  Offset? sampledLumaPixel(Offset point) {
    if (!point.dx.isFinite ||
        !point.dy.isFinite ||
        !(Offset.zero & uprightSize).contains(point)) {
      return null;
    }
    final (x, y) = _unrotate(point.dx.floor(), point.dy.floor());
    return Offset(
      crop.left + (x * crop.width / sampleSize.width).floorToDouble(),
      crop.top + (y * crop.height / sampleSize.height).floorToDouble(),
    );
  }

  /// Reported aspect-corrected position in the unrotated decoded sample grid.
  /// Refuses absent or conflicting ratios; this is not metric scene geometry.
  Offset? reportedAspectSample(Offset point) {
    final aspect = aspectEvidence.agreedRatio;
    final sample = sampledLumaPixel(point);
    if (aspect == null || sample == null) return null;
    return Offset(sample.dx * aspect.widthOverHeight, sample.dy);
  }

  /// Upper bound on one neighbouring preview-bin step in the unrotated,
  /// aspect-corrected grid. This describes decimation, not localization error.
  Size? get reportedAspectSampleStep {
    final aspect = aspectEvidence.agreedRatio;
    if (aspect == null) return null;
    return Size(
      (crop.width / sampleSize.width).ceil() * aspect.widthOverHeight,
      (crop.height / sampleSize.height).ceilToDouble(),
    );
  }

  (int, int) _unrotate(int x, int y) => switch (rotationDegrees) {
    90 => (y, sampleSize.height.toInt() - 1 - x),
    180 => (sampleSize.width.toInt() - 1 - x, sampleSize.height.toInt() - 1 - y),
    270 => (sampleSize.width.toInt() - 1 - y, x),
    _ => (x, y),
  };

  @override
  bool operator ==(Object other) =>
      other is PreviewGeometry &&
      kind == other.kind &&
      decodedSize == other.decodedSize &&
      crop == other.crop &&
      sampleSize == other.sampleSize &&
      rotationDegrees == other.rotationDegrees &&
      aspectEvidence == other.aspectEvidence &&
      decoderColorRange == other.decoderColorRange;

  @override
  int get hashCode => Object.hash(kind, decodedSize, crop, sampleSize, rotationDegrees, aspectEvidence, decoderColorRange);
}
