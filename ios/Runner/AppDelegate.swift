import Flutter
import UIKit
import AVFoundation
import ARKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let reportExport = SavedReportExportChannel()
  private let inspectionWorker = DispatchQueue(label: "pacelens.video_inspection", qos: .userInitiated)
  private var inspectionBusy = false
  private let methodChannelName = "pacelens/high_speed_camera"
  private let eventChannelName = "pacelens/high_speed_camera/status"
  private let videoInspectorChannelName = "pacelens/video_inspector"
  private let arDepthChannelName = "pacelens/ar_depth"
  private let arDepthSamplesChannelName = "pacelens/ar_depth/samples"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    IOSCaptureForegroundAccess.shared.install()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PaceLensCameraChannels") else {
      return
    }
    let messenger = registrar.messenger()
    let readScope = IOSVideoReadScope()
    SelectedVideoFrameChannel.register(messenger: messenger, readScope: readScope)
    #if DEBUG
    IOSCaptureDebugChannel.register(with: registrar, readScope: readScope, reportExport: reportExport)
    #else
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
    #endif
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
        self.enqueueInspection(uriString, readScope: readScope, result: result)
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
    return IOSCaptureCatalog.profiles()
  }

  private func enqueueInspection(_ uri: String, readScope: IOSVideoReadScope, result: @escaping FlutterResult) {
    guard !inspectionBusy, let ticket = readScope.beginRead() else {
      result(FlutterError(code: "INSPECTION_BUSY", message: "A video inspection is already active.", details: nil))
      return
    }
    inspectionBusy = true
    inspectionWorker.async {
      let response = autoreleasepool { self.inspectionResponse(uri) }
      DispatchQueue.main.async {
        self.inspectionBusy = false
        if readScope.endRead(ticket) { result(response) }
      }
    }
  }

  private func inspectionResponse(_ uri: String) -> Any {
    do {
      return try inspectVideo(uriString: uri)
    } catch {
      return FlutterError(code: "VIDEO_INSPECTION_FAILED", message: error.localizedDescription, details: nil)
    }
  }

  private func inspectVideo(uriString: String) throws -> [String: Any] {
    let deadline = VideoInspectionTime.overallDeadline()
    let result = try inspectWithinBudget(uriString: uriString, deadline: deadline)
    try VideoInspectionTime.checkDeadline(deadline)
    return result
  }

  private func inspectWithinBudget(uriString: String, deadline: TimeInterval) throws -> [String: Any] {
    let asset = LocalVideoAsset.make(try LocalVideoAsset.url(uriString))
    try VideoInspectionTime.checkDeadline(deadline)
    let track = try LocalVideoAsset.singleVideoTrack(asset)
    let timeline = try IOSImportedVideoTimeline(duration: asset.duration, trackRange: track.timeRange)
    let size = try inspectionSize(track)
    let times = try samplePresentationTimestamps(asset: asset, track: track, timeline: timeline,
      limit: 1800, deadline: deadline)
    let diagnostics = InspectionTimestampDiagnostics(times)
    let fps = diagnostics.nominalFps(reported: Double(track.nominalFrameRate))
    return inspectionPayload(uriString, size, timeline.durationUs, fps, diagnostics)
  }

  private func inspectionSize(_ track: AVAssetTrack) throws -> (Int, Int) {
    let size = track.naturalSize.applying(track.preferredTransform)
    guard let width = Int(exactly: abs(size.width).rounded()),
      let height = Int(exactly: abs(size.height).rounded()), width > 0, height > 0 else {
      throw LocalVideoAsset.failure("Invalid video dimensions.")
    }
    return (width, height)
  }

  // Declarative channel payload; diagnostics are for the sampled prefix only.
  private func inspectionPayload(
    _ uri: String, _ size: (Int, Int), _ duration: Int64, _ fps: Double,
    _ diagnostics: InspectionTimestampDiagnostics
  ) -> [String: Any] {
    return [
      "uri": uri, "width": size.0, "height": size.1,
      "nominalFps": fps, "durationUs": duration,
      "hasStableTimestamps": diagnostics.stable,
      "isLikelyReencoded": false,
      "sampledFrameCount": diagnostics.count,
      "hasMonotonicTimestamps": diagnostics.monotonic,
      "hasDuplicatedTimestamps": diagnostics.duplicated,
      "hasIrregularFrameSpacing": diagnostics.irregular,
      "averageFrameIntervalUs": diagnostics.averageIntervalUs.map { $0 as Any } ?? NSNull(),
      "warnings": diagnostics.warnings(fps: fps)
    ]
  }

  private func samplePresentationTimestamps(asset: AVAsset, track: AVAssetTrack, timeline: IOSImportedVideoTimeline,
    limit: Int, deadline: TimeInterval
  ) throws -> [Int64] {
    try VideoInspectionTime.checkDeadline(deadline)
    let reader = try AVAssetReader(asset: asset)
    defer { if reader.status == .reading { reader.cancelReading() } }
    let output = try VideoInspectionTime.configureOutput(reader, track: track)
    try VideoInspectionTime.checkDeadline(deadline)
    guard reader.startReading() else { throw reader.error ?? LocalVideoAsset.failure("Cannot start sample reader.") }
    return try collectInspectionTimes(reader, output, timeline, limit, deadline)
  }

  private func collectInspectionTimes(
    _ reader: AVAssetReader, _ output: AVAssetReaderTrackOutput, _ timeline: IOSImportedVideoTimeline, _ limit: Int,
    _ overallDeadline: TimeInterval
  ) throws -> [Int64] {
    let deadline = VideoInspectionTime.sampleDeadline(overallDeadline)
    var times = [Int64]()
    while times.count < limit {
      guard let time = try nextInspectionTime(output, timeline, deadline) else { break }
      times.append(time)
    }
    guard reader.status == .completed || (reader.status == .reading && times.count == limit) else {
      throw reader.error ?? LocalVideoAsset.failure("Incomplete video inspection.")
    }
    return times
  }

  private func nextInspectionTime(
    _ output: AVAssetReaderTrackOutput, _ timeline: IOSImportedVideoTimeline, _ deadline: TimeInterval
  ) throws -> Int64? {
    return try autoreleasepool {
      try VideoInspectionTime.checkDeadline(deadline)
      let sample = output.copyNextSampleBuffer()
      try VideoInspectionTime.checkDeadline(deadline)
      guard let sample else { return nil }
      guard IOSCompressedSamplePolicy.accepts(sample) else {
        throw LocalVideoAsset.failure("Invalid or inaccessible compressed video sample.")
      }
      return try timeline.presentation(IOSImportedSampleTime.presentation(sample))
    }
  }

}

