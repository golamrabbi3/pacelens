import AVFoundation
import Foundation
import UIKit

enum IOSCaptureAccessError: Error, Equatable {
  case foregroundRequired, permissionRequired, permissionDenied, permissionBusy
}

/// A short-lived active-scene generation. Lock covers only scalar state;
/// no UIKit, camera or owner calls take place while holding it.
final class IOSCaptureForegroundEpoch {
  private let lock = NSLock()
  private var scene: ObjectIdentifier?
  private var generation: UUID?

  /// Returns whether another active scene was replaced.
  @discardableResult
  func activate(_ id: ObjectIdentifier) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard scene != id else { return false }
    let replaced = scene != nil
    scene = id
    generation = UUID()
    return replaced
  }

  @discardableResult
  func deactivate(_ id: ObjectIdentifier) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard scene == id else { return false }
    scene = nil
    generation = nil
    return true
  }

  var token: UUID? {
    lock.lock()
    defer { lock.unlock() }
    return generation
  }

  func permits(_ candidate: UUID?) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return candidate != nil && candidate == generation
  }
}

/// Process-wide foreground and video permission admission. Permission
/// completion never starts a recording or restores an invalidated token.
final class IOSCaptureForegroundAccess {
  static let shared = IOSCaptureForegroundAccess()
  private let epoch: IOSCaptureForegroundEpoch
  private let status: () -> AVAuthorizationStatus
  private let request: (@escaping (Bool) -> Void) -> Void
  private var observers: [NSObjectProtocol] = []
  private var permissionPending = false

  init(epoch: IOSCaptureForegroundEpoch = IOSCaptureForegroundEpoch(),
    status: @escaping () -> AVAuthorizationStatus = { AVCaptureDevice.authorizationStatus(for: .video) },
    request: @escaping (@escaping (Bool) -> Void) -> Void = {
      AVCaptureDevice.requestAccess(for: .video, completionHandler: $0)
    }
  ) {
    self.epoch = epoch
    self.status = status
    self.request = request
  }

  /// Install before the first scene activation. The app declares single-scene
  /// support; replacement still invalidates the preceding generation.
  func install() {
    dispatchPrecondition(condition: .onQueue(.main))
    guard observers.isEmpty else { return }
    observe(UIScene.didActivateNotification) { access, scene in
      if access.epoch.activate(ObjectIdentifier(scene)) { access.cancelUncollected() }
    }
    observe(UIScene.willDeactivateNotification) { access, scene in access.deactivate(scene) }
    observe(UIScene.didEnterBackgroundNotification) { access, scene in access.deactivate(scene) }
    observe(UIScene.didDisconnectNotification) { access, scene in access.deactivate(scene) }
  }

  private func observe(_ name: Notification.Name,
    action: @escaping (IOSCaptureForegroundAccess, UIWindowScene) -> Void
  ) {
    observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
      [weak self] note in
      guard let self = self, let scene = note.object as? UIWindowScene else { return }
      action(self, scene)
    })
  }

  private func deactivate(_ scene: UIWindowScene) {
    if epoch.deactivate(ObjectIdentifier(scene)) { cancelUncollected() }
  }

  private func cancelUncollected() {
    guard let owner = IOSCaptureOwner.shared else { return }
    owner.queue.async { owner.cancelUncollected() }
  }

  /// Obtain only from an explicit foreground action, after permission grant.
  func authorizedToken() throws -> UUID {
    dispatchPrecondition(condition: .onQueue(.main))
    guard let token = epoch.token else { throw IOSCaptureAccessError.foregroundRequired }
    try requireAuthorized(token)
    return token
  }

  /// Safe to recheck on the owner queue before and after blocking calls.
  func requireAuthorized(_ token: UUID?) throws {
    guard epoch.permits(token) else { throw IOSCaptureAccessError.foregroundRequired }
    try requirePermission()
    guard epoch.permits(token) else { throw IOSCaptureAccessError.foregroundRequired }
  }

  private func requirePermission() throws {
    switch status() {
    case .authorized: return
    case .notDetermined: throw IOSCaptureAccessError.permissionRequired
    default: throw IOSCaptureAccessError.permissionDenied
    }
  }

  /// The future channel calls this only from an explicit user action. The
  /// result describes permission, not foreground activity or capture success.
  func requestPermission(_ completion: @escaping (Result<Void, Error>) -> Void) {
    dispatchPrecondition(condition: .onQueue(.main))
    guard epoch.token != nil else {
      return completion(.failure(IOSCaptureAccessError.foregroundRequired))
    }
    guard !permissionPending else { return completion(.failure(IOSCaptureAccessError.permissionBusy)) }
    guard status() == .notDetermined else { return completion(Result { try requirePermission() }) }
    permissionPending = true
    request { _ in
      DispatchQueue.main.async { self.completePermission(completion) }
    }
  }

  private func completePermission(_ completion: (Result<Void, Error>) -> Void) {
    permissionPending = false
    completion(Result { try requirePermission() })
  }

  deinit {
    observers.forEach { NotificationCenter.default.removeObserver($0) }
  }
}
