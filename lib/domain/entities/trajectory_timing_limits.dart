/// Conservative maximum gap shared by tracking assistance and retained fits.
/// This is a review policy, not proof of object identity or sensor cadence.
abstract final class TrajectoryTimingLimits {
  static const maximumAdjacentGap = Duration(milliseconds: 100);
}
