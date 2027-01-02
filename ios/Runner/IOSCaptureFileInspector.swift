import AVFoundation
import CoreMedia
import Foundation

enum IOSCaptureFileError: Error, Equatable {
  case invalidAsset, invalidGeometry, invalidAdmission, unsupportedSample
  case unexpectedTimestamp, unexpectedSampleCount, incompleteRead, inspectionTimedOut
}

/// Metadata-only admission for compressed AVAssetReader output, not decoded images.
enum IOSCompressedSamplePolicy {
  static func accepts(_ sample: CMSampleBuffer) -> Bool {
    guard CMSampleBufferIsValid(sample), CMSampleBufferDataIsReady(sample),
      let data = CMSampleBufferGetDataBuffer(sample) else { return false }
    return accepts(count: CMSampleBufferGetNumSamples(sample),
      declaredBytes: CMSampleBufferGetTotalSampleSize(sample),
      availableBytes: CMBlockBufferGetDataLength(data))
  }

  static func accepts(count: Int, declaredBytes: Int, availableBytes: Int) -> Bool {
    return count == 1 && declaredBytes > 0 && declaredBytes <= availableBytes
  }

  static func matchesFormat(_ format: CMFormatDescription?, size: CGSize) -> Bool {
    guard let format = format, CMFormatDescriptionGetMediaType(format) == kCMMediaType_Video,
      CMFormatDescriptionGetMediaSubType(format) == kCMVideoCodecType_H264 else { return false }
    let dimensions = CMVideoFormatDescriptionGetDimensions(format)
    let aperture = CMVideoFormatDescriptionGetCleanAperture(format, originIsAtTopLeft: true)
    let presentation = CMVideoFormatDescriptionGetPresentationDimensions(format,
      usePixelAspectRatio: true, useCleanAperture: true)
    return CGSize(width: Int(dimensions.width), height: Int(dimensions.height)) == size
      && aperture == CGRect(origin: .zero, size: size) && presentation == size
  }
}

/// Full compressed-file presentation evidence, not decoded frames or sensor time.
struct IOSCaptureFileEvidence {
  let sampleCount: Int
  let firstPTS: CMTime
  let lastPTS: CMTime
  let duration: CMTime
  let width: Int
  let height: Int
}

/// Compare every compressed sample to the exact source-time offset from the
/// writer session origin. No microsecond rounding or nominal-rate inference.
struct IOSCapturePTSReconciler {
  private let source: [CMTime]
  private(set) var count = 0
  private(set) var firstPTS: CMTime?
  private(set) var lastPTS: CMTime?

  init(admission: IOSWriterAdmission) throws {
    guard (2...IOSWriterAdmission.maximumSamples).contains(admission.count),
      let first = admission.firstPTS, IOSSampleTime.isExact(first) else {
      throw IOSCaptureFileError.invalidAdmission
    }
    source = admission.acceptedPTS
  }

  mutating func record(_ pts: CMTime) throws {
    guard count < source.count else { throw IOSCaptureFileError.unexpectedSampleCount }
    guard IOSSampleTime.isExact(pts), let expected = expectedPTS(),
      CMTimeCompare(pts, expected) == 0 else { throw IOSCaptureFileError.unexpectedTimestamp }
    if let last = lastPTS, IOSSampleTime.positiveDifference(pts, last) == nil {
      throw IOSCaptureFileError.unexpectedTimestamp
    }
    if firstPTS == nil { firstPTS = pts }
    lastPTS = pts
    count += 1
  }

  private func expectedPTS() -> CMTime? {
    if count == 0 { return .zero }
    return IOSSampleTime.positiveDifference(source[count], source[0])
  }

  func requireComplete() throws {
    guard count == source.count else { throw IOSCaptureFileError.unexpectedSampleCount }
  }
}

/// Eight-second cooperative budget across the entire finalized-file inspection.
struct IOSCaptureInspectionBudget {
  private let start: TimeInterval
  private let clock: () -> TimeInterval

  init(clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
    self.clock = clock
    self.start = clock()
  }

  func checkActive() throws {
    let now = clock()
    guard start.isFinite, now.isFinite, start >= 0, now >= start, now - start < 8 else {
      throw IOSCaptureFileError.inspectionTimedOut
    }
  }

  func checked<T>(_ operation: () throws -> T) throws -> T {
    try checkActive()
    let value = try operation()
    try checkActive()
    return value
  }
}

enum IOSCaptureFileInspector {
  private static let maximumDuration = CMTime(value: 11, timescale: 1)

