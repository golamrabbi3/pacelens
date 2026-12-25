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
  case busy, noRecording, alreadyCollecting, staleClip, cancelled
}

/// Single process-wide queue and capture slot. The future channel dispatches
/// every call here and marshals completions back to the main thread.
/// A verified clip remains leased until its exact URI is released or disposed.
final class IOSCaptureOwner {
  typealias Terminal = (Result<IOSOwnedStagedCapture, Error>) -> Void
  typealias RunFactory = (IOSFixedCaptureRequest, @escaping Terminal) -> IOSCaptureRunning
  private enum Phase { case idle, running, ready, collected, disposing, cleanupRequired }

  static let shared: IOSCaptureOwner? = IOSCaptureScratch.shared.map { scratch in
    let queue = DispatchQueue(label: "pacelens.ios.capture.owner", qos: .userInitiated)
    return IOSCaptureOwner(queue: queue) { request, terminal in
      IOSCaptureRun(queue: queue, scratch: scratch, request: request, onTerminal: terminal)
    }
  }

  let queue: DispatchQueue
  private let makeRun: RunFactory
  private var phase = Phase.idle
  private var run: IOSCaptureRunning?
  private var generation: UUID?
  private var result: Result<IOSOwnedStagedCapture, Error>?
  private var collector: Terminal?
  private var disposer: ((Result<Void, Error>) -> Void)?
  private var collectedURL: URL?

  init(queue: DispatchQueue, makeRun: @escaping RunFactory) {
    self.queue = queue
    self.makeRun = makeRun
  }

  func start(_ request: IOSFixedCaptureRequest) throws {
    checkOwner()
    guard phase == .idle else { throw IOSCaptureOwnerError.busy }
    let id = UUID()
    let next = makeRun(request) { [weak self] outcome in self?.terminal(id, outcome) }
    generation = id
    run = next
    phase = .running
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

  /// At most one pending stop/collect. Auto-limited runs may already be ready.
  /// A successful result is delivered once, and the clip remains owned.
  func collect(_ completion: @escaping Terminal) {
    checkOwner()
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
      collectedURL = clip.capture.video.url
      phase = .collected
      completion(.success(clip))
    case .failure(let error):
      completion(.failure(recoverFailure(error)))
    }
  }

  /// Do not release a clip while a preview still uses it. A mismatched URI
  /// cannot delete a current lease; failed cleanup permits an exact retry.
  func release(_ url: URL) throws {
    checkOwner()
    guard phase == .collected, collectedURL == url else { throw IOSCaptureOwnerError.staleClip }
    try releaseCurrent()
  }

  /// Cancel an active run, wait for its writer/reader to terminate, then
  /// release the lease. A second dispose while waiting is explicitly busy.
  func dispose(_ completion: @escaping (Result<Void, Error>) -> Void) {
    checkOwner()
    guard phase != .disposing else { return completion(.failure(IOSCaptureOwnerError.busy)) }
    guard phase != .idle else { return completion(.success(())) }
    disposer = completion
    let wasRunning = phase == .running
    phase = .disposing
    cancelCollector()
    if wasRunning { run?.cancel() } else { finishDispose() }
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
    result = nil
    collector = nil
    collectedURL = nil
    phase = .idle
  }

  private func checkOwner() {
    dispatchPrecondition(condition: .onQueue(queue))
    dispatchPrecondition(condition: .notOnQueue(.main))
  }
}
