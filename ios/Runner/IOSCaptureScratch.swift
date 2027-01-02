import Darwin
import Foundation

enum IOSCaptureScratchError: Error, Equatable {
  case busy, unavailable, insufficientSpace, staleLease, unexpectedEntry, invalidSize
}

struct IOSCaptureScratchLease: Equatable {
  fileprivate let directory: URL
  var url: URL { directory.appendingPathComponent("clip.mp4", isDirectory: false) }
}

/// Single process-scoped capture owner; serialize calls on its background queue.
/// The lease remains active through staged verification and preview retention.
/// Never pass imported or explicitly saved media to this store.
final class IOSCaptureScratch {
  static let maximumFileBytes: Int64 = 128 * 1024 * 1024
  static let minimumFreeBytes: Int64 = 256 * 1024 * 1024
  static let shared: IOSCaptureScratch? = FileManager.default.urls(for: .cachesDirectory,
    in: .userDomainMask).first.map { IOSCaptureScratch(cacheDirectory: $0) }

  private let root: URL
  private let availableBytes: (URL) throws -> Int64
  private let files = FileManager.default
  private var recovered = false
  private var active: IOSCaptureScratchLease?

  init(cacheDirectory: URL, availableBytes: @escaping (URL) throws -> Int64 = IOSCaptureScratch.freeBytes) {
    root = cacheDirectory.appendingPathComponent("pacelens-ios-native-capture", isDirectory: true)
    self.availableBytes = availableBytes
  }

  static func freeBytes(_ directory: URL) throws -> Int64 {
    let fresh = URL(fileURLWithPath: directory.path, isDirectory: true)
    let values = try fresh.resourceValues(forKeys: [.volumeAvailableCapacityKey])
    guard let capacity = values.volumeAvailableCapacity, capacity >= 0 else {
      throw IOSCaptureScratchError.unavailable
    }
    return Int64(capacity)
  }

  func reserve() throws -> IOSCaptureScratchLease {
    guard active == nil else { throw IOSCaptureScratchError.busy }
    try ensureRoot()
    if !recovered { try recoverOrphans() }
    guard try availableBytes(root) >= Self.minimumFreeBytes else {
      throw IOSCaptureScratchError.insufficientSpace
    }
    let lease = IOSCaptureScratchLease(directory: root.appendingPathComponent(
      "capture-\(UUID().uuidString)", isDirectory: true))
    try createExclusiveDirectory(lease.directory)
    active = lease
    return lease
  }

  private func createExclusiveDirectory(_ directory: URL) throws {
    let result = directory.withUnsafeFileSystemRepresentation { path in
      path.map { Darwin.mkdir($0, 0o700) } ?? -1
    }
    guard result == 0 else { throw IOSCaptureScratchError.unavailable }
  }

  private func ensureRoot() throws {
    if !files.fileExists(atPath: root.path) {
      try files.createDirectory(at: root, withIntermediateDirectories: false,
        attributes: [.posixPermissions: 0o700])
    }
    try requireDirectory(root)
  }

  private func recoverOrphans() throws {
    let entries = try files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
    for entry in entries where Self.isCaptureDirectoryName(entry.lastPathComponent) {
      try clean(IOSCaptureScratchLease(directory: entry))
    }
    recovered = true
  }

  static func isCaptureDirectoryName(_ name: String) -> Bool {
    guard name.hasPrefix("capture-"),
      let id = UUID(uuidString: String(name.dropFirst("capture-".count))) else { return false }
    return name == "capture-\(id.uuidString)"
  }

  /// Call periodically from the owner, not every high-FPS sample. A missing
  /// or empty file is allowed while the writer starts. This is not a hard cap.
  func checkGrowingFile(_ lease: IOSCaptureScratchLease) throws {
    try requireActive(lease)
    try requireDirectory(lease.directory)
    if files.fileExists(atPath: lease.url.path) { _ = try Self.checkedFileSize(lease.url) }
  }

  /// Before file handoff; size is not evidence of valid media or cadence.
  func validateFinalizedFile(_ lease: IOSCaptureScratchLease) throws -> Int64 {
    try requireActive(lease)
    try requireDirectory(lease.directory)
    let size = try Self.checkedFileSize(lease.url)
    guard size > 0 else { throw IOSCaptureScratchError.invalidSize }
    return size
  }

  static func checkedFileSize(_ url: URL) throws -> Int64 {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    guard attributes[.type] as? FileAttributeType == .typeRegular,
      let size = (attributes[.size] as? NSNumber)?.int64Value,
      size >= 0, size <= Self.maximumFileBytes else { throw IOSCaptureScratchError.invalidSize }
    return size
  }

  /// Call after writer termination (or preview release). Failed cleanup keeps
  /// the lease active for retry; a stale lease can never delete another clip.
  func release(_ lease: IOSCaptureScratchLease) throws {
    guard active == lease else { throw IOSCaptureScratchError.staleLease }
    if files.fileExists(atPath: root.path) {
      try requireDirectory(root)
      try clean(lease)
    }
    active = nil
  }

  private func requireActive(_ lease: IOSCaptureScratchLease) throws {
    guard active == lease else { throw IOSCaptureScratchError.staleLease }
    try requireDirectory(root)
  }

