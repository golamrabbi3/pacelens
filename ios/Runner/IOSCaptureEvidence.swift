import CoreMedia
import Foundation

enum IOSCaptureEvidenceError: Error, Equatable {
  case inconsistentDelivery, inconsistentFile
}

/// Compact, versioned evidence for an exclusively owned, reconciled clip.
/// Source PTS are AVFoundation delivered sample times, not sensor timestamps.
/// Encoded PTS are compressed-file observations, not decoded frame indices.
struct IOSCaptureEvidence {
  private let delivered: IOSSampleCadenceEvidence
  private let admission: IOSWriterAdmission
  private let file: IOSCaptureFileEvidence
  private let bytes: Int64

  init(_ clip: IOSOwnedStagedCapture) throws {
    delivered = clip.capture.deliveredCadence
    admission = clip.capture.video.writerAdmission
    file = clip.fileEvidence
    bytes = clip.fileBytes
    try validateDelivery()
    try validateFile()
  }

  private func validateDelivery() throws {
    guard (2...IOSWriterAdmission.maximumSamples).contains(admission.count),
      delivered.delivered == admission.count, delivered.accepted == admission.count,
      delivered.rejected == 0, delivered.invalidIntervals == 0,
      delivered.dropNotifications >= 0, delivered.adjacentIntervals >= 0,
      delivered.adjacentIntervals < admission.count,
      admission.count - 1 - delivered.adjacentIntervals <= delivered.dropNotifications,
      sameTime(delivered.firstPTS, admission.firstPTS),
      sameTime(delivered.lastPTS, admission.lastPTS) else {
      throw IOSCaptureEvidenceError.inconsistentDelivery
    }
    try validateIntervals()
  }

  private func validateIntervals() throws {
    if delivered.adjacentIntervals == 0 {
      guard delivered.minimumInterval == nil, delivered.maximumInterval == nil else {
        throw IOSCaptureEvidenceError.inconsistentDelivery
      }
      return
    }
    guard let minimum = delivered.minimumInterval, let maximum = delivered.maximumInterval,
      IOSSampleTime.isExact(minimum), IOSSampleTime.isExact(maximum),
      minimum.value > 0, CMTimeCompare(minimum, maximum) <= 0 else {
      throw IOSCaptureEvidenceError.inconsistentDelivery
    }
  }

  private func validateFile() throws {
    guard file.sampleCount == admission.count, bytes > 0, bytes <= IOSCaptureScratch.maximumFileBytes,
      (1...4096).contains(file.width), (1...4096).contains(file.height),
      sameTime(file.firstPTS, .zero), let first = admission.firstPTS, let last = admission.lastPTS,
      let span = IOSSampleTime.positiveDifference(last, first),
      CMTimeCompare(span, IOSWriterAdmission.maximumSpan) <= 0,
      sameTime(file.lastPTS, span), IOSSampleTime.isExact(file.duration),
      CMTimeCompare(file.duration, file.lastPTS) > 0,
      CMTimeCompare(file.duration, CMTime(value: 11, timescale: 1)) <= 0 else {
      throw IOSCaptureEvidenceError.inconsistentFile
    }
  }

  private func sameTime(_ lhs: CMTime?, _ rhs: CMTime?) -> Bool {
    guard let lhs = lhs, let rhs = rhs, IOSSampleTime.isExact(lhs), IOSSampleTime.isExact(rhs) else {
      return false
    }
    return CMTimeCompare(lhs, rhs) == 0
  }

  /// Flutter StandardMessageCodec-compatible scalars/maps/lists only.
  /// Optional intervals are absent when not observed; never synthesized.
  var payload: [String: Any] {
    return ["version": 2, "source": "avFoundationDeliveredSamplePts",
      "delivered": deliveredPayload, "writer": writerPayload, "encoded": encodedPayload]
  }

  private var deliveredPayload: [String: Any] {
    var map: [String: Any] = ["count": delivered.delivered, "validCount": delivered.accepted,
      "rejectedCount": delivered.rejected, "dropNotifications": delivered.dropNotifications,
      "invalidIntervals": delivered.invalidIntervals, "adjacentIntervals": delivered.adjacentIntervals]
    map["firstPts"] = rational(delivered.firstPTS)
    map["lastPts"] = rational(delivered.lastPTS)
    map["minimumInterval"] = rational(delivered.minimumInterval)
    map["maximumInterval"] = rational(delivered.maximumInterval)
    map["continuousElapsed"] = rational(delivered.continuousElapsed)
    return map
  }

  private var writerPayload: [String: Any] {
    var map: [String: Any] = ["acceptedCount": admission.count]
    map["firstPts"] = rational(admission.firstPTS)
    map["lastPts"] = rational(admission.lastPTS)
    map["acceptedPts"] = admission.acceptedPTS.map { [$0.value, Int64($0.timescale)] }
    return map
  }

  private var encodedPayload: [String: Any] {
    var map: [String: Any] = ["sampleCount": file.sampleCount,
      "width": file.width, "height": file.height, "fileBytes": bytes]
    map["firstPts"] = rational(file.firstPTS)
    map["lastPts"] = rational(file.lastPTS)
    map["duration"] = rational(file.duration)
    return map
  }

  private func rational(_ time: CMTime?) -> [Int64]? {
    guard let time = time else { return nil }
    return [time.value, Int64(time.timescale)]
  }
}
