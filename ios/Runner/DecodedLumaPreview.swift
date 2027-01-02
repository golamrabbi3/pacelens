import AVFoundation
import CoreFoundation
import CoreGraphics
import CoreVideo
import Foundation

/// Metadata report only; no inferred square-pixel default.
struct IOSPixelAspect: Equatable {
  let width: Int
  let height: Int

  var payload: [String: Int] { ["width": width, "height": height] }

  static func track(_ format: CMFormatDescription) -> IOSPixelAspect? {
    let raw = CMFormatDescriptionGetExtension(format,
      extensionKey: kCMFormatDescriptionExtension_PixelAspectRatio)
    return parse(raw, horizontal: kCMFormatDescriptionKey_PixelAspectRatioHorizontalSpacing,
      vertical: kCMFormatDescriptionKey_PixelAspectRatioVerticalSpacing)
  }

  static func decoder(_ buffer: CVPixelBuffer) -> IOSPixelAspect? {
    let raw = attachment(buffer)
    return parse(raw, horizontal: kCVImageBufferPixelAspectRatioHorizontalSpacingKey,
      vertical: kCVImageBufferPixelAspectRatioVerticalSpacingKey)
  }

  private static func attachment(_ buffer: CVPixelBuffer) -> CFTypeRef? {
    if #available(iOS 15.0, *) {
      return CVBufferCopyAttachment(buffer, kCVImageBufferPixelAspectRatioKey, nil)
    }
    return CVBufferGetAttachment(buffer, kCVImageBufferPixelAspectRatioKey, nil)?.takeUnretainedValue()
  }

  static func parse(_ raw: Any?, horizontal: CFString, vertical: CFString) -> IOSPixelAspect? {
    guard let fields = raw as? [String: Any],
      let width = spacing(fields[horizontal as String]),
      let height = spacing(fields[vertical as String]) else { return nil }
    return IOSPixelAspect(width: width, height: height)
  }

  private static func spacing(_ raw: Any?) -> Int? {
    guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
      let value = Int(exactly: number.doubleValue), value > 0,
      value <= Int(Int32.max) else { return nil }
    return value
  }
}

/// Full decoded raster only. No inferred clean aperture or pixel aspect.
struct DecodedLumaGrid {
  let width: Int
  let height: Int
  let sampleWidth: Int
  let sampleHeight: Int
  let rotation: Int
  let trackAspect: IOSPixelAspect?

  init?(width: Int, height: Int, rotation: Int, trackAspect: IOSPixelAspect? = nil) {
    guard (1...4096).contains(width), (1...4096).contains(height),
      [0, 90, 180, 270].contains(rotation) else { return nil }
    self.width = width
    self.height = height
    self.rotation = rotation
    self.trackAspect = trackAspect
    let scale = min(1.0, 640.0 / Double(max(width, height)))
    sampleWidth = max(1, Int((Double(width) * scale).rounded()))
    sampleHeight = max(1, Int((Double(height) * scale).rounded()))
  }

  var uprightWidth: Int { rotation == 90 || rotation == 270 ? sampleHeight : sampleWidth }
  var uprightHeight: Int { rotation == 90 || rotation == 270 ? sampleWidth : sampleHeight }

  static func rotation(_ transform: CGAffineTransform) -> Int? {
    guard transform.tx.isFinite, transform.ty.isFinite else { return nil }
    switch (transform.a, transform.b, transform.c, transform.d) {
    case (1, 0, 0, 1): return 0
    case (0, 1, -1, 0): return 90
    case (-1, 0, 0, -1): return 180
    case (0, -1, 1, 0): return 270
    default: return nil
    }
  }

  private func unrotate(_ x: Int, _ y: Int) -> (Int, Int) {
    switch rotation {
    case 90: return (y, sampleHeight - 1 - x)
    case 180: return (sampleWidth - 1 - x, sampleHeight - 1 - y)
    case 270: return (sampleWidth - 1 - y, x)
    default: return (x, y)
    }
  }

  func sourceOffset(x: Int, y: Int, stride: Int) -> Int {
    let (sx, sy) = unrotate(x, y)
    return (sy * height / sampleHeight) * stride + sx * width / sampleWidth
  }

  /// Reads only visible luma bytes; caller holds the plane lock.
  func sample(_ source: UnsafePointer<UInt8>, stride: Int) -> Data? {
    guard stride >= width, stride <= Int.max / height else { return nil }
    var bytes = [UInt8](repeating: 0, count: uprightWidth * uprightHeight)
    for y in 0..<uprightHeight {
      for x in 0..<uprightWidth {
        bytes[y * uprightWidth + x] = source[sourceOffset(x: x, y: y, stride: stride)]
      }
    }
    return Data(bytes)
  }

  // Declarative wire payload; both reports remain separate.
  func geometry(decoderAspect: IOSPixelAspect?) -> [String: Any] {
    return ["kind": "iosDecodedLumaV1", "decodedWidth": width, "decodedHeight": height,
      "cropLeft": 0, "cropTop": 0, "cropWidth": width, "cropHeight": height,
      "sampleWidth": sampleWidth, "sampleHeight": sampleHeight, "rotationDegrees": rotation,
      "decoderColorRange": "limited",
      "pixelAspect": ["track": trackAspect.map { $0.payload as Any } ?? NSNull(),
        "decoder": decoderAspect.map { $0.payload as Any } ?? NSNull()]]
  }
}

