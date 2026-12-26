import AVFoundation
import Foundation

enum IOSCaptureRunError: Error {
  case invalidState, unavailableSession, interrupted, unexpectedStop, runtimeFailure
  case cancelled, invalidClock, mismatchedStagedFile
  case cleanupFailed(cause: Error, cleanup: Error)
}

enum IOSCaptureRunBudget {
  // Leave headroom below the writer's 10-second / 2,400-sample admission bounds.
  static let wallSeconds: TimeInterval = 8

  static func shouldFinish(start: TimeInterval, now: TimeInterval) throws -> Bool {
    guard start.isFinite, now.isFinite, start >= 0, now >= start else {
      throw IOSCaptureRunError.invalidClock
    }
    return now - start >= wallSeconds
  }
}

struct IOSOwnedStagedCapture {
  let capture: IOSStagedCapture
  let fileBytes: Int64
  let fileEvidence: IOSCaptureFileEvidence
}

/// One internal run, retained by a single process owner. All entry points
/// and terminal completion run on its background serial queue. The owner
/// must keep this run alive until staged release or successful cleanup.
/// No Flutter or external file handoff yet.
final class IOSCaptureRun: IOSCaptureRunning {
  private enum Phase { case idle, starting, recording, finishing, verifying, staged, failed, closed }
  private let queue: DispatchQueue
  private let verificationQueue = DispatchQueue(label: "pacelens.ios.capture.verify", qos: .userInitiated)
  private let scratch: IOSCaptureScratch
  private let request: IOSFixedCaptureRequest
  private let checkAccess: () throws -> Void
  private var onTerminal: ((Result<IOSOwnedStagedCapture, Error>) -> Void)?
  private var phase = Phase.idle
  private var lease: IOSCaptureScratchLease?
  private var prepared: IOSPreparedCaptureSession?
  private var sink: IOSCaptureRecordingSink?
  private var observers: [NSObjectProtocol] = []
  private var timer: DispatchSourceTimer?
  private var startedAt: TimeInterval = 0
  private var cancelled = false

  init(queue: DispatchQueue, scratch: IOSCaptureScratch, request: IOSFixedCaptureRequest,
    checkAccess: @escaping () throws -> Void = {},
    onTerminal: @escaping (Result<IOSOwnedStagedCapture, Error>) -> Void
  ) {
    self.queue = queue
    self.scratch = scratch
    self.request = request
    self.checkAccess = checkAccess
    self.onTerminal = onTerminal
  }

  /// Start failure is returned synchronously, not via the terminal callback.
  func start() throws {
    checkOwner()
    guard phase == .idle else { throw IOSCaptureRunError.invalidState }
    phase = .starting
    do {
      try checkAccess()
      try prepare()
      try startPrepared()
    } catch {
      onTerminal = nil
      throw failAndCleanup(error)
    }
  }

  private func prepare() throws {
    let reserved = try scratch.reserve()
    lease = reserved
    let session = try IOSPreparedCaptureSession.prepare(request: request)
    prepared = session
    let recordingSink = try session.makeRecordingSink(lease: reserved) { [weak self] error in
      self?.enqueueFault(error)
    }
    sink = recordingSink
    try session.attach(recordingSink)
    observe(session.session)
  }

  private func startPrepared() throws {
    guard let prepared = prepared, let sink = sink else { throw IOSCaptureRunError.unavailableSession }
    try checkAccess()
    prepared.session.startRunning()
    try checkAccess()
    try checkRunning(prepared)
    startedAt = ProcessInfo.processInfo.systemUptime
    try prepared.sampleQueue.sync { try sink.arm() }
    phase = .recording
    startMonitor()
  }

  private func checkRunning(_ prepared: IOSPreparedCaptureSession) throws {
    guard !prepared.session.isInterrupted else { throw IOSCaptureRunError.interrupted }
    guard prepared.session.isRunning else { throw IOSCaptureRunError.unexpectedStop }
    guard prepared.matchesReadback() else { throw IOSCaptureConfigurationError.readbackMismatch }
  }

