import AVFoundation
import CoreFoundation
import CoreVideo
import Flutter
import UIKit
import XCTest
@testable import Runner

class RunnerTests: XCTestCase {

  private func staging() -> SavedReportStaging {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
    return SavedReportStaging(directory: directory)
  }

  func testReportStagingPreservesUTF8AndRemovesOnlyOwnedFile() throws {
    let storage = staging()
    let data = Data(#"{"warning":"বাংলা"}"#.utf8)
    let file = try storage.stage(data)
    XCTAssertEqual(file.lastPathComponent, "PaceLens-report.json")
    XCTAssertEqual(try Data(contentsOf: file), data)
    let other = storage.directory.appendingPathComponent("unrelated.txt")
    try Data([1]).write(to: other)
    storage.remove()
    XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: other.path))
  }

  func testReportStagingRejectsEmptyAndOversizedPayloads() throws {
    let storage = staging()
    XCTAssertThrowsError(try storage.stage(Data()))
    XCTAssertThrowsError(try storage.stage(Data(count: SavedReportStaging.maxBytes + 1)))
    XCTAssertFalse(FileManager.default.fileExists(atPath: storage.file.path))
    let capped = Data(repeating: 0x30, count: SavedReportStaging.maxBytes)
    let file = try storage.stage(capped)
    XCTAssertEqual(try Data(contentsOf: file), capped)
  }

  func testReportStagingReplacesPreviousPayloadWithoutAppending() throws {
    let storage = staging()
    _ = try storage.stage(Data("previous report".utf8))
    let current = Data("new".utf8)
    let file = try storage.stage(current)
    XCTAssertEqual(try Data(contentsOf: file), current)
    storage.remove()
    storage.remove()
    XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
  }

  func testInspectionTimeMatchesNativePreviewRounding() throws {
    XCTAssertEqual(try VideoInspectionTime.microseconds(CMTime(value: 1, timescale: 60)), 16667)
    XCTAssertEqual(try VideoInspectionTime.microseconds(CMTime(value: 1, timescale: 2_000_000)), 1)
    XCTAssertThrowsError(try VideoInspectionTime.microseconds(.invalid))
    XCTAssertThrowsError(try VideoInspectionTime.microseconds(CMTime(value: -1, timescale: 2_000_000)))
    XCTAssertThrowsError(try VideoInspectionTime.presentation(.zero, .zero))
  }

  func testInspectionDiagnosticsRejectReorderedAndNonadjacentDuplicates() {
    let diagnostics = InspectionTimestampDiagnostics([0, 8333, 16667, 8333])
    XCTAssertFalse(diagnostics.monotonic)
    XCTAssertTrue(diagnostics.duplicated)
    XCTAssertFalse(diagnostics.stable)
    XCTAssertNil(diagnostics.averageIntervalUs)
    XCTAssertEqual(diagnostics.nominalFps(reported: .nan), 0)
  }

  func testInspectionDiagnosticsRetainObservedPrefixEvidence() {
    let diagnostics = InspectionTimestampDiagnostics([0, 8333, 16667, 25000])
    XCTAssertTrue(diagnostics.stable)
    XCTAssertFalse(diagnostics.duplicated)
    XCTAssertEqual(diagnostics.averageIntervalUs, 8333)
    XCTAssertEqual(diagnostics.nominalFps(reported: 120), 120)
    XCTAssertGreaterThan(diagnostics.nominalFps(reported: 0), 120)
    XCTAssertFalse(InspectionTimestampDiagnostics([0, 8333]).stable)
  }

  func testLocalVideoAssetRejectsNetworkAndIndirectUris() throws {
    XCTAssertTrue(try LocalVideoAsset.url("file:///tmp/clip.MOV").isFileURL)
    for uri in ["https://example.com/clip.mov", "file://host/tmp/clip.mov",
                "file:///tmp/clip.mov?x=1", "file:///tmp/clip.txt", "clip.mov"] {
      XCTAssertThrowsError(try LocalVideoAsset.url(uri))
    }
  }
  func testDecodedLumaGridUsesActualStrideAndOrthogonalRotation() throws {
    let source: [UInt8] = [1, 2, 3, 99, 4, 5, 6, 99]
    let cases: [(Int, [UInt8])] = [(0, [1, 2, 3, 4, 5, 6]),
      (90, [4, 1, 5, 2, 6, 3]), (180, [6, 5, 4, 3, 2, 1]), (270, [3, 6, 2, 5, 1, 4])]
    for (rotation, expected) in cases {
      let grid = try XCTUnwrap(DecodedLumaGrid(width: 3, height: 2, rotation: rotation))
      let result = source.withUnsafeBufferPointer { grid.sample($0.baseAddress!, stride: 4) }
      XCTAssertEqual(result, Data(expected))
    }
  }

  func testDecodedLumaGridBoundsAndNonIntegerDecimation() throws {
    let grid = try XCTUnwrap(DecodedLumaGrid(width: 641, height: 320, rotation: 90))
    XCTAssertEqual(grid.uprightWidth, 320)
    XCTAssertEqual(grid.uprightHeight, 640)
    XCTAssertEqual(grid.sourceOffset(x: 0, y: 639, stride: 672), 319 * 672 + 639)
    XCTAssertNil(DecodedLumaGrid(width: 4097, height: 1, rotation: 0))
    XCTAssertNil(DecodedLumaGrid(width: 10, height: 10, rotation: 45))
    XCTAssertNil(DecodedLumaGrid.rotation(CGAffineTransform(scaleX: -1, y: 1)))
    XCTAssertEqual(DecodedLumaGrid.rotation(CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 320, ty: 0)), 90)
  }
  func testIOSAspectRejectsMalformedAndBooleanValues() {
    let horizontal = kCVImageBufferPixelAspectRatioHorizontalSpacingKey
    let vertical = kCVImageBufferPixelAspectRatioVerticalSpacingKey
    let invalid: [Any] = [true, 0, -1, 1.5, Double.infinity, Int64(Int32.max) + 1, "2"]
    for value in invalid {
      let raw = [horizontal as String: value, vertical as String: 1]
      XCTAssertNil(IOSPixelAspect.parse(raw, horizontal: horizontal, vertical: vertical))
    }
    XCTAssertNil(IOSPixelAspect.parse(nil, horizontal: horizontal, vertical: vertical))
  }

  func testIOSDecoderAspectReadsOnlyExplicitAttachment() throws {
    var pixelBuffer: CVPixelBuffer?
    let status = CVPixelBufferCreate(kCFAllocatorDefault, 4, 4,
      kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, &pixelBuffer)
    XCTAssertEqual(status, kCVReturnSuccess)
    let buffer = try XCTUnwrap(pixelBuffer)
    XCTAssertNil(IOSPixelAspect.decoder(buffer))
    let ratio = [kCVImageBufferPixelAspectRatioHorizontalSpacingKey as String: 4,
      kCVImageBufferPixelAspectRatioVerticalSpacingKey as String: 3]
    CVBufferSetAttachment(buffer, kCVImageBufferPixelAspectRatioKey, ratio as CFDictionary, .shouldPropagate)
    XCTAssertEqual(IOSPixelAspect.decoder(buffer), IOSPixelAspect(width: 4, height: 3))
    CVBufferRemoveAttachment(buffer, kCVImageBufferPixelAspectRatioKey)
    XCTAssertNil(IOSPixelAspect.decoder(buffer))
  }

  func testIOSAspectPayloadDoesNotSubstituteTrackForDecoder() throws {
    let track = IOSPixelAspect(width: 2, height: 1)
    let grid = try XCTUnwrap(DecodedLumaGrid(width: 16, height: 8, rotation: 0, trackAspect: track))
    let geometry = grid.geometry(decoderAspect: nil)
    let reports = try XCTUnwrap(geometry["pixelAspect"] as? [String: Any])
    XCTAssertEqual(reports["track"] as? [String: Int], track.payload)
    XCTAssertTrue(reports["decoder"] is NSNull)
  }
  func testIOSFormatAspectReadsExplicitExtension() throws {
    let ratio = [kCMFormatDescriptionKey_PixelAspectRatioHorizontalSpacing as String: 8,
      kCMFormatDescriptionKey_PixelAspectRatioVerticalSpacing as String: 6]
    let extensions = [kCMFormatDescriptionExtension_PixelAspectRatio as String: ratio]
    var format: CMVideoFormatDescription?
    let status = CMVideoFormatDescriptionCreate(allocator: kCFAllocatorDefault,
      codecType: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, width: 16, height: 8,
      extensions: extensions as CFDictionary, formatDescriptionOut: &format)
    XCTAssertEqual(status, noErr)
    XCTAssertEqual(IOSPixelAspect.track(try XCTUnwrap(format)), IOSPixelAspect(width: 8, height: 6))
  }
  func testIOSFixedRateUsesExactDurationEndpoint() {
    let slow = CMTime(value: 1, timescale: 30)
    XCTAssertEqual(IOSFixedCaptureRate.endpoint(minimum: CMTime(value: 2, timescale: 240), maximum: slow), 120)
    XCTAssertEqual(IOSFixedCaptureRate.endpoint(minimum: CMTime(value: 1, timescale: 240), maximum: slow), 240)
    XCTAssertNil(IOSFixedCaptureRate.endpoint(minimum: CMTime(value: 1001, timescale: 120000), maximum: slow))
    XCTAssertNil(IOSFixedCaptureRate.endpoint(minimum: .invalid, maximum: slow))
    XCTAssertNil(IOSFixedCaptureRate.endpoint(minimum: slow, maximum: CMTime(value: 1, timescale: 120)))
  }

  func testIOSFixedRequestRequiresCurrentExactFormatAndRate() throws {
    var map: [String: Any] = ["cameraId": "rear", "nativeFormatId": "format",
      "width": 1920, "height": 1080, "minimumFps": 120.0, "maximumFps": 120.0]
    let request = try XCTUnwrap(IOSFixedCaptureRequest(map))
    let dims = CMVideoDimensions(width: 1920, height: 1080)
    XCTAssertTrue(request.matches(camera: "rear", format: "format", dimensions: dims, fps: 120))
    XCTAssertFalse(request.matches(camera: "rear", format: "changed", dimensions: dims, fps: 120))
    XCTAssertFalse(request.matches(camera: "rear", format: "format", dimensions: dims, fps: 240))
    map["minimumFps"] = 60
    XCTAssertNil(IOSFixedCaptureRequest(map))
    map["minimumFps"] = true
    XCTAssertNil(IOSFixedCaptureRequest(map))
  }
  func testIOSCaptureReadbackRequiresBothExactRationalDurations() {
    let rate = CMTime(value: 1, timescale: 120)
    let equivalent = CMTime(value: 2, timescale: 240)
    let slower = CMTime(value: 1, timescale: 60)
    XCTAssertTrue(IOSCaptureReadback.durationsMatch(expected: rate, minimum: equivalent, maximum: rate))
    XCTAssertFalse(IOSCaptureReadback.durationsMatch(expected: rate, minimum: rate, maximum: slower))
    XCTAssertFalse(IOSCaptureReadback.durationsMatch(expected: rate, minimum: .invalid, maximum: rate))
    XCTAssertFalse(IOSCaptureReadback.durationsMatch(expected: .zero, minimum: .zero, maximum: .zero))
  }

  func testIOSCaptureReadbackChecksActualBufferDimensionsAndPixelFormat() throws {
    let format = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
    var buffer: CVPixelBuffer?
    XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 16, 8, format, nil, &buffer), kCVReturnSuccess)
    let sample = try XCTUnwrap(buffer)
    let actual = CMVideoDimensions(width: 16, height: 8)
    XCTAssertTrue(IOSCaptureReadback.matches(sample, dimensions: actual, pixelFormat: format))
    XCTAssertFalse(IOSCaptureReadback.matches(sample, dimensions: CMVideoDimensions(width: 8, height: 16), pixelFormat: format))
    XCTAssertFalse(IOSCaptureReadback.matches(sample, dimensions: actual, pixelFormat: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange))
  }

  func testIOSDeliveredCadenceUsesExactRationalIntervals() throws {
    var cadence = IOSSampleCadenceAccumulator()
    cadence.recordDelivery(pts: .zero, matchesFormat: true)
    cadence.recordDelivery(pts: CMTime(value: 2, timescale: 240), matchesFormat: true)
    cadence.recordDelivery(pts: CMTime(value: 3, timescale: 120), matchesFormat: true)
    let evidence = cadence.evidence
    XCTAssertEqual(evidence.delivered, 3)
    XCTAssertEqual(evidence.accepted, 3)
    XCTAssertEqual(evidence.adjacentIntervals, 2)
    XCTAssertEqual(CMTimeCompare(try XCTUnwrap(evidence.minimumInterval), CMTime(value: 1, timescale: 120)), 0)
    XCTAssertEqual(CMTimeCompare(try XCTUnwrap(evidence.maximumInterval), CMTime(value: 2, timescale: 120)), 0)
    XCTAssertEqual(CMTimeCompare(try XCTUnwrap(evidence.continuousElapsed), CMTime(value: 3, timescale: 120)), 0)
  }

  func testIOSDropAndRejectedSamplesBreakAdjacency() {
    var cadence = IOSSampleCadenceAccumulator()
    cadence.recordDelivery(pts: .zero, matchesFormat: true)
    cadence.recordDropNotification()
    cadence.recordDelivery(pts: CMTime(value: 2, timescale: 120), matchesFormat: true)
    cadence.recordDelivery(pts: CMTime(value: 3, timescale: 120), matchesFormat: false)
    cadence.recordDelivery(pts: .invalid, matchesFormat: true)
    cadence.recordDelivery(pts: CMTime(value: 5, timescale: 120), matchesFormat: true)
    XCTAssertEqual(cadence.evidence.delivered, 5)
    XCTAssertEqual(cadence.evidence.rejected, 2)
    XCTAssertEqual(cadence.evidence.dropNotifications, 1)
    XCTAssertEqual(cadence.evidence.adjacentIntervals, 0)
    XCTAssertNil(cadence.evidence.continuousElapsed)
  }

  func testIOSCadenceRejectsDuplicateAndBackwardIntervals() {
    var cadence = IOSSampleCadenceAccumulator()
    cadence.recordDelivery(pts: CMTime(value: 2, timescale: 120), matchesFormat: true)
    cadence.recordDelivery(pts: CMTime(value: 4, timescale: 240), matchesFormat: true)
    cadence.recordDelivery(pts: CMTime(value: 1, timescale: 120), matchesFormat: true)
    XCTAssertEqual(cadence.evidence.invalidIntervals, 2)
    XCTAssertNil(cadence.evidence.minimumInterval)
    XCTAssertNil(cadence.evidence.continuousElapsed)
  }

  func testIOSCadenceRejectsNonExactAndNonZeroEpochTimes() {
    let rounded = CMTime(value: 1, timescale: 120, flags: [.valid, .hasBeenRounded], epoch: 0)
    let otherEpoch = CMTime(value: 1, timescale: 120, flags: .valid, epoch: 1)
    XCTAssertFalse(IOSSampleTime.isExact(rounded))
    XCTAssertFalse(IOSSampleTime.isExact(otherEpoch))
    XCTAssertFalse(IOSSampleTime.isExact(CMTime(value: -1, timescale: 120)))
    XCTAssertFalse(IOSSampleTime.isExact(.indefinite))
  }

  func testIOSCadenceCannotMeasureSingleDelivery() {
    var cadence = IOSSampleCadenceAccumulator()
    cadence.recordDelivery(pts: .zero, matchesFormat: true)
    XCTAssertNil(cadence.evidence.continuousElapsed)
    XCTAssertNil(cadence.evidence.maximumInterval)
  }


  func testIOSWriterAdmissionOnlyCountsExplicitAcceptance() throws {
    var admission = IOSWriterAdmission()
    let pts = CMTime(value: 3, timescale: 120)
    try admission.validate(pts)
    XCTAssertEqual(admission.count, 0)
    admission.recordAccepted(pts)
    XCTAssertEqual(admission.count, 1)
    XCTAssertThrowsError(try admission.validate(CMTime(value: 6, timescale: 240)))
    XCTAssertThrowsError(try admission.validate(.zero))
    XCTAssertThrowsError(try admission.validate(.invalid))
    XCTAssertEqual(admission.count, 1)
  }

  func testIOSWriterAdmissionUsesExactSpanFromFirstTimestamp() throws {
    var admission = IOSWriterAdmission()
    let first = CMTime(value: 1200, timescale: 120)
    try admission.validate(first)
    admission.recordAccepted(first)
    try admission.validate(CMTime(value: 2400, timescale: 120))
    XCTAssertThrowsError(try admission.validate(CMTime(value: 2401, timescale: 120))) { error in
      XCTAssertEqual(error as? IOSVideoWriterError, .timeBudget)
    }
  }

  func testIOSWriterAdmissionRejectsSampleBudgetBeforeAppend() throws {
    var admission = IOSWriterAdmission()
    for index in 0..<IOSWriterAdmission.maximumSamples {
      let pts = CMTime(value: Int64(index), timescale: 240)
      try admission.validate(pts)
      admission.recordAccepted(pts)
    }
    XCTAssertThrowsError(try admission.validate(CMTime(value: 2400, timescale: 240))) { error in
      XCTAssertEqual(error as? IOSVideoWriterError, .sampleBudget)
    }
    XCTAssertEqual(admission.count, 2400)
  }

}