struct DecodedLumaPreview {
  let image: CGImage
  let time: CMTime
  let grid: DecodedLumaGrid
  let decoderAspect: IOSPixelAspect?
}

/// Shared cooperative selected-preview budget; does not interrupt native calls.
struct IOSPreviewDeadline {
  private static let overallSeconds: TimeInterval = 12
  private static let mappedScanSeconds: TimeInterval = 8
  private let expiresAt: TimeInterval
  private let clock: () -> TimeInterval

  init(clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
    self.init(expiresAt: clock() + Self.overallSeconds, clock: clock)
  }

  private init(expiresAt: TimeInterval, clock: @escaping () -> TimeInterval) {
    self.expiresAt = expiresAt
    self.clock = clock
  }

  func mappedScanLimit() -> IOSPreviewDeadline {
    return IOSPreviewDeadline(expiresAt: min(expiresAt, clock() + Self.mappedScanSeconds), clock: clock)
  }

  func checkActive() throws {
    guard clock() < expiresAt else {
      throw LocalVideoAsset.failure("Selected preview timed out.")
    }
  }
}

/// A completed/mapping-unavailable scan may use the unmapped fallback.
/// Reader failure and exact-request exhaustion must not trigger it.
/// Free seeks retain the existing fallback after the sample cap.
enum IOSMappedPreviewScan {
  static let maximumSamples = 600

  static func search<T>(requiresExact: Bool, next: () throws -> (Bool, T?)) throws -> T? {
    for _ in 0..<maximumSamples {
      let (finished, frame) = try next()
      if finished { return frame }
    }
    if requiresExact {
      throw LocalVideoAsset.failure("Exact mapped preview exceeded its sample budget.")
    }
    return nil
  }

  // Only the observed scan prefix is known; the remainder is not indexed here.
  static func record(_ time: CMTime, timeline: IOSImportedVideoTimeline,
    seen: inout Set<Int64>) throws {
    let key = try timeline.presentation(time)
    guard seen.count < maximumSamples, seen.insert(key).inserted else {
      throw LocalVideoAsset.failure("Duplicate mapped preview timestamp or sample limit exceeded.")
    }
  }

  /// Check decoded sample metadata against its own image, not the compressed track format.
  static func requireImage(_ format: CMFormatDescription?, _ image: CVPixelBuffer?) throws -> CVPixelBuffer {
    guard let format, let image, CMFormatDescriptionGetMediaType(format) == kCMMediaType_Video,
      CMVideoFormatDescriptionMatchesImageBuffer(format, imageBuffer: image) else {
      throw LocalVideoAsset.failure("Decoded video sample format and image are inconsistent.")
    }
    return image
  }

  static func requireReadable(_ status: AVAssetReader.Status, error: Error?) throws {
    guard status == .reading || status == .completed else {
      throw error ?? LocalVideoAsset.failure("Mapped preview reader became unavailable.")
    }
  }

  static func requireCompleted(_ status: AVAssetReader.Status, error: Error?) throws {
    guard status == .completed else {
      throw error ?? LocalVideoAsset.failure("Mapped preview reader did not complete.")
    }
  }
}

/// Bounded, exact decoded-sample path. An unavailable mapping never becomes a
/// guessed one; the caller may use the existing unmapped image generator.
enum DecodedLumaPreviewSource {
  static func frame(asset: AVAsset, track: AVAssetTrack,
    selection: IOSSelectedPreviewTime, timeline: IOSImportedVideoTimeline,
    deadline: IOSPreviewDeadline) throws -> DecodedLumaPreview? {
    try deadline.checkActive()
    guard let grid = eligibleGrid(track) else { return nil }
    try timeline.validateRequest(selection)
    try deadline.checkActive()
    let reader = try AVAssetReader(asset: asset)
    try deadline.checkActive()
    let output = lumaOutput(track)
    reader.timeRange = readRange(selection.time, timeline)
    guard try start(reader, output, deadline) else { return nil }
    defer { if reader.status == .reading { reader.cancelReading() } }
    try deadline.checkActive()
    return try scan(reader, output, grid, selection, timeline, deadline.mappedScanLimit())
  }

  private static func start(_ reader: AVAssetReader, _ output: AVAssetReaderTrackOutput,
    _ deadline: IOSPreviewDeadline) throws -> Bool {
    try deadline.checkActive()
    guard reader.canAdd(output) else { return false }
    try deadline.checkActive()
    reader.add(output)
    try deadline.checkActive()
    guard reader.startReading() else {
      throw reader.error ?? LocalVideoAsset.failure("Cannot start mapped preview reader.")
    }
    return true
  }

