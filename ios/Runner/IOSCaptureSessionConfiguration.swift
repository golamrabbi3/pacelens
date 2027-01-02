import AVFoundation
import CoreVideo
import Foundation

enum IOSCaptureConfigurationError: LocalizedError {
  case mainThread, permission, unavailableChoice, inputRejected, outputRejected
  case invalidDuration, missingConnection, unsupportedPixelFormat, readbackMismatch, running

  var errorDescription: String? {
    switch self {
    case .mainThread: return "Capture configuration requires a background owner."
    case .permission: return "Camera permission is required."
    case .unavailableChoice: return "The selected camera format is no longer available."
    case .inputRejected: return "Capture input could not be attached."
    case .outputRejected: return "Capture output could not be attached."
    case .invalidDuration: return "The selected frame duration is no longer supported."
    case .missingConnection: return "A video connection could not be established."
    case .unsupportedPixelFormat: return "The selected pixel format is unavailable at the output."
    case .readbackMismatch: return "Capture configuration did not preserve the requested format and duration."
    case .running: return "Stop capture before removing its configuration."
    }
  }
}

/// Metadata/readback helpers only, not actual observed frame timing.
enum IOSCaptureReadback {
  static func durationsMatch(expected: CMTime, minimum: CMTime, maximum: CMTime) -> Bool {
    return valid(expected) && valid(minimum) && valid(maximum) &&
      CMTimeCompare(expected, minimum) == 0 && CMTimeCompare(expected, maximum) == 0
  }

  private static func valid(_ time: CMTime) -> Bool {
    return time.isNumeric && time.epoch == 0 && time.value > 0 &&
      time.timescale > 0 && !time.flags.contains(.hasBeenRounded)
  }

  static func matchesSample(
    _ sample: CMSampleBuffer, dimensions: CMVideoDimensions, pixelFormat: OSType
  ) -> Bool {
    guard IOSSampleTime.isReadySingleSample(sample),
      let buffer = IOSSampleImage.matching(CMSampleBufferGetFormatDescription(sample),
        CMSampleBufferGetImageBuffer(sample)) else { return false }
    return matches(buffer, dimensions: dimensions, pixelFormat: pixelFormat)
  }

  static func matches(
    _ buffer: CVPixelBuffer, dimensions: CMVideoDimensions, pixelFormat: OSType
  ) -> Bool {
    return CVPixelBufferGetWidth(buffer) == Int(dimensions.width) &&
      CVPixelBufferGetHeight(buffer) == Int(dimensions.height) &&
      CVPixelBufferGetPixelFormatType(buffer) == pixelFormat &&
      CVPixelBufferGetPlaneCount(buffer) == 2
  }
}

/// A single owned video-only session. Preparation never starts capture.
/// Caller must serialize all session/device operations on a background owner,
/// retain the delegate, stop the session, and drain sampleQueue before teardown.
final class IOSPreparedCaptureSession {
  let session = AVCaptureSession()
  let output = AVCaptureVideoDataOutput()
  let sampleQueue = DispatchQueue(label: "pacelens.ios.capture.samples", qos: .userInitiated)
  let choice: IOSFixedCaptureChoice
  private let input: AVCaptureDeviceInput

  var pixelFormat: OSType {
    return CMFormatDescriptionGetMediaSubType(choice.format.formatDescription)
  }

  private init(choice: IOSFixedCaptureChoice) throws {
    self.choice = choice
    input = try AVCaptureDeviceInput(device: choice.device)
  }

