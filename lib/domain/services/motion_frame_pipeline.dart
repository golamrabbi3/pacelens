import '../entities/frame_timing.dart';
import 'open_cv_motion_tracker.dart';

typedef MotionDetection = MotionSample? Function(
  MotionFrame previous,
  MotionFrame current,
);

/// Holds one frame only. A missing, malformed or discontinuous frame
/// breaks the track instead of joining observations across that gap.
class MotionFramePipeline {
  MotionFramePipeline({
    required MotionDetection detect,
    this.maximumFrameGap = const Duration(milliseconds: 100),
  }) : _detect = detect;

  final MotionDetection _detect;
  final Duration maximumFrameGap;
  MotionFrame? _previous;
  FrameTiming? _previousTiming;

  MotionSample? observe(MotionFrame? frame, FrameTiming timing) {
    if (frame == null || !_isValid(frame) || timing.timestamp.isNegative) {
      reset();
      return null;
    }
    final previous = _previous;
    final previousTiming = _previousTiming;
    _previous = frame;
    _previousTiming = timing;
    if (previous == null || previousTiming == null ||
        !previous.matches(frame) ||
        !timing.isContinuousAfter(previousTiming, maximumFrameGap)) return null;
    return _detect(previous, frame);
  }

  bool _isValid(MotionFrame frame) =>
      frame.width > 0 && frame.height > 0 && frame.step > 0 &&
      frame.gridWidth > 0 && frame.gridHeight > 0 &&
      frame.values.length == frame.gridWidth * frame.gridHeight;

  void reset() {
    _previous = null;
    _previousTiming = null;
  }
}