  private static func lumaOutput(_ track: AVAssetTrack) -> AVAssetReaderTrackOutput {
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
    ])
    output.alwaysCopiesSampleData = false
    return output
  }

  private static func eligibleGrid(_ track: AVAssetTrack) -> DecodedLumaGrid? {
    guard let formats = track.formatDescriptions as? [CMFormatDescription], formats.count == 1,
      let format = formats.first, CMFormatDescriptionGetMediaSubType(format) == kCMVideoCodecType_H264,
      let rotation = DecodedLumaGrid.rotation(track.preferredTransform) else { return nil }
    let dims = CMVideoFormatDescriptionGetDimensions(format)
    guard let grid = DecodedLumaGrid(width: Int(dims.width), height: Int(dims.height),
      rotation: rotation, trackAspect: IOSPixelAspect.track(format)),
      CMVideoFormatDescriptionGetCleanAperture(format, originIsAtTopLeft: true) == fullRect(grid) else {
      return nil
    }
    return grid
  }

  private static func fullRect(_ grid: DecodedLumaGrid) -> CGRect {
    return CGRect(x: 0, y: 0, width: grid.width, height: grid.height)
  }

  private static func readRange(_ requested: CMTime, _ timeline: IOSImportedVideoTimeline) -> CMTimeRange {
    let earlier = CMTimeSubtract(requested, CMTime(value: 1, timescale: 1))
    let start = CMTimeCompare(earlier, timeline.start) > 0 ? earlier : timeline.start
    return CMTimeRange(start: start, end: timeline.end)
  }

  private static func scan(
    _ reader: AVAssetReader, _ output: AVAssetReaderTrackOutput, _ grid: DecodedLumaGrid,
    _ selection: IOSSelectedPreviewTime, _ timeline: IOSImportedVideoTimeline, _ deadline: IOSPreviewDeadline
  ) throws -> DecodedLumaPreview? {
    var seen = Set<Int64>()
    return try IOSMappedPreviewScan.search(requiresExact: selection.requiresExact) {
      let candidate = try autoreleasepool {
        try nextCandidate(reader, output, grid, selection.time, timeline, deadline, seen: &seen)
      }
      try IOSMappedPreviewScan.requireReadable(reader.status, error: reader.error)
      try deadline.checkActive()
      return candidate
    }
  }

  private static func nextCandidate(
    _ reader: AVAssetReader, _ output: AVAssetReaderTrackOutput, _ grid: DecodedLumaGrid,
    _ requested: CMTime, _ timeline: IOSImportedVideoTimeline, _ deadline: IOSPreviewDeadline,
    seen: inout Set<Int64>
  ) throws -> (Bool, DecodedLumaPreview?) {
    try deadline.checkActive()
    let sample = output.copyNextSampleBuffer()
    try deadline.checkActive()
    guard let sample else {
      try IOSMappedPreviewScan.requireCompleted(reader.status, error: reader.error)
      return (true, nil)
    }
    let time = try IOSImportedSampleTime.presentation(sample)
    let buffer = try IOSMappedPreviewScan.requireImage(CMSampleBufferGetFormatDescription(sample),
      CMSampleBufferGetImageBuffer(sample))
    try IOSMappedPreviewScan.record(time, timeline: timeline, seen: &seen)
    guard CMTimeCompare(time, requested) == 0 else { return (false, nil) }
    return (true, render(buffer, grid, time))
  }

  private static func render(_ buffer: CVPixelBuffer, _ grid: DecodedLumaGrid, _ time: CMTime) -> DecodedLumaPreview? {
    guard matches(buffer, grid),
      let data = readPlane(buffer, grid), let image = image(data, grid) else { return nil }
    return DecodedLumaPreview(image: image, time: time, grid: grid,
      decoderAspect: IOSPixelAspect.decoder(buffer))
  }

  private static func matches(_ buffer: CVPixelBuffer, _ grid: DecodedLumaGrid) -> Bool {
    return CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange &&
      CVPixelBufferGetPlaneCount(buffer) == 2 &&
      CVPixelBufferGetWidth(buffer) == grid.width &&
      CVPixelBufferGetHeight(buffer) == grid.height &&
      CVPixelBufferGetWidthOfPlane(buffer, 0) == grid.width &&
      CVPixelBufferGetHeightOfPlane(buffer, 0) == grid.height &&
      CVImageBufferGetCleanRect(buffer) == fullRect(grid) &&
      CVImageBufferIsFlipped(buffer)
  }

  private static func readPlane(_ buffer: CVPixelBuffer, _ grid: DecodedLumaGrid) -> Data? {
    guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let address = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return nil }
    return grid.sample(address.assumingMemoryBound(to: UInt8.self),
      stride: CVPixelBufferGetBytesPerRowOfPlane(buffer, 0))
  }

  private static func image(_ data: Data, _ grid: DecodedLumaGrid) -> CGImage? {
    guard let provider = CGDataProvider(data: data as CFData) else { return nil }
    return CGImage(width: grid.uprightWidth, height: grid.uprightHeight, bitsPerComponent: 8,
      bitsPerPixel: 8, bytesPerRow: grid.uprightWidth, space: CGColorSpaceCreateDeviceGray(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider,
      decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }
}
