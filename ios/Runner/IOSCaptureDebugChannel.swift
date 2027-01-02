#if DEBUG
import Flutter
import Foundation

/// One pending main-thread result. Taking or cancelling a ticket makes every
/// later callback for it stale; detach drops the callback without using an old engine.
final class IOSCaptureReplyGate {
  private var pending: (UUID, FlutterResult)?

  func begin(_ reply: @escaping FlutterResult) -> UUID {
    precondition(pending == nil)
    let ticket = UUID()
    pending = (ticket, reply)
    return ticket
  }

  func contains(_ ticket: UUID) -> Bool { pending?.0 == ticket }

  func take(_ ticket: UUID) -> FlutterResult? {
    guard contains(ticket) else { return nil }
    let reply = pending?.1
    pending = nil
    return reply
  }

  func cancel(_ error: FlutterError) {
    let reply = pending?.1
    pending = nil
    reply?(error)
  }

  func detach() { pending = nil }
}

private enum IOSCaptureDebugFailure: Error {
  case unavailable, busy, invalidProfile, noRecording
}

private enum IOSCaptureDebugErrors {
  static func make(_ code: String, _ message: String) -> FlutterError {
    return FlutterError(code: code, message: message, details: nil)
  }

  static func response(_ error: Error) -> FlutterError {
    if let access = error as? IOSCaptureAccessError { return accessResponse(access) }
    if let failure = error as? IOSCaptureDebugFailure { return bridgeResponse(failure) }
    if (error as? IOSCaptureOwnerError) == .busy {
      return make("CAMERA_BUSY", "Capture or clip cleanup is busy.")
    }
    return make("IOS_CAPTURE_FAILED", "Native capture or cleanup failed.")
  }

  private static func accessResponse(_ error: IOSCaptureAccessError) -> FlutterError {
    switch error {
    case .permissionDenied, .permissionRequired:
      return make("CAMERA_PERMISSION", "Camera permission is required.")
    case .foregroundRequired:
      return make("CAPTURE_INACTIVE", "Capture requires an active foreground scene.")
    case .permissionBusy:
      return make("CAMERA_BUSY", "Camera permission request is pending.")
    }
  }

  private static func bridgeResponse(_ error: IOSCaptureDebugFailure) -> FlutterError {
    switch error {
    case .invalidProfile:
      return make("INVALID_CAPTURE_PROFILE", "A fixed native capture profile is required.")
    case .noRecording:
      return make("NO_RECORDING", "No recording is available.")
    case .busy:
      return make("CAMERA_BUSY", "Capture or clip cleanup is busy.")
    case .unavailable:
      return make("IOS_CAPTURE_UNAVAILABLE", "Native capture storage is unavailable.")
    }
  }
}

/// Engine-local main-thread API. It owns no video bytes; all capture and clip
/// operations are dispatched to the process owner with this engine's client ID.
final class IOSCaptureDebugSession: NativeClipExportSource {
  private enum Phase { case idle, selected, permission, starting, recording, collecting, collected, discarding, retaining, retained, releasing, disposing, detached }
  private let owner: IOSCaptureOwner
  private let access: IOSCaptureForegroundAccess
  private let readScope: IOSVideoReadScope
  private let exportStaging: IOSCaptureExportStaging
  private let client = UUID()
  private let replies = IOSCaptureReplyGate()
  private var phase = Phase.idle
  private var selected: IOSFixedCaptureRequest?
  private var accessToken: UUID?
  private var collected: URL?
  private var statusPending = false

  init(owner: IOSCaptureOwner, access: IOSCaptureForegroundAccess,
    readScope: IOSVideoReadScope = IOSVideoReadScope(),
    exportStaging: IOSCaptureExportStaging = .shared
  ) {
    self.owner = owner
    self.access = access
    self.readScope = readScope
    self.exportStaging = exportStaging
  }

  private var canSelect: Bool { phase == .idle || phase == .selected }

  func initialize(_ arguments: Any?, reply: FlutterResult) {
    guard canSelect else { return reply(IOSCaptureDebugErrors.response(IOSCaptureDebugFailure.busy)) }
    guard let request = IOSFixedCaptureRequest(arguments) else {
      return reply(IOSCaptureDebugErrors.response(IOSCaptureDebugFailure.invalidProfile))
    }
    selected = request
    phase = .selected
    reply(nil)
  }