  static func prepare(request: IOSFixedCaptureRequest) throws -> IOSPreparedCaptureSession {
    guard !Thread.isMainThread else { throw IOSCaptureConfigurationError.mainThread }
    guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
      throw IOSCaptureConfigurationError.permission
    }
    guard let choice = IOSCaptureCatalog.resolve(request), choice.device.isConnected else {
      throw IOSCaptureConfigurationError.unavailableChoice
    }
    let prepared = try IOSPreparedCaptureSession(choice: choice)
    try prepared.configure()
    return prepared
  }

  private func configure() throws {
    session.beginConfiguration()
    do {
      try attachInputAndOutput()
      try configureDevice()
      try configureVideoOutput()
    } catch {
      removeConfiguration()
      session.commitConfiguration()
      throw error
    }
    session.commitConfiguration()
    try finishConfiguration()
  }

  private func finishConfiguration() throws {
    guard matchesReadback() else {
      try discard()
      throw IOSCaptureConfigurationError.readbackMismatch
    }
  }

  /// Build the writer with the same resolved choice and serial sample queue.
  /// Owner holds the lease and releases it only after writer termination.
  func makeRecordingSink(
    lease: IOSCaptureScratchLease, onFault: @escaping (Error) -> Void
  ) throws -> IOSCaptureRecordingSink {
    guard !Thread.isMainThread else { throw IOSCaptureConfigurationError.mainThread }
    guard !session.isRunning else { throw IOSCaptureConfigurationError.running }
    dispatchPrecondition(condition: .notOnQueue(sampleQueue))
    return try sampleQueue.sync {
      let writer = try IOSBoundedVideoWriter(url: lease.url, choice: choice, queue: sampleQueue)
      return IOSCaptureRecordingSink(queue: sampleQueue, writer: writer, output: output,
        dimensions: choice.dimensions, pixelFormat: pixelFormat, onFault: onFault)
    }
  }

  /// The owner retains the sink. Attach only before running the session.
  func attach(_ sink: IOSCaptureRecordingSink) throws {
    guard !Thread.isMainThread else { throw IOSCaptureConfigurationError.mainThread }
    guard !session.isRunning else { throw IOSCaptureConfigurationError.running }
    guard sink.belongs(to: output, queue: sampleQueue), matchesReadback() else {
      throw IOSCaptureConfigurationError.readbackMismatch
    }
    output.setSampleBufferDelegate(sink, queue: sampleQueue)
  }

  /// Stop first, then detach, then drain sampleQueue on the owner.
  func detach() throws {
    guard !Thread.isMainThread else { throw IOSCaptureConfigurationError.mainThread }
    guard !session.isRunning else { throw IOSCaptureConfigurationError.running }
    output.setSampleBufferDelegate(nil, queue: nil)
  }

  private func attachInputAndOutput() throws {
    guard session.canAddInput(input) else { throw IOSCaptureConfigurationError.inputRejected }
    session.addInput(input)
    guard session.canAddOutput(output) else { throw IOSCaptureConfigurationError.outputRejected }
    session.addOutput(output)
  }

  private func configureDevice() throws {
    let device = choice.device
    try device.lockForConfiguration()
    defer { device.unlockForConfiguration() }
    guard device.isConnected, device.formats.contains(choice.format), durationStillSupported() else {
      throw IOSCaptureConfigurationError.invalidDuration
    }
    device.activeFormat = choice.format
    setFixedDuration(device)
  }

  private func durationStillSupported() -> Bool {
    return choice.format.videoSupportedFrameRateRanges.contains { range in
      IOSFixedCaptureRate.endpoint(minimum: range.minFrameDuration, maximum: range.maxFrameDuration) == choice.fps &&
        CMTimeCompare(range.minFrameDuration, choice.duration) == 0
    }
  }

  private func setFixedDuration(_ device: AVCaptureDevice) {
    let duration = choice.duration
    let currentMaximum = device.activeVideoMaxFrameDuration
    if currentMaximum.isNumeric && CMTimeCompare(duration, currentMaximum) > 0 {
      device.activeVideoMaxFrameDuration = duration
      device.activeVideoMinFrameDuration = duration
    } else {
      device.activeVideoMinFrameDuration = duration
      device.activeVideoMaxFrameDuration = duration
    }
  }

  private func configureVideoOutput() throws {
    guard output.availableVideoPixelFormatTypes.contains(pixelFormat) else {
      throw IOSCaptureConfigurationError.unsupportedPixelFormat
    }
    output.automaticallyConfiguresOutputBufferDimensions = false
    output.deliversPreviewSizedOutputBuffers = false
    output.alwaysDiscardsLateVideoFrames = true
    output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: pixelFormat]
    guard let connection = output.connection(with: .video) else {
      throw IOSCaptureConfigurationError.missingConnection
    }
    configureConnection(connection)
  }

  private func configureConnection(_ connection: AVCaptureConnection) {
    connection.preferredVideoStabilizationMode = .off
    if connection.isVideoMirroringSupported {
      connection.automaticallyAdjustsVideoMirroring = false
      connection.isVideoMirrored = false
    }
  }

  // Check after commit and again after the future owner's startRunning().
  func matchesReadback() -> Bool {
    let device = choice.device
    return device.isConnected && device.activeFormat == choice.format &&
      session.sessionPreset == .inputPriority &&
      session.inputs.count == 1 && session.outputs.count == 1 &&
      session.inputs.first === input && session.outputs.first === output &&
      matchesOutputReadback() &&
      IOSCaptureReadback.durationsMatch(expected: choice.duration,
        minimum: device.activeVideoMinFrameDuration, maximum: device.activeVideoMaxFrameDuration)
  }

  private func matchesOutputReadback() -> Bool {
    guard let connection = output.connection(with: .video),
      let reported = output.videoSettings?[kCVPixelBufferPixelFormatTypeKey as String] as? NSNumber else {
      return false
    }
    return reported.uint32Value == pixelFormat && output.alwaysDiscardsLateVideoFrames &&
      !output.automaticallyConfiguresOutputBufferDimensions && !output.deliversPreviewSizedOutputBuffers &&
      !connection.isVideoMirrored && connection.preferredVideoStabilizationMode == .off
  }

  /// Call from the serial sample delegate; do not retain the sample here.
  func matchesSample(_ sample: CMSampleBuffer) -> Bool {
    return IOSCaptureReadback.matchesSample(sample, dimensions: choice.dimensions, pixelFormat: pixelFormat)
  }

  /// Owner stopped and detached. Drain previously queued callbacks before removal.
  func discardAfterDraining() throws {
    dispatchPrecondition(condition: .notOnQueue(sampleQueue))
    sampleQueue.sync {}
    try discard()
  }

  /// No implicit stop or queue wait. The future owner must stop and drain first.
  func discard() throws {
    try detach()
    session.beginConfiguration()
    removeConfiguration()
    session.commitConfiguration()
  }

  private func removeConfiguration() {
    if session.outputs.contains(output) { session.removeOutput(output) }
    if session.inputs.contains(input) { session.removeInput(input) }
  }
}
