import 'dart:typed_data';
import 'dart:ui';

import 'package:crypto/crypto.dart';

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
  );

  static const maxDimension = 640;
  static const maxEncodedBytes = 2 * 1024 * 1024;

  final Duration timestamp;
  final int width;
  final int height;
  final Uint8List pngBytes;
  final PreviewGeometry? geometry;

  late final PreviewFrameIdentity identity = PreviewFrameIdentity(
    timestamp: timestamp,
    width: width,
    height: height,
    pngSha256: sha256.convert(pngBytes).toString(),
    geometry: geometry,
  );

  factory SelectedVideoFrame.fromMap(Map<Object?, Object?> map) {
    final timestamp = map['actualTimestampUs'];
    final (width, height) = _dimensions(map);
    if (timestamp is! int || timestamp < 0) {
      throw const FormatException('Invalid native frame timestamp.');
    }
    final geometry = PreviewGeometry.parse(
      map['geometry'],
      Size(width.toDouble(), height.toDouble()),
    );
    return SelectedVideoFrame._(
      Duration(microseconds: timestamp),
      width,
      height,
      _validatedBytes(map['pngBytes'], width, height),
      geometry,
    );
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
        header.getUint32(20) == height;
  }
}
