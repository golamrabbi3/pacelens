import Flutter
import UIKit
import AVFoundation
import ARKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let reportExport = SavedReportExportChannel()
  private let methodChannelName = "pacelens/high_speed_camera"
  private let eventChannelName = "pacelens/high_speed_camera/status"
  private let videoInspectorChannelName = "pacelens/video_inspector"
  private let arDepthChannelName = "pacelens/ar_depth"
  private let arDepthSamplesChannelName = "pacelens/ar_depth/samples"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PaceLensCameraChannels") else {
      return
    }
    let messenger = registrar.messenger()
    SelectedVideoFrameChannel.register(messenger: messenger)
    reportExport.register(messenger: messenger)
    FlutterMethodChannel(name: methodChannelName, binaryMessenger: messenger).setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterError(code: "NO_APP_DELEGATE", message: "App delegate is unavailable.", details: nil))
        return
      }
      switch call.method {
      case "getSupportedProfiles":
        result(self.supportedProfiles())
      case "initialize":
        result(FlutterError(code: "UNSUPPORTED_NATIVE_CAPTURE", message: "Native capture is not enabled.", details: nil))
      case "startRecording":
        result(FlutterError(
          code: "UNSUPPORTED_NATIVE_CAPTURE",
          message: "AVFoundation high-speed recording is not enabled in this MVP.",
          details: nil
        ))
      case "stopRecording":
        result(FlutterError(code: "NO_RECORDING", message: "No active native recording exists.", details: nil))
      case "dispose":
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    FlutterMethodChannel(name: videoInspectorChannelName, binaryMessenger: messenger).setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterError(code: "NO_APP_DELEGATE", message: "App delegate is unavailable.", details: nil))
        return
      }
      switch call.method {
      case "inspectVideo":
        guard
          let arguments = call.arguments as? [String: Any],
          let uriString = arguments["uri"] as? String
        else {
          result(FlutterError(code: "MISSING_URI", message: "Video URI is required.", details: nil))
          return
        }
        do {
          result(try self.inspectVideo(uriString: uriString))
        } catch {
          result(FlutterError(code: "VIDEO_INSPECTION_FAILED", message: error.localizedDescription, details: nil))
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    FlutterMethodChannel(name: arDepthChannelName, binaryMessenger: messenger).setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterError(code: "NO_APP_DELEGATE", message: "App delegate is unavailable.", details: nil))
        return
      }
      switch call.method {
      case "checkCapability":
        result(self.arDepthCapability())
      case "startSession":
        result(FlutterError(
          code: "UNSUPPORTED_AR_DEPTH",
          message: "ARKit depth sampling is not implemented in this build.",
          details: nil
        ))
      case "stopSession":
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    FlutterEventChannel(name: eventChannelName, binaryMessenger: messenger).setStreamHandler(CameraStatusStreamHandler())
    FlutterEventChannel(name: arDepthSamplesChannelName, binaryMessenger: messenger).setStreamHandler(ArDepthSampleStreamHandler())
  }

  private func arDepthCapability() -> [String: Any] {
    let reason: String
    if #available(iOS 14.0, *) {
      let supportsSceneDepth = ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
      reason = supportsSceneDepth
        ? "ARKit scene depth is available, but AR depth sampling is not implemented in this build."
        : "This device does not support ARKit scene depth."
    } else {
      reason = "ARKit scene depth requires iOS 14.0 or newer."
    }
    return [
      "supported": false,
      "reason": reason,
      "platform": "ios"
    ]
  }

  private func supportedProfiles() -> [[String: Any]] {
    let discovery = AVCaptureDevice.DiscoverySession(
      deviceTypes: [.builtInWideAngleCamera, .builtInDualWideCamera, .builtInTripleCamera],
      mediaType: .video,
      position: .back
    )
    return discovery.devices.flatMap { device in
      device.formats.flatMap { format in profiles(device: device, format: format) }
    }
  }

  private func profiles(device: AVCaptureDevice, format: AVCaptureDevice.Format) -> [[String: Any]] {
    let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
    guard dimensions.width > 0, dimensions.height > 0 else { return [] }
    return format.videoSupportedFrameRateRanges.filter { $0.maxFrameRate >= 60 }.map { range in
      profile(cameraId: device.uniqueID, dimensions: dimensions, range: range)
    }
  }

  private func profile(cameraId: String, dimensions: CMVideoDimensions, range: AVFrameRateRange) -> [String: Any] {
    return [
      "cameraId": cameraId,
      "width": Int(dimensions.width),
      "height": Int(dimensions.height),
      "minimumFps": range.minFrameRate,
      "maximumFps": range.maxFrameRate,
      "isHighSpeed": range.maxFrameRate >= 120,
      "supportsStableTimestamps": false,
      "timestampClock": "unknown"
    ]
  }

  private func inspectVideo(uriString: String) throws -> [String: Any?] {
    let url = URL(string: uriString) ?? URL(fileURLWithPath: uriString)
    let asset = AVAsset(url: url)
    guard let track = asset.tracks(withMediaType: .video).first else {
      throw NSError(domain: "PaceLens", code: 1, userInfo: [NSLocalizedDescriptionKey: "No video track found."])
    }

    let transformedSize = track.naturalSize.applying(track.preferredTransform)
    let width = Int(abs(transformedSize.width))
    let height = Int(abs(transformedSize.height))
    let durationSeconds = CMTimeGetSeconds(asset.duration)
    let durationUs = durationSeconds.isFinite ? Int64(durationSeconds * 1_000_000) : 0
    let timestamps = try samplePresentationTimestamps(asset: asset, track: track, limit: 1800)
    let diagnostics = timestampDiagnostics(timestamps)
    let computedFps: Double
    if let averageIntervalUs = diagnostics.averageIntervalUs, averageIntervalUs > 0 {
      computedFps = 1_000_000.0 / Double(averageIntervalUs)
    } else {
      computedFps = 0
    }
    let trackFps = Double(track.nominalFrameRate)
    let nominalFps = trackFps >= 1 ? trackFps : computedFps
    var warnings: [String] = []
    if nominalFps < 120 {
      warnings.append("120 FPS or higher is recommended.")
    }
    if nominalFps < 60 {
      warnings.append("Video below 60 FPS is not suitable for analysis.")
    }
    if !diagnostics.monotonic || diagnostics.duplicated || timestamps.count < 4 {
      warnings.append("Video timestamps are not reliable enough.")
    }
    if diagnostics.irregular {
      warnings.append("Video frame spacing is irregular; analysis must use timestamps.")
    }
    let hasStableTimestamps = diagnostics.monotonic && !diagnostics.duplicated && timestamps.count >= 4

    return [
      "uri": uriString,
      "width": width,
      "height": height,
      "nominalFps": nominalFps,
      "durationUs": durationUs,
      "hasStableTimestamps": hasStableTimestamps,
      "isLikelyReencoded": false,
      "sampledFrameCount": timestamps.count,
      "hasMonotonicTimestamps": diagnostics.monotonic,
      "hasDuplicatedTimestamps": diagnostics.duplicated,
      "hasIrregularFrameSpacing": diagnostics.irregular,
      "averageFrameIntervalUs": diagnostics.averageIntervalUs,
      "warnings": warnings
    ]
  }

  private func samplePresentationTimestamps(asset: AVAsset, track: AVAssetTrack, limit: Int) throws -> [Int64] {
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    output.alwaysCopiesSampleData = false
    guard reader.canAdd(output) else {
      throw NSError(domain: "PaceLens", code: 2, userInfo: [NSLocalizedDescriptionKey: "Cannot read video samples."])
    }
    reader.add(output)
    guard reader.startReading() else {
      throw reader.error ?? NSError(domain: "PaceLens", code: 3, userInfo: [NSLocalizedDescriptionKey: "Cannot start video reader."])
    }
    var timestamps: [Int64] = []
    while timestamps.count < limit, let sample = output.copyNextSampleBuffer() {
      let time = CMSampleBufferGetPresentationTimeStamp(sample)
      let seconds = CMTimeGetSeconds(time)
      if seconds.isFinite {
        timestamps.append(Int64(seconds * 1_000_000))
      }
    }
    return timestamps
  }

  private struct TimestampDiagnostics {
    let monotonic: Bool
    let duplicated: Bool
    let irregular: Bool
    let averageIntervalUs: Int64?
  }

  private func timestampDiagnostics(_ timestamps: [Int64]) -> TimestampDiagnostics {
    guard timestamps.count >= 2 else {
      return TimestampDiagnostics(monotonic: false, duplicated: false, irregular: false, averageIntervalUs: nil)
    }
    var monotonic = true
    var duplicated = false
    var intervals: [Int64] = []
    for index in 1..<timestamps.count {
      let interval = timestamps[index] - timestamps[index - 1]
      if interval <= 0 {
        monotonic = false
      }
      if interval == 0 {
        duplicated = true
      }
      if interval > 0 {
        intervals.append(interval)
      }
    }
    guard !intervals.isEmpty else {
      return TimestampDiagnostics(monotonic: false, duplicated: duplicated, irregular: false, averageIntervalUs: nil)
    }
    let average = Int64(Double(intervals.reduce(0, +)) / Double(intervals.count))
    let sorted = intervals.sorted()
    let median = sorted[sorted.count / 2]
    let irregular = median > 0 && intervals.contains { abs($0 - median) > Int64(Double(median) * 0.35) }
    return TimestampDiagnostics(monotonic: monotonic, duplicated: duplicated, irregular: irregular, averageIntervalUs: average)
  }
}

