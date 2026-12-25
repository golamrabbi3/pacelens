import AVFoundation
import CoreMedia
import CoreVideo
import Foundation

/// Delivered output evidence only; not sensor, encoder or saved-file timing.
/// Drops are notification counts; discontinuities may hide additional loss.
struct IOSSampleCadenceEvidence {
  fileprivate(set) var delivered = 0
  fileprivate(set) var accepted = 0
  fileprivate(set) var rejected = 0
  fileprivate(set) var dropNotifications = 0
  fileprivate(set) var invalidIntervals = 0
  fileprivate(set) var adjacentIntervals = 0
  fileprivate(set) var minimumInterval: CMTime?
  fileprivate(set) var maximumInterval: CMTime?
  fileprivate(set) var firstPTS: CMTime?
  fileprivate(set) var lastPTS: CMTime?

  /// Observed span, not proof of uniform cadence or absence of silent loss.
  var continuousElapsed: CMTime? {
    guard delivered > 1, accepted == delivered, dropNotifications == 0,
      invalidIntervals == 0, adjacentIntervals == delivered - 1,
      let first = firstPTS, let last = lastPTS else { return nil }
    return IOSSampleTime.positiveDifference(last, first)
  }
}

enum IOSSampleTime {
  static func isExact(_ time: CMTime) -> Bool {
    return time.isNumeric && time.epoch == 0 && time.value >= 0 &&
      time.timescale > 0 && !time.flags.contains(.hasBeenRounded)
  }

  static func positiveDifference(_ later: CMTime, _ earlier: CMTime) -> CMTime? {
    guard isExact(later), isExact(earlier), CMTimeCompare(later, earlier) > 0 else { return nil }
    let interval = CMTimeSubtract(later, earlier)
    return isExact(interval) && interval.value > 0 ? interval : nil
  }
}

/// Single serial sample-queue owner, O(1) state; never retains sample buffers.
struct IOSSampleCadenceAccumulator {
  private(set) var evidence = IOSSampleCadenceEvidence()
  private var previous: CMTime?

  mutating func recordDelivery(pts: CMTime, matchesFormat: Bool) {
    evidence.delivered += 1
    guard matchesFormat, IOSSampleTime.isExact(pts) else {
      evidence.rejected += 1
      previous = nil
      return
    }
    evidence.accepted += 1
    if evidence.firstPTS == nil { evidence.firstPTS = pts }
    evidence.lastPTS = pts
    if let prior = previous { recordInterval(pts, prior) }
    previous = pts
  }

  mutating func recordDropNotification() {
    evidence.dropNotifications += 1
    previous = nil
  }

  private mutating func recordInterval(_ later: CMTime, _ earlier: CMTime) {
    guard let interval = IOSSampleTime.positiveDifference(later, earlier) else {
      evidence.invalidIntervals += 1
      return
    }
    evidence.adjacentIntervals += 1
    if evidence.minimumInterval.map({ CMTimeCompare(interval, $0) < 0 }) ?? true {
      evidence.minimumInterval = interval
    }
    if evidence.maximumInterval.map({ CMTimeCompare(interval, $0) > 0 }) ?? true {
      evidence.maximumInterval = interval
    }
  }
}

/// Retain for one prepared session. Read evidence only on the callback queue
/// or after the session owner has stopped capture and drained that queue.
final class IOSCaptureSampleObserver: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
  private let dimensions: CMVideoDimensions
  private let pixelFormat: OSType
  private var cadence = IOSSampleCadenceAccumulator()

  init(dimensions: CMVideoDimensions, pixelFormat: OSType) {
    self.dimensions = dimensions
    self.pixelFormat = pixelFormat
    super.init()
  }

  var evidence: IOSSampleCadenceEvidence { cadence.evidence }

  func captureOutput(
    _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
  ) {
    let matches = IOSCaptureReadback.matchesSample(sampleBuffer, dimensions: dimensions, pixelFormat: pixelFormat)
    cadence.recordDelivery(pts: CMSampleBufferGetPresentationTimeStamp(sampleBuffer), matchesFormat: matches)
  }

  func captureOutput(
    _ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
  ) {
    cadence.recordDropNotification()
  }
}