  func permission(_ reply: @escaping FlutterResult) {
    guard canSelect else { return reply(IOSCaptureDebugErrors.response(IOSCaptureDebugFailure.busy)) }
    selected = nil
    let ticket = begin(.permission, reply)
    access.requestPermission { outcome in
      let response: Any = self.permissionResponse(outcome)
      self.finish(ticket, phase: .idle, response: response)
    }
  }

  private func permissionResponse(_ outcome: Result<Void, Error>) -> Any {
    switch outcome {
    case .success: return true
    case .failure(let error):
      if (error as? IOSCaptureAccessError) == .permissionDenied { return false }
      return IOSCaptureDebugErrors.response(error)
    }
  }

  func start(_ reply: @escaping FlutterResult) {
    guard phase == .selected, let request = selected else {
      return reply(IOSCaptureDebugErrors.response(IOSCaptureDebugFailure.invalidProfile))
    }
    do {
      let token = try access.authorizedToken()
      accessToken = token
      enqueueStart(request, token: token, ticket: begin(.starting, reply))
    } catch {
      reply(IOSCaptureDebugErrors.response(error))
    }
  }

  private func enqueueStart(_ request: IOSFixedCaptureRequest, token: UUID, ticket: UUID) {
    owner.queue.async {
      let outcome = Result { try self.owner.start(request, token: token, client: self.client) }
      DispatchQueue.main.async { self.completeStart(ticket, token: token, outcome: outcome) }
    }
  }

  private func completeStart(_ ticket: UUID, token: UUID, outcome: Result<Void, Error>) {
    guard replies.contains(ticket) else { return }
    do {
      try outcome.get()
      try access.requireAuthorized(token)
      finish(ticket, phase: .recording, response: nil)
    } catch {
      // Dispose is queued before any retry; no stale success is published.
      cleanupFailedStart(ticket, error: error)
    }
  }

  private func cleanupFailedStart(_ ticket: UUID, error: Error) {
    phase = .disposing
    disposeAfterDraining { outcome in
      let response = self.cleanupResponse(outcome) ?? IOSCaptureDebugErrors.response(error)
      self.finish(ticket, phase: .idle, response: response)
    }
  }

  /// Read-only snapshot, independent of the single mutation reply ticket.
  func status(_ reply: @escaping FlutterResult) {
    guard phase == .recording else { return reply(IOSCaptureStatus.inactive.rawValue) }
    guard !statusPending else { return reply(IOSCaptureDebugErrors.response(IOSCaptureDebugFailure.busy)) }
    statusPending = true
    owner.queue.async {
      let snapshot = self.owner.status(client: self.client)
      DispatchQueue.main.async { self.completeStatus(snapshot, reply: reply) }
    }
  }

  private func completeStatus(_ snapshot: IOSCaptureStatus, reply: FlutterResult) {
    statusPending = false
    guard phase != .detached else { return }
    reply((phase == .recording ? snapshot : .inactive).rawValue)
  }

  func stop(_ reply: @escaping FlutterResult) {
    guard phase == .recording, let request = selected, let token = accessToken else {
      return reply(IOSCaptureDebugErrors.response(IOSCaptureDebugFailure.noRecording))
    }
    let ticket = begin(.collecting, reply)
    owner.queue.async {
      self.owner.collect(client: self.client) { result in
        let outcome = result.flatMap { self.envelope($0, request: request) }
        DispatchQueue.main.async { self.completeStop(ticket, token: token, outcome: outcome) }
      }
    }
  }

  private typealias ClipResponse = (URL, [String: Any])

  private func envelope(_ clip: IOSOwnedStagedCapture, request: IOSFixedCaptureRequest) -> Result<ClipResponse, Error> {
    let url = clip.capture.video.url
    do {
      return .success((url, try IOSCaptureRecordingEnvelope.make(clip, request: request)))
    } catch {
      return .failure(releaseAfterEnvelopeFailure(url, cause: error))
    }
  }

  private func releaseAfterEnvelopeFailure(_ url: URL, cause: Error) -> Error {
    do {
      try owner.release(url, client: client)
      return cause
    } catch {
      return error
    }
  }

  private func completeStop(_ ticket: UUID, token: UUID, outcome: Result<ClipResponse, Error>) {
    guard replies.contains(ticket) else { return releaseStale(outcome) }
    do {
      let (url, payload) = try outcome.get()
      try access.requireAuthorized(token)
      collected = url
      finish(ticket, phase: .collected, response: payload)
    } catch {
      releaseStale(outcome)
      finish(ticket, phase: .idle, response: IOSCaptureDebugErrors.response(error))
    }
  }