  private func requireDirectory(_ url: URL) throws {
    let attributes = try files.attributesOfItem(atPath: url.path)
    guard attributes[.type] as? FileAttributeType == .typeDirectory else {
      throw IOSCaptureScratchError.unexpectedEntry
    }
  }

  private func clean(_ lease: IOSCaptureScratchLease) throws {
    guard files.fileExists(atPath: lease.directory.path) else { return }
    try requireDirectory(lease.directory)
    let entries = try files.contentsOfDirectory(at: lease.directory, includingPropertiesForKeys: nil)
    guard entries.count <= 1, entries.allSatisfy({ $0.lastPathComponent == lease.url.lastPathComponent })
      else { throw IOSCaptureScratchError.unexpectedEntry }
    if !entries.isEmpty { try removeOwnedFile(lease.url) }
    try removeEmptyDirectory(lease.directory)
  }

  private func removeOwnedFile(_ url: URL) throws {
    let attributes = try files.attributesOfItem(atPath: url.path)
    guard attributes[.type] as? FileAttributeType == .typeRegular else {
      throw IOSCaptureScratchError.unexpectedEntry
    }
    try files.removeItem(at: url)
  }

  // Unlike recursive removeItem, rmdir refuses a newly nonempty directory.
  private func removeEmptyDirectory(_ url: URL) throws {
    let result = url.withUnsafeFileSystemRepresentation { path in
      path.map { Darwin.rmdir($0) } ?? -1
    }
    guard result == 0 else { throw IOSCaptureScratchError.unavailable }
  }
}

#if DEBUG
/// Serialized by the capture owner queue. The independent temporary lease can
/// outlive the source clip while a document picker exports its own copy.
final class IOSCaptureExportStaging {
  static let shared = IOSCaptureExportStaging(scratch: IOSCaptureScratch(
    cacheDirectory: FileManager.default.temporaryDirectory))

  private let scratch: IOSCaptureScratch
  private var failedLease: IOSCaptureScratchLease?
  private var stagedLease: IOSCaptureScratchLease?

  init(scratch: IOSCaptureScratch) { self.scratch = scratch }

  func stage(_ source: URL, expectedBytes: Int64) throws -> IOSCaptureScratchLease {
    try recoverFailedStage()
    try Self.requireSize(source, expectedBytes)
    let lease = try scratch.reserve()
    do {
      try IOSExactFileCopy.copy(source, to: lease.url, expectedBytes: expectedBytes)
      try Self.requireSize(source, expectedBytes)
      guard try scratch.validateFinalizedFile(lease) == expectedBytes else {
        throw IOSCaptureScratchError.invalidSize
      }
      stagedLease = lease
      return lease
    } catch {
      throw cleanupFailure(lease, cause: error)
    }
  }

  func release(_ lease: IOSCaptureScratchLease) throws {
    guard stagedLease == lease else { throw IOSCaptureScratchError.staleLease }
    stagedLease = nil
    failedLease = lease
    try recoverFailedStage()
  }

  private func recoverFailedStage() throws {
    guard let lease = failedLease else { return }
    try scratch.release(lease)
    failedLease = nil
  }

  private func cleanupFailure(_ lease: IOSCaptureScratchLease, cause: Error) -> Error {
    failedLease = lease
    do {
      try recoverFailedStage()
      return cause
    } catch {
      return IOSCaptureRunError.cleanupFailed(cause: cause, cleanup: error)
    }
  }

  private static func requireSize(_ url: URL, _ expected: Int64) throws {
    guard expected > 0, try IOSCaptureScratch.checkedFileSize(url) == expected else {
      throw IOSCaptureScratchError.invalidSize
    }
  }

}

/// Shared bounded streaming transfer for private debug exports.
enum IOSExactFileCopy {
  static func copy(_ source: URL, to destination: URL, expectedBytes: Int64) throws {
    guard expectedBytes > 0 else { throw IOSCaptureScratchError.invalidSize }
    guard let input = InputStream(url: source),
      let output = OutputStream(url: destination, append: false) else {
      throw IOSCaptureScratchError.unavailable
    }
    input.open()
    defer { input.close() }
    output.open()
    defer { output.close() }
    try transfer(input, output, expectedBytes: expectedBytes)
  }

  private static func transfer(_ input: InputStream, _ output: OutputStream, expectedBytes: Int64) throws {
    var buffer = [UInt8](repeating: 0, count: 64 * 1024)
    var remaining = expectedBytes
    while remaining > 0 {
      let limit = min(buffer.count, Int(remaining))
      let count = input.read(&buffer, maxLength: limit)
      guard count > 0 else { throw IOSCaptureScratchError.invalidSize }
      try write(buffer, count: count, to: output)
      remaining -= Int64(count)
    }
    guard input.read(&buffer, maxLength: 1) == 0 else {
      throw IOSCaptureScratchError.invalidSize
    }
    guard output.streamError == nil else { throw IOSCaptureScratchError.unavailable }
  }

  private static func write(_ buffer: [UInt8], count: Int, to output: OutputStream) throws {
    try buffer.withUnsafeBufferPointer { bytes in
      guard let start = bytes.baseAddress else { throw IOSCaptureScratchError.unavailable }
      var offset = 0
      while offset < count {
        let written = output.write(start.advanced(by: offset), maxLength: count - offset)
        guard written > 0 else { throw IOSCaptureScratchError.unavailable }
        offset += written
      }
    }
  }
}
#endif
