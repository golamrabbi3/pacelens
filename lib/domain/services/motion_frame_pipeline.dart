import '../entities/frame_timing.dart';
import 'live_motion_tracker.dart';

typedef MotionDetection = MotionSample? Function(
  MotionFrame previous,
  MotionFrame current,
);

typedef MotionDiagnosis = MotionFrameResult Function(
  MotionFrame previous,
  MotionFrame current,
);

/// Holds one frame only. A missing, malformed or discontinuous frame
/// breaks the track instead of joining observations across that gap.
class MotionFramePipeline {
  MotionFramePipeline({
    required MotionDetection detect,
    this.maximumFrameGap = const Duration(milliseconds: 100),
  }) : _diagnose = ((previous, current) {
    final sample = detect(previous, current);
    return sample == null ? const MotionFrameResult.noMotion()
        : MotionFrameResult.detected(sample);
  });

  MotionFramePipeline.diagnostic({
    required MotionDiagnosis diagnose,
    this.maximumFrameGap = const Duration(milliseconds: 100),
  }) : _diagnose = diagnose;

  final MotionDiagnosis _diagnose;
  final Duration maximumFrameGap;
  MotionFrame? _previous;
  FrameTiming? _previousTiming;

  MotionSample? observe(MotionFrame? frame, FrameTiming timing) =>
      observeDetailed(frame, timing).sample;

  MotionFrameResult observeDetailed(MotionFrame? frame, FrameTiming timing) {
    if (frame == null || !frame.isValid || timing.timestamp.isNegative || timing.index < 0) {
      reset();
      return const MotionFrameResult.invalidFrame();
    }
    final previous = _previous;
    final previousTiming = _previousTiming;
    _previous = frame;
    _previousTiming = timing;
    if (previous == null || previousTiming == null) return const MotionFrameResult.awaitingPair();
    if (!previous.matches(frame) ||
        !timing.isContinuousAfter(previousTiming, maximumFrameGap)) return const MotionFrameResult.discontinuous();
    return _diagnose(previous, frame);
  }

  void reset() {
    _previous = null;
    _previousTiming = null;
  }
}