  /// Only a finalized, exclusively owned scratch MP4. The caller checks
  /// lease and size before/after inspection and releases only after return.
  static func inspect(_ video: IOSStagedVideo, width: Int, height: Int,
    budget: IOSCaptureInspectionBudget = IOSCaptureInspectionBudget()
  ) throws -> IOSCaptureFileEvidence {
    let asset = try budget.checked { LocalVideoAsset.make(video.url) }
    let metadata = try budget.checked { try validateAsset(asset, width: width, height: height) }
    var reconciliation = try IOSCapturePTSReconciler(admission: video.writerAdmission)
    try budget.checked {
      try read(asset, track: metadata.track, duration: metadata.duration,
        size: CGSize(width: width, height: height), budget: budget, reconciliation: &reconciliation)
    }
    return try budget.checked {
      try evidence(reconciliation, duration: metadata.duration, width: width, height: height)
    }
  }

  private static func evidence(_ reconciliation: IOSCapturePTSReconciler, duration: CMTime,
    width: Int, height: Int
  ) throws -> IOSCaptureFileEvidence {
    guard let first = reconciliation.firstPTS, let last = reconciliation.lastPTS else {
      throw IOSCaptureFileError.unexpectedSampleCount
    }
    return IOSCaptureFileEvidence(sampleCount: reconciliation.count, firstPTS: first, lastPTS: last,
      duration: duration, width: width, height: height)
  }

  private static func validateAsset(_ asset: AVURLAsset, width: Int, height: Int
  ) throws -> (track: AVAssetTrack, duration: CMTime) {
    let duration = asset.duration
    guard asset.isReadable, !asset.hasProtectedContent, asset.tracks.count == 1,
      let track = asset.tracks(withMediaType: .video).first,
      IOSSampleTime.isExact(duration), duration.value > 0,
      CMTimeCompare(duration, maximumDuration) <= 0 else { throw IOSCaptureFileError.invalidAsset }
    try validateGeometry(track, width: width, height: height)
    return (track, duration)
  }

  private static func validateGeometry(_ track: AVAssetTrack, width: Int, height: Int) throws {
    let size = CGSize(width: width, height: height)
    guard track.preferredTransform.isIdentity, track.naturalSize == size,
      let formats = track.formatDescriptions as? [CMFormatDescription], formats.count == 1,
      IOSCompressedSamplePolicy.matchesFormat(formats.first, size: size) else {
      throw IOSCaptureFileError.invalidGeometry
    }
  }

  private static func read(_ asset: AVURLAsset, track: AVAssetTrack, duration: CMTime,
    size: CGSize, budget: IOSCaptureInspectionBudget, reconciliation: inout IOSCapturePTSReconciler
  ) throws {
    let reader = try budget.checked { try AVAssetReader(asset: asset) }
    defer { if reader.status == .reading { reader.cancelReading() } }
    let output = try budget.checked { try configureOutput(reader, track: track) }
    guard try budget.checked({ reader.startReading() }) else {
      throw reader.error ?? IOSCaptureFileError.incompleteRead
    }
    try collect(reader, output: output, duration: duration, size: size, budget: budget,
      reconciliation: &reconciliation)
  }

  private static func configureOutput(_ reader: AVAssetReader, track: AVAssetTrack
  ) throws -> AVAssetReaderTrackOutput {
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    output.alwaysCopiesSampleData = false
    guard reader.canAdd(output) else { throw IOSCaptureFileError.incompleteRead }
    reader.add(output)
    return output
  }

  private static func collect(_ reader: AVAssetReader, output: AVAssetReaderTrackOutput,
    duration: CMTime, size: CGSize, budget: IOSCaptureInspectionBudget,
    reconciliation: inout IOSCapturePTSReconciler
  ) throws {
    while let pts = try nextPTS(output, duration: duration, size: size, budget: budget) {
      try reconciliation.record(pts)
    }
    guard reader.status == .completed else { throw reader.error ?? IOSCaptureFileError.incompleteRead }
    try reconciliation.requireComplete()
  }

  private static func nextPTS(_ output: AVAssetReaderTrackOutput, duration: CMTime,
    size: CGSize, budget: IOSCaptureInspectionBudget
  ) throws -> CMTime? {
    return try autoreleasepool {
      let sample = try budget.checked { output.copyNextSampleBuffer() }
      guard let sample = sample else { return nil }
      guard IOSCompressedSamplePolicy.accepts(sample),
        IOSCompressedSamplePolicy.matchesFormat(CMSampleBufferGetFormatDescription(sample), size: size)
        else { throw IOSCaptureFileError.unsupportedSample }
      guard let pts = IOSSampleTime.agreedPresentation(sample),
        CMTimeCompare(pts, duration) < 0 else {
        throw IOSCaptureFileError.unexpectedTimestamp
      }
      return pts
    }
  }
}
