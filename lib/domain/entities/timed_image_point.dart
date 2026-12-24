import 'dart:ui';

/// Geometry and observed time only; no fabricated index or tracker confidence.
abstract interface class TimedImagePoint {
  Duration get timestamp;
  Offset get imagePoint;
}
