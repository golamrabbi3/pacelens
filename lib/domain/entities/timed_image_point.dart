import 'dart:ui';

import 'native_presentation_time.dart';

/// Geometry and observed time only; no fabricated index or tracker confidence.
abstract interface class TimedImagePoint {
  Duration get timestamp;
  Offset get imagePoint;
}

/// A preview point may have a rational native presentation value. Missing
/// evidence is explicit; native-time regression must not substitute UI keys.
abstract interface class NativeTimedImagePoint implements TimedImagePoint {
  NativePresentationTime? get nativeTime;
}
