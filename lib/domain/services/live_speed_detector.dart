import 'dart:math' as math;

import '../entities/frame_timing.dart';
import '../entities/live_guide_measurement.dart';

export '../entities/live_guide_measurement.dart';

enum LiveSpeedDetectionState {
  waitingForStart,
  tracking,
  tooMuchMotion,
  invalidDistance,
  invalidMotion,
  complete,
}

class LiveSpeedDetectionUpdate {
  const LiveSpeedDetectionUpdate({
    required this.state,
    required this.elapsed,
    required this.statusMessage,
    this.speedKph,
    this.direction,
    this.measurement,
  });

  LiveSpeedDetectionUpdate.completed(LiveGuideMeasurement result)
    : state = LiveSpeedDetectionState.complete,
      elapsed = result.elapsed,
      statusMessage = 'Experimental speed estimated from guide crossings.',
      speedKph = result.speedKph,
      direction = result.direction,
      measurement = result;

  final LiveSpeedDetectionState state;
  final Duration elapsed;
  final String statusMessage;
  final double? speedKph;
  final LiveSpeedDirection? direction;
  final LiveGuideMeasurement? measurement;

  bool get shouldStop => state == LiveSpeedDetectionState.complete;

  double? get speedMph {
    final speed = speedKph;
    return speed == null ? null : speed / 1.609344;
  }
}

class LiveSpeedDetector {
  LiveSpeedDetector({
    this.leftGuide = 0.27,
    this.rightGuide = 0.73,
    this.maxMotionCoverage = 0.70,
    this.maximumFrameGap = const Duration(milliseconds: 100),
  }) : assert(leftGuide > 0 && leftGuide < rightGuide && rightGuide < 1);

  final double leftGuide;
  final double rightGuide;
  final double maxMotionCoverage;
  final Duration maximumFrameGap;

  _Position? _previous;
  LiveSpeedDirection? _direction;
  Duration? _startedAt;
  double? _distanceMetres;
  _CrossingEvidence? _evidence;

  void reset() {
    _previous = null;
    _direction = null;
    _startedAt = null;
    _distanceMetres = null;
    _evidence = null;
  }

  LiveSpeedDetectionUpdate observeNoMotion(Duration timestamp) {
    // A missed detection breaks continuity. Never bridge unrelated motion.
    reset();
    return _waiting();
  }

  LiveSpeedDetectionUpdate observeMotion({
    required double normalizedX,
    double? normalizedLeftX,
    double? normalizedRightX,
    required double coverage,
    required Duration timestamp,
    required double distanceMetres,
    FrameTimestampSource timingSource = FrameTimestampSource.unknown,
  }) {
    final current = _Position(normalizedX, timestamp, coverage, timingSource);
    final invalid = _validate(current, distanceMetres);
    if (invalid != null) return invalid;
    final previous = _previous;
    _previous = current;
    if (previous == null) return _waiting();
    if (_direction == null) {
      return _startCrossing(previous, current, distanceMetres);
    }
    return _continueCrossing(previous, current, distanceMetres);
  }

  LiveSpeedDetectionUpdate? _validate(
    _Position current,
    double distance,
  ) {
    if (!distance.isFinite || distance <= 0) return _invalidDistance();
    final coverage = current.coverage;
    if (!coverage.isFinite || coverage < 0 || coverage > maxMotionCoverage) {
      return _rejected(LiveSpeedDetectionState.tooMuchMotion,
          'Too much or invalid scene movement. Hold the phone steady.');
    }
    if (!_isValidPosition(current)) return _invalidMotion();
    if (_distanceMetres != null && _distanceMetres != distance) {
      return _invalidDistance();
    }
    return null;
  }

  bool _isValidPosition(_Position current) {
    if (!current.x.isFinite || current.x < 0 || current.x > 1 ||
        current.time.isNegative) return false;
    final previous = _previous;
    if (previous == null) return true;
    final gap = current.time - previous.time;
    return current.source == previous.source &&
        gap > Duration.zero && gap <= maximumFrameGap;
  }

  LiveSpeedDetectionUpdate _startCrossing(
    _Position previous, _Position current, double distance,
  ) {
    final direction = _crossingDirection(previous, current);
    if (direction == null) return _waiting();
    final start = _startGuide(direction);
    final end = _endGuide(direction);
    if (_crosses(previous.x, current.x, end, direction)) {
      return _invalidMotion();
    }
    _direction = direction;
    _startedAt = _interpolate(previous, current, start);
    _distanceMetres = distance;
    _evidence = _CrossingEvidence(previous, current);
    return _tracking(current.time);
  }

