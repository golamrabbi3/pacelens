import 'dart:math' as math;
import 'dart:typed_data';

/// Integer pixel-index statistics for one eight-connected changed region.
class ConnectedMotionRegion {
  int _minX = 0, _minY = 0, _maxX = 0, _maxY = 0;
  int _count = 0, _sumX = 0, _sumY = 0;

  int get minX => _minX;
  int get minY => _minY;
  int get maxX => _maxX;
  int get maxY => _maxY;
  int get count => _count;

  double get centreX => _sumX / count;
  double get centreY => _sumY / count;

  void _add(int x, int y) {
    if (_count == 0) {
      _minX = _maxX = x;
      _minY = _maxY = y;
    }
    _minX = math.min(_minX, x);
    _minY = math.min(_minY, y);
    _maxX = math.max(_maxX, x);
    _maxY = math.max(_maxY, y);
    _count++;
    _sumX += x;
    _sumY += y;
  }
}

/// Consumes an owned mask in row-major order; each changed pixel is queued
/// at most once. Callers bound raster sizes before constructing the mask.
class ConnectedMotionRegions {
  ConnectedMotionRegions(this.mask, this.width, this.height)
      : _queue = Int32List(mask.length);

  final Uint8List mask;
  final int width;
  final int height;
  final Int32List _queue;
  int _tail = 0;

  /// Null means the candidate cap was exceeded; no arbitrary subset returned.
  List<ConnectedMotionRegion>? scan({
    required int minimumPixels,
    required int maximumRegions,
  }) {
    if (!_valid || minimumPixels <= 0 || maximumRegions <= 0) return null;
    final regions = <ConnectedMotionRegion>[];
    for (var i = 0; i < mask.length; i++) {
      if (mask[i] == 0) continue;
      final region = _component(i);
      if (region.count < minimumPixels) continue;
      if (regions.length == maximumRegions) return null;
      regions.add(region);
    }
    return regions;
  }

  bool get _valid => width > 0 && height > 0 &&
      mask.length % width == 0 && mask.length ~/ width == height;

  ConnectedMotionRegion _component(int start) {
    _tail = 0;
    _enqueue(start);
    final region = ConnectedMotionRegion();
    for (var head = 0; head < _tail; head++) {
      final point = _queue[head];
      final x = point % width;
      final y = point ~/ width;
      region._add(x, y);
      _neighbors(x, y);
    }
    return region;
  }

  void _neighbors(int x, int y) {
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        final nx = x + dx;
        final ny = y + dy;
        if (nx < 0 || ny < 0 || nx >= width || ny >= height) continue;
        _enqueue(ny * width + nx);
      }
    }
  }

  void _enqueue(int index) {
    if (mask[index] == 0) return;
    mask[index] = 0;
    _queue[_tail++] = index;
  }
}