enum LocalVideoAsset {
  static func url(_ uri: String) throws -> URL {
    guard let url = URL(string: uri), url.isFileURL, (url.host ?? "").isEmpty,
      url.path.hasPrefix("/"), url.query == nil, url.fragment == nil,
      ["mov", "mp4", "m4v"].contains(url.pathExtension.lowercased()) else {
      throw failure("A local MOV, MP4 or M4V file is required.")
    }
    return url
  }

  static func make(_ url: URL) -> AVURLAsset {
    return AVURLAsset(url: url, options: [
      AVURLAssetPreferPreciseDurationAndTimingKey: true,
      AVURLAssetReferenceRestrictionsKey: NSNumber(value: AVAssetReferenceRestrictions.forbidAll.rawValue)
    ])
  }

  // An asset-wide image generator does not carry our explicit reader track selection.
  static func singleVideoTrack(_ asset: AVAsset) throws -> AVAssetTrack {
    let tracks = asset.tracks(withMediaType: .video)
    guard !asset.hasProtectedContent, tracks.count == 1, let track = tracks.first else {
      throw failure("An unprotected asset with exactly one video track is required.")
    }
    return track
  }

  static func failure(_ description: String) -> NSError {
    return NSError(domain: "PaceLens.LocalVideo", code: 1,
      userInfo: [NSLocalizedDescriptionKey: description])
  }
}