final class CameraStatusStreamHandler: NSObject, FlutterStreamHandler {
  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    events([
      "kind": "idle",
      "message": "Camera capability channel is ready.",
      "motionScore": 0.0
    ])
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    return nil
  }
}

final class ArDepthSampleStreamHandler: NSObject, FlutterStreamHandler {
  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    return FlutterError(
      code: "UNSUPPORTED_AR_DEPTH",
      message: "ARKit depth sampling is not implemented in this build.",
      details: nil
    )
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    return nil
  }
}

/// One queued request at most; no continuous frame transfer or native image cache.
private final class SelectedVideoFrameChannel {
  private let worker = DispatchQueue(label: "pacelens.video_preview", qos: .userInitiated)
  private var busy = false
  private static let maxDimension = 640
  private static let maxEncodedBytes = 2 * 1024 * 1024

  static func register(messenger: FlutterBinaryMessenger) {
    let handler = SelectedVideoFrameChannel()
    FlutterMethodChannel(name: "pacelens/video_preview", binaryMessenger: messenger)
      .setMethodCallHandler(handler.handle)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported": result(true)
    case "frameAt", "timestampIndex": enqueue(call, result: result)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func enqueue(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard !busy else {
      result(FlutterError(code: "FRAME_BUSY", message: "A frame request is already active.", details: nil))
      return
    }
    busy = true
    worker.async {
      let response = autoreleasepool { self.response(call) }
      DispatchQueue.main.async {
        self.busy = false
        result(response)
      }
    }
  }

  private func response(_ call: FlutterMethodCall) -> Any {
    do {
      if call.method == "timestampIndex" {
        return try timestampIndex(url: localURL(call.arguments))
      }
      let (url, time) = try request(call.arguments)
      return try decode(url: url, time: time)
    } catch {
      return FlutterError(code: "FRAME_PREVIEW_FAILED", message: error.localizedDescription, details: nil)
    }
  }

  private func request(_ arguments: Any?) throws -> (URL, CMTime) {
    guard let args = arguments as? [String: Any],
      let timestamp = args["timestampUs"] as? Int64, timestamp >= 0 else {
      throw failure("A nonnegative integer timestamp is required.")
    }
    return (try localURL(args), try requestedTime(args["nativeTime"], rounded: timestamp))
  }

  private func requestedTime(_ raw: Any?, rounded: Int64) throws -> CMTime {
    guard let raw else { return CMTime(value: rounded, timescale: 1_000_000) }
    guard let pair = raw as? [Int64], pair.count == 2,
      pair[0] >= 0, pair[1] > 0, pair[1] <= Int64(Int32.max) else {
      throw failure("Invalid native presentation time.")
    }
    let time = CMTime(value: pair[0], timescale: Int32(pair[1]))
    let scaled = CMTimeConvertScale(time, timescale: 1_000_000, method: .roundHalfAwayFromZero)
    guard scaled.isNumeric, scaled.value == rounded else {
      throw failure("Contradictory native presentation time.")
    }
    return time
  }

  private func localURL(_ arguments: Any?) throws -> URL {
    guard let args = arguments as? [String: Any],
      let uri = args["uri"] as? String, let url = URL(string: uri),
      url.isFileURL, (url.host ?? "").isEmpty, url.path.hasPrefix("/"),
      url.query == nil, url.fragment == nil,
      ["mov", "mp4", "m4v"].contains(url.pathExtension.lowercased()) else {
      throw failure("A local MOV, MP4 or M4V file is required.")
    }
    return url
  }

  // Reads compressed samples only. Presentation candidates require exact preview retrieval.
  private func timestampIndex(url: URL) throws -> [String: Any] {
    let asset = localAsset(url)
    let track = try timestampTrack(asset)
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    output.alwaysCopiesSampleData = false
    guard reader.canAdd(output) else { throw failure("Cannot read video samples.") }
    reader.add(output)
    guard reader.startReading() else { throw reader.error ?? failure("Cannot start sample reader.") }
    defer { if reader.status == .reading { reader.cancelReading() } }
    return try collectTimestamps(reader, output: output, duration: asset.duration)
  }

  private func timestampTrack(_ asset: AVAsset) throws -> AVAssetTrack {
    guard let track = asset.tracks(withMediaType: .video).first,
      asset.duration.isNumeric, CMTimeCompare(asset.duration, .zero) > 0,
      !asset.hasProtectedContent else {
      throw failure("An unprotected video track with positive duration is required.")
    }
    return track
  }

  private func collectTimestamps(
    _ reader: AVAssetReader, output: AVAssetReaderTrackOutput, duration: CMTime
  ) throws -> [String: Any] {
    let deadline = ProcessInfo.processInfo.systemUptime + 8
    var timestamps = [Int64: CMTime]()
    while let time = try nextTimestamp(output, deadline: deadline) {
      let rounded = try presentationMicroseconds(time, duration: duration)
      guard timestamps.count < 12_000, timestamps[rounded] == nil else {
        throw failure("Timestamp candidate limit exceeded or duplicate rounded timestamp.")
      }
      timestamps[rounded] = time
    }
    guard reader.status == .completed, !timestamps.isEmpty else {
      throw reader.error ?? failure("Incomplete or empty timestamp scan.")
    }
    return timestampPayload(timestamps)
  }

  private func timestampPayload(_ times: [Int64: CMTime]) -> [String: Any] {
    let ordered = times.sorted { $0.key < $1.key }
    return ["timestampsUs": ordered.map { $0.key },
      "nativeTimes": ordered.map { nativeTimePayload($0.value) }]
  }

  private func nativeTimePayload(_ time: CMTime) -> [Int64] {
    return [time.value, Int64(time.timescale)]
  }

  private func nextTimestamp(
    _ output: AVAssetReaderTrackOutput, deadline: TimeInterval
  ) throws -> CMTime? {
    return try autoreleasepool {
      try checkDeadline(deadline)
      let sample = output.copyNextSampleBuffer()
      try checkDeadline(deadline)
      guard let sample else { return nil }
      guard CMSampleBufferGetNumSamples(sample) == 1 else {
        throw failure("Multiple or empty sample buffers are unsupported.")
      }
      return CMSampleBufferGetPresentationTimeStamp(sample)
    }
  }

  private func checkDeadline(_ deadline: TimeInterval) throws {
    guard ProcessInfo.processInfo.systemUptime < deadline else {
      throw failure("Timestamp scan timed out.")
    }
  }

  private func decode(url: URL, time: CMTime) throws -> [String: Any] {
    let asset = localAsset(url)
    try validate(asset: asset, time: time)
    let generator = imageGenerator(asset)
    var actualTime = CMTime.invalid
    // Synchronous API supports the existing iOS deployment target; runs off the UI thread.
    let image = try generator.copyCGImage(at: time, actualTime: &actualTime)
    let timestamp = try presentationMicroseconds(actualTime, duration: asset.duration)
    return try payload(image: image, timestamp: timestamp, nativeTime: actualTime)
  }

  private func localAsset(_ url: URL) -> AVURLAsset {
    return AVURLAsset(url: url, options: [
      AVURLAssetPreferPreciseDurationAndTimingKey: true,
      AVURLAssetReferenceRestrictionsKey: NSNumber(value: AVAssetReferenceRestrictions.forbidAll.rawValue)
    ])
  }

  private func validate(asset: AVAsset, time: CMTime) throws {
    guard let track = asset.tracks(withMediaType: .video).first,
      asset.duration.isNumeric, CMTimeCompare(time, asset.duration) < 0
    else {
      throw failure("Requested time is outside the video or no video track exists.")
    }
    let size = track.naturalSize
    guard size.width > 0, size.height > 0, size.width <= 4096, size.height <= 4096 else {
      throw failure("Video dimensions exceed the selected-frame decoder limit.")
    }
  }

  private func imageGenerator(_ asset: AVAsset) -> AVAssetImageGenerator {
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: Self.maxDimension, height: Self.maxDimension)
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    return generator
  }

