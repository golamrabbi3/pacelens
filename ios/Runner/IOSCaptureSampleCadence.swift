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

  static func isReadySingleSample(_ sample: CMSampleBuffer) -> Bool {
    return CMSampleBufferIsValid(sample) && CMSampleBufferDataIsReady(sample) &&
      CMSampleBufferGetNumSamples(sample) == 1
  }

  static func agrees(_ source: CMTime, _ output: CMTime) -> Bool {
    return isExact(source) && isExact(output) && CMTimeCompare(source, output) == 0
  }

  /// Preserve the original rational PTS; never substitute a shifted output.
  static func agreedPresentation(_ sample: CMSampleBuffer) -> CMTime? {
    guard isReadySingleSample(sample) else { return nil }
    let source = CMSampleBufferGetPresentationTimeStamp(sample)
    let output = CMSampleBufferGetOutputPresentationTimeStamp(sample)
    return agrees(source, output) ? source : nil
  }

  static func positiveDifference(_ later: CMTime, _ earlier: CMTime) -> CMTime? {
    guard isExact(later), isExact(earlier), CMTimeCompare(later, earlier) > 0 else { return nil }
    let interval = CMTimeSubtract(later, earlier)
    return isExact(interval) && interval.value > 0 ? interval : nil
  }
}

/// Native video sample format/image agreement shared by capture and mapped decode.
enum IOSSampleImage {
  static func matching(_ format: CMFormatDescription?, _ image: CVPixelBuffer?) -> CVPixelBuffer? {
    guard let format, let image, CMFormatDescriptionGetMediaType(format) == kCMMediaType_Video,
      CMVideoFormatDescriptionMatchesImageBuffer(format, imageBuffer: image) else { return nil }
    return image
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
