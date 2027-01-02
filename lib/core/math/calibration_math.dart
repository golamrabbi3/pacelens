import 'dart:ui';

import '../../core/errors/analysis_error.dart';
import '../../domain/entities/linear_calibration.dart';

class CalibrationMath {
  const CalibrationMath._();

  static LinearCalibration createLinear({
    required Offset pointA,
    required Offset pointB,
    required double knownDistanceMetres,
    required Size frameSize,
  }) {
    _validateInput(pointA, pointB, knownDistanceMetres, frameSize);
    try {
      return LinearCalibration.fromPoints(
        pointA: pointA,
        pointB: pointB,
        knownDistanceMetres: knownDistanceMetres,
        frameSize: frameSize,
      );
    } on FormatException {
      throw const InvalidCalibration();
    }
  }

  static void _validateInput(Offset a, Offset b, double distance, Size size) {
    if (!_validFrameSize(size) || !_insideFrame(a, size) || !_insideFrame(b, size)) {
      throw const InvalidCalibration();
    }
    final pixels = (b - a).distance;
    final scale = distance / pixels;
    if (pixels < 40 || !scale.isFinite || scale <= 0 || scale > 1) {
      throw const InvalidCalibration();
    }
  }

  // Arithmetic consistency tolerance, not a physical measurement tolerance.
  static const _relativeTolerance = 1e-6;

  static bool isValidLinear(LinearCalibration calibration) {
    if (!_validScalars(calibration)) return false;
    final delta = calibration.pointB - calibration.pointA;
    final length = delta.distance;
    if (!length.isFinite || length <= 0) return false;
    final scale = calibration.knownDistanceMetres / length;
    return scale.isFinite && scale > 0 &&
        (calibration.metresPerPixel / scale - 1).abs() <= _relativeTolerance &&
        (calibration.directionX - delta.dx / length).abs() <= _relativeTolerance &&
        (calibration.directionY - delta.dy / length).abs() <= _relativeTolerance;
  }

  static bool _validScalars(LinearCalibration calibration) =>
      calibration.pointA.isFinite && calibration.pointB.isFinite &&
      calibration.metresPerPixel.isFinite &&
      calibration.metresPerPixel > 0 &&
      calibration.knownDistanceMetres.isFinite &&
      calibration.knownDistanceMetres > 0 &&
      calibration.directionX.isFinite &&
      calibration.directionY.isFinite &&
      calibration.confidence.isFinite &&
      calibration.confidence >= 0 && calibration.confidence <= 1;

  static double projectPixels(Offset point, LinearCalibration calibration) {
    final relative = point - calibration.pointA;
    return relative.dx * calibration.directionX +
        relative.dy * calibration.directionY;
  }

  static double projectedDisplacementPixels(
    Offset from,
    Offset to,
    LinearCalibration calibration,
  ) {
    return projectPixels(to, calibration) - projectPixels(from, calibration);
  }

  static double pixelsToMetres(double pixels, LinearCalibration calibration) {
    return pixels * calibration.metresPerPixel;
  }

  static double secondsBetween(Duration a, Duration b) {
    return (b.inMicroseconds - a.inMicroseconds) /
        Duration.microsecondsPerSecond;
  }

  static bool _validFrameSize(Size size) =>
      size.width.isFinite && size.height.isFinite &&
      size.width > 0 && size.height > 0;

  static bool _insideFrame(Offset point, Size frameSize) {
    return point.dx >= 0 &&
        point.dy >= 0 &&
        point.dx <= frameSize.width &&
        point.dy <= frameSize.height &&
        point.dx.isFinite &&
        point.dy.isFinite;
  }
}
