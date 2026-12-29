import Foundation

#if DEBUG
/// Independent native picker copy; Dart may only supply a private cache archive.
final class IOSPreviewArchiveStaging {
  static let filename = "PaceLens-preview.tar"
  static let maxBytes: Int64 = 64 * 2 * 1024 * 1024 + 256 * 1024 + 67 * 512

  private enum AdmissionError: Error { case invalidSource, invalidSize, busy }
  private let cache: URL?
  private let temporary: URL
  private let queue = DispatchQueue(label: "pacelens.preview-archive")
  private let files = FileManager.default
  private var owned: URL?
  private var active = false

  init(cache: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
       temporary: URL = FileManager.default.temporaryDirectory) {
    self.cache = cache
    self.temporary = temporary
  }

  func stage(_ arguments: Any?, completion: @escaping (Result<StagedFileExport, Error>) -> Void) {
    queue.async {
      let result = Result { try self.prepare(arguments) }
      DispatchQueue.main.async { completion(result) }
    }
  }

  private func prepare(_ arguments: Any?) throws -> StagedFileExport {
    guard !active else { throw AdmissionError.busy }
    try cleanOwned()
    let source = try privateSource(arguments)
    let size = try Self.size(source)
    let destination = try reserve()
    do {
      try IOSExactFileCopy.copy(source, to: destination, expectedBytes: size)
      guard try Self.size(destination) == size, try Self.size(source) == size else { throw AdmissionError.invalidSize }
      active = true
      return handle(destination)
    } catch {
      try cleanOwned()
      throw error
    }
  }

  private func privateSource(_ arguments: Any?) throws -> URL {
    guard let cache, let text = arguments as? String, let url = URL(string: text),
      url.isFileURL, (url.host ?? "").isEmpty, url.query == nil, url.fragment == nil,
      url.user == nil, url.password == nil, url.port == nil else { throw AdmissionError.invalidSource }
    let transfer = url.deletingLastPathComponent()
    let bundle = transfer.deletingLastPathComponent()
    guard url.lastPathComponent == Self.filename,
      Self.matches(transfer.lastPathComponent, prefix: "transfer-"),
      Self.matches(bundle.lastPathComponent, prefix: "pacelens-preview-"),
      Self.isPrivateLayout(url, bundle: bundle, transfer: transfer, cache: cache)
      else { throw AdmissionError.invalidSource }
    return url
  }

  private static func matches(_ name: String, prefix: String) -> Bool {
    guard name.hasPrefix(prefix) else { return false }
    let suffix = String(name.dropFirst(prefix.count))
    return suffix.range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) != nil
  }

  private static func isPrivateLayout(_ url: URL, bundle: URL, transfer: URL, cache: URL) -> Bool {
    let root = cache.resolvingSymlinksInPath().standardizedFileURL
    let parent = bundle.deletingLastPathComponent().standardizedFileURL.path
    guard parent == cache.standardizedFileURL.path || parent == root.path else { return false }
    let expected = root.appendingPathComponent(bundle.lastPathComponent)
      .appendingPathComponent(transfer.lastPathComponent).appendingPathComponent(filename)
    return url.resolvingSymlinksInPath().standardizedFileURL.path == expected.path
  }

  private static func size(_ url: URL) throws -> Int64 {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    guard attributes[.type] as? FileAttributeType == .typeRegular,
      let value = (attributes[.size] as? NSNumber)?.int64Value,
      value > 0, value <= maxBytes else { throw AdmissionError.invalidSize }
    return value
  }

  private func reserve() throws -> URL {
    let directory = temporary.appendingPathComponent("pacelens-native-preview-\(UUID().uuidString)",
      isDirectory: true)
    try files.createDirectory(at: directory, withIntermediateDirectories: false,
      attributes: [.posixPermissions: 0o700, .protectionKey: FileProtectionType.complete])
    owned = directory
    return directory.appendingPathComponent(Self.filename)
  }

  private func handle(_ url: URL) -> StagedFileExport {
    StagedFileExport(url: url) { completion in
      self.queue.async {
        let result = Result { try self.release(url) }
        DispatchQueue.main.async { completion(result) }
      }
    }
  }

  private func release(_ url: URL) throws {
    guard active, owned?.appendingPathComponent(Self.filename) == url else {
      throw AdmissionError.invalidSource
    }
    active = false
    try cleanOwned()
  }

  private func cleanOwned() throws {
    guard let directory = owned else { return }
    if files.fileExists(atPath: directory.path) { try files.removeItem(at: directory) }
    owned = nil
  }
}
#endif
