import AVFoundation
import CoreMedia
import CoreVideo
import Foundation

enum IOSVideoWriterError: Error, Equatable {
  case invalidDestination, unsupportedSettings, invalidState, invalidSample
  case nonIncreasingPTS, sampleBudget, timeBudget, cannotStart
  case backpressure, appendFailed, insufficientSamples, finalizationFailed
}

/// Bounded admission evidence, not a verified encoded sample count or duration.
struct IOSWriterAdmission {
  static let maximumSamples = 2400
  static let maximumSpan = CMTime(value: 10, timescale: 1)
  private(set) var acceptedPTS: [CMTime] = []
  var count: Int { acceptedPTS.count }
  var firstPTS: CMTime? { acceptedPTS.first }
  var lastPTS: CMTime? { acceptedPTS.last }

  func validate(_ pts: CMTime) throws {
    guard IOSSampleTime.isExact(pts) else { throw IOSVideoWriterError.invalidSample }
    guard count < Self.maximumSamples else { throw IOSVideoWriterError.sampleBudget }
    if let last = lastPTS, IOSSampleTime.positiveDifference(pts, last) == nil {
      throw IOSVideoWriterError.nonIncreasingPTS
    }
    if let first = firstPTS { try checkSpan(pts, first) }
  }

  private func checkSpan(_ pts: CMTime, _ first: CMTime) throws {
    guard let span = IOSSampleTime.positiveDifference(pts, first),
      CMTimeCompare(span, Self.maximumSpan) <= 0 else { throw IOSVideoWriterError.timeBudget }
  }

  /// Call only after validate and a successful native append.
  mutating func recordAccepted(_ pts: CMTime) {
    precondition(count < Self.maximumSamples)
    acceptedPTS.append(pts)
  }
}

struct IOSStagedVideo {
  let url: URL
  let writerAdmission: IOSWriterAdmission
}

/// Video-only staged writer. All calls (including finalization completion)
/// run on the supplied serial queue; owner stops and drains capture first.
/// Destination must be an exclusive, nonexistent file in owner-managed private
/// scratch storage. Owner must remove it on any failure/cancel, verify the file
/// and transfer ownership separately. Never published or returned to Flutter.
final class IOSBoundedVideoWriter: IOSCaptureWriting {
  private enum State { case prepared, writing, failed, finishing, closed }
  private let queue: DispatchQueue
  private let writer: AVAssetWriter
  private let input: AVAssetWriterInput
  private let dimensions: CMVideoDimensions
  private let pixelFormat: OSType
  private var state = State.prepared
  private var admission = IOSWriterAdmission()

  init(url: URL, choice: IOSFixedCaptureChoice, queue: DispatchQueue) throws {
    dispatchPrecondition(condition: .onQueue(queue))
    try Self.validateDestination(url)
    self.queue = queue
    dimensions = choice.dimensions
    pixelFormat = CMFormatDescriptionGetMediaSubType(choice.format.formatDescription)
    let assetWriter = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let videoInput = try Self.makeInput(assetWriter, choice)
    assetWriter.add(videoInput)
    writer = assetWriter
    input = videoInput
  }

  private static func validateDestination(_ url: URL) throws {
    guard url.isFileURL, url.pathExtension.lowercased() == "mp4",
      !FileManager.default.fileExists(atPath: url.path) else {
      throw IOSVideoWriterError.invalidDestination
    }
  }

  private static func makeInput(
    _ writer: AVAssetWriter, _ choice: IOSFixedCaptureChoice
  ) throws -> AVAssetWriterInput {
    let settings = videoSettings(choice)
    guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
      throw IOSVideoWriterError.unsupportedSettings
    }
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    input.expectsMediaDataInRealTime = true
    guard writer.canAdd(input) else { throw IOSVideoWriterError.unsupportedSettings }
    return input
  }

  private static func videoSettings(_ choice: IOSFixedCaptureChoice) -> [String: Any] {
    return [AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: Int(choice.dimensions.width),
      AVVideoHeightKey: Int(choice.dimensions.height),
      AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: 40_000_000,
        AVVideoExpectedSourceFrameRateKey: choice.fps,
        AVVideoAllowFrameReorderingKey: false
      ]]
  }

  /// No app-side frame queue, retry, retiming or synthetic sample insertion.
  /// Any refusal is terminal; owner must stop capture and abort after draining.
  func append(_ sample: CMSampleBuffer) throws {
    dispatchPrecondition(condition: .onQueue(queue))
    guard state == .prepared || state == .writing else { throw IOSVideoWriterError.invalidState }
    do {
      try appendValidated(sample)
    } catch {
      state = .failed
      throw error
    }
  }

  private func appendValidated(_ sample: CMSampleBuffer) throws {
    guard IOSCaptureReadback.matchesSample(sample, dimensions: dimensions, pixelFormat: pixelFormat)
      else { throw IOSVideoWriterError.invalidSample }
    guard let pts = IOSSampleTime.agreedPresentation(sample)
      else { throw IOSVideoWriterError.invalidSample }
    try admission.validate(pts)
    if state == .prepared { try start(at: pts) }
    guard writer.status == .writing else { throw writer.error ?? IOSVideoWriterError.appendFailed }
    guard input.isReadyForMoreMediaData else { throw IOSVideoWriterError.backpressure }
    guard input.append(sample) else { throw writer.error ?? IOSVideoWriterError.appendFailed }
    admission.recordAccepted(pts)
  }

  private func start(at pts: CMTime) throws {
    guard writer.startWriting() else { throw writer.error ?? IOSVideoWriterError.cannotStart }
    writer.startSession(atSourceTime: pts)
    state = .writing
  }

  /// Must be invoked only after capture is stopped and callbacks are drained.
  /// Completion is asynchronous; staged success still requires file validation.
  func finish(_ completion: @escaping (Result<IOSStagedVideo, Error>) -> Void) throws {
    dispatchPrecondition(condition: .onQueue(queue))
    guard state == .writing else { throw IOSVideoWriterError.invalidState }
    guard admission.count >= 2 else { throw IOSVideoWriterError.insufficientSamples }
    guard writer.status == .writing else { throw writer.error ?? IOSVideoWriterError.finalizationFailed }
    state = .finishing
    input.markAsFinished()
    writer.finishWriting {
      self.queue.async { self.complete(completion) }
    }
  }

  private func complete(_ completion: (Result<IOSStagedVideo, Error>) -> Void) {
    state = .closed
    guard writer.status == .completed else {
      completion(.failure(writer.error ?? IOSVideoWriterError.finalizationFailed))
      return
    }
    completion(.success(IOSStagedVideo(url: writer.outputURL, writerAdmission: admission)))
  }

  /// Before finish only. During asynchronous finalization the owner must
  /// await completion and discard any stale result instead of racing cancellation.
  func abort() throws {
    dispatchPrecondition(condition: .onQueue(queue))
    guard state != .finishing else { throw IOSVideoWriterError.invalidState }
    guard state != .closed else { return }
    if writer.status == .writing { writer.cancelWriting() }
    state = .closed
  }
}
