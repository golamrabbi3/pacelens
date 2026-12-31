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
    selection: IOSSelectedPreviewTime) throws -> DecodedLumaPreview? {
    guard let grid = eligibleGrid(track) else { return nil }
    _ = try VideoInspectionTime.presentation(selection.time, asset.duration)
    let reader = try AVAssetReader(asset: asset)
    let output = lumaOutput(track)
    reader.timeRange = readRange(selection.time, asset.duration)
    guard reader.canAdd(output) else { return nil }
    reader.add(output)
    guard reader.startReading() else {
      throw reader.error ?? LocalVideoAsset.failure("Cannot start mapped preview reader.")
    }
    defer { if reader.status == .reading { reader.cancelReading() } }
    return try scan(reader, output, grid, selection, asset.duration)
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

  private static func readRange(_ requested: CMTime, _ duration: CMTime) -> CMTimeRange {
    let earlier = CMTimeSubtract(requested, CMTime(value: 1, timescale: 1))
    let start = CMTimeCompare(earlier, .zero) > 0 ? earlier : .zero
    return CMTimeRange(start: start, end: duration)
  }

  private static func scan(
    _ reader: AVAssetReader, _ output: AVAssetReaderTrackOutput, _ grid: DecodedLumaGrid,
    _ selection: IOSSelectedPreviewTime, _ duration: CMTime
  ) throws -> DecodedLumaPreview? {
    let deadline = ProcessInfo.processInfo.systemUptime + 8
    return try IOSMappedPreviewScan.search(requiresExact: selection.requiresExact) {
      try autoreleasepool {
        try nextCandidate(reader, output, grid, selection.time, duration, deadline)
      }
    }
  }

  private static func nextCandidate(
    _ reader: AVAssetReader, _ output: AVAssetReaderTrackOutput, _ grid: DecodedLumaGrid,
    _ requested: CMTime, _ duration: CMTime, _ deadline: TimeInterval
  ) throws -> (Bool, DecodedLumaPreview?) {
    try VideoInspectionTime.checkDeadline(deadline)
    let sample = output.copyNextSampleBuffer()
    try VideoInspectionTime.checkDeadline(deadline)
    guard let sample else {
      try IOSMappedPreviewScan.requireCompleted(reader.status, error: reader.error)
      return (true, nil)
    }
    let time = CMSampleBufferGetPresentationTimeStamp(sample)
    _ = try VideoInspectionTime.presentation(time, duration)
    guard CMTimeCompare(time, requested) == 0 else { return (false, nil) }
    return (true, render(sample, grid, time))
  }

  private static func render(_ sample: CMSampleBuffer, _ grid: DecodedLumaGrid, _ time: CMTime) -> DecodedLumaPreview? {
    guard CMSampleBufferGetNumSamples(sample) == 1,
      let buffer = CMSampleBufferGetImageBuffer(sample), matches(buffer, grid),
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