enum VideoInspectionTime {
  static func microseconds(_ time: CMTime) throws -> Int64 {
    let scaled = CMTimeConvertScale(time, timescale: 1_000_000, method: .roundHalfAwayFromZero)
    guard time.isNumeric, time.epoch == 0, time.timescale > 0,
      scaled.isNumeric, scaled.epoch == 0, scaled.value >= 0,
      CMTimeCompare(time, .zero) >= 0 else {
      throw LocalVideoAsset.failure("Invalid video time.")
    }
    return scaled.value
  }

  static func positiveDuration(_ duration: CMTime) throws -> Int64 {
    let rounded = try microseconds(duration)
    guard rounded > 0 else { throw LocalVideoAsset.failure("Video duration must be positive.") }
    return rounded
  }

  static func presentation(_ time: CMTime, _ duration: CMTime) throws -> Int64 {
    guard IOSSampleTime.isExact(time) else {
      throw LocalVideoAsset.failure("Exact sample presentation time is unavailable.")
    }
    let rounded = try microseconds(time)
    let durationUs = try positiveDuration(duration)
    guard CMTimeCompare(time, duration) < 0, rounded < durationUs else {
      throw LocalVideoAsset.failure("Presentation time is outside the video navigation range.")
    }
    return rounded
  }

  static func configureOutput(_ reader: AVAssetReader, track: AVAssetTrack) throws -> AVAssetReaderTrackOutput {
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    output.alwaysCopiesSampleData = false
    guard reader.canAdd(output) else { throw LocalVideoAsset.failure("Cannot read video samples.") }
    reader.add(output)
    return output
  }

  static func overallDeadline(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval {
    return now + 12
  }

  static func sampleDeadline(_ overall: TimeInterval,
    now: TimeInterval = ProcessInfo.processInfo.systemUptime
  ) -> TimeInterval {
    return min(overall, now + 8)
  }

  static func checkDeadline(_ deadline: TimeInterval,
    now: TimeInterval = ProcessInfo.processInfo.systemUptime
  ) throws {
    guard deadline.isFinite, now.isFinite, now < deadline else {
      throw LocalVideoAsset.failure("Video sample scan timed out.")
    }
  }
}

/// Refuse a sample whose native output timeline differs from its source PTS.
enum IOSImportedSampleTime {
  static func presentation(_ sample: CMSampleBuffer) throws -> CMTime {
    guard CMSampleBufferIsValid(sample), CMSampleBufferDataIsReady(sample),
      CMSampleBufferGetNumSamples(sample) == 1 else {
      throw LocalVideoAsset.failure("Invalid or inaccessible video sample.")
    }
    return try agreed(CMSampleBufferGetPresentationTimeStamp(sample),
      CMSampleBufferGetOutputPresentationTimeStamp(sample))
  }

  static func agreed(_ source: CMTime, _ output: CMTime) throws -> CMTime {
    guard IOSSampleTime.isExact(source), IOSSampleTime.isExact(output),
      CMTimeCompare(source, output) == 0 else {
      throw LocalVideoAsset.failure("Source and output presentation times do not agree.")
    }
    return source
  }
}

/// Container navigation and the selected track's actual timeline extent are distinct metadata.
struct IOSImportedVideoTimeline {
  let duration: CMTime
  let durationUs: Int64
  let start: CMTime
  let end: CMTime

  init(duration: CMTime, trackRange: CMTimeRange) throws {
    self.duration = duration
    durationUs = try VideoInspectionTime.positiveDuration(duration)
    start = trackRange.start
    end = trackRange.end
    guard trackRange.isValid, start.isNumeric, end.isNumeric,
      start.epoch == 0, end.epoch == 0, CMTimeCompare(start, .zero) >= 0,
      CMTimeCompare(start, end) < 0, CMTimeCompare(end, duration) <= 0 else {
      throw LocalVideoAsset.failure("Invalid selected video track time range.")
    }
  }

