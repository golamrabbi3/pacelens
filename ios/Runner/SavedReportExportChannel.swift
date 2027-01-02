import Flutter
import UIKit

/// Stages only the single bounded report requested by the user, not source media.
struct SavedReportStaging {
  static let maxBytes = 256 * 1024

  private enum StagingError: Error { case invalidSize }

  let directory: URL

  init(directory: URL = FileManager.default.temporaryDirectory
    .appendingPathComponent("PaceLensReportExport", isDirectory: true)) {
    self.directory = directory
  }

  var file: URL { directory.appendingPathComponent("PaceLens-report.json") }

  func stage(_ data: Data) throws -> URL {
    guard !data.isEmpty, data.count <= Self.maxBytes else {
      throw StagingError.invalidSize
    }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try data.write(to: file, options: [.atomic, .completeFileProtection])
    return file
  }

  func remove() {
    // Only the app-owned staging file, never the selected destination.
    try? FileManager.default.removeItem(at: file)
  }
}

/// Independently staged native file held until document picker cleanup.
struct StagedFileExport {
  let url: URL
  let release: (@escaping (Result<Void, Error>) -> Void) -> Void
}

protocol NativeClipExportSource: AnyObject {
  func stageClip(_ arguments: Any?, completion: @escaping (Result<StagedFileExport, Error>) -> Void)
}

/// Main-thread request lifetime. Keep the slot until the staged file has
/// actually been released, even if the engine can no longer receive a reply.
final class NativeFileExportRequest {
  let source: NativeClipExportSource
  let stagingFailureCode: String
  private let cleanupFailureCode: String
  var staged: StagedFileExport?
  private(set) var interruption: FlutterError?
  private var reply: FlutterResult?
  private var finishing = false
  private var completed = false

  init(source: NativeClipExportSource, stagingFailureCode: String = "CLIP_STAGING_FAILED",
       cleanupFailureCode: String = "CLIP_EXPORT_CLEANUP_FAILED", reply: @escaping FlutterResult) {
    self.source = source
    self.stagingFailureCode = stagingFailureCode
    self.cleanupFailureCode = cleanupFailureCode
    self.reply = reply
  }

  func interrupt(_ error: FlutterError, detached: Bool) {
    interruption = error
    if detached { reply = nil }
  }

  func finish(_ outcome: Any, completed: @escaping () -> Void) {
    guard !finishing else { return }
    finishing = true
    let finish: (Result<Void, Error>) -> Void = { cleanup in
      guard !self.completed else { return }
      self.completed = true
      let callback = self.reply
      self.reply = nil
      completed()
      callback?(self.response(outcome, cleanup: cleanup))
    }
    if let staged { staged.release(finish) }
    else { finish(.success(())) }
  }

  private func response(_ outcome: Any, cleanup: Result<Void, Error>) -> Any {
    if case .failure = cleanup {
      return FlutterError(code: cleanupFailureCode, message: nil, details: nil)
    }
    if let interruption { return interruption }
    return outcome
  }
}

private final class PreviewRecoveryRequest {
  let owner: NativeClipExportSource
  var reply: FlutterResult?

  init(owner: NativeClipExportSource, reply: @escaping FlutterResult) {
    self.owner = owner
    self.reply = reply
  }
}

