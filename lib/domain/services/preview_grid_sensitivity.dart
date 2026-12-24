import 'dart:math' as math;
import 'dart:ui';

import '../../core/errors/analysis_error.dart';
import '../../core/math/calibration_math.dart';
import '../entities/linear_calibration.dart';
import '../entities/preview_geometry.dart';
import 'preview_trajectory_preparation.dart';

class PreviewSensitivityRange {
  const PreviewSensitivityRange(this.minimum, this.maximum);

  final double minimum;
  final double maximum;
}

/// Exact one-bin edit scenario, not an uncertainty interval or speed estimate.
/// No annotations, filter membership, timestamps or physical distance change.
class PreviewGridSensitivity {
  const PreviewGridSensitivity._({
    required this.scaleFactors,
    required this.calibrationEdits,
    required this.invalidCalibrationEdits,
    required this.signedEndpointMetres,
  });

  final PreviewSensitivityRange scaleFactors;
  final int calibrationEdits;
  final int invalidCalibrationEdits;
  final PreviewSensitivityRange? signedEndpointMetres;

  static PreviewGridSensitivity inspect(
    PreparedPreviewTrajectory data, {required bool keepsBoundaries},
  ) {
    final geometry = data.plan.calibration.frameIdentity.geometry!;
    final preview = data.plan.calibration.calibration;
    final endpoints = keepsBoundaries ? _boundaries(data, geometry) : null;
    final summary = _SensitivitySummary(data.calibration, endpoints);
    for (final a in _neighbours(geometry, preview.pointA)) {
      for (final b in _neighbours(geometry, preview.pointB)) {
        summary.add(_editCalibration(data, geometry, a, b));
      }
    }
    return summary.finish();
  }

  static Iterable<Offset> _neighbours(PreviewGeometry geometry, Offset point) sync* {
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        final mapped = geometry.reportedAspectSample(point + Offset(dx.toDouble(), dy.toDouble()));
        if (mapped != null) yield mapped;
      }
    }
  }

  static _EndpointEdits _boundaries(PreparedPreviewTrajectory data, PreviewGeometry geometry) {
    final track = data.plan.track;
    final start = track.forFrame(track.window.start!)!;
    final end = track.forFrame(track.window.end!)!;
    return _EndpointEdits(
      _neighbours(geometry, start.imagePoint).toList(),
      _neighbours(geometry, end.imagePoint).toList(),
    );
  }

  static LinearCalibration? _editCalibration(
    PreparedPreviewTrajectory data, PreviewGeometry geometry, Offset a, Offset b,
  ) {
    final aspect = geometry.aspectEvidence.agreedRatio!.widthOverHeight;
    try {
      return CalibrationMath.createLinear(
        pointA: a, pointB: b,
        knownDistanceMetres: data.calibration.knownDistanceMetres,
        frameSize: Size(geometry.decodedSize.width * aspect, geometry.decodedSize.height),
      );
    } on InvalidCalibration {
      return null;
    }
  }
}

class _EndpointEdits {
  const _EndpointEdits(this.start, this.end);

  final List<Offset> start;
  final List<Offset> end;

  PreviewSensitivityRange projectedRange(LinearCalibration calibration) {
    final a = _project(start, calibration);
    final b = _project(end, calibration);
    return PreviewSensitivityRange(b.minimum - a.maximum, b.maximum - a.minimum);
  }

  PreviewSensitivityRange _project(List<Offset> edits, LinearCalibration calibration) {
    final range = _RangeAccumulator();
    for (final point in edits) {
      range.add(CalibrationMath.pixelsToMetres(
        CalibrationMath.projectPixels(point, calibration), calibration,
      ));
    }
    return range.finish();
  }
}

class _SensitivitySummary {
  _SensitivitySummary(this.original, this.endpoints);

  final LinearCalibration original;
  final _EndpointEdits? endpoints;
  final _scale = _RangeAccumulator();
  final _displacement = _RangeAccumulator();
  int _edits = 0;
  int _invalid = 0;

  void add(LinearCalibration? calibration) {
    _edits++;
    if (calibration == null) {
      _invalid++;
      return;
    }
    _scale.add(calibration.metresPerPixel / original.metresPerPixel);
    final range = endpoints?.projectedRange(calibration);
    if (range == null) return;
    _displacement.add(range.minimum);
    _displacement.add(range.maximum);
  }

  PreviewGridSensitivity finish() => PreviewGridSensitivity._(
    scaleFactors: _scale.finish(),
    calibrationEdits: _edits,
    invalidCalibrationEdits: _invalid,
    signedEndpointMetres: endpoints == null ? null : _displacement.finish(),
  );
}

class _RangeAccumulator {
  double _minimum = double.infinity;
  double _maximum = double.negativeInfinity;

  void add(double value) {
    if (!value.isFinite) throw const InvalidCalibration();
    _minimum = math.min(_minimum, value);
    _maximum = math.max(_maximum, value);
  }

  PreviewSensitivityRange finish() {
    if (!_minimum.isFinite || !_maximum.isFinite) throw const InvalidCalibration();
    return PreviewSensitivityRange(_minimum, _maximum);
  }
}
