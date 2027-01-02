import Foundation

/// A started run emits one terminal callback on the owner queue; start
/// failure throws without emitting. Cancel may complete synchronously.
protocol IOSCaptureRunning: AnyObject {
  func start() throws
  func stop()
  func cancel()
  func release() throws
}

enum IOSCaptureOwnerError: Error, Equatable {
  case busy, noRecording, alreadyCollecting, staleClip, cancelled, staleClient
}

/// Snapshots of owned terminal state, not a live sensor/recording clock.
enum IOSCaptureStatus: String {
  case pending, ready, failed, inactive
}

/// Single process-wide queue and capture slot. The future channel dispatches
/// every call here and marshals completions back to the main thread.
/// A verified clip remains leased until its exact URI is released or disposed.
final class IOSCaptureOwner {
  typealias Terminal = (Result<IOSOwnedStagedCapture, Error>) -> Void
  typealias RunFactory = (IOSFixedCaptureRequest, UUID?, @escaping Terminal) -> IOSCaptureRunning
  private enum Phase { case idle, running, ready, collected, retained, disposing, cleanupRequired }

  static let shared: IOSCaptureOwner? = IOSCaptureScratch.shared.map { scratch in
    let queue = DispatchQueue(label: "pacelens.ios.capture.owner", qos: .userInitiated)
    let access = IOSCaptureForegroundAccess.shared
    return IOSCaptureOwner(queue: queue, requiresClient: true, validateAccess: access.requireAuthorized) { request, token, terminal in
      IOSCaptureRun(queue: queue, scratch: scratch, request: request,
        checkAccess: { try access.requireAuthorized(token) }, onTerminal: terminal)
    }
  }

  let queue: DispatchQueue
  private let makeRun: RunFactory
  private let validateAccess: (UUID?) throws -> Void
  private let requiresClient: Bool
  private var accessToken: UUID?
  private var clientID: UUID?
  private var phase = Phase.idle
  private var run: IOSCaptureRunning?
  private var generation: UUID?
  private var result: Result<IOSOwnedStagedCapture, Error>?
  private var collector: Terminal?
  private var disposer: ((Result<Void, Error>) -> Void)?
  private var collectedURL: URL?
  private var collectedBytes: Int64?

  init(queue: DispatchQueue, requiresClient: Bool = false,
    validateAccess: @escaping (UUID?) throws -> Void = { _ in },
    makeRun: @escaping RunFactory
  ) {
    self.queue = queue
    self.requiresClient = requiresClient
    self.validateAccess = validateAccess
    self.makeRun = makeRun
  }

  func start(_ request: IOSFixedCaptureRequest, token: UUID? = nil, client: UUID? = nil) throws {
    checkOwner()
    guard phase == .idle else { throw IOSCaptureOwnerError.busy }
    guard !requiresClient || client != nil else { throw IOSCaptureOwnerError.staleClient }
    try validateAccess(token)
    let id = UUID()
    let next = makeRun(request, token) { [weak self] outcome in self?.terminal(id, outcome) }
    generation = id
    accessToken = token
    clientID = client
    run = next
    phase = .running
    try startRun(next)
  }

  private func startRun(_ next: IOSCaptureRunning) throws {
    do {
      try next.start()
    } catch {
      throw recoverFailure(error)
    }
  }

  private func recoverFailure(_ error: Error) -> Error {
    phase = .cleanupRequired
    do {
      try releaseCurrent()
      return error
    } catch let cleanup {
      return IOSCaptureRunError.cleanupFailed(cause: error, cleanup: cleanup)
    }
  }

  func status(client: UUID) -> IOSCaptureStatus {
    checkOwner()
    guard clientID == client else { return .inactive }
    do { try validateAccess(accessToken) } catch { return .inactive }
    switch phase {
    case .running: return .pending
    case .ready: return terminalStatus
    case .cleanupRequired: return .failed
    default: return .inactive
    }
  }

  private var terminalStatus: IOSCaptureStatus {
    guard let result = result else { return .failed }
    switch result {
    case .success: return .ready
    case .failure: return .failed
    }
  }

  /// At most one pending stop/collect. Auto-limited runs may already be ready.
  /// A successful result is delivered once, and the clip remains owned.
  func collect(client: UUID? = nil, _ completion: @escaping Terminal) {
    checkOwner()
    guard clientID == client else { return completion(.failure(IOSCaptureOwnerError.staleClient)) }
    switch phase {
    case .running:
      guard collector == nil else { return completion(.failure(IOSCaptureOwnerError.alreadyCollecting)) }
      collector = completion
      run?.stop()
    case .ready:
      consume(completion)
    default:
      completion(.failure(IOSCaptureOwnerError.noRecording))
    }
  }

  private func terminal(_ id: UUID, _ outcome: Result<IOSOwnedStagedCapture, Error>) {
    checkOwner()
    guard generation == id else { return }
    if phase == .disposing {
      finishDispose()
    } else if phase == .running {
      phase = .ready
      result = outcome
      if let callback = collector {
        collector = nil
        consume(callback)
      }
    }
  }