  func requireTrackTime(_ time: CMTime) throws {
    guard time.isNumeric, time.epoch == 0,
      CMTimeCompare(time, start) >= 0, CMTimeCompare(time, end) < 0 else {
      throw LocalVideoAsset.failure("Presentation time is outside the selected video track.")
    }
  }

  func presentation(_ time: CMTime) throws -> Int64 {
    try requireTrackTime(time)
    return try VideoInspectionTime.presentation(time, duration)
  }

  func validateRequest(_ selection: IOSSelectedPreviewTime) throws {
    _ = try VideoInspectionTime.presentation(selection.time, duration)
    if selection.requiresExact { try requireTrackTime(selection.time) }
    guard CMTimeCompare(selection.time, end) < 0 else {
      throw LocalVideoAsset.failure("Requested time is beyond the selected video track.")
    }
  }
}

struct InspectionTimestampDiagnostics {
  let count: Int
  let monotonic: Bool
  let duplicated: Bool
  let irregular: Bool
  let averageIntervalUs: Int64?

  init(_ timestamps: [Int64]) {
    count = timestamps.count
    let intervals = zip(timestamps, timestamps.dropFirst()).map { pair in pair.1 - pair.0 }
    monotonic = count >= 2 && intervals.allSatisfy { $0 > 0 }
    duplicated = Set(timestamps).count != count
    let positive = intervals.filter { $0 > 0 }
    averageIntervalUs = monotonic ? Self.average(positive) : nil
    irregular = Self.isIrregular(positive)
  }

  var stable: Bool { count >= 4 && monotonic && !duplicated }

  private static func average(_ intervals: [Int64]) -> Int64? {
    guard !intervals.isEmpty else { return nil }
    let mean = intervals.reduce(0.0) { $0 + Double($1) } / Double(intervals.count)
    return Int64(exactly: mean.rounded(.towardZero))
  }

  private static func isIrregular(_ intervals: [Int64]) -> Bool {
    let sorted = intervals.sorted()
    guard !sorted.isEmpty else { return false }
    let median = sorted[sorted.count / 2]
    return intervals.contains { abs($0 - median) > Int64(Double(median) * 0.35) }
  }

  func nominalFps(reported: Double) -> Double {
    if reported.isFinite && reported >= 1 { return reported }
    guard let interval = averageIntervalUs, interval > 0 else { return 0 }
    return 1_000_000 / Double(interval)
  }

