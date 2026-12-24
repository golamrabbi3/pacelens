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

final class SavedReportExportChannel: NSObject, UIDocumentPickerDelegate,
  UIAdaptivePresentationControllerDelegate {
  private let staging = SavedReportStaging()
  private var pending: FlutterResult?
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
    finish(error("EXPORT_INTERRUPTED"))
  }

  func register(messenger: FlutterBinaryMessenger) {
    if pending == nil { staging.remove() }
    FlutterMethodChannel(name: "pacelens/report_export", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard let self else {
          result(FlutterError(code: "EXPORT_UNAVAILABLE", message: nil, details: nil))
          return
        }
        self.handle(call, result: result)
      }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "saveJsonReport" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard pending == nil else {
      result(error("EXPORT_BUSY"))
      return
    }
    export(call.arguments, result: result)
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
      showPicker(file, from: presenter, result: result)
    } catch {
      staging.remove()
      result(self.error("STAGING_FAILED"))
    }
  }

  private func showPicker(_ file: URL, from presenter: UIViewController, result: @escaping FlutterResult) {
    let picker = documentPicker(file)
    picker.delegate = self
    pending = result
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
