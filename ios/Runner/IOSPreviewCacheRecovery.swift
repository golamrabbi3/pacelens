import Darwin
import Foundation

#if DEBUG
enum IOSPreviewCacheLayout {
  static let archiveName = "PaceLens-preview.tar"
  static let nativePrefix = "pacelens-native-preview-"

  static func isBundle(_ name: String) -> Bool { matches(name, prefix: "pacelens-preview-") }
  static func isTransfer(_ name: String) -> Bool { matches(name, prefix: "transfer-") }

  private static func matches(_ name: String, prefix: String) -> Bool {
    guard name.hasPrefix(prefix) else { return false }
    let suffix = String(name.dropFirst(prefix.count))
    return suffix.range(of: #"\A[A-Za-z0-9_-]{1,64}\z"#, options: .regularExpression) != nil
  }

  static func isStagedFile(_ name: String) -> Bool {
    name == "report.json" ||
      name.range(of: #"\A(0|[1-9][0-9]{0,18})\.png\z"#, options: .regularExpression) != nil
  }

  static func isNativeCopy(_ name: String) -> Bool {
    guard name.hasPrefix(nativePrefix),
      let id = UUID(uuidString: String(name.dropFirst(nativePrefix.count))) else { return false }
    return name == nativePrefix + id.uuidString
  }
}

/// Process-wide lazy recovery. Never sweep a second time after staging is admitted.
final class IOSPreviewCacheRecovery {
  static let shared = IOSPreviewCacheRecovery()
  private enum RecoveryError: Error { case invalidLayout, cleanupFailed }
  private let lock = NSLock()
  private var recovered = false

  func recoverOnce(cache: URL, temporary: URL) throws {
    lock.lock()
    defer { lock.unlock() }
    guard !recovered else { return }
    try Self.sweep(cache, matches: IOSPreviewCacheLayout.isBundle, clean: Self.cleanBundle)
    try Self.sweep(temporary, matches: IOSPreviewCacheLayout.isNativeCopy, clean: Self.cleanNativeCopy)
    recovered = true
  }

  private static func sweep(_ root: URL, matches: (String) -> Bool, clean: (URL) throws -> Void) throws {
    let canonical = root.resolvingSymlinksInPath().standardizedFileURL
    for entry in try children(canonical) where matches(entry.lastPathComponent) {
      try clean(entry)
    }
  }

  private static func cleanBundle(_ bundle: URL) throws {
    let entries = try children(bundle)
    let transfers = entries.filter { IOSPreviewCacheLayout.isTransfer($0.lastPathComponent) }
    let staged = entries.filter { !IOSPreviewCacheLayout.isTransfer($0.lastPathComponent) }
    guard entries.count <= 66, transfers.count <= 1,
      staged.allSatisfy({ IOSPreviewCacheLayout.isStagedFile($0.lastPathComponent) && regular($0) })
      else { throw RecoveryError.invalidLayout }
    let archives = try transfers.flatMap(archiveEntries)
    // Validate all expected entries before deleting any files in this bundle.
    for file in staged + archives { try unlinkFile(file) }
    for transfer in transfers { try removeDirectory(transfer) }
    try removeDirectory(bundle)
  }

  static func cleanNativeCopy(_ directory: URL) throws {
    guard IOSPreviewCacheLayout.isNativeCopy(directory.lastPathComponent) else {
      throw RecoveryError.invalidLayout
    }
    for file in try archiveEntries(directory) { try unlinkFile(file) }
    try removeDirectory(directory)
  }

  private static func archiveEntries(_ directory: URL) throws -> [URL] {
    let entries = try children(directory)
    guard entries.count <= 1, entries.allSatisfy({
      $0.lastPathComponent == IOSPreviewCacheLayout.archiveName && regular($0)
    }) else { throw RecoveryError.invalidLayout }
    return entries
  }

  private static func children(_ directory: URL) throws -> [URL] {
    guard kind(directory, equals: .typeDirectory) else { throw RecoveryError.invalidLayout }
    return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
  }

  private static func regular(_ file: URL) -> Bool { kind(file, equals: .typeRegular) }

  private static func kind(_ url: URL, equals expected: FileAttributeType) -> Bool {
    guard url.resolvingSymlinksInPath().standardizedFileURL.path == url.standardizedFileURL.path,
      let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return false }
    return attributes[.type] as? FileAttributeType == expected
  }

  private static func unlinkFile(_ url: URL) throws {
    guard regular(url) else { throw RecoveryError.invalidLayout }
    let result = url.withUnsafeFileSystemRepresentation { $0.map { Darwin.unlink($0) } ?? -1 }
    guard result == 0 else { throw RecoveryError.cleanupFailed }
  }

  private static func removeDirectory(_ url: URL) throws {
    guard kind(url, equals: .typeDirectory) else { throw RecoveryError.invalidLayout }
    let result = url.withUnsafeFileSystemRepresentation { $0.map { Darwin.rmdir($0) } ?? -1 }
    guard result == 0 else { throw RecoveryError.cleanupFailed }
  }
}
#endif
