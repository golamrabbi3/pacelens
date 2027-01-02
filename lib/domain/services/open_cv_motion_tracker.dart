import 'live_motion_tracker.dart';

export 'live_motion_tracker.dart';

/// Compatibility name for the historical two-frame detector. Its implementation
/// now uses a bounded Dart mask, with no per-frame native matrix allocation.
typedef OpenCvMotionTracker = LiveMotionTracker;
