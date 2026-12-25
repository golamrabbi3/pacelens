import AVFoundation
import CoreFoundation
import CoreVideo
import Foundation

/// Exact upper endpoint of an advertised native duration range. Never round
/// 59.94/119.88/239.76 into an integer recording request.
enum IOSFixedCaptureRate {
  static func endpoint(minimum: CMTime, maximum: CMTime) -> Int? {
    guard valid(minimum), valid(maximum), CMTimeCompare(minimum, maximum) <= 0,
      Int64(minimum.timescale) % minimum.value == 0 else { return nil }
    let fps = Int(Int64(minimum.timescale) / minimum.value)
    return (60...240).contains(fps) ? fps : nil
  }

  private static func valid(_ time: CMTime) -> Bool {
    return time.isNumeric && time.epoch == 0 && time.value > 0 &&
      time.timescale > 0 && !time.flags.contains(.hasBeenRounded)
  }

  static func positiveInt(_ raw: Any?) -> Int? {
    guard let value = raw as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
      let integer = Int(exactly: value.doubleValue), integer > 0,
      integer <= Int(Int32.max) else { return nil }
    return integer
  }
}

struct IOSFixedCaptureRequest {
  let cameraId: String
  let formatId: String
  let width: Int
  let height: Int
  let fps: Int

  init?(_ arguments: Any?) {
    guard let map = arguments as? [String: Any],
      let cameraId = map["cameraId"] as? String, !cameraId.isEmpty,
      let formatId = map["nativeFormatId"] as? String, !formatId.isEmpty,
      let width = IOSFixedCaptureRate.positiveInt(map["width"]),
      let height = IOSFixedCaptureRate.positiveInt(map["height"]),
      let fps = IOSFixedCaptureRate.positiveInt(map["maximumFps"]),
      IOSFixedCaptureRate.positiveInt(map["minimumFps"]) == fps,
      (60...240).contains(fps), width <= 4096, height <= 4096 else { return nil }
    self.cameraId = cameraId
    self.formatId = formatId
    self.width = width
    self.height = height
    self.fps = fps
  }

  func matches(camera: String, format: String, dimensions: CMVideoDimensions, fps: Int) -> Bool {
    return cameraId == camera && formatId == format && width == Int(dimensions.width) &&
      height == Int(dimensions.height) && self.fps == fps
  }
}

struct IOSFixedCaptureChoice {
  let device: AVCaptureDevice
  let format: AVCaptureDevice.Format
  let formatId: String
  let dimensions: CMVideoDimensions
  let fps: Int
  let duration: CMTime

  func matches(_ request: IOSFixedCaptureRequest) -> Bool {
    return request.matches(camera: device.uniqueID, format: formatId, dimensions: dimensions, fps: fps)
  }

  var payload: [String: Any] {
    return IOSCaptureCatalog.payload(cameraId: device.uniqueID, dimensions: dimensions,
      minimum: Double(fps), maximum: Double(fps), formatId: formatId)
  }
}

enum IOSCaptureCatalog {
  static func devices() -> [AVCaptureDevice] {
    return AVCaptureDevice.DiscoverySession(
      deviceTypes: [.builtInWideAngleCamera, .builtInDualWideCamera, .builtInTripleCamera],
      mediaType: .video, position: .back).devices
  }

  static func profiles() -> [[String: Any]] {
    return devices().flatMap { device in
      device.formats.enumerated().flatMap { index, format in
        profiles(device: device, format: format, index: index)
      }
    }
  }

  private static func profiles(
    device: AVCaptureDevice, format: AVCaptureDevice.Format, index: Int
  ) -> [[String: Any]] {
    let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
    guard dimensions.width > 0, dimensions.height > 0 else { return [] }
    return format.videoSupportedFrameRateRanges.flatMap { range in
      rangeProfiles(device, format, index, dimensions, range)
    }
  }

  private static func rangeProfiles(
    _ device: AVCaptureDevice, _ format: AVCaptureDevice.Format, _ index: Int,
    _ dimensions: CMVideoDimensions, _ range: AVFrameRateRange
  ) -> [[String: Any]] {
    guard validRange(range) else { return [] }
    let advertised = payload(cameraId: device.uniqueID, dimensions: dimensions,
      minimum: range.minFrameRate, maximum: range.maxFrameRate)
    guard let choice = fixedChoice(device, format, index, dimensions, range) else { return [advertised] }
    return range.minFrameRate == Double(choice.fps) && range.maxFrameRate == Double(choice.fps)
      ? [choice.payload] : [advertised, choice.payload]
  }

  // Re-enumerate on selection; the format ID is session-local, not a stable hardware ID.
  static func resolve(_ request: IOSFixedCaptureRequest) -> IOSFixedCaptureChoice? {
    guard let device = devices().first(where: { $0.uniqueID == request.cameraId }) else { return nil }
    for (index, format) in device.formats.enumerated() {
      let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
      for range in format.videoSupportedFrameRateRanges {
        if let choice = fixedChoice(device, format, index, dimensions, range), choice.matches(request) {
          return choice
        }
      }
    }
    return nil
  }

  private static func fixedChoice(
    _ device: AVCaptureDevice, _ format: AVCaptureDevice.Format, _ index: Int,
    _ dimensions: CMVideoDimensions, _ range: AVFrameRateRange
  ) -> IOSFixedCaptureChoice? {
    guard validRange(range), device.deviceType == .builtInWideAngleCamera, device.position == .back,
      eligible(format, dimensions),
      let fps = IOSFixedCaptureRate.endpoint(minimum: range.minFrameDuration, maximum: range.maxFrameDuration)
    else { return nil }
    let subtype = CMFormatDescriptionGetMediaSubType(format.formatDescription)
    let id = formatId(index, subtype, dimensions, range)
    return IOSFixedCaptureChoice(device: device, format: format, formatId: id,
      dimensions: dimensions, fps: fps, duration: range.minFrameDuration)
  }

  private static func validRange(_ range: AVFrameRateRange) -> Bool {
    return range.minFrameRate.isFinite && range.maxFrameRate.isFinite &&
      range.minFrameRate > 0 && range.maxFrameRate >= max(60, range.minFrameRate)
  }

  private static func eligible(_ format: AVCaptureDevice.Format, _ dims: CMVideoDimensions) -> Bool {
    let subtype = CMFormatDescriptionGetMediaSubType(format.formatDescription)
    return (1...4096).contains(Int(dims.width)) && (1...4096).contains(Int(dims.height)) &&
      [kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange].contains(subtype)
  }

  private static func formatId(
    _ index: Int, _ subtype: FourCharCode, _ dims: CMVideoDimensions, _ range: AVFrameRateRange
  ) -> String {
    let minimum = range.minFrameDuration
    let maximum = range.maxFrameDuration
    return "ios-v1:\(index):\(subtype):\(dims.width)x\(dims.height):\(minimum.value)/\(minimum.timescale):\(maximum.value)/\(maximum.timescale)"
  }

  // Declarative channel payload; capability is not a measured cadence.
  static func payload(
    cameraId: String, dimensions: CMVideoDimensions, minimum: Double, maximum: Double,
    formatId: String? = nil
  ) -> [String: Any] {
    var map: [String: Any] = ["cameraId": cameraId, "width": Int(dimensions.width),
      "height": Int(dimensions.height), "minimumFps": minimum, "maximumFps": maximum,
      "isHighSpeed": maximum >= 120, "supportsStableTimestamps": false, "timestampClock": "unknown"]
    if let formatId { map["nativeFormatId"] = formatId }
    return map
  }
}