final class SavedReportExportChannel: NSObject, UIDocumentPickerDelegate,
  UIAdaptivePresentationControllerDelegate {
  private let staging = SavedReportStaging()
  #if DEBUG
  private let archiveStaging = IOSPreviewArchiveStaging()
  #endif
  private var pending: FlutterResult?
  private var fileRequest: NativeFileExportRequest?
  private var recovery: PreviewRecoveryRequest?
  private var busy: Bool { pending != nil || fileRequest != nil || recovery != nil }
  private var activePicker: UIDocumentPickerViewController?
  private weak var activeScene: UIWindowScene?

  override init() {
    super.init()
    NotificationCenter.default.addObserver(
      self, selector: #selector(sceneDisconnected(_:)),
      name: UIScene.didDisconnectNotification, object: nil
    )
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  @objc private func sceneDisconnected(_ notification: Notification) {
    guard let scene = notification.object as? UIWindowScene,
          activeScene === scene else { return }
    if let request = fileRequest { interruptFile(request, detached: false) }
    else { finish(error("EXPORT_INTERRUPTED")) }
  }

  func register(messenger: FlutterBinaryMessenger, clipSource: NativeClipExportSource? = nil) {
    if !busy { staging.remove() }
    FlutterMethodChannel(name: "pacelens/report_export", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self, weak clipSource] call, result in
        guard let self else {
          result(FlutterError(code: "EXPORT_UNAVAILABLE", message: nil, details: nil))
          return
        }
        self.handle(call, clipSource: clipSource, result: result)
      }
  }

  private func handle(_ call: FlutterMethodCall, clipSource: NativeClipExportSource?, result: @escaping FlutterResult) {
    switch call.method {
    case "saveJsonReport":
      guard !busy else { return result(error("EXPORT_BUSY")) }
      export(call.arguments, result: result)
    case "saveNativeDebugClip":
      guard let clipSource else { return result(FlutterMethodNotImplemented) }
      guard !busy else { return result(error("EXPORT_BUSY")) }
      exportClip(call.arguments, source: clipSource, result: result)
    case "saveDebugPreviewArchive":
      exportArchiveIfAvailable(call.arguments, owner: clipSource, result: result)
    case "recoverDebugPreviewCache":
      recoverPreviewCache(owner: clipSource, result: result)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func recoverPreviewCache(owner: NativeClipExportSource?, result: @escaping FlutterResult) {
    #if DEBUG
    guard let owner else { return result(error("EXPORT_UNAVAILABLE")) }
    guard !busy else { return result(error("EXPORT_BUSY")) }
    let request = PreviewRecoveryRequest(owner: owner, reply: result)
    recovery = request
    archiveStaging.recover { self.finishRecovery(request, outcome: $0) }
    #else
    result(error("UNSUPPORTED_EXPORT"))
    #endif
  }

  private func finishRecovery(_ request: PreviewRecoveryRequest, outcome: Result<Void, Error>) {
    guard recovery === request else { return }
    recovery = nil
    switch outcome {
    case .success: request.reply?(true)
    case .failure: request.reply?(error("PREVIEW_CACHE_RECOVERY_FAILED"))
    }
  }

  private func exportArchiveIfAvailable(_ arguments: Any?, owner: NativeClipExportSource?,
                                        result: @escaping FlutterResult) {
    #if DEBUG
    guard let owner else { return result(error("EXPORT_UNAVAILABLE")) }
    guard !busy else { return result(error("EXPORT_BUSY")) }
    guard let presenter = presentationHost(), let scene = presenter.viewIfLoaded?.window?.windowScene else {
      return result(error("PICKER_UNAVAILABLE"))
    }
    let request = NativeFileExportRequest(source: owner, stagingFailureCode: "ARCHIVE_UNAVAILABLE",
      cleanupFailureCode: "ARCHIVE_EXPORT_CLEANUP_FAILED", reply: result)
    fileRequest = request
    activeScene = scene
    archiveStaging.stage(arguments) { self.completeStage(request, outcome: $0) }
    #else
    result(error("UNSUPPORTED_EXPORT"))
    #endif
  }

  private func exportClip(_ arguments: Any?, source: NativeClipExportSource, result: @escaping FlutterResult) {
    guard let presenter = presentationHost(), let scene = presenter.viewIfLoaded?.window?.windowScene else {
      return result(error("PICKER_UNAVAILABLE"))
    }
    let request = NativeFileExportRequest(source: source, reply: result)
    fileRequest = request
    activeScene = scene
    source.stageClip(arguments) { self.completeStage(request, outcome: $0) }
  }

  private func completeStage(_ request: NativeFileExportRequest, outcome: Result<StagedFileExport, Error>) {
    switch outcome {
    case .success(let staged):
      request.staged = staged
      presentFile(request, file: staged.url)
    case .failure:
      finishFile(request, outcome: error(request.stagingFailureCode))
    }
  }

  private func presentFile(_ request: NativeFileExportRequest, file: URL) {
    guard request.interruption == nil, let presenter = presentationHost(),
      let scene = activeScene, presenter.viewIfLoaded?.window?.windowScene === scene else {
      return finishFile(request, outcome: error("PICKER_UNAVAILABLE"))
    }
    showPicker(file, from: presenter)
  }

  func detachFileExportOwner(_ source: NativeClipExportSource) {
    if recovery?.owner === source { recovery?.reply = nil }
    guard let request = fileRequest, request.source === source else { return }
    interruptFile(request, detached: true)
  }

  private func interruptFile(_ request: NativeFileExportRequest, detached: Bool) {
    request.interrupt(error("EXPORT_INTERRUPTED"), detached: detached)
    guard let picker = activePicker else { return }
    activePicker = nil
    dismissFilePicker(picker) {
      self.finishFile(request, outcome: self.error("EXPORT_INTERRUPTED"))
    }
  }

  private func dismissFilePicker(_ picker: UIDocumentPickerViewController, completed: @escaping () -> Void) {
    guard picker.presentingViewController != nil else { return completed() }
    if picker.isBeingDismissed, let coordinator = picker.transitionCoordinator,
       coordinator.animate(alongsideTransition: nil, completion: { context in
         if context.isCancelled { picker.dismiss(animated: false, completion: completed) }
         else { completed() }
       }) { return }
    picker.dismiss(animated: false, completion: completed)
  }

  private func finishFile(_ request: NativeFileExportRequest, outcome: Any) {
    guard fileRequest === request else { return }
    activePicker = nil
    activeScene = nil
    request.finish(outcome) { self.fileRequest = nil }
  }

  private func export(_ arguments: Any?, result: @escaping FlutterResult) {
    guard let data = (arguments as? FlutterStandardTypedData)?.data,
          !data.isEmpty, data.count <= SavedReportStaging.maxBytes else {
      result(error("INVALID_REPORT"))
      return
    }
    guard let presenter = presentationHost() else {
      result(error("PICKER_UNAVAILABLE"))
      return
    }
    present(data, from: presenter, result: result)
  }

  private func presentationHost() -> UIViewController? {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .filter { $0.activationState == .foregroundActive }
      .flatMap { $0.windows }
      .filter { $0.isKeyWindow }
    guard windows.count == 1, let root = windows.first?.rootViewController,
          root.viewIfLoaded?.window != nil, root.presentedViewController == nil,
          !root.isBeingDismissed, !root.isBeingPresented else { return nil }
    return root
  }

  private func present(_ data: Data, from presenter: UIViewController, result: @escaping FlutterResult) {
    do {
      let file = try staging.stage(data)
      pending = result
      showPicker(file, from: presenter)
    } catch {
      staging.remove()
      result(self.error("STAGING_FAILED"))
    }
  }

  private func showPicker(_ file: URL, from presenter: UIViewController) {
    let picker = documentPicker(file)
    picker.delegate = self
    activePicker = picker
    activeScene = presenter.viewIfLoaded?.window?.windowScene
    presenter.present(picker, animated: true)
    picker.presentationController?.delegate = self
  }

  private func documentPicker(_ file: URL) -> UIDocumentPickerViewController {
    if #available(iOS 14.0, *) {
      return UIDocumentPickerViewController(forExporting: [file], asCopy: true)
    }
    return UIDocumentPickerViewController(url: file, in: .exportToService)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard activePicker === controller else { return }
    if urls.count == 1 { finish(true) }
    else { finish(error("INVALID_DESTINATION")) }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    guard activePicker === controller else { return }
    finish(false)
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    guard activePicker === presentationController.presentedViewController else { return }
    finish(false)
  }

  private func finish(_ outcome: Any) {
    if let request = fileRequest { return finishFile(request, outcome: outcome) }
    guard let result = pending else { return }
    pending = nil
    activePicker = nil
    activeScene = nil
    staging.remove()
    result(outcome)
  }

  private func error(_ code: String) -> FlutterError {
    FlutterError(code: code, message: nil, details: nil)
  }
}