  private func releaseStale(_ outcome: Result<ClipResponse, Error>) {
    guard case .success(let (url, _)) = outcome else { return }
    releaseAfterDraining(url) { _ in }
  }

  private func matchingURL(_ arguments: Any?) -> URL? {
    guard let url = collected, let uri = arguments as? String,
      (try? LocalVideoAsset.url(uri)) == url else { return nil }
    return url
  }

  /// Always complete the native staging callback, including after detach.
  /// The document request owns staged cleanup independently of engine replies.
  func stageClip(_ arguments: Any?, completion: @escaping (Result<StagedFileExport, Error>) -> Void) {
    guard phase == .collected, let url = matchingURL(arguments) else {
      return completion(.failure(IOSCaptureDebugFailure.noRecording))
    }
    guard let ticket = readScope.beginRead() else {
      return completion(.failure(IOSCaptureDebugFailure.busy))
    }
    enqueueStage(url, ticket: ticket, completion: completion)
  }

  private func enqueueStage(_ url: URL, ticket: UUID, completion: @escaping (Result<StagedFileExport, Error>) -> Void) {
    owner.queue.async {
      let outcome = Result {
        try self.owner.stageCollectedClip(url, client: self.client, staging: self.exportStaging)
      }.map(self.exportHandle)
      DispatchQueue.main.async {
        _ = self.readScope.endRead(ticket)
        completion(outcome)
      }
    }
  }

  private func exportHandle(_ lease: IOSCaptureScratchLease) -> StagedFileExport {
    StagedFileExport(url: lease.url) { completion in
      self.owner.queue.async {
        let result = Result { try self.exportStaging.release(lease) }
        DispatchQueue.main.async { completion(result) }
      }
    }
  }

  func discard(_ arguments: Any?, reply: @escaping FlutterResult) {
    guard phase == .collected, let url = matchingURL(arguments) else { return reply(false) }
    let ticket = begin(.discarding, reply)
    releaseAfterDraining(url) { outcome in
      self.completeClipRelease(ticket, recovery: .collected, outcome: outcome)
    }
  }

  func retain(_ arguments: Any?, reply: @escaping FlutterResult) {
    guard phase == .collected, let url = matchingURL(arguments) else { return reply(false) }
    let ticket = begin(.retaining, reply)
    owner.queue.async {
      let outcome = Result { try self.owner.retainPreview(url, client: self.client) }
      DispatchQueue.main.async { self.completeRetain(ticket, outcome: outcome) }
    }
  }

  private func completeRetain(_ ticket: UUID, outcome: Result<Void, Error>) {
    switch outcome {
    case .success: finish(ticket, phase: .retained, response: true)
    case .failure(let error):
      finish(ticket, phase: .collected, response: IOSCaptureDebugErrors.response(error))
    }
  }

  func releasePreview(_ arguments: Any?, reply: @escaping FlutterResult) {
    guard phase == .retained, let url = matchingURL(arguments) else { return reply(false) }
    let ticket = begin(.releasing, reply)
    releaseAfterDraining(url, retained: true) { outcome in
      self.completeClipRelease(ticket, recovery: .retained, outcome: outcome)
    }
  }

  private func completeClipRelease(_ ticket: UUID, recovery: Phase, outcome: Result<Void, Error>) {
    guard replies.contains(ticket) else { return }
    switch outcome {
    case .success:
      collected = nil
      finish(ticket, phase: .idle, response: true)
    case .failure(let error):
      finish(ticket, phase: recovery, response: IOSCaptureDebugErrors.response(error))
    }
  }

  func dispose(_ reply: @escaping FlutterResult) {
    guard phase != .disposing && phase != .detached else {
      return reply(IOSCaptureDebugErrors.response(IOSCaptureDebugFailure.busy))
    }
    if phase == .retaining || phase == .retained || phase == .releasing { return reply(nil) }
    replies.cancel(IOSCaptureDebugErrors.make("CAPTURE_CANCELLED", "Capture was cancelled."))
    let ticket = begin(.disposing, reply)
    disposeAfterDraining { outcome in self.completeDispose(ticket, outcome: outcome) }
  }

  private func completeDispose(_ ticket: UUID, outcome: Result<Void, Error>) {
    guard replies.contains(ticket) else { return }
    collected = nil
    finish(ticket, phase: .idle, response: cleanupResponse(outcome))
  }

  private func cleanupResponse(_ outcome: Result<Void, Error>) -> FlutterError? {
    if case .failure(let error) = outcome { return IOSCaptureDebugErrors.response(error) }
    return nil
  }

