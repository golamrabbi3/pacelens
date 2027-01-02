import '../../core/math/speed_units.dart';
import '../entities/ar_depth_motion_sample.dart';

enum ArDepthSpeedState {
  waitingForMotion,
  lowConfidence,
  invalidTimestamp,
  tracking,
}

class ArDepthSpeedUpdate {
  const ArDepthSpeedUpdate({
    required this.state,
    required this.statusMessage,
    this.speedKph,
    this.confidence,
  });

  final ArDepthSpeedState state;
  final String statusMessage;
  final double? speedKph;
  final double? confidence;

  double? get speedMph {
    final speed = speedKph;
    return speed == null ? null : speed / 1.609344;
  }
}

class ArDepthSpeedEstimator {
  ArDepthSpeedEstimator({this.minimumConfidence = 0.35});

  final double minimumConfidence;

  ArDepthMotionSample? _previousSample;

  void reset() {
    _previousSample = null;
  }

  ArDepthSpeedUpdate observe(ArDepthMotionSample sample) {
    if (sample.timestamp.isNegative) return _invalidTimestamp();
    if (!_isEligible(sample)) return _unreliable();
    final previous = _previousSample;
    if (previous != null && sample.timestamp <= previous.timestamp) {
      return _invalidTimestamp();
    }
    _previousSample = sample;
    if (previous == null) return _waiting(sample);
    return _rate(previous, sample);
  }

  bool _isEligible(ArDepthMotionSample sample) =>
      sample.hasValidPosition && sample.hasValidConfidence &&
      minimumConfidence.isFinite && minimumConfidence >= 0 &&
      minimumConfidence <= 1 && sample.confidence >= minimumConfidence &&
      sample.trackingState == 'normal';

  ArDepthSpeedUpdate _unreliable() {
    reset();
    return const ArDepthSpeedUpdate(
      state: ArDepthSpeedState.lowConfidence,
      statusMessage: 'AR depth tracking or position is not reliable enough.',
    );
  }

  ArDepthSpeedUpdate _invalidTimestamp() {
    reset();
    return const ArDepthSpeedUpdate(
      state: ArDepthSpeedState.invalidTimestamp,
      statusMessage: 'AR depth timestamps are not valid.',
    );
  }

  ArDepthSpeedUpdate _waiting(ArDepthMotionSample sample) =>
      ArDepthSpeedUpdate(
        state: ArDepthSpeedState.waitingForMotion,
        statusMessage: 'Waiting for AR world-position motion...',
        confidence: sample.confidence,
      );

  ArDepthSpeedUpdate _rate(
    ArDepthMotionSample previous, ArDepthMotionSample sample,
  ) {
    final speed = SpeedUnits.distanceOverDurationKph(
      previous.distanceTo(sample), sample.timestamp - previous.timestamp,
    );
    if (speed == null) return _unreliable();
    return ArDepthSpeedUpdate(
      state: ArDepthSpeedState.tracking,
      statusMessage: 'Experimental AR depth speed estimate.',
      speedKph: speed,
      confidence: previous.confidence < sample.confidence
          ? previous.confidence : sample.confidence,
    );
  }
}