  private func observe(_ session: AVCaptureSession) {
    observe(AVCaptureSession.wasInterruptedNotification, session, error: IOSCaptureRunError.interrupted)
    observe(AVCaptureSession.didStopRunningNotification, session, error: IOSCaptureRunError.unexpectedStop)
    observers.append(NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification,
      object: session, queue: nil) { [weak self] note in
      self?.enqueueFault((note.userInfo?[AVCaptureSessionErrorKey] as? Error) ?? IOSCaptureRunError.runtimeFailure)
    })
  }

  private func observe(_ name: Notification.Name, _ session: AVCaptureSession, error: Error) {
    observers.append(NotificationCenter.default.addObserver(forName: name, object: session, queue: nil) {
      [weak self] _ in self?.enqueueFault(error)
    })
  }

  private func enqueueFault(_ error: Error) {
    queue.async { [weak self] in
      guard let self = self, self.phase == .recording else { return }
      self.terminate(error)
    }
  }

  private func startMonitor() {
    let monitor = DispatchSource.makeTimerSource(queue: queue)
    monitor.schedule(deadline: .now() + .milliseconds(250), repeating: .milliseconds(250))
    monitor.setEventHandler { [weak self] in self?.tick() }
    timer = monitor
    monitor.resume()
  }

  private func tick() {
    guard phase == .recording, let prepared = prepared, let lease = lease else { return }
    do {
      try checkAccess()
      try checkRunning(prepared)
      try scratch.checkGrowingFile(lease)
      if try IOSCaptureRunBudget.shouldFinish(start: startedAt, now: ProcessInfo.processInfo.systemUptime) {
        stop()
      }
    } catch {
      terminate(error)
    }
  }

  /// Cooperative normal stop: quiesce capture before asynchronous writer finish.
  func stop() {
    checkOwner()
    guard phase == .recording else { return }
    phase = .finishing
    do {
      try checkAccess()
      guard let prepared = prepared else { throw IOSCaptureRunError.unavailableSession }
      try checkRunning(prepared)
      try quiesce()
      try finishWriter()
    } catch {
      terminate(error)
    }
  }

  private func finishWriter() throws {
    guard let prepared = prepared, let sink = sink else { throw IOSCaptureRunError.unavailableSession }
    try prepared.sampleQueue.sync {
      try sink.finish { result in
        self.queue.async { self.complete(result) }
      }
    }
  }

  private func complete(_ result: Result<IOSStagedCapture, Error>) {
    guard phase == .finishing else { return }
    do {
      guard !cancelled else { throw IOSCaptureRunError.cancelled }
      let staged = try result.get()
      let bytes = try validateStagedFile(staged)
      phase = .verifying
      inspect(staged, bytes: bytes)
    } catch {
      terminate(error)
    }
  }

  private func validateStagedFile(_ staged: IOSStagedCapture) throws -> Int64 {
    guard let lease = lease, staged.video.url == lease.url else { throw IOSCaptureRunError.mismatchedStagedFile }
    return try scratch.validateFinalizedFile(lease)
  }

  private func inspect(_ staged: IOSStagedCapture, bytes: Int64) {
    verificationQueue.async {
      let result = Result {
        try IOSCaptureFileInspector.inspect(staged.video, width: self.request.width, height: self.request.height)
      }
      self.queue.async { self.completeInspection(staged, bytes: bytes, result: result) }
    }
  }

  private func completeInspection(_ staged: IOSStagedCapture, bytes: Int64,
    result: Result<IOSCaptureFileEvidence, Error>
  ) {
    guard phase == .verifying else { return }
    do {
      guard !cancelled else { throw IOSCaptureRunError.cancelled }
      let evidence = try result.get()
      guard try validateStagedFile(staged) == bytes else { throw IOSCaptureRunError.mismatchedStagedFile }
      try finishStaged(IOSOwnedStagedCapture(capture: staged, fileBytes: bytes, fileEvidence: evidence))
    } catch {
      terminate(error)
    }
  }

  private func finishStaged(_ clip: IOSOwnedStagedCapture) throws {
    try checkAccess()
    _ = try IOSCaptureEvidence(clip)
    phase = .staged
    prepared = nil
    sink = nil
    emit(.success(clip))
  }

  /// Explicit cancellation during finish or verification invalidates success.
  /// Wait for the writer/reader before releasing the exclusive scratch lease.
  func cancel() {
    checkOwner()
    if phase == .finishing || phase == .verifying {
      cancelled = true
    } else if phase == .recording {
      terminate(IOSCaptureRunError.cancelled)
    }
  }

  private func terminate(_ error: Error) {
    let terminal = failAndCleanup(error)
    emit(.failure(terminal))
  }

  private func failAndCleanup(_ error: Error) -> Error {
    phase = .failed
    do {
      try cleanup()
      return error
    } catch let cleanupError {
      return IOSCaptureRunError.cleanupFailed(cause: error, cleanup: cleanupError)
    }
  }

  /// Call from the owner to release a staged clip or retry a failed cleanup.
  /// On cleanup failure the run retains its lease for another retry.
  func release() throws {
    checkOwner()
    guard phase == .staged || phase == .failed else { throw IOSCaptureRunError.invalidState }
    try cleanup()
    phase = .closed
  }

  private func cleanup() throws {
    try quiesce()
    if let prepared = prepared, let sink = sink {
      try prepared.sampleQueue.sync { try sink.abort() }
    }
    prepared = nil
    sink = nil
    if let lease = lease {
      try scratch.release(lease)
      self.lease = nil
    }
  }

  private func quiesce() throws {
    stopMonitor()
    guard let prepared = prepared else { return }
    if prepared.session.isRunning { prepared.session.stopRunning() }
    try prepared.detach()
    try prepared.discardAfterDraining()
  }

  private func stopMonitor() {
    timer?.cancel()
    timer = nil
    observers.forEach { NotificationCenter.default.removeObserver($0) }
    observers.removeAll()
  }

  private func emit(_ result: Result<IOSOwnedStagedCapture, Error>) {
    let callback = onTerminal
    onTerminal = nil
    callback?(result)
  }

  private func checkOwner() {
    dispatchPrecondition(condition: .onQueue(queue))
    dispatchPrecondition(condition: .notOnQueue(.main))
  }
}