  func warnings(fps: Double) -> [String] {
    var result = ["Timing diagnostics describe sampled compressed buffers, not verified decoded frames or sensor timing."]
    if fps < 120 { result.append("120 FPS or higher is recommended.") }
    if fps < 60 { result.append("Video below 60 FPS is not suitable for analysis.") }
    if !stable { result.append("Video timestamps are not reliable enough.") }
    if irregular { result.append("Video frame spacing is irregular; analysis must use timestamps.") }
    return result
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

enum IOSSelectedPreviewTimeError: Error, Equatable {
  case notExact
}

/// The rounded navigation key never replaces an explicitly requested native PTS.
struct IOSSelectedPreviewTime {
  let time: CMTime
  let requiresExact: Bool

  private init(time: CMTime, requiresExact: Bool) {
    self.time = time
    self.requiresExact = requiresExact
  }

  static func parse(_ raw: Any?, rounded: Int64) throws -> IOSSelectedPreviewTime {
    guard rounded >= 0 else { throw LocalVideoAsset.failure("Invalid preview time.") }
    guard let raw else {
      return IOSSelectedPreviewTime(time: CMTime(value: rounded, timescale: 1_000_000),
        requiresExact: false)
    }
    guard let pair = raw as? [Int64], pair.count == 2,
      pair[0] >= 0, pair[1] > 0, pair[1] <= Int64(Int32.max) else {
      throw LocalVideoAsset.failure("Invalid native presentation time.")
    }
    let time = CMTime(value: pair[0], timescale: Int32(pair[1]))
    guard try VideoInspectionTime.microseconds(time) == rounded else {
      throw LocalVideoAsset.failure("Contradictory native presentation time.")
    }
    return IOSSelectedPreviewTime(time: time, requiresExact: true)
  }

  func presentation(_ actual: CMTime, timeline: IOSImportedVideoTimeline) throws -> Int64 {
    try timeline.requireTrackTime(actual)
    return try presentation(actual, duration: timeline.duration)
  }

  func presentation(_ actual: CMTime, duration: CMTime) throws -> Int64 {
    let rounded = try VideoInspectionTime.presentation(actual, duration)
    if requiresExact && CMTimeCompare(actual, time) != 0 {
      throw IOSSelectedPreviewTimeError.notExact
    }
    return rounded
  }
}

/// One queued request at most; no continuous frame transfer or native image cache.
private final class SelectedVideoFrameChannel {
  private let readScope: IOSVideoReadScope
  private let worker = DispatchQueue(label: "pacelens.video_preview", qos: .userInitiated)
  private var busy = false
  private static let maxDimension = 640
  private static let maxEncodedBytes = 2 * 1024 * 1024

  private init(readScope: IOSVideoReadScope) {
    self.readScope = readScope
  }

  static func register(messenger: FlutterBinaryMessenger, readScope: IOSVideoReadScope) {
    let handler = SelectedVideoFrameChannel(readScope: readScope)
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
    guard !busy, let ticket = readScope.beginRead() else {
      result(FlutterError(code: "FRAME_BUSY", message: "A frame request is already active.", details: nil))
      return
    }
    busy = true
    worker.async {
      let response = autoreleasepool { self.response(call) }
      DispatchQueue.main.async {
        self.busy = false
        if self.readScope.endRead(ticket) { result(response) }
      }
    }
  }

  private func response(_ call: FlutterMethodCall) -> Any {
    do {
      if call.method == "timestampIndex" {
        return try timestampIndex(url: localURL(call.arguments))
      }
      let (url, selection) = try request(call.arguments)
      return try decode(url: url, selection: selection)
    } catch IOSSelectedPreviewTimeError.notExact {
      return FlutterError(code: "FRAME_NOT_EXACT",
        message: "No frame at the exact requested presentation time.", details: nil)
    } catch {
      return FlutterError(code: "FRAME_PREVIEW_FAILED", message: error.localizedDescription, details: nil)
    }
  }

  private func request(_ arguments: Any?) throws -> (URL, IOSSelectedPreviewTime) {
    guard let args = arguments as? [String: Any],
      let timestamp = args["timestampUs"] as? Int64, timestamp >= 0 else {
      throw failure("A nonnegative integer timestamp is required.")
    }
    return (try localURL(args),
      try IOSSelectedPreviewTime.parse(args["nativeTime"], rounded: timestamp))
  }

  private func localURL(_ arguments: Any?) throws -> URL {
    guard let args = arguments as? [String: Any], let uri = args["uri"] as? String else {
      throw failure("A local video URI is required.")
    }
    return try LocalVideoAsset.url(uri)
  }

  // Reads compressed samples only. Presentation candidates require exact preview retrieval.
  private func timestampIndex(url: URL) throws -> [String: Any] {
    let deadline = VideoInspectionTime.overallDeadline()
    let result = try timestampIndexWithinBudget(url: url, deadline: deadline)
    try VideoInspectionTime.checkDeadline(deadline)
    return result
  }

  private func timestampIndexWithinBudget(url: URL, deadline: TimeInterval) throws -> [String: Any] {
    let asset = localAsset(url)
    try VideoInspectionTime.checkDeadline(deadline)
    let track = try LocalVideoAsset.singleVideoTrack(asset)
    let timeline = try IOSImportedVideoTimeline(duration: asset.duration, trackRange: track.timeRange)
    try VideoInspectionTime.checkDeadline(deadline)
    let reader = try AVAssetReader(asset: asset)
    defer { if reader.status == .reading { reader.cancelReading() } }
    let output = try VideoInspectionTime.configureOutput(reader, track: track)
    try VideoInspectionTime.checkDeadline(deadline)
    guard reader.startReading() else { throw reader.error ?? failure("Cannot start sample reader.") }
    return try collectTimestamps(reader, output: output, timeline: timeline, overallDeadline: deadline)
  }

  private func collectTimestamps(
    _ reader: AVAssetReader, output: AVAssetReaderTrackOutput, timeline: IOSImportedVideoTimeline,
    overallDeadline: TimeInterval
  ) throws -> [String: Any] {
    let deadline = VideoInspectionTime.sampleDeadline(overallDeadline)
    var timestamps = [Int64: CMTime]()
    while let time = try nextTimestamp(output, deadline: deadline) {
      let rounded = try timeline.presentation(time)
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
      try VideoInspectionTime.checkDeadline(deadline)
      let sample = output.copyNextSampleBuffer()
      try VideoInspectionTime.checkDeadline(deadline)
      guard let sample else { return nil }
      guard IOSCompressedSamplePolicy.accepts(sample) else {
        throw failure("Invalid or inaccessible compressed video sample.")
      }
      return try IOSImportedSampleTime.presentation(sample)
    }
  }

  private func decode(url: URL, selection: IOSSelectedPreviewTime) throws -> [String: Any] {
    let deadline = IOSPreviewDeadline()
    let result = try decodeWithinBudget(url: url, selection: selection, deadline: deadline)
    try deadline.checkActive()
    return result
  }

  private func decodeWithinBudget(url: URL, selection: IOSSelectedPreviewTime,
    deadline: IOSPreviewDeadline) throws -> [String: Any] {
    let asset = localAsset(url)
    try deadline.checkActive()
    let track = try LocalVideoAsset.singleVideoTrack(asset)
    let timeline = try IOSImportedVideoTimeline(duration: asset.duration, trackRange: track.timeRange)
    try validate(track: track, selection: selection, timeline: timeline)
    try deadline.checkActive()
    if let mapped = try mappedPreview(asset: asset, track: track,
      selection: selection, timeline: timeline, deadline: deadline) { return mapped }
    try deadline.checkActive()
    return try generatedPreview(asset: asset, selection: selection, timeline: timeline, deadline: deadline)
  }

  private func mappedPreview(asset: AVAsset, track: AVAssetTrack, selection: IOSSelectedPreviewTime,
    timeline: IOSImportedVideoTimeline, deadline: IOSPreviewDeadline) throws -> [String: Any]? {
    guard let frame = try DecodedLumaPreviewSource.frame(asset: asset, track: track,
        selection: selection, timeline: timeline, deadline: deadline) else { return nil }
    try deadline.checkActive()
    let timestamp = try selection.presentation(frame.time, timeline: timeline)
    try deadline.checkActive()
    var result = try payload(image: frame.image, timestamp: timestamp, nativeTime: frame.time)
    result["geometry"] = frame.grid.geometry(decoderAspect: frame.decoderAspect)
    return result
  }

  private func generatedPreview(asset: AVAsset, selection: IOSSelectedPreviewTime,
    timeline: IOSImportedVideoTimeline, deadline: IOSPreviewDeadline) throws -> [String: Any] {
    let generator = imageGenerator(asset)
    var actualTime = CMTime.invalid
    try deadline.checkActive()
    // Synchronous API supports the existing iOS deployment target; runs off the UI thread.
    let image = try generator.copyCGImage(at: selection.time, actualTime: &actualTime)
    try deadline.checkActive()
    let timestamp = try selection.presentation(actualTime, timeline: timeline)
    try deadline.checkActive()
    return try payload(image: image, timestamp: timestamp, nativeTime: actualTime)
  }

  private func localAsset(_ url: URL) -> AVURLAsset {
    return LocalVideoAsset.make(url)
  }

  private func validate(track: AVAssetTrack, selection: IOSSelectedPreviewTime,
    timeline: IOSImportedVideoTimeline) throws {
    try timeline.validateRequest(selection)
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