  private func presentationMicroseconds(_ time: CMTime, duration: CMTime) throws -> Int64 {
    let scaled = CMTimeConvertScale(time, timescale: 1_000_000, method: .roundHalfAwayFromZero)
    guard time.isNumeric, time.epoch == 0, time.timescale > 0,
      scaled.isNumeric, scaled.epoch == 0, scaled.value >= 0,
      CMTimeCompare(time, .zero) >= 0, CMTimeCompare(time, duration) < 0 else {
      throw failure("Decoder returned an invalid presentation timestamp.")
    }
    return scaled.value
  }

  private func payload(image: CGImage, timestamp: Int64, nativeTime: CMTime) throws -> [String: Any] {
    guard image.width > 0, image.width <= Self.maxDimension,
      image.height > 0, image.height <= Self.maxDimension,
      let png = UIImage(cgImage: image).pngData(), png.count <= Self.maxEncodedBytes
    else {
      throw failure("Decoded frame exceeds preview limits or cannot be encoded.")
    }
    return ["actualTimestampUs": timestamp, "nativeTime": nativeTimePayload(nativeTime), "width": image.width,
      "height": image.height, "pngBytes": FlutterStandardTypedData(bytes: png)]
  }

  private func failure(_ description: String) -> NSError {
    return NSError(domain: "PaceLens.VideoPreview", code: 1,
      userInfo: [NSLocalizedDescriptionKey: description])
  }
}
