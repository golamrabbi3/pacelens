import AVFoundation
import CoreMedia
import CoreVideo
import Foundation

protocol IOSCaptureWriting: AnyObject {
  func append(_ sample: CMSampleBuffer) throws
  func finish(_ completion: @escaping (Result<IOSStagedVideo, Error>) -> Void) throws
  func abort() throws
}

struct IOSStagedCapture {
  let video: IOSStagedVideo
  let deliveredCadence: IOSSampleCadenceEvidence
}

/// One serial sample queue. Never retains buffers or enqueues sample work.
/// A future session owner must retain the sink, arm only after post-start
/// readback, then stop/detach/drain before finishing or aborting.
final class IOSCaptureRecordingSink: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
  private enum State { case prepared, accepting, failed, finishing, closed }
  private let queue: DispatchQueue
  private let writer: IOSCaptureWriting
  private let output: AVCaptureVideoDataOutput
  private let dimensions: CMVideoDimensions
  private let pixelFormat: OSType
  private let onFault: (Error) -> Void
  private var cadence = IOSSampleCadenceAccumulator()
  private var state = State.prepared

  /// Fault handler executes on the sample queue. It must enqueue owner work
  /// and return immediately, never synchronously stop or drain the session.
  init(queue: DispatchQueue, writer: IOSCaptureWriting, output: AVCaptureVideoDataOutput,
    dimensions: CMVideoDimensions, pixelFormat: OSType, onFault: @escaping (Error) -> Void
  ) {
    self.queue = queue
    self.writer = writer
    self.output = output
    self.dimensions = dimensions
    self.pixelFormat = pixelFormat
    self.onFault = onFault
    super.init()
  }

  func belongs(to output: AVCaptureVideoDataOutput, queue: DispatchQueue) -> Bool {
    return self.output === output && self.queue === queue
  }

  var deliveredCadence: IOSSampleCadenceEvidence {
    dispatchPrecondition(condition: .onQueue(queue))
    return cadence.evidence
  }

  func arm() throws {
    dispatchPrecondition(condition: .onQueue(queue))
    guard state == .prepared else { throw IOSVideoWriterError.invalidState }
    state = .accepting
  }

  func captureOutput(
    _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
  ) {
    guard output === self.output else { return }
    accept(sampleBuffer)
  }

  func captureOutput(
    _ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
  ) {
    guard output === self.output else { return }
    recordDrop()
  }

  func accept(_ sample: CMSampleBuffer) {
    dispatchPrecondition(condition: .onQueue(queue))
    guard state == .accepting else { return }
    // Invalid marks refused timing evidence, never a stored or written timestamp.
    let pts = IOSSampleTime.agreedPresentation(sample) ?? .invalid
    let matches = IOSCaptureReadback.matchesSample(sample, dimensions: dimensions, pixelFormat: pixelFormat)
    cadence.recordDelivery(pts: pts, matchesFormat: matches)
    do {
      try write(sample, pts: pts, matches: matches)
    } catch {
      state = .failed
      onFault(error)
    }
  }

  private func write(_ sample: CMSampleBuffer, pts: CMTime, matches: Bool) throws {
    guard matches, IOSSampleTime.isExact(pts) else { throw IOSVideoWriterError.invalidSample }
    try writer.append(sample)
  }

  func recordDrop() {
    dispatchPrecondition(condition: .onQueue(queue))
    guard state == .accepting else { return }
    cadence.recordDropNotification()
  }

  /// Only after capture stopped, delegate detached and sample queue drained.
  /// Writer admission and delivered evidence remain separate in this result.
  func finish(_ completion: @escaping (Result<IOSStagedCapture, Error>) -> Void) throws {
    dispatchPrecondition(condition: .onQueue(queue))
    guard state == .accepting else { throw IOSVideoWriterError.invalidState }
    state = .finishing
    do {
      try writer.finish { result in
        self.complete(result, completion: completion)
      }
    } catch {
      state = .failed
      throw error
    }
  }

  private func complete(
    _ result: Result<IOSStagedVideo, Error>, completion: (Result<IOSStagedCapture, Error>) -> Void
  ) {
    dispatchPrecondition(condition: .onQueue(queue))
    guard state == .finishing else { return }
    state = .closed
    completion(result.map { IOSStagedCapture(video: $0, deliveredCadence: cadence.evidence) })
  }

  /// Before finalization only, after stop/detach/drain. Stale finalization
  /// results must be discarded by the owner, not cancelled concurrently.
  func abort() throws {
    dispatchPrecondition(condition: .onQueue(queue))
    guard state != .finishing else { throw IOSVideoWriterError.invalidState }
    guard state != .closed else { return }
    try writer.abort()
    state = .closed
  }
}