  private func consume(_ completion: Terminal) {
    guard let outcome = result else { return completion(.failure(IOSCaptureOwnerError.noRecording)) }
    result = nil
    switch outcome {
    case .success(let clip):
      consumeSuccess(clip, completion)
    case .failure(let error):
      completion(.failure(recoverFailure(error)))
    }
  }

  private func consumeSuccess(_ clip: IOSOwnedStagedCapture, _ completion: Terminal) {
    do {
      try validateAccess(accessToken)
      collectedURL = clip.capture.video.url
      collectedBytes = clip.fileBytes
      phase = .collected
      completion(.success(clip))
    } catch {
      completion(.failure(recoverFailure(error)))
    }
  }

  /// Background loss invalidates only recording or uncollected results.
  /// An already handed-off preview retains its exact lease.
  func cancelUncollected() {
    checkOwner()
    guard phase == .running || phase == .ready else { return }
    dispose(client: clientID) { _ in /* Failed cleanup retains the slot for explicit retry. */ }
  }

  /// Do not release a clip while a preview still uses it. A mismatched URI
  /// cannot delete a current lease; failed cleanup permits an exact retry.
  func release(_ url: URL, client: UUID? = nil) throws {
    checkOwner()
    try requireClip(url, client: client, phase: .collected)
    try releaseCurrent()
  }

  #if DEBUG
  /// Copy only the collected, exact client lease. This queue serializes the
  /// copy with physical source cleanup; caller must release the separate lease.
  func stageCollectedClip(_ url: URL, client: UUID, staging: IOSCaptureExportStaging) throws -> IOSCaptureScratchLease {
    checkOwner()
    try requireClip(url, client: client, phase: .collected)
    guard let bytes = collectedBytes else { throw IOSCaptureOwnerError.staleClip }
    return try staging.stage(url, expectedBytes: bytes)
  }
  #endif

  /// The preview route claims the same lease, rather than copying media.
  func retainPreview(_ url: URL, client: UUID? = nil) throws {
    checkOwner()
    try requireClip(url, client: client, phase: .collected)
    phase = .retained
  }

  func releasePreview(_ url: URL, client: UUID? = nil) throws {
    checkOwner()
    try requireClip(url, client: client, phase: .retained)
    try releaseCurrent()
  }

  private func requireClip(_ url: URL, client: UUID?, phase required: Phase) throws {
    guard clientID == client else { throw IOSCaptureOwnerError.staleClient }
    guard phase == required, collectedURL == url else { throw IOSCaptureOwnerError.staleClip }
  }

  /// Cancel an active run, wait for its writer/reader to terminate, then
  /// release an unretained lease. A preview must release explicitly after its
  /// readers stop. A same-client caller joins a pending disposal; a stale
  /// engine cannot dispose a different client's slot.
  func dispose(client: UUID? = nil, _ completion: @escaping (Result<Void, Error>) -> Void) {
    checkOwner()
    guard phase != .idle else { return completion(.success(())) }
    guard clientID == client else { return completion(.failure(IOSCaptureOwnerError.staleClient)) }
    guard phase != .retained else { return completion(.success(())) }
    if phase == .disposing { return joinDisposal(completion) }
    disposer = completion
    let wasRunning = phase == .running
    phase = .disposing
    cancelCollector()
    if wasRunning { run?.cancel() } else { finishDispose() }
  }

  /// Engine detach is permitted only after the shared reader fence drains.
  func detachClient(_ client: UUID, _ completion: @escaping (Result<Void, Error>) -> Void) {
    checkOwner()
    guard phase != .idle else { return completion(.success(())) }
    guard clientID == client else { return completion(.failure(IOSCaptureOwnerError.staleClient)) }
    if phase == .retained, let url = collectedURL {
      return completion(Result { try releasePreview(url, client: client) })
    }
    if phase == .disposing { return joinDisposal { self.completeDetachedDisposal(client, $0, completion) } }
    dispose(client: client, completion)
  }

  private func joinDisposal(_ completion: @escaping (Result<Void, Error>) -> Void) {
    let previous = disposer
    disposer = { outcome in
      previous?(outcome)
      completion(outcome)
    }
  }

  private func completeDetachedDisposal(_ client: UUID, _ outcome: Result<Void, Error>,
    _ completion: @escaping (Result<Void, Error>) -> Void
  ) {
    if case .failure = outcome { detachClient(client, completion) }
    else { completion(outcome) }
  }

  private func cancelCollector() {
    let callback = collector
    collector = nil
    callback?(.failure(IOSCaptureOwnerError.cancelled))
  }

  private func finishDispose() {
    let callback = disposer
    disposer = nil
    phase = .cleanupRequired
    do {
      try releaseCurrent()
      callback?(.success(()))
    } catch {
      callback?(.failure(error))
    }
  }

  private func releaseCurrent() throws {
    try run?.release()
    run = nil
    generation = nil
    accessToken = nil
    clientID = nil
    result = nil
    collector = nil
    collectedURL = nil
    collectedBytes = nil
    phase = .idle
  }

  private func checkOwner() {
    dispatchPrecondition(condition: .onQueue(queue))
    dispatchPrecondition(condition: .notOnQueue(.main))
  }
}