  func detach() {
    guard phase != .detached else { return }
    phase = .detached
    replies.detach()
    readScope.detach()
    disposeAfterDraining(detaching: true) { _ in }
  }

  private func disposeAfterDraining(detaching: Bool = false, _ completion: @escaping (Result<Void, Error>) -> Void) {
    readScope.quiesce { drained in
      self.owner.queue.async {
        self.disposeOwned(detaching: detaching) { outcome in
          DispatchQueue.main.async {
            drained()
            completion(outcome)
          }
        }
      }
    }
  }

  private func disposeOwned(detaching: Bool, completion: @escaping (Result<Void, Error>) -> Void) {
    if detaching { owner.detachClient(client, completion) }
    else { owner.dispose(client: client, completion) }
  }

  private func releaseAfterDraining(_ url: URL, retained: Bool = false, completion: @escaping (Result<Void, Error>) -> Void) {
    readScope.quiesce { drained in
      self.owner.queue.async {
        let outcome = Result { try self.releaseOwned(url, retained: retained) }
        DispatchQueue.main.async {
          drained()
          completion(outcome)
        }
      }
    }
  }

  private func releaseOwned(_ url: URL, retained: Bool) throws {
    if retained { try owner.releasePreview(url, client: client) }
    else { try owner.release(url, client: client) }
  }

  private func begin(_ next: Phase, _ reply: @escaping FlutterResult) -> UUID {
    phase = next
    return replies.begin(reply)
  }

  private func finish(_ ticket: UUID, phase next: Phase, response: Any?) {
    guard let reply = replies.take(ticket) else { return }
    phase = next
    if next == .idle {
      selected = nil
      accessToken = nil
    }
    reply(response)
  }
}

/// Registered only in debug builds. Preview release and detach wait for
/// admitted inspection/preview workers before releasing the exact lease.
final class IOSCaptureDebugChannel: NSObject, FlutterPlugin {
  private let readScope: IOSVideoReadScope
  private let session: IOSCaptureDebugSession?
  private weak var reportExport: SavedReportExportChannel?

  private init(readScope: IOSVideoReadScope, reportExport: SavedReportExportChannel?) {
    self.readScope = readScope
    self.reportExport = reportExport
    self.session = IOSCaptureOwner.shared.map {
      IOSCaptureDebugSession(owner: $0, access: IOSCaptureForegroundAccess.shared, readScope: readScope)
    }
    super.init()
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    register(with: registrar, readScope: IOSVideoReadScope())
  }

  static func register(with registrar: FlutterPluginRegistrar, readScope: IOSVideoReadScope,
    reportExport: SavedReportExportChannel? = nil
  ) {
    let channel = FlutterMethodChannel(name: "pacelens/high_speed_camera", binaryMessenger: registrar.messenger())
    let plugin = IOSCaptureDebugChannel(readScope: readScope, reportExport: reportExport)
    registrar.addMethodCallDelegate(plugin, channel: channel)
    registrar.publish(plugin)
    reportExport?.register(messenger: registrar.messenger(), clipSource: plugin.session)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    dispatchPrecondition(condition: .onQueue(.main))
    if call.method == "getSupportedProfiles" { return result(IOSCaptureCatalog.profiles()) }
    guard let session = session else {
      return result(IOSCaptureDebugErrors.response(IOSCaptureDebugFailure.unavailable))
    }
    dispatch(call, session: session, result: result)
  }

  private func dispatch(_ call: FlutterMethodCall, session: IOSCaptureDebugSession, result: @escaping FlutterResult) {
    switch call.method {
    case "initialize": session.initialize(call.arguments, reply: result)
    case "requestRecordingPermission": session.permission(result)
    case "startRecording": session.start(result)
    case "getRecordingStatus": session.status(result)
    case "stopRecording": session.stop(result)
    case "discardRecording": session.discard(call.arguments, reply: result)
    case "retainRecordingForPreview": session.retain(call.arguments, reply: result)
    case "releasePreviewRecording": session.releasePreview(call.arguments, reply: result)
    case "dispose": session.dispose(result)
    default: result(FlutterMethodNotImplemented)
    }
  }

  func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    if Thread.isMainThread {
      detachSession()
    } else {
      DispatchQueue.main.async { self.detachSession() }
    }
  }

  private func detachSession() {
    if let session { reportExport?.detachFileExportOwner(session) }
    readScope.detach()
    session?.detach()
  }
}
#endif
