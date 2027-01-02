import 'dart:typed_data';
import 'dart:ui';

import 'package:crypto/crypto.dart';

import 'native_presentation_time.dart';
import 'preview_frame_identity.dart';
import 'preview_geometry.dart';

/// One upright, bounded preview image at its native presentation timestamp.
/// This is not a full-resolution tracking frame or a verified frame index.
class SelectedVideoFrame {
  SelectedVideoFrame._(
    this.timestamp,
    this.width,
    this.height,
    this.pngBytes,
    this.geometry,
    this.nativeTime,
  );

  static const maxDimension = 640;
  static const maxEncodedBytes = 2 * 1024 * 1024;

  final Duration timestamp;
  final int width;
  final int height;
  final Uint8List pngBytes;
  final PreviewGeometry? geometry;
  final NativePresentationTime? nativeTime;

  late final PreviewFrameIdentity identity = PreviewFrameIdentity(
    timestamp: timestamp,
    width: width,
    height: height,
    pngSha256: sha256.convert(pngBytes).toString(),
    geometry: geometry,
    nativeTime: nativeTime,
  );

  factory SelectedVideoFrame.fromMap(Map<Object?, Object?> map) {
    final (width, height) = _dimensions(map);
    final rounded = _timestamp(map['actualTimestampUs']);
    return SelectedVideoFrame._(
      rounded,
      width,
      height,
      _validatedBytes(map['pngBytes'], width, height),
      PreviewGeometry.parse(map['geometry'], Size(width.toDouble(), height.toDouble())),
      NativePresentationTime.parse(map['nativeTime'], rounded),
    );
  }

  static Duration _timestamp(Object? value) {
    if (value is! int || value < 0) {
      throw const FormatException('Invalid native frame timestamp.');
    }
    return Duration(microseconds: value);
  }

  static Uint8List _validatedBytes(Object? bytes, int width, int height) {
    if (bytes is! Uint8List || !_validPng(bytes, width, height)) {
      throw const FormatException('Invalid native frame preview.');
    }
    return Uint8List.fromList(bytes).asUnmodifiableView();
  }

  static (int, int) _dimensions(Map<Object?, Object?> map) {
    final width = map['width'];
    final height = map['height'];
    if (width is! int ||
        height is! int ||
        !_validDimension(width) ||
        !_validDimension(height)) {
      throw const FormatException('Invalid native frame dimensions.');
    }
    return (width, height);
  }

  static bool _validDimension(int value) => value > 0 && value <= maxDimension;

  static bool _validPng(Uint8List bytes, int width, int height) {
    if (bytes.length < 33 || bytes.length > maxEncodedBytes) return false;
    final header = ByteData.sublistView(bytes);
    return header.getUint32(0) == 0x89504e47 &&
        header.getUint32(4) == 0x0d0a1a0a &&
        header.getUint32(8) == 13 &&
        header.getUint32(12) == 0x49484452 &&
        header.getUint32(16) == width &&
        header.getUint32(20) == height &&
        _hasStillImageStructure(header);
  }

  // Bound the encoded container before it becomes a frame identity. Pixel
  // decoding remains a separate check; this does not validate CRC or zlib.
  static bool _hasStillImageStructure(ByteData data) {
    var offset = 33;
    var hasData = false;
    int? lastDataEnd;
    while (offset <= data.lengthInBytes - 12) {
      final length = data.getUint32(offset);
      final type = data.getUint32(offset + 4);
      if (length > data.lengthInBytes - offset - 12 || _unsupportedChunk(type)) {
        return false;
      }
      offset += length + 12;
      if (type == 0x49454e44) {
        return hasData && length == 0 && offset == data.lengthInBytes;
      }
      if (type == 0x49444154) {
        if (lastDataEnd != null && lastDataEnd != offset - length - 12) return false;
        lastDataEnd = offset;
        hasData = hasData || length > 0;
      }
    }
    return false;
  }

  // A second header or APNG control/data chunk cannot identify one still.
  static bool _unsupportedChunk(int type) =>
      type == 0x49484452 || // IHDR
      type == 0x6163544c || // acTL
      type == 0x6663544c || // fcTL
      type == 0x66644154; // fdAT
}
