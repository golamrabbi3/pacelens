import Foundation

/// Shared admission fence across inspection/preview handlers and engines.
/// All bookkeeping is main-queue only. Cleanup runs off-main and must
/// return its completion to the main queue before admitting another reader.
final class IOSVideoReadBarrier {
  static let shared = IOSVideoReadBarrier()

  private var readers = Set<UUID>()
  private var cleanups = Set<UUID>()
  private var waiting: [() -> Void] = []

  func beginRead() -> UUID? {
    checkMain()
    guard cleanups.isEmpty else { return nil }
    let ticket = UUID()
    readers.insert(ticket)
    return ticket
  }

  func endRead(_ ticket: UUID) {
    checkMain()
    guard readers.remove(ticket) != nil else { return }
    drain()
  }

  /// Close admission before scheduling cleanup. Every already-admitted
  /// reader must return from its worker/autoreleasepool before cleanup starts.
  func quiesce(_ cleanup: @escaping (@escaping () -> Void) -> Void) {
    checkMain()
    let ticket = UUID()
    cleanups.insert(ticket)
    waiting.append { cleanup { self.completeCleanup(ticket) } }
    drain()
  }

  private func drain() {
    guard readers.isEmpty else { return }
    let ready = waiting
    waiting.removeAll()
    ready.forEach { $0() }
  }

  private func completeCleanup(_ ticket: UUID) {
    checkMain()
    cleanups.remove(ticket)
  }

  private func checkMain() {
    dispatchPrecondition(condition: .onQueue(.main))
  }
}

/// Engine-local reply lifetime, separate from physical reader lifetime.
/// Detachment suppresses results but never drops a live reader reservation.
final class IOSVideoReadScope {
  private let barrier: IOSVideoReadBarrier
  private var detached = false

  init(barrier: IOSVideoReadBarrier = .shared) {
    self.barrier = barrier
  }

  func beginRead() -> UUID? {
    dispatchPrecondition(condition: .onQueue(.main))
    return detached ? nil : barrier.beginRead()
  }

  /// Only call after the worker has returned and released native reader references.
  func endRead(_ ticket: UUID) -> Bool {
    dispatchPrecondition(condition: .onQueue(.main))
    barrier.endRead(ticket)
    return !detached
  }

  func quiesce(_ cleanup: @escaping (@escaping () -> Void) -> Void) {
    barrier.quiesce(cleanup)
  }

  func detach() {
    dispatchPrecondition(condition: .onQueue(.main))
    detached = true
  }
}