  LiveSpeedDetectionUpdate _continueCrossing(
    _Position previous, _Position current, double distance,
  ) {
    final direction = _direction!;
    if (!_movesForward(previous.x, current.x, direction)) {
      return _invalidMotion();
    }
    _evidence!.append(previous, current);
    final end = _endGuide(direction);
    if (!_crosses(previous.x, current.x, end, direction)) {
      return _tracking(current.time);
    }
    final elapsed = _interpolate(previous, current, end) - _startedAt!;
    if (elapsed <= Duration.zero) return _invalidMotion();
    return _complete(elapsed, distance, direction, current.time - previous.time);
  }

  LiveSpeedDirection? _crossingDirection(_Position a, _Position b) {
    if (_crosses(a.x, b.x, leftGuide, LiveSpeedDirection.leftToRight)) {
      return LiveSpeedDirection.leftToRight;
    }
    if (_crosses(a.x, b.x, rightGuide, LiveSpeedDirection.rightToLeft)) {
      return LiveSpeedDirection.rightToLeft;
    }
    return null;
  }

  bool _movesForward(double a, double b, LiveSpeedDirection direction) =>
      direction == LiveSpeedDirection.leftToRight ? b >= a : b <= a;

  bool _crosses(double a, double b, double guide,
      LiveSpeedDirection direction) =>
      direction == LiveSpeedDirection.leftToRight
          ? a < guide && b >= guide
          : a > guide && b <= guide;

  double _startGuide(LiveSpeedDirection direction) =>
      direction == LiveSpeedDirection.leftToRight ? leftGuide : rightGuide;

  double _endGuide(LiveSpeedDirection direction) =>
      direction == LiveSpeedDirection.leftToRight ? rightGuide : leftGuide;

  Duration _interpolate(_Position a, _Position b, double guide) {
    final fraction = (guide - a.x) / (b.x - a.x);
    final interval = (b.time - a.time).inMicroseconds;
    return a.time + Duration(microseconds: (interval * fraction).round());
  }

  LiveSpeedDetectionUpdate _complete(Duration elapsed, double distance,
      LiveSpeedDirection direction, Duration exitBracket) {
    final seconds = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    final speed = distance / seconds * 3.6;
    if (!speed.isFinite || speed <= 0) return _invalidMotion();
    final measurement = _evidence!.snapshot(distance, elapsed, speed, direction, exitBracket);
    reset();
    return LiveSpeedDetectionUpdate.completed(measurement);
  }

  LiveSpeedDetectionUpdate _tracking(Duration timestamp) =>
      LiveSpeedDetectionUpdate(
        state: LiveSpeedDetectionState.tracking,
        elapsed: timestamp - _startedAt!,
        statusMessage: 'Tracking motion between guide lines...',
        direction: _direction,
      );

  LiveSpeedDetectionUpdate _waiting() => const LiveSpeedDetectionUpdate(
    state: LiveSpeedDetectionState.waitingForStart,
    elapsed: Duration.zero,
    statusMessage: 'Waiting for a moving object to cross a guide line...',
  );

  LiveSpeedDetectionUpdate _invalidDistance() => _rejected(
    LiveSpeedDetectionState.invalidDistance,
    'Enter and keep a valid measured guide-line distance.',
  );

  LiveSpeedDetectionUpdate _invalidMotion() => _rejected(
    LiveSpeedDetectionState.invalidMotion,
    'Tracking interrupted or too few frames. Try again.',
  );

  LiveSpeedDetectionUpdate _rejected(
    LiveSpeedDetectionState state, String message,
  ) {
    reset();
    return LiveSpeedDetectionUpdate(
      state: state, elapsed: Duration.zero, statusMessage: message,
    );
  }
}

class _Position {
  const _Position(this.x, this.time, this.coverage, this.source);
  final double x;
  final Duration time;
  final double coverage;
  final FrameTimestampSource source;
}

class _CrossingEvidence {
  _CrossingEvidence(_Position previous, _Position current)
    : entryBracket = current.time - previous.time,
      maximumGap = current.time - previous.time,
      peakCoverage = math.max(previous.coverage, current.coverage),
      source = current.source;

  final Duration entryBracket;
  final FrameTimestampSource source;
  int count = 2;
  Duration maximumGap;
  double peakCoverage;

  void append(_Position previous, _Position current) {
    count++;
    final gap = current.time - previous.time;
    if (gap > maximumGap) maximumGap = gap;
    peakCoverage = math.max(peakCoverage, current.coverage);
  }

  LiveGuideMeasurement snapshot(double distance, Duration elapsed, double speed,
      LiveSpeedDirection direction, Duration exitBracket) => LiveGuideMeasurement(
    distanceMetres: distance,
    elapsed: elapsed,
    speedKph: speed,
    direction: direction,
    timingSource: source,
    observationCount: count,
    maximumObservationGap: maximumGap,
    entryBracket: entryBracket,
    exitBracket: exitBracket,
    peakCoverage: peakCoverage,
  );
}
