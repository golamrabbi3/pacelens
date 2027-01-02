import AVFoundation
import CoreFoundation
import CoreVideo
import Flutter
import UIKit
import XCTest
@testable import Runner

class RunnerTests: XCTestCase {

  func testClipExportRequestWaitsForCleanupAndIgnoresDuplicateFinish() {
    let cleanup = TestClipExportCleanup()
    var replies = 0
    var completions = 0
    let request = NativeFileExportRequest(source: TestClipExportSource()) { value in
      XCTAssertEqual(value as? Bool, true)
      replies += 1
    }
    request.staged = cleanup.stage
    request.finish(true) { completions += 1 }
    request.finish(false) { XCTFail("Duplicate finish") }
    XCTAssertEqual(cleanup.calls, 1)
    XCTAssertEqual(replies, 0)
    XCTAssertEqual(completions, 0)
    cleanup.complete(.success(()))
    XCTAssertEqual(replies, 1)
    XCTAssertEqual(completions, 1)
  }

  func testClipExportRequestDetachDuringCleanupDropsReply() {
    let cleanup = TestClipExportCleanup()
    let request = NativeFileExportRequest(source: TestClipExportSource()) { _ in
      XCTFail("Detached engine received export result")
    }
    var finished = false
    request.staged = cleanup.stage
    request.finish(true) { finished = true }
    request.interrupt(FlutterError(code: "EXPORT_INTERRUPTED", message: nil, details: nil), detached: true)
    XCTAssertFalse(finished)
    cleanup.complete(.success(()))
    XCTAssertTrue(finished)
  }

  func testClipExportRequestInterruptedBeforeStageStillCleansFile() {
    let cleanup = TestClipExportCleanup()
    var replyCode: String?
    let request = NativeFileExportRequest(source: TestClipExportSource()) { value in
      replyCode = (value as? FlutterError)?.code
    }
    request.interrupt(FlutterError(code: "EXPORT_INTERRUPTED", message: nil, details: nil), detached: false)
    request.staged = cleanup.stage
    request.finish(true) {}
    XCTAssertNil(replyCode)
    cleanup.complete(.success(()))
    XCTAssertEqual(replyCode, "EXPORT_INTERRUPTED")
  }

  func testClipExportRequestReportsCleanupFailureNotSuccess() {
    let cleanup = TestClipExportCleanup()
    var replyCode: String?
    let request = NativeFileExportRequest(source: TestClipExportSource()) { value in
      replyCode = (value as? FlutterError)?.code
    }
    request.staged = cleanup.stage
    request.finish(true) {}
    cleanup.complete(.failure(IOSCaptureScratchError.unavailable))
    XCTAssertEqual(replyCode, "CLIP_EXPORT_CLEANUP_FAILED")
  }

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

  func testLocalVideoRejectsAssetWithOnlyAudio() throws {
    let asset = AVMutableComposition()
    _ = try XCTUnwrap(asset.addMutableTrack(withMediaType: .audio, preferredTrackID: 1))
    XCTAssertThrowsError(try LocalVideoAsset.singleVideoTrack(asset))
  }

  func testLocalVideoAllowsSingleVideoWithSeparateAudioTrack() throws {
    let asset = AVMutableComposition()
    let video = try XCTUnwrap(asset.addMutableTrack(withMediaType: .video, preferredTrackID: 1))
    _ = try XCTUnwrap(asset.addMutableTrack(withMediaType: .audio, preferredTrackID: 2))
    XCTAssertEqual(try LocalVideoAsset.singleVideoTrack(asset).trackID, video.trackID)
  }

  func testLocalVideoRejectsAmbiguousMultipleVideoTracks() throws {
    let asset = AVMutableComposition()
    _ = try XCTUnwrap(asset.addMutableTrack(withMediaType: .video, preferredTrackID: 1))
    _ = try XCTUnwrap(asset.addMutableTrack(withMediaType: .video, preferredTrackID: 2))
    XCTAssertEqual(asset.tracks(withMediaType: .video).count, 2)
    XCTAssertThrowsError(try LocalVideoAsset.singleVideoTrack(asset))
  }

  func testInspectionTimeMatchesNativePreviewRounding() throws {
    XCTAssertEqual(try VideoInspectionTime.microseconds(CMTime(value: 1, timescale: 60)), 16667)
    XCTAssertEqual(try VideoInspectionTime.microseconds(CMTime(value: 1, timescale: 2_000_000)), 1)
    XCTAssertThrowsError(try VideoInspectionTime.microseconds(.invalid))
    XCTAssertThrowsError(try VideoInspectionTime.microseconds(CMTime(value: -1, timescale: 2_000_000)))
    XCTAssertThrowsError(try VideoInspectionTime.presentation(.zero, .zero))
  }

  func testImportedPresentationRejectsRoundedNavigationKeyAtDuration() throws {
    let duration = CMTime(value: 1, timescale: 1)
    let justBeforeEnd = CMTime(value: 1_999_999, timescale: 2_000_000)
    XCTAssertTrue(CMTimeCompare(justBeforeEnd, duration) < 0)
    XCTAssertEqual(try VideoInspectionTime.microseconds(justBeforeEnd), 1_000_000)
    XCTAssertThrowsError(try VideoInspectionTime.presentation(justBeforeEnd, duration))
    let inRange = CMTime(value: 999_999, timescale: 1_000_000)
    XCTAssertEqual(try VideoInspectionTime.presentation(inRange, duration), 999_999)
  }

  func testImportedPresentationRejectsRationalTimeOutsideRoundedDownDuration() throws {
    let duration = CMTime(value: 9_999_994, timescale: 10_000_000)
    let actual = CMTime(value: 9_999_991, timescale: 10_000_000)
    XCTAssertTrue(CMTimeCompare(actual, duration) < 0)
    XCTAssertEqual(try VideoInspectionTime.positiveDuration(duration), 999_999)
    XCTAssertThrowsError(try VideoInspectionTime.presentation(actual, duration))
  }

  func testSelectedPreviewRejectsExactAndFreeResultsAtRoundedDuration() throws {
    let duration = CMTime(value: 1, timescale: 1)
    let actual = CMTime(value: 1_999_999, timescale: 2_000_000)
    let exact = try IOSSelectedPreviewTime.parse([Int64(1_999_999), 2_000_000], rounded: 1_000_000)
    let free = try IOSSelectedPreviewTime.parse(nil, rounded: 999_999)
    XCTAssertThrowsError(try exact.presentation(actual, duration: duration))
    XCTAssertThrowsError(try free.presentation(actual, duration: duration))
  }

  private func delayedVideoTimeline() throws -> IOSImportedVideoTimeline {
    return try IOSImportedVideoTimeline(duration: CMTime(value: 10, timescale: 1),
      trackRange: CMTimeRange(start: CMTime(value: 2, timescale: 1),
        duration: CMTime(value: 4, timescale: 1)))
  }

  func testImportedTrackBoundsRejectLeadingAndTrailingNonVideoTime() throws {
    let timeline = try delayedVideoTimeline()
    XCTAssertEqual(timeline.durationUs, 10_000_000)
    XCTAssertThrowsError(try timeline.presentation(CMTime(value: 1, timescale: 1)))
    XCTAssertEqual(try timeline.presentation(CMTime(value: 2, timescale: 1)), 2_000_000)
    XCTAssertEqual(try timeline.presentation(CMTime(value: 5999, timescale: 1000)), 5_999_000)
    XCTAssertThrowsError(try timeline.presentation(CMTime(value: 6, timescale: 1)))
  }

  func testImportedTrackRejectsEmptyAndContradictoryRange() {
    let duration = CMTime(value: 10, timescale: 1)
    XCTAssertThrowsError(try IOSImportedVideoTimeline(duration: duration,
      trackRange: CMTimeRange(start: .zero, duration: .zero)))
    XCTAssertThrowsError(try IOSImportedVideoTimeline(duration: duration,
      trackRange: CMTimeRange(start: .zero, duration: CMTime(value: 11, timescale: 1))))
    XCTAssertThrowsError(try IOSImportedVideoTimeline(duration: duration, trackRange: .invalid))
  }

  func testImportedTrackRequestAllowsFreeLeadingSeekButRejectsExactAndTrailingSeek() throws {
    let timeline = try delayedVideoTimeline()
    let free = try IOSSelectedPreviewTime.parse(nil, rounded: 0)
    let exact = try IOSSelectedPreviewTime.parse([Int64(0), 1], rounded: 0)
    let trailing = try IOSSelectedPreviewTime.parse(nil, rounded: 6_000_000)
    XCTAssertNoThrow(try timeline.validateRequest(free))
    XCTAssertThrowsError(try timeline.validateRequest(exact))
    XCTAssertThrowsError(try timeline.validateRequest(trailing))
    XCTAssertThrowsError(try free.presentation(.zero, timeline: timeline))
    XCTAssertEqual(try free.presentation(CMTime(value: 2, timescale: 1), timeline: timeline), 2_000_000)
  }

  func testImportedInspectionBudgetCapsSampleScanAndOverallWork() throws {
    let overall = VideoInspectionTime.overallDeadline(now: 50)
    XCTAssertEqual(overall, 62)
    XCTAssertEqual(VideoInspectionTime.sampleDeadline(overall, now: 50), 58)
    XCTAssertEqual(VideoInspectionTime.sampleDeadline(overall, now: 57), 62)
    XCTAssertNoThrow(try VideoInspectionTime.checkDeadline(overall, now: 61.999))
    XCTAssertThrowsError(try VideoInspectionTime.checkDeadline(overall, now: 62))
  }

  func testImportedInspectionExpiredSetupCannotResetScanBudget() {
    let overall = VideoInspectionTime.overallDeadline(now: 50)
    let scan = VideoInspectionTime.sampleDeadline(overall, now: 63)
    XCTAssertEqual(scan, overall)
    XCTAssertThrowsError(try VideoInspectionTime.checkDeadline(scan, now: 63))
    XCTAssertThrowsError(try VideoInspectionTime.checkDeadline(scan, now: .infinity))
  }

  func testSelectedPreviewDeadlineRejectsAtOverallBoundary() throws {
    var now: TimeInterval = 50
    let deadline = IOSPreviewDeadline(clock: { now })
    now = 61.999
    XCTAssertNoThrow(try deadline.checkActive())
    now = 62
    XCTAssertThrowsError(try deadline.checkActive())
  }

  func testMappedScanDeadlineRetainsEightSecondLimit() throws {
    var now: TimeInterval = 50
    let deadline = IOSPreviewDeadline(clock: { now })
    let scan = deadline.mappedScanLimit()
    now = 57.999
    XCTAssertNoThrow(try scan.checkActive())
    now = 58
    XCTAssertThrowsError(try scan.checkActive())
    XCTAssertNoThrow(try deadline.checkActive())
  }

  func testMappedScanDeadlineCannotExtendOverallBudget() throws {
    var now: TimeInterval = 50
    let deadline = IOSPreviewDeadline(clock: { now })
    now = 56
    let scan = deadline.mappedScanLimit()
    now = 61.999
    XCTAssertNoThrow(try scan.checkActive())
    now = 62
    XCTAssertThrowsError(try scan.checkActive())
    XCTAssertThrowsError(try deadline.checkActive())
  }

  func testMappedScanCreatedAfterExpiryIsAlreadyExpired() {
    var now: TimeInterval = 50
    let deadline = IOSPreviewDeadline(clock: { now })
    now = 63
    let scan = deadline.mappedScanLimit()
    XCTAssertThrowsError(try scan.checkActive())
  }

  func testSelectedPreviewDeadlineDoesNotResetAtMappedFallback() throws {
    var now: TimeInterval = 50
    let deadline = IOSPreviewDeadline(clock: { now })
    now = 54
    XCTAssertNoThrow(try deadline.checkActive())
    now = 58
    XCTAssertNoThrow(try deadline.checkActive())
    now = 62
    XCTAssertThrowsError(try deadline.checkActive())
    let next = IOSPreviewDeadline(clock: { now })
    XCTAssertNoThrow(try next.checkActive())
  }

  func testMappedPreviewSearchReturnsMatchAtLastAllowedStep() throws {
    var calls = 0
    let result: Int? = try IOSMappedPreviewScan.search(requiresExact: true) {
      calls += 1
      return calls == IOSMappedPreviewScan.maximumSamples ? (true, 7) : (false, nil)
    }
    XCTAssertEqual(result, 7)
    XCTAssertEqual(calls, IOSMappedPreviewScan.maximumSamples)
  }

  func testExactMappedPreviewSearchExhaustionThrowsNotFallback() {
    var calls = 0
    XCTAssertThrowsError(try IOSMappedPreviewScan.search(requiresExact: true) { () -> (Bool, Int?) in
      calls += 1
      return (false, nil)
    })
    XCTAssertEqual(calls, IOSMappedPreviewScan.maximumSamples)
  }

  func testFreeMappedPreviewSearchExhaustionRetainsFallback() throws {
    var calls = 0
    let result: Int? = try IOSMappedPreviewScan.search(requiresExact: false) {
      calls += 1
      return (false, nil)
    }
    XCTAssertNil(result)
    XCTAssertEqual(calls, IOSMappedPreviewScan.maximumSamples)
  }

  func testMappedPreviewSearchStopsOnCompletedOrUnrenderableCandidate() throws {
    var calls = 0
    let result: Int? = try IOSMappedPreviewScan.search(requiresExact: true) {
      calls += 1
      return (true, nil)
    }
    XCTAssertNil(result)
    XCTAssertEqual(calls, 1)
  }

  func testMappedPreviewTimeLedgerAcceptsReorderingButRejectsNonadjacentRepeat() throws {
    let timeline = try delayedVideoTimeline()
    var seen = Set<Int64>()
    let later = CMTime(value: 3, timescale: 1)
    let earlier = CMTime(value: 2, timescale: 1)
    try IOSMappedPreviewScan.record(later, timeline: timeline, seen: &seen)
    try IOSMappedPreviewScan.record(earlier, timeline: timeline, seen: &seen)
    XCTAssertThrowsError(try IOSMappedPreviewScan.record(later, timeline: timeline, seen: &seen))
    XCTAssertEqual(seen, Set([Int64(2_000_000), 3_000_000]))
  }

  func testMappedPreviewTimeLedgerRejectsDifferentRationalsWithSameNavigationKey() throws {
    let timeline = try delayedVideoTimeline()
    var seen = Set<Int64>()
    let first = CMTime(value: 2, timescale: 1)
    let second = CMTime(value: 20_000_001, timescale: 10_000_000)
    XCTAssertNotEqual(CMTimeCompare(first, second), 0)
    try IOSMappedPreviewScan.record(first, timeline: timeline, seen: &seen)
    XCTAssertThrowsError(try IOSMappedPreviewScan.record(second, timeline: timeline, seen: &seen))
    XCTAssertEqual(seen.count, 1)
  }

  func testMappedPreviewTimeLedgerRefusesOutOfRangeEvidenceWithoutMutation() throws {
    let timeline = try delayedVideoTimeline()
    var seen = Set<Int64>()
    XCTAssertThrowsError(try IOSMappedPreviewScan.record(.zero, timeline: timeline, seen: &seen))
    XCTAssertTrue(seen.isEmpty)
  }

  func testMappedPreviewTimeLedgerCannotGrowPastSampleBudget() throws {
    let timeline = try delayedVideoTimeline()
    var seen = Set<Int64>()
    for offset in 0..<IOSMappedPreviewScan.maximumSamples {
      let time = CMTime(value: Int64(2000 + offset), timescale: 1000)
      try IOSMappedPreviewScan.record(time, timeline: timeline, seen: &seen)
    }
    let extra = CMTime(value: 3, timescale: 1)
    XCTAssertThrowsError(try IOSMappedPreviewScan.record(extra, timeline: timeline, seen: &seen))
    XCTAssertEqual(seen.count, IOSMappedPreviewScan.maximumSamples)
  }

  func testMappedPreviewAdmitsMatchingDecodedFormatAndImage() throws {
    let sample = try captureSample(CMTime(value: 1, timescale: 120))
    let buffer = try IOSMappedPreviewScan.requireImage(CMSampleBufferGetFormatDescription(sample),
      CMSampleBufferGetImageBuffer(sample))
    XCTAssertEqual(CVPixelBufferGetWidth(buffer), 16)
    XCTAssertEqual(CVPixelBufferGetHeight(buffer), 8)
  }

  func testMappedPreviewRejectsMissingDecodedFormatOrImage() throws {
    let sample = try captureSample(.zero)
    XCTAssertThrowsError(try IOSMappedPreviewScan.requireImage(nil, CMSampleBufferGetImageBuffer(sample)))
    XCTAssertThrowsError(try IOSMappedPreviewScan.requireImage(CMSampleBufferGetFormatDescription(sample), nil))
  }

  func testMappedPreviewRejectsDifferentDecodedFormatDimensions() throws {
    let first = try captureSample(.zero, width: 16)
    let second = try captureSample(.zero, width: 32)
    XCTAssertThrowsError(try IOSMappedPreviewScan.requireImage(CMSampleBufferGetFormatDescription(first),
      CMSampleBufferGetImageBuffer(second)))
  }

  func testMappedPreviewRejectsDifferentDecodedPixelFormat() throws {
    let sample = try captureSample(.zero)
    var other: CVPixelBuffer?
    XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 16, 8,
      kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, nil, &other), kCVReturnSuccess)
    XCTAssertThrowsError(try IOSMappedPreviewScan.requireImage(CMSampleBufferGetFormatDescription(sample),
      try XCTUnwrap(other)))
  }

  func testMappedPreviewRejectsImageAttachmentMissingFromFormat() throws {
    let sample = try captureSample(.zero)
    let buffer = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
    let format = try XCTUnwrap(CMSampleBufferGetFormatDescription(sample))
    let ratio = [kCVImageBufferPixelAspectRatioHorizontalSpacingKey as String: 4,
      kCVImageBufferPixelAspectRatioVerticalSpacingKey as String: 3]
    CVBufferSetAttachment(buffer, kCVImageBufferPixelAspectRatioKey, ratio as CFDictionary, .shouldPropagate)
    XCTAssertThrowsError(try IOSMappedPreviewScan.requireImage(format, buffer))
  }

  func testMappedPreviewDoesNotFallbackAfterFormatContradiction() throws {
    var calls = 0
    XCTAssertThrowsError(try IOSMappedPreviewScan.search(requiresExact: false) { () -> (Bool, Int?) in
      calls += 1
      _ = try IOSMappedPreviewScan.requireImage(nil, nil)
      return (true, nil)
    })
    XCTAssertEqual(calls, 1)
  }

  func testMappedPreviewReaderAllowsOnlyReadingOrCompletedCandidate() throws {
    XCTAssertNoThrow(try IOSMappedPreviewScan.requireReadable(.reading, error: nil))
    XCTAssertNoThrow(try IOSMappedPreviewScan.requireReadable(.completed, error: nil))
    for status in [AVAssetReader.Status.unknown, .failed, .cancelled] {
      XCTAssertThrowsError(try IOSMappedPreviewScan.requireReadable(status, error: nil))
    }
  }

  func testMappedPreviewReaderCandidatePropagatesOriginalFailure() {
    let error = NSError(domain: "PaceLens.TestReader", code: 18)
    XCTAssertThrowsError(try IOSMappedPreviewScan.requireReadable(.failed, error: error)) {
      XCTAssertEqual($0 as NSError, error)
    }
  }

  func testMappedPreviewReaderRequiresCompletedStatusAtEnd() throws {
    XCTAssertNoThrow(try IOSMappedPreviewScan.requireCompleted(.completed, error: nil))
    for status in [AVAssetReader.Status.unknown, .reading, .failed, .cancelled] {
      XCTAssertThrowsError(try IOSMappedPreviewScan.requireCompleted(status, error: nil))
    }
  }

  func testMappedPreviewReaderFailurePropagatesOriginalError() {
    let error = NSError(domain: "PaceLens.TestReader", code: 17)
    XCTAssertThrowsError(try IOSMappedPreviewScan.requireCompleted(.failed, error: error)) {
      XCTAssertEqual($0 as NSError, error)
    }
  }

  func testImportedPresentationRejectsAlreadyRoundedSampleButAllowsNavigationRounding() throws {
    let duration = CMTime(value: 1, timescale: 1)
    let exact = CMTime(value: 1, timescale: 60)
    let rounded = CMTime(value: 1, timescale: 60, flags: [.valid, .hasBeenRounded], epoch: 0)
    XCTAssertEqual(try VideoInspectionTime.presentation(exact, duration), 16667)
    XCTAssertThrowsError(try VideoInspectionTime.presentation(rounded, duration))
    // The microsecond helper remains suitable for container duration metadata.
    XCTAssertEqual(try VideoInspectionTime.microseconds(rounded), 16667)
  }

  func testIOSPreviewRejectsRoundedActualTimeEvenWhenRationalValueMatches() throws {
    let actual = CMTime(value: 2, timescale: 60, flags: [.valid, .hasBeenRounded], epoch: 0)
    let duration = CMTime(value: 1, timescale: 1)
    let exact = try IOSSelectedPreviewTime.parse([Int64(1), 30], rounded: 33333)
    let free = try IOSSelectedPreviewTime.parse(nil, rounded: 33333)
    XCTAssertThrowsError(try exact.presentation(actual, duration: duration))
    XCTAssertThrowsError(try free.presentation(actual, duration: duration))
  }

  func testIOSNativePreviewAcceptsEquivalentRationalPresentationTime() throws {
    let request = try IOSSelectedPreviewTime.parse([Int64(1), 30], rounded: 33333)
    XCTAssertTrue(request.requiresExact)
    let actual = CMTime(value: 2, timescale: 60)
    XCTAssertEqual(try request.presentation(actual, duration: CMTime(value: 1, timescale: 1)), 33333)
  }

  func testIOSNativePreviewRefusesDifferentTimeWithSameRoundedKey() throws {
    let request = try IOSSelectedPreviewTime.parse([Int64(1), 30], rounded: 33333)
    let actual = CMTime(value: 33333, timescale: 1_000_000)
    XCTAssertThrowsError(try request.presentation(actual, duration: CMTime(value: 1, timescale: 1))) {
      XCTAssertEqual($0 as? IOSSelectedPreviewTimeError, .notExact)
    }
  }

  func testIOSNativePreviewRefusesLaterActualPresentationTime() throws {
    let request = try IOSSelectedPreviewTime.parse([Int64(1), 30], rounded: 33333)
    let actual = CMTime(value: 2, timescale: 30)
    XCTAssertThrowsError(try request.presentation(actual, duration: CMTime(value: 1, timescale: 1))) {
      XCTAssertEqual($0 as? IOSSelectedPreviewTimeError, .notExact)
    }
  }

  func testIOSFreeSeekStillReturnsDifferentReportedPresentationTime() throws {
    let request = try IOSSelectedPreviewTime.parse(nil, rounded: 33333)
    XCTAssertFalse(request.requiresExact)
    let actual = CMTime(value: 2, timescale: 30)
    XCTAssertEqual(try request.presentation(actual, duration: CMTime(value: 1, timescale: 1)), 66667)
  }

  func testIOSPreviewRejectsInvalidTimeAndOutOfDurationEvenOnFreeSeek() throws {
    let request = try IOSSelectedPreviewTime.parse(nil, rounded: 33333)
    let duration = CMTime(value: 1, timescale: 1)
    XCTAssertThrowsError(try request.presentation(.invalid, duration: duration))
    XCTAssertThrowsError(try request.presentation(duration, duration: duration))
    XCTAssertThrowsError(try request.presentation(CMTime(value: -1, timescale: 1), duration: duration))
  }

  func testIOSNativePreviewRejectsContradictoryOrMalformedRequest() {
    XCTAssertThrowsError(try IOSSelectedPreviewTime.parse([Int64(1), 30], rounded: 33334))
    XCTAssertThrowsError(try IOSSelectedPreviewTime.parse([Int64(1), 0], rounded: 33333))
    XCTAssertThrowsError(try IOSSelectedPreviewTime.parse([Int64(1)], rounded: 33333))
    XCTAssertThrowsError(try IOSSelectedPreviewTime.parse(nil, rounded: -1))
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
    XCTAssertEqual(geometry["decoderColorRange"] as? String, "limited")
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

  func testIOSCaptureReadbackAdmitsMatchingSampleFormatAndImage() throws {
    let sample = try captureSample(.zero)
    let dimensions = CMVideoDimensions(width: 16, height: 8)
    let format = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
    XCTAssertTrue(IOSCaptureReadback.matchesSample(sample, dimensions: dimensions, pixelFormat: format))
    XCTAssertFalse(IOSCaptureReadback.matchesSample(sample,
      dimensions: CMVideoDimensions(width: 8, height: 16), pixelFormat: format))
  }

  func testIOSCaptureReadbackRefusesInvalidatedSample() throws {
    let sample = try captureSample(.zero)
    XCTAssertEqual(CMSampleBufferInvalidate(sample), noErr)
    XCTAssertFalse(IOSCaptureReadback.matchesSample(sample, dimensions: CMVideoDimensions(width: 16, height: 8),
      pixelFormat: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange))
  }

  func testIOSCaptureReadbackRefusesContradictoryImageAttachment() throws {
    let sample = try captureSampleWithChangedAspect()
    XCTAssertFalse(IOSCaptureReadback.matchesSample(sample, dimensions: CMVideoDimensions(width: 16, height: 8),
      pixelFormat: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange))
  }

  func testIOSRecordingSinkRefusesFormatImageMismatchBeforeWriter() throws {
    let queue = DispatchQueue(label: "test.capture")
    let writer = TestCaptureWriter()
    var faults = 0
    let sink = captureSink(queue, writer: writer) { _ in faults += 1 }
    let sample = try captureSampleWithChangedAspect()
    try queue.sync {
      try sink.arm()
      sink.accept(sample)
      XCTAssertEqual(faults, 1)
      XCTAssertEqual(sink.deliveredCadence.rejected, 1)
      XCTAssertEqual(writer.admission.count, 0)
      try sink.abort()
    }
  }

  private func captureSampleWithChangedAspect() throws -> CMSampleBuffer {
    let sample = try captureSample(.zero)
    let buffer = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
    let aspect = [kCVImageBufferPixelAspectRatioHorizontalSpacingKey as String: 4,
      kCVImageBufferPixelAspectRatioVerticalSpacingKey as String: 3]
    CVBufferSetAttachment(buffer, kCVImageBufferPixelAspectRatioKey, aspect as CFDictionary, .shouldPropagate)
    return sample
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


  func testCaptureInspectionBudgetRefusesExpiredSetupAndLateSuccess() throws {
    var now: TimeInterval = 50
    let budget = IOSCaptureInspectionBudget(clock: { now })
    now = 57.999
    XCTAssertEqual(try budget.checked { 7 }, 7)
    XCTAssertThrowsError(try budget.checked {
      now = 58
      return 8
    }) { error in
      XCTAssertEqual(error as? IOSCaptureFileError, .inspectionTimedOut)
    }
    var called = false
    XCTAssertThrowsError(try budget.checked { called = true })
    XCTAssertFalse(called)
  }

  func testCaptureInspectionBudgetRejectsInvalidClock() {
    var now: TimeInterval = 50
    let budget = IOSCaptureInspectionBudget(clock: { now })
    now = 49
    XCTAssertThrowsError(try budget.checkActive())
    now = .infinity
    XCTAssertThrowsError(try budget.checkActive())
  }

  func testCaptureFileInspectorRejectsExpiredBudgetBeforeAssetAccess() throws {
    var now: TimeInterval = 50
    let budget = IOSCaptureInspectionBudget(clock: { now })
    let video = IOSStagedVideo(url: URL(fileURLWithPath: "/nonexistent-test.mp4"),
      writerAdmission: try sourceAdmission())
    now = 58
    XCTAssertThrowsError(try IOSCaptureFileInspector.inspect(video, width: 16, height: 8,
      budget: budget)) { error in
      XCTAssertEqual(error as? IOSCaptureFileError, .inspectionTimedOut)
    }
  }

  func testIOSCompressedSampleRequiresOneNonemptyAccessiblePayload() {
    XCTAssertTrue(IOSCompressedSamplePolicy.accepts(count: 1, declaredBytes: 8, availableBytes: 8))
    XCTAssertTrue(IOSCompressedSamplePolicy.accepts(count: 1, declaredBytes: 8, availableBytes: 9))
    XCTAssertFalse(IOSCompressedSamplePolicy.accepts(count: 0, declaredBytes: 8, availableBytes: 8))
    XCTAssertFalse(IOSCompressedSamplePolicy.accepts(count: 2, declaredBytes: 8, availableBytes: 8))
    XCTAssertFalse(IOSCompressedSamplePolicy.accepts(count: 1, declaredBytes: 0, availableBytes: 8))
    XCTAssertFalse(IOSCompressedSamplePolicy.accepts(count: 1, declaredBytes: 8, availableBytes: 7))
  }

  private func compressedFormat(_ codec: OSType, width: Int32 = 16, height: Int32 = 8,
    extensions: CFDictionary? = nil
  ) throws -> CMVideoFormatDescription {
    var format: CMVideoFormatDescription?
    let status = CMVideoFormatDescriptionCreate(allocator: kCFAllocatorDefault,
      codecType: codec, width: width, height: height, extensions: extensions, formatDescriptionOut: &format)
    XCTAssertEqual(status, noErr)
    return try XCTUnwrap(format)
  }

  func testIOSCompressedFormatRequiresMatchingCodecAndRaster() throws {
    let size = CGSize(width: 16, height: 8)
    let matching = try compressedFormat(kCMVideoCodecType_H264)
    let wrongCodec = try compressedFormat(kCMVideoCodecType_HEVC)
    let wrongRaster = try compressedFormat(kCMVideoCodecType_H264, width: 32)
    XCTAssertTrue(IOSCompressedSamplePolicy.matchesFormat(matching, size: size))
    XCTAssertFalse(IOSCompressedSamplePolicy.matchesFormat(nil, size: size))
    XCTAssertFalse(IOSCompressedSamplePolicy.matchesFormat(wrongCodec, size: size))
    XCTAssertFalse(IOSCompressedSamplePolicy.matchesFormat(wrongRaster, size: size))
  }

  func testIOSCompressedFormatRejectsNonSquarePresentation() throws {
    let ratio = [kCMFormatDescriptionKey_PixelAspectRatioHorizontalSpacing as String: 2,
      kCMFormatDescriptionKey_PixelAspectRatioVerticalSpacing as String: 1]
    let extensions = [kCMFormatDescriptionExtension_PixelAspectRatio as String: ratio]
    let stretched = try compressedFormat(kCMVideoCodecType_H264, extensions: extensions as CFDictionary)
    XCTAssertFalse(IOSCompressedSamplePolicy.matchesFormat(stretched, size: CGSize(width: 16, height: 8)))
  }

  func testIOSDecodedImageBufferIsNotCompressedSampleEvidence() throws {
    let image = try captureSample(.zero)
    XCTAssertTrue(CMSampleBufferDataIsReady(image))
    XCTAssertEqual(CMSampleBufferGetNumSamples(image), 1)
    XCTAssertFalse(IOSCompressedSamplePolicy.accepts(image))
  }

  func testImportedSampleTimeAcceptsDefaultOutputTime() throws {
    let sample = try captureSample(CMTime(value: 2, timescale: 60))
    let source = CMSampleBufferGetPresentationTimeStamp(sample)
    XCTAssertEqual(CMTimeCompare(try IOSImportedSampleTime.presentation(sample), source), 0)
  }

  func testImportedSampleTimePreservesSourceRationalWhenOutputAgrees() throws {
    let sample = try captureSample(CMTime(value: 2, timescale: 60))
    let source = CMSampleBufferGetPresentationTimeStamp(sample)
    XCTAssertEqual(CMSampleBufferSetOutputPresentationTimeStamp(sample,
      newValue: CMTime(value: 1, timescale: 30)), noErr)
    let accepted = try IOSImportedSampleTime.presentation(sample)
    XCTAssertEqual(accepted.value, source.value)
    XCTAssertEqual(accepted.timescale, source.timescale)
  }

  func testImportedSampleTimeRejectsShiftedOutputEvenWithSameRoundedKey() throws {
    let sample = try captureSample(CMTime(value: 1, timescale: 30))
    let shifted = CMTime(value: 33_333, timescale: 1_000_000)
    XCTAssertEqual(CMSampleBufferSetOutputPresentationTimeStamp(sample, newValue: shifted), noErr)
    XCTAssertEqual(try VideoInspectionTime.microseconds(shifted), 33_333)
    XCTAssertThrowsError(try IOSImportedSampleTime.presentation(sample))
  }

  func testImportedSampleTimeRejectsAlreadyRoundedOutput() throws {
    let source = CMTime(value: 1, timescale: 30)
    let roundedOutput = CMTime(value: 1, timescale: 30, flags: [.valid, .hasBeenRounded], epoch: 0)
    XCTAssertThrowsError(try IOSImportedSampleTime.agreed(source, roundedOutput))
  }

  func testImportedSampleTimeRejectsInvalidatedBuffer() throws {
    let sample = try captureSample(.zero)
    XCTAssertEqual(CMSampleBufferInvalidate(sample), noErr)
    XCTAssertFalse(CMSampleBufferIsValid(sample))
    XCTAssertThrowsError(try IOSImportedSampleTime.presentation(sample))
  }

  func testCapturePresentationPreservesSourceRationalWhenOutputAgrees() throws {
    let sample = try captureSampleWithOutput(CMTime(value: 2, timescale: 240),
      output: CMTime(value: 1, timescale: 120))
    let source = CMSampleBufferGetPresentationTimeStamp(sample)
    let accepted = try XCTUnwrap(IOSSampleTime.agreedPresentation(sample))
    XCTAssertEqual(accepted.value, source.value)
    XCTAssertEqual(accepted.timescale, source.timescale)
  }

  func testCapturePresentationRefusesRoundedOrShiftedOutput() throws {
    let sample = try captureSampleWithOutput(CMTime(value: 1, timescale: 120),
      output: CMTime(value: 8_333, timescale: 1_000_000))
    XCTAssertNil(IOSSampleTime.agreedPresentation(sample))
    let rounded = CMTime(value: 1, timescale: 120, flags: [.valid, .hasBeenRounded], epoch: 0)
    XCTAssertFalse(IOSSampleTime.agrees(CMTime(value: 1, timescale: 120), rounded))
  }

  func testCapturePresentationRefusesInvalidatedSample() throws {
    let sample = try captureSample(.zero)
    XCTAssertEqual(CMSampleBufferInvalidate(sample), noErr)
    XCTAssertNil(IOSSampleTime.agreedPresentation(sample))
  }

  func testIOSRecordingSinkRefusesShiftedPTSBeforeWriter() throws {
    let queue = DispatchQueue(label: "test.capture")
    let writer = TestCaptureWriter()
    var faults = 0
    let sink = captureSink(queue, writer: writer) { _ in faults += 1 }
    let sample = try captureSampleWithOutput(.zero, output: CMTime(value: 1, timescale: 120))
    try queue.sync {
      try sink.arm()
      sink.accept(sample)
      XCTAssertEqual(faults, 1)
      XCTAssertEqual(sink.deliveredCadence.rejected, 1)
      XCTAssertEqual(writer.admission.count, 0)
      try sink.abort()
    }
  }

  private func captureSampleWithOutput(_ source: CMTime, output: CMTime) throws -> CMSampleBuffer {
    let sample = try captureSample(source)
    XCTAssertEqual(CMSampleBufferSetOutputPresentationTimeStamp(sample, newValue: output), noErr)
    return sample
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


  private func captureCache() throws -> URL {
    let cache = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: false)
    addTeardownBlock { try? FileManager.default.removeItem(at: cache) }
    return cache
  }

  private func captureStore(_ cache: URL) -> IOSCaptureScratch {
    return IOSCaptureScratch(cacheDirectory: cache, availableBytes: { _ in IOSCaptureScratch.minimumFreeBytes })
  }

  func testIOSCaptureScratchRejectsLowSpace() throws {
    let store = IOSCaptureScratch(cacheDirectory: try captureCache(), availableBytes: { _ in 0 })
    XCTAssertThrowsError(try store.reserve()) { error in
      XCTAssertEqual(error as? IOSCaptureScratchError, .insufficientSpace)
    }
  }

  func testIOSCaptureScratchLeaseCannotDeleteAnotherClip() throws {
    let store = captureStore(try captureCache())
    let first = try store.reserve()
    XCTAssertFalse(FileManager.default.fileExists(atPath: first.url.path))
    XCTAssertThrowsError(try store.reserve())
    try store.release(first)
    let second = try store.reserve()
    try Data([1]).write(to: second.url)
    XCTAssertThrowsError(try store.release(first))
    XCTAssertEqual(try store.validateFinalizedFile(second), 1)
    try store.release(second)
    XCTAssertFalse(FileManager.default.fileExists(atPath: second.url.path))
  }

  func testIOSCaptureScratchRecoversOnlyRecognizedOrphans() throws {
    let cache = try captureCache()
    let first = try captureStore(cache).reserve()
    try Data([1]).write(to: first.url)
    let unrelated = first.url.deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("user.mp4")
    try Data([2]).write(to: unrelated)
    let store = captureStore(cache)
    let next = try store.reserve()
    XCTAssertFalse(FileManager.default.fileExists(atPath: first.url.path))
    XCTAssertEqual(try Data(contentsOf: unrelated), Data([2]))
    try store.release(next)
  }

  func testIOSCaptureScratchPreservesUnexpectedLeaseContents() throws {
    let store = captureStore(try captureCache())
    let lease = try store.reserve()
    let unrelated = lease.url.deletingLastPathComponent().appendingPathComponent("unexpected")
    try Data([1]).write(to: unrelated)
    XCTAssertThrowsError(try store.release(lease))
    XCTAssertEqual(try Data(contentsOf: unrelated), Data([1]))
    XCTAssertThrowsError(try store.reserve())
    try FileManager.default.removeItem(at: unrelated)
    try store.release(lease)
  }

  func testIOSCaptureScratchRefusesSymlinkClip() throws {
    let cache = try captureCache()
    let store = captureStore(cache)
    let lease = try store.reserve()
    let original = cache.appendingPathComponent("original.mp4")
    try Data([7]).write(to: original)
    try FileManager.default.createSymbolicLink(at: lease.url, withDestinationURL: original)
    XCTAssertThrowsError(try store.validateFinalizedFile(lease))
    XCTAssertThrowsError(try store.release(lease))
    XCTAssertEqual(try Data(contentsOf: original), Data([7]))
    try FileManager.default.removeItem(at: lease.url)
    try store.release(lease)
  }

  func testIOSCaptureScratchRejectsEmptyAndOversizedFinalizedFile() throws {
    let store = captureStore(try captureCache())
    let lease = try store.reserve()
    try Data().write(to: lease.url)
    try store.checkGrowingFile(lease)
    XCTAssertThrowsError(try store.validateFinalizedFile(lease))
    let handle = try FileHandle(forWritingTo: lease.url)
    try handle.truncate(atOffset: UInt64(IOSCaptureScratch.maximumFileBytes + 1))
    try handle.close()
    XCTAssertThrowsError(try store.checkGrowingFile(lease))
    XCTAssertThrowsError(try store.validateFinalizedFile(lease))
    try store.release(lease)
  }


  private func captureSample(_ pts: CMTime, width: Int = 16) throws -> CMSampleBuffer {
    var pixel: CVPixelBuffer?
    XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, width, 8,
      kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, &pixel), kCVReturnSuccess)
    let buffer = try XCTUnwrap(pixel)
    var format: CMVideoFormatDescription?
    XCTAssertEqual(CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault,
      imageBuffer: buffer, formatDescriptionOut: &format), noErr)
    var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 120),
      presentationTimeStamp: pts, decodeTimeStamp: .invalid)
    var sample: CMSampleBuffer?
    XCTAssertEqual(CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault,
      imageBuffer: buffer, formatDescription: try XCTUnwrap(format), sampleTiming: &timing,
      sampleBufferOut: &sample), noErr)
    return try XCTUnwrap(sample)
  }

  private func captureSink(
    _ queue: DispatchQueue, writer: TestCaptureWriter, onFault: @escaping (Error) -> Void
  ) -> IOSCaptureRecordingSink {
    return IOSCaptureRecordingSink(queue: queue, writer: writer, output: AVCaptureVideoDataOutput(),
      dimensions: CMVideoDimensions(width: 16, height: 8),
      pixelFormat: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, onFault: onFault)
  }

  func testIOSRecordingSinkIgnoresPreArmAndPostAbortSamples() throws {
    let queue = DispatchQueue(label: "test.capture")
    let writer = TestCaptureWriter()
    let sink = captureSink(queue, writer: writer) { _ in XCTFail("Unexpected fault") }
    let sample = try captureSample(.zero)
    try queue.sync {
      sink.accept(sample)
      XCTAssertEqual(writer.admission.count, 0)
      try sink.arm()
      sink.accept(sample)
      try sink.abort()
      sink.accept(sample)
      XCTAssertEqual(writer.admission.count, 1)
      XCTAssertEqual(sink.deliveredCadence.delivered, 1)
    }
  }

  func testIOSRecordingSinkReportsWriterFaultOnce() throws {
    let queue = DispatchQueue(label: "test.capture")
    let writer = TestCaptureWriter()
    writer.refuseAppend = true
    var faults = 0
    let sink = captureSink(queue, writer: writer) { _ in faults += 1 }
    let sample = try captureSample(.zero)
    try queue.sync {
      try sink.arm()
      sink.accept(sample)
      sink.accept(sample)
      XCTAssertEqual(faults, 1)
      XCTAssertEqual(sink.deliveredCadence.delivered, 1)
      XCTAssertEqual(writer.admission.count, 0)
      XCTAssertThrowsError(try sink.finish { _ in XCTFail("Invalid finish") })
      try sink.abort()
    }
  }

  func testIOSRecordingSinkRefusesMismatchedGeometryBeforeWriter() throws {
    let queue = DispatchQueue(label: "test.capture")
    let writer = TestCaptureWriter()
    var faults = 0
    let sink = captureSink(queue, writer: writer) { _ in faults += 1 }
    let wrongSize = try captureSample(.zero, width: 32)
    try queue.sync {
      try sink.arm()
      sink.accept(wrongSize)
      XCTAssertEqual(faults, 1)
      XCTAssertEqual(sink.deliveredCadence.rejected, 1)
      XCTAssertEqual(writer.admission.count, 0)
      try sink.abort()
    }
  }

  func testIOSRecordingSinkKeepsDropAndWriterEvidenceSeparate() throws {
    let queue = DispatchQueue(label: "test.capture")
    let writer = TestCaptureWriter()
    let sink = captureSink(queue, writer: writer) { _ in XCTFail("Unexpected fault") }
    let first = try captureSample(.zero)
    let second = try captureSample(CMTime(value: 2, timescale: 120))
    try queue.sync {
      try sink.arm()
      sink.accept(first)
      sink.recordDrop()
      sink.accept(second)
      try sink.finish { result in
        guard case .success(let staged) = result else { return XCTFail("Expected staged result") }
        XCTAssertEqual(staged.video.writerAdmission.count, 2)
        XCTAssertEqual(staged.deliveredCadence.dropNotifications, 1)
        XCTAssertNil(staged.deliveredCadence.continuousElapsed)
      }
    }
  }


  func testIOSCaptureRunWallBudgetUsesElapsedTime() throws {
    XCTAssertFalse(try IOSCaptureRunBudget.shouldFinish(start: 100, now: 107.99))
    XCTAssertTrue(try IOSCaptureRunBudget.shouldFinish(start: 100, now: 108))
    XCTAssertTrue(try IOSCaptureRunBudget.shouldFinish(start: 100, now: 120))
    XCTAssertThrowsError(try IOSCaptureRunBudget.shouldFinish(start: 100, now: 99))
    XCTAssertThrowsError(try IOSCaptureRunBudget.shouldFinish(start: .nan, now: 108))
  }

  func testIOSCaptureRunStartFailureDoesNotEmitTerminalOrReserveAgain() throws {
    let queue = DispatchQueue(label: "test.capture.owner")
    let store = IOSCaptureScratch(cacheDirectory: try captureCache(), availableBytes: { _ in 0 })
    let request = try XCTUnwrap(IOSFixedCaptureRequest(["cameraId": "test", "nativeFormatId": "test",
      "width": 16, "height": 8, "minimumFps": 120, "maximumFps": 120]))
    let run = IOSCaptureRun(queue: queue, scratch: store, request: request) { _ in
      XCTFail("Synchronous start failure must not emit a terminal callback")
    }
    let done = expectation(description: "Owner cleanup")
    queue.async {
      XCTAssertThrowsError(try run.start()) { error in
        XCTAssertEqual(error as? IOSCaptureScratchError, .insufficientSpace)
      }
      XCTAssertThrowsError(try run.start())
      run.cancel()
      XCTAssertNoThrow(try run.release())
      done.fulfill()
    }
    wait(for: [done], timeout: 5)
  }


  private func sourceAdmission() throws -> IOSWriterAdmission {
    var admission = IOSWriterAdmission()
    for pts in [CMTime(value: 10, timescale: 1), CMTime(value: 1201, timescale: 120),
      CMTime(value: 1203, timescale: 120)] {
      try admission.validate(pts)
      admission.recordAccepted(pts)
    }
    return admission
  }

  func testIOSCapturePTSReconcilerRequiresEveryExactOffset() throws {
    var check = try IOSCapturePTSReconciler(admission: sourceAdmission())
    try check.record(.zero)
    try check.record(CMTime(value: 2, timescale: 240))
    try check.record(CMTime(value: 3, timescale: 120))
    try check.requireComplete()
    XCTAssertEqual(check.count, 3)
    XCTAssertThrowsError(try check.record(CMTime(value: 4, timescale: 120)))
  }

  func testIOSCapturePTSReconcilerRejectsInteriorRetimingAndIncompleteFile() throws {
    var check = try IOSCapturePTSReconciler(admission: sourceAdmission())
    try check.record(.zero)
    XCTAssertThrowsError(try check.record(CMTime(value: 1, timescale: 100)))
    XCTAssertEqual(check.count, 1)
    XCTAssertThrowsError(try check.requireComplete())
  }

  func testIOSCapturePTSReconcilerRejectsNonzeroOriginAndRoundedPTS() throws {
    var check = try IOSCapturePTSReconciler(admission: sourceAdmission())
    XCTAssertThrowsError(try check.record(CMTime(value: 1, timescale: 120)))
    try check.record(.zero)
    let rounded = CMTime(value: 1, timescale: 120, flags: [.valid, .hasBeenRounded], epoch: 0)
    XCTAssertThrowsError(try check.record(rounded))
    XCTAssertThrowsError(try check.record(.invalid))
    XCTAssertEqual(check.count, 1)
  }


  private func ownerRequest() throws -> IOSFixedCaptureRequest {
    return try XCTUnwrap(IOSFixedCaptureRequest(["cameraId": "test", "nativeFormatId": "test",
      "width": 16, "height": 8, "minimumFps": 120, "maximumFps": 120]))
  }

  private func ownerClip(url: URL = URL(fileURLWithPath: "/test-owned.mp4")) throws -> IOSOwnedStagedCapture {
    let admission = try sourceAdmission()
    let video = IOSStagedVideo(url: url, writerAdmission: admission)
    let staged = IOSStagedCapture(video: video, deliveredCadence: IOSSampleCadenceEvidence())
    let evidence = IOSCaptureFileEvidence(sampleCount: 3, firstPTS: .zero,
      lastPTS: CMTime(value: 3, timescale: 120), duration: CMTime(value: 4, timescale: 120),
      width: 16, height: 8)
    return IOSOwnedStagedCapture(capture: staged, fileBytes: 100, fileEvidence: evidence)
  }

  private func captureOwner(_ queue: DispatchQueue, run: TestOwnedCaptureRun) -> IOSCaptureOwner {
    return IOSCaptureOwner(queue: queue) { _, _, terminal in
      run.terminal = terminal
      return run
    }
  }

  func testIOSCaptureOwnerStatusIsClientScopedAndNonConsuming() throws {
    let request = try ownerRequest()
    let clip = try ownerClip()
    let queue = DispatchQueue(label: "test.capture.owner")
    let run = TestOwnedCaptureRun()
    let owner = captureOwner(queue, run: run)
    let client = UUID()
    let done = expectation(description: "Native terminal snapshot")
    queue.async {
      XCTAssertEqual(owner.status(client: client), .inactive)
      XCTAssertNoThrow(try owner.start(request, client: client))
      XCTAssertEqual(owner.status(client: client), .pending)
      XCTAssertEqual(owner.status(client: UUID()), .inactive)
      run.emit(.success(clip))
      XCTAssertEqual(owner.status(client: client), .ready)
      XCTAssertEqual(owner.status(client: client), .ready)
      owner.collect(client: client) { result in XCTAssertNoThrow(try result.get()) }
      XCTAssertEqual(owner.status(client: client), .inactive)
      XCTAssertNoThrow(try owner.release(clip.capture.video.url, client: client))
      done.fulfill()
    }
    wait(for: [done], timeout: 5)
  }

  func testIOSCaptureOwnerStatusReportsFailedTerminalWithoutConsuming() throws {
    let request = try ownerRequest()
    let queue = DispatchQueue(label: "test.capture.owner")
    let run = TestOwnedCaptureRun()
    let owner = captureOwner(queue, run: run)
    let client = UUID()
    let done = expectation(description: "Failed terminal snapshot")
    queue.async {
      XCTAssertNoThrow(try owner.start(request, client: client))
      run.emit(.failure(IOSCaptureOwnerError.cancelled))
      XCTAssertEqual(owner.status(client: client), .failed)
      owner.collect(client: client) { result in XCTAssertThrowsError(try result.get()) }
      XCTAssertEqual(owner.status(client: client), .inactive)
      done.fulfill()
    }
    wait(for: [done], timeout: 5)
  }

  func testIOSCaptureOwnerRetainsExactClipUntilRelease() throws {
    let request = try ownerRequest()
    let clip = try ownerClip()
    let queue = DispatchQueue(label: "test.capture.owner")
    let run = TestOwnedCaptureRun()
    let owner = captureOwner(queue, run: run)
    let done = expectation(description: "Retained clip")
    queue.async {
      XCTAssertNoThrow(try owner.start(request))
      run.emit(.success(clip))
      owner.collect { result in XCTAssertNoThrow(try result.get()) }
      XCTAssertThrowsError(try owner.start(request))
      XCTAssertThrowsError(try owner.release(URL(fileURLWithPath: "/other.mp4")))
      XCTAssertEqual(run.releaseCount, 0)
      XCTAssertNoThrow(try owner.release(clip.capture.video.url))
      XCTAssertEqual(run.releaseCount, 1)
      done.fulfill()
    }
    wait(for: [done], timeout: 5)
  }

  func testIOSCaptureOwnerDisposeWaitsForTerminalAndRejectsSecondCollect() throws {
    let request = try ownerRequest()
    let clip = try ownerClip()
    let queue = DispatchQueue(label: "test.capture.owner")
    let run = TestOwnedCaptureRun()
    let owner = captureOwner(queue, run: run)
    let done = expectation(description: "Disposed after terminal")
    queue.async {
      XCTAssertNoThrow(try owner.start(request))
      owner.collect { result in
        XCTAssertThrowsError(try result.get()) { error in
          XCTAssertEqual(error as? IOSCaptureOwnerError, .cancelled)
        }
      }
      owner.collect { result in
        XCTAssertThrowsError(try result.get()) { error in
          XCTAssertEqual(error as? IOSCaptureOwnerError, .alreadyCollecting)
        }
      }
      XCTAssertEqual(run.stopCount, 1)
      owner.dispose { result in
        XCTAssertNoThrow(try result.get())
        XCTAssertEqual(run.releaseCount, 1)
        done.fulfill()
      }
      XCTAssertEqual(run.cancelCount, 1)
      XCTAssertEqual(run.releaseCount, 0)
      run.emit(.success(clip))
    }
    wait(for: [done], timeout: 5)
  }

  func testIOSCaptureOwnerFailedCleanupRetainsSlotForRetry() throws {
    let request = try ownerRequest()
    let queue = DispatchQueue(label: "test.capture.owner")
    let run = TestOwnedCaptureRun()
    let owner = captureOwner(queue, run: run)
    let done = expectation(description: "Cleanup retry")
    queue.async {
      run.startError = IOSCaptureOwnerError.cancelled
      run.releaseError = IOSCaptureOwnerError.busy
      XCTAssertThrowsError(try owner.start(request))
      XCTAssertThrowsError(try owner.start(request))
      owner.dispose { result in XCTAssertThrowsError(try result.get()) }
      run.releaseError = nil
      owner.dispose { result in XCTAssertNoThrow(try result.get()) }
      XCTAssertEqual(run.releaseCount, 3)
      done.fulfill()
    }
    wait(for: [done], timeout: 5)
  }

  private func evidenceClip(drop: Bool = false, encodedCount: Int = 3,
    lastPTS: CMTime = CMTime(value: 3, timescale: 120),
    url: URL = URL(fileURLWithPath: "/test-owned.mp4")
  ) throws -> IOSOwnedStagedCapture {
    let admission = try sourceAdmission()
    var cadence = IOSSampleCadenceAccumulator()
    for (index, pts) in admission.acceptedPTS.enumerated() {
      if drop && index == 1 { cadence.recordDropNotification() }
      cadence.recordDelivery(pts: pts, matchesFormat: true)
    }
    let video = IOSStagedVideo(url: url, writerAdmission: admission)
    let file = IOSCaptureFileEvidence(sampleCount: encodedCount, firstPTS: .zero,
      lastPTS: lastPTS, duration: CMTime(value: 4, timescale: 120), width: 16, height: 8)
    return IOSOwnedStagedCapture(capture: IOSStagedCapture(video: video,
      deliveredCadence: cadence.evidence), fileBytes: 100, fileEvidence: file)
  }

  func testIOSCaptureEvidencePreservesDistinctExactTimingDomains() throws {
    let payload = try IOSCaptureEvidence(evidenceClip()).payload
    let delivered = try XCTUnwrap(payload["delivered"] as? [String: Any])
    let writer = try XCTUnwrap(payload["writer"] as? [String: Any])
    let encoded = try XCTUnwrap(payload["encoded"] as? [String: Any])
    XCTAssertEqual(payload["version"] as? Int, 2)
    XCTAssertEqual(payload["source"] as? String, "avFoundationDeliveredSamplePts")
    XCTAssertEqual(delivered["count"] as? Int, 3)
    XCTAssertEqual(writer["acceptedCount"] as? Int, 3)
    XCTAssertEqual(encoded["sampleCount"] as? Int, 3)
    XCTAssertEqual(writer["firstPts"] as? [Int64], [10, 1])
    XCTAssertEqual(writer["acceptedPts"] as? [[Int64]], [[10, 1], [1201, 120], [1203, 120]])
    XCTAssertEqual(encoded["firstPts"] as? [Int64], [0, 1])
    XCTAssertEqual(encoded["lastPts"] as? [Int64], [3, 120])
    XCTAssertNotNil(delivered["continuousElapsed"])
    XCTAssertNil(payload["sensorFps"])
  }

  func testIOSCaptureEvidenceDoesNotInferContinuityAcrossDrop() throws {
    let payload = try IOSCaptureEvidence(evidenceClip(drop: true)).payload
    let delivered = try XCTUnwrap(payload["delivered"] as? [String: Any])
    let writer = try XCTUnwrap(payload["writer"] as? [String: Any])
    XCTAssertEqual(writer["acceptedPts"] as? [[Int64]], [[10, 1], [1201, 120], [1203, 120]])
    XCTAssertEqual(delivered["dropNotifications"] as? Int, 1)
    XCTAssertEqual(delivered["adjacentIntervals"] as? Int, 1)
    XCTAssertNil(delivered["continuousElapsed"])
  }

  func testIOSCaptureEvidenceRefusesContradictoryCountsAndEndpoints() throws {
    XCTAssertThrowsError(try IOSCaptureEvidence(ownerClip()))
    XCTAssertThrowsError(try IOSCaptureEvidence(evidenceClip(encodedCount: 2)))
    XCTAssertThrowsError(try IOSCaptureEvidence(evidenceClip(lastPTS: CMTime(value: 1, timescale: 120))))
  }

  func testIOSCaptureForegroundEpochInvalidatesOldTokensAndIgnoresStaleScene() throws {
    let epoch = IOSCaptureForegroundEpoch()
    let firstScene = NSObject()
    let secondScene = NSObject()
    XCTAssertFalse(epoch.permits(nil))
    XCTAssertFalse(epoch.activate(ObjectIdentifier(firstScene)))
    let first = try XCTUnwrap(epoch.token)
    XCTAssertTrue(epoch.permits(first))
    XCTAssertTrue(epoch.activate(ObjectIdentifier(secondScene)))
    XCTAssertFalse(epoch.permits(first))
    XCTAssertFalse(epoch.deactivate(ObjectIdentifier(firstScene)))
    let second = try XCTUnwrap(epoch.token)
    XCTAssertTrue(epoch.permits(second))
    XCTAssertTrue(epoch.deactivate(ObjectIdentifier(secondScene)))
    XCTAssertFalse(epoch.permits(second))
    XCTAssertFalse(epoch.activate(ObjectIdentifier(secondScene)))
    XCTAssertFalse(epoch.permits(second))
  }

  func testIOSCaptureAccessRequiresExplicitAuthorizedActiveGeneration() throws {
    let epoch = IOSCaptureForegroundEpoch()
    let scene = NSObject()
    var status = AVAuthorizationStatus.notDetermined
    let access = IOSCaptureForegroundAccess(epoch: epoch, status: { status },
      request: { _ in XCTFail("Token validation must never prompt") })
    epoch.activate(ObjectIdentifier(scene))
    let token = try XCTUnwrap(epoch.token)
    XCTAssertThrowsError(try access.requireAuthorized(token))
    status = .denied
    XCTAssertThrowsError(try access.requireAuthorized(token))
    status = .authorized
    XCTAssertNoThrow(try access.requireAuthorized(token))
    epoch.deactivate(ObjectIdentifier(scene))
    XCTAssertThrowsError(try access.requireAuthorized(token))
  }

  func testIOSCaptureOwnerForegroundLossCancelsPendingCollection() throws {
    let request = try ownerRequest()
    let clip = try ownerClip()
    let queue = DispatchQueue(label: "test.capture.owner")
    let run = TestOwnedCaptureRun()
    let owner = captureOwner(queue, run: run)
    let done = expectation(description: "Foreground cancellation")
    queue.async {
      XCTAssertNoThrow(try owner.start(request))
      owner.collect { result in
        XCTAssertThrowsError(try result.get()) { error in
          XCTAssertEqual(error as? IOSCaptureOwnerError, .cancelled)
        }
      }
      owner.cancelUncollected()
      XCTAssertEqual(run.cancelCount, 1)
      XCTAssertEqual(run.releaseCount, 0)
      run.emit(.success(clip))
      XCTAssertEqual(run.releaseCount, 1)
      done.fulfill()
    }
    wait(for: [done], timeout: 5)
  }

  func testIOSCaptureOwnerForegroundLossPreservesCollectedClip() throws {
    let request = try ownerRequest()
    let clip = try ownerClip()
    let queue = DispatchQueue(label: "test.capture.owner")
    let run = TestOwnedCaptureRun()
    let owner = captureOwner(queue, run: run)
    let done = expectation(description: "Preserved preview lease")
    queue.async {
      XCTAssertNoThrow(try owner.start(request))
      run.emit(.success(clip))
      owner.collect { result in XCTAssertNoThrow(try result.get()) }
      owner.cancelUncollected()
      XCTAssertEqual(run.releaseCount, 0)
      XCTAssertNoThrow(try owner.release(clip.capture.video.url))
      XCTAssertEqual(run.releaseCount, 1)
      done.fulfill()
    }
    wait(for: [done], timeout: 5)
  }

  func testIOSCaptureOwnerRejectsStaleTokenBeforeStartAndCollection() throws {
    let request = try ownerRequest()
    let clip = try ownerClip()
    let epoch = IOSCaptureForegroundEpoch()
    let scene = NSObject()
    let queue = DispatchQueue(label: "test.capture.owner")
    let run = TestOwnedCaptureRun()
    let access = IOSCaptureForegroundAccess(epoch: epoch, status: { .authorized })
    let owner = IOSCaptureOwner(queue: queue, validateAccess: access.requireAuthorized) { _, _, terminal in
      run.terminal = terminal
      return run
    }
    epoch.activate(ObjectIdentifier(scene))
    let token = try XCTUnwrap(epoch.token)
    let done = expectation(description: "Stale access")
    queue.async {
      XCTAssertThrowsError(try owner.start(request))
      XCTAssertEqual(run.startCount, 0)
      XCTAssertNoThrow(try owner.start(request, token: token))
      run.emit(.success(clip))
      epoch.deactivate(ObjectIdentifier(scene))
      owner.collect { result in XCTAssertThrowsError(try result.get()) }
      XCTAssertEqual(run.releaseCount, 1)
      done.fulfill()
    }
    wait(for: [done], timeout: 5)
  }

  func testIOSCaptureOwnerClientCannotCollectOrDisposeAnotherClientsRun() throws {
    let request = try ownerRequest()
    let clip = try ownerClip()
    let queue = DispatchQueue(label: "test.capture.owner")
    let run = TestOwnedCaptureRun()
    let owner = IOSCaptureOwner(queue: queue, requiresClient: true) { _, _, terminal in
      run.terminal = terminal
      return run
    }
    let client = UUID()
    let stale = UUID()
    let done = expectation(description: "Client isolation")
    queue.async {
      XCTAssertThrowsError(try owner.start(request))
      XCTAssertNoThrow(try owner.start(request, client: client))
      owner.collect(client: stale) { result in
        XCTAssertThrowsError(try result.get()) { error in
          XCTAssertEqual(error as? IOSCaptureOwnerError, .staleClient)
        }
      }
      owner.dispose(client: stale) { result in XCTAssertThrowsError(try result.get()) }
      XCTAssertEqual(run.cancelCount, 0)
      XCTAssertEqual(run.releaseCount, 0)
      run.emit(.success(clip))
      owner.collect(client: client) { result in XCTAssertNoThrow(try result.get()) }
      XCTAssertThrowsError(try owner.release(clip.capture.video.url, client: stale))
      XCTAssertNoThrow(try owner.release(clip.capture.video.url, client: client))
      done.fulfill()
    }
    wait(for: [done], timeout: 5)
  }

  func testIOSCaptureOwnerRetainedPreviewSurvivesDisposeAndRequiresExactRelease() throws {
    let request = try ownerRequest()
    let clip = try ownerClip()
    let url = clip.capture.video.url
    let queue = DispatchQueue(label: "test.capture.owner")
    let run = TestOwnedCaptureRun()
    let owner = captureOwner(queue, run: run)
    let client = UUID()
    let done = expectation(description: "Preview retention")
    queue.async {
      XCTAssertNoThrow(try owner.start(request, client: client))
      run.emit(.success(clip))
      owner.collect(client: client) { result in XCTAssertNoThrow(try result.get()) }
      XCTAssertThrowsError(try owner.retainPreview(url, client: UUID()))
      XCTAssertNoThrow(try owner.retainPreview(url, client: client))
      owner.cancelUncollected()
      owner.dispose(client: client) { result in XCTAssertNoThrow(try result.get()) }
      XCTAssertThrowsError(try owner.release(url, client: client))
      XCTAssertThrowsError(try owner.releasePreview(URL(fileURLWithPath: "/other.mp4"), client: client))
      XCTAssertEqual(run.releaseCount, 0)
      XCTAssertNoThrow(try owner.releasePreview(url, client: client))
      XCTAssertEqual(run.releaseCount, 1)
      done.fulfill()
    }
    wait(for: [done], timeout: 5)
  }

  func testIOSCaptureOwnerDetachReleasesOnlyOwnRetainedClip() throws {
    let request = try ownerRequest()
    let clip = try ownerClip()
    let queue = DispatchQueue(label: "test.capture.owner")
    let run = TestOwnedCaptureRun()
    let owner = captureOwner(queue, run: run)
    let client = UUID()
    let done = expectation(description: "Retained detach")
    queue.async {
      XCTAssertNoThrow(try owner.start(request, client: client))
      run.emit(.success(clip))
      owner.collect(client: client) { result in XCTAssertNoThrow(try result.get()) }
      XCTAssertNoThrow(try owner.retainPreview(clip.capture.video.url, client: client))
      owner.detachClient(UUID()) { result in XCTAssertThrowsError(try result.get()) }
      XCTAssertEqual(run.releaseCount, 0)
      owner.detachClient(client) { result in XCTAssertNoThrow(try result.get()) }
      XCTAssertEqual(run.releaseCount, 1)
      done.fulfill()
    }
    wait(for: [done], timeout: 5)
  }

  func testIOSCaptureOwnerForegroundDisposalCanBeJoinedByItsClient() throws {
    let request = try ownerRequest()
    let clip = try ownerClip()
    let queue = DispatchQueue(label: "test.capture.owner")
    let run = TestOwnedCaptureRun()
    let owner = captureOwner(queue, run: run)
    let client = UUID()
    let done = expectation(description: "Foreground cleanup join")
    queue.async {
      XCTAssertNoThrow(try owner.start(request, client: client))
      owner.cancelUncollected()
      owner.dispose(client: UUID()) { result in XCTAssertThrowsError(try result.get()) }
      owner.dispose(client: client) { result in
        XCTAssertNoThrow(try result.get())
        XCTAssertEqual(run.releaseCount, 1)
        done.fulfill()
      }
      XCTAssertEqual(run.cancelCount, 1)
      XCTAssertEqual(run.releaseCount, 0)
      run.emit(.success(clip))
    }
    wait(for: [done], timeout: 5)
  }

  func testIOSCaptureOwnerJoinedDisposalReportsCleanupFailureAndAllowsRetry() throws {
    let request = try ownerRequest()
    let queue = DispatchQueue(label: "test.capture.owner")
    let run = TestOwnedCaptureRun()
    let owner = captureOwner(queue, run: run)
    let client = UUID()
    let done = expectation(description: "Joined cleanup failure")
    queue.async {
      XCTAssertNoThrow(try owner.start(request, client: client))
      run.releaseError = IOSCaptureOwnerError.busy
      owner.dispose(client: client) { result in XCTAssertThrowsError(try result.get()) }
      owner.dispose(client: client) { result in XCTAssertThrowsError(try result.get()) }
      run.emit(.failure(IOSCaptureOwnerError.cancelled))
      XCTAssertEqual(run.releaseCount, 1)
      run.releaseError = nil
      owner.dispose(client: client) { result in XCTAssertNoThrow(try result.get()) }
      XCTAssertEqual(run.releaseCount, 2)
      done.fulfill()
    }
    wait(for: [done], timeout: 5)
  }

  func testIOSCaptureOwnerDetachJoinsPendingDisposal() throws {
    let request = try ownerRequest()
    let clip = try ownerClip()
    let queue = DispatchQueue(label: "test.capture.owner")
    let run = TestOwnedCaptureRun()
    let owner = captureOwner(queue, run: run)
    let client = UUID()
    let done = expectation(description: "Detached disposal")
    queue.async {
      XCTAssertNoThrow(try owner.start(request, client: client))
      owner.dispose(client: client) { result in XCTAssertNoThrow(try result.get()) }
      owner.detachClient(client) { result in
        XCTAssertNoThrow(try result.get())
        XCTAssertEqual(run.releaseCount, 1)
        done.fulfill()
      }
      XCTAssertEqual(run.releaseCount, 0)
      run.emit(.success(clip))
    }
    wait(for: [done], timeout: 5)
  }

  func testIOSCaptureRecordingEnvelopeReportsExactFileEvidenceNotNominalRate() throws {
    let clip = try evidenceClip()
    let payload = try IOSCaptureRecordingEnvelope.make(clip, request: ownerRequest())
    let profile = try XCTUnwrap(payload["cameraProfile"] as? [String: Any])
    XCTAssertEqual(payload["platform"] as? String, "ios")
    XCTAssertEqual(payload["uri"] as? String, clip.capture.video.url.absoluteString)
    XCTAssertEqual(payload["width"] as? Int, 16)
    XCTAssertEqual(payload["height"] as? Int, 8)
    XCTAssertEqual(payload["durationUs"] as? Int64, 33333)
    XCTAssertEqual(profile["maximumFps"] as? Double, 120)
    XCTAssertEqual(profile["supportsStableTimestamps"] as? Bool, false)
    XCTAssertNil(payload["nominalFps"])
    XCTAssertNil(payload["captureCadence"])
    XCTAssertNil(payload["motionScore"])
    XCTAssertNotNil(payload["iosCaptureEvidence"])
  }

  func testIOSCaptureRecordingEnvelopeRejectsMismatchedProfileAndInvalidEvidence() throws {
    let wrong = try XCTUnwrap(IOSFixedCaptureRequest(["cameraId": "test", "nativeFormatId": "test",
      "width": 32, "height": 8, "minimumFps": 120, "maximumFps": 120]))
    XCTAssertThrowsError(try IOSCaptureRecordingEnvelope.make(evidenceClip(), request: wrong))
    XCTAssertThrowsError(try IOSCaptureRecordingEnvelope.make(ownerClip(), request: ownerRequest()))
  }

  #if DEBUG

  private func previewRecoveryRoots() throws -> (URL, URL) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let cache = root.appendingPathComponent("cache")
    let temporary = root.appendingPathComponent("temporary")
    try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
    addTeardownBlock { try FileManager.default.removeItem(at: root) }
    return (cache, temporary)
  }

  private func recoveryBundle(_ cache: URL, name: String = "old") throws -> URL {
    let bundle = cache.appendingPathComponent("pacelens-preview-\(name)")
    try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: false)
    return bundle
  }

  private func recoveryNativeCopy(_ temporary: URL) throws -> URL {
    let directory = temporary.appendingPathComponent(IOSPreviewCacheLayout.nativePrefix + UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    try Data([2]).write(to: directory.appendingPathComponent(IOSPreviewCacheLayout.archiveName))
    return directory
  }

  func testPreviewRecoveryRemovesRecognizedDartAndNativeOrphansOnly() throws {
    let (cache, temporary) = try previewRecoveryRoots()
    let orphan = try recoveryBundle(cache)
    try Data([1]).write(to: orphan.appendingPathComponent("0.png"))
    let transfer = orphan.appendingPathComponent("transfer-old")
    try FileManager.default.createDirectory(at: transfer, withIntermediateDirectories: false)
    try Data([2]).write(to: transfer.appendingPathComponent(IOSPreviewCacheLayout.archiveName))
    let native = try recoveryNativeCopy(temporary)
    let unrelated = cache.appendingPathComponent("source.mp4")
    try Data([3]).write(to: unrelated)
    try IOSPreviewCacheRecovery().recoverOnce(cache: cache, temporary: temporary)
    XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
    XCTAssertFalse(FileManager.default.fileExists(atPath: native.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.path))
  }

  func testPreviewRecoveryGatePreservesCurrentProcessBundlesAndNativeCopies() throws {
    let (cache, temporary) = try previewRecoveryRoots()
    let recovery = IOSPreviewCacheRecovery()
    try recovery.recoverOnce(cache: cache, temporary: temporary)
    let active = try recoveryBundle(cache, name: "active")
    let native = try recoveryNativeCopy(temporary)
    try recovery.recoverOnce(cache: cache, temporary: temporary)
    XCTAssertTrue(FileManager.default.fileExists(atPath: active.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: native.path))
    try IOSPreviewCacheRecovery().recoverOnce(cache: cache, temporary: temporary)
    XCTAssertFalse(FileManager.default.fileExists(atPath: active.path))
    XCTAssertFalse(FileManager.default.fileExists(atPath: native.path))
  }

  func testPreviewRecoveryRejectsSymlinkBeforeDeletionAndCanRetry() throws {
    let (cache, temporary) = try previewRecoveryRoots()
    let orphan = try recoveryBundle(cache)
    let report = orphan.appendingPathComponent("report.json")
    let target = cache.appendingPathComponent("source.mp4")
    try Data([1]).write(to: report)
    try Data([2]).write(to: target)
    let link = orphan.appendingPathComponent("0.png")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
    let recovery = IOSPreviewCacheRecovery()
    XCTAssertThrowsError(try recovery.recoverOnce(cache: cache, temporary: temporary))
    XCTAssertTrue(FileManager.default.fileExists(atPath: report.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: target.path))
    try FileManager.default.removeItem(at: link)
    try recovery.recoverOnce(cache: cache, temporary: temporary)
    XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
  }

  func testNativePreviewRecoveryRefusesUnexpectedChildAndCanRetry() throws {
    let (cache, temporary) = try previewRecoveryRoots()
    let native = try recoveryNativeCopy(temporary)
    let archive = native.appendingPathComponent(IOSPreviewCacheLayout.archiveName)
    let unknown = native.appendingPathComponent("unrelated.mp4")
    try Data([3]).write(to: unknown)
    let recovery = IOSPreviewCacheRecovery()
    XCTAssertThrowsError(try recovery.recoverOnce(cache: cache, temporary: temporary))
    XCTAssertTrue(FileManager.default.fileExists(atPath: archive.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: unknown.path))
    try FileManager.default.removeItem(at: unknown)
    try recovery.recoverOnce(cache: cache, temporary: temporary)
    XCTAssertFalse(FileManager.default.fileExists(atPath: native.path))
  }

  private func previewArchiveFixture() throws -> (URL, URL, IOSPreviewArchiveStaging) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let cache = root.appendingPathComponent("cache")
    let destination = root.appendingPathComponent("temporary")
    let transfer = cache.appendingPathComponent("pacelens-preview-test/transfer-test")
    try FileManager.default.createDirectory(at: transfer, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
    addTeardownBlock { try FileManager.default.removeItem(at: root) }
    return (transfer.appendingPathComponent(IOSPreviewArchiveStaging.filename), destination,
      IOSPreviewArchiveStaging(cache: cache, temporary: destination))
  }

  func testPreviewArchiveStagesIndependentExactCopyAndReleasesOwnedDirectory() throws {
    let (source, temporary, staging) = try previewArchiveFixture()
    let payload = Data((0..<130_001).map { UInt8($0 % 251) })
    try payload.write(to: source)
    let done = expectation(description: "archive released")
    staging.stage(source.absoluteString) { result in
      do {
        let handle = try result.get()
        XCTAssertEqual(handle.url.lastPathComponent, IOSPreviewArchiveStaging.filename)
        try FileManager.default.removeItem(at: source)
        XCTAssertEqual(try Data(contentsOf: handle.url), payload)
        handle.release { cleanup in
          XCTAssertNoThrow(try cleanup.get())
          XCTAssertEqual(try? FileManager.default.contentsOfDirectory(atPath: temporary.path), [])
          done.fulfill()
        }
      } catch { XCTFail("Archive staging failed: \(error)"); done.fulfill() }
    }
    wait(for: [done], timeout: 5)
  }

  func testPreviewArchiveRejectsForeignUriAndEmptyFile() throws {
    let (source, temporary, staging) = try previewArchiveFixture()
    try Data().write(to: source)
    for value in [source.absoluteString, "file://remote/PaceLens-preview.tar",
                  temporary.appendingPathComponent(IOSPreviewArchiveStaging.filename).absoluteString] {
      let done = expectation(description: "archive rejected")
      staging.stage(value) { result in
        XCTAssertThrowsError(try result.get())
        XCTAssertEqual(try? FileManager.default.contentsOfDirectory(atPath: temporary.path), [])
        done.fulfill()
      }
      wait(for: [done], timeout: 5)
    }
  }

  func testPreviewArchiveRejectsOversizedFileAndSymlink() throws {
    let (source, temporary, staging) = try previewArchiveFixture()
    XCTAssertTrue(FileManager.default.createFile(atPath: source.path, contents: nil))
    let writer = try FileHandle(forWritingTo: source)
    writer.truncateFile(atOffset: UInt64(IOSPreviewArchiveStaging.maxBytes + 1))
    writer.closeFile()
    let oversized = expectation(description: "oversized archive rejected")
    staging.stage(source.absoluteString) { result in
      XCTAssertThrowsError(try result.get())
      oversized.fulfill()
    }
    wait(for: [oversized], timeout: 5)
    try FileManager.default.removeItem(at: source)
    let foreign = temporary.appendingPathComponent("foreign.tar")
    try Data([1]).write(to: foreign)
    try FileManager.default.createSymbolicLink(at: source, withDestinationURL: foreign)
    let linked = expectation(description: "symlink rejected")
    staging.stage(source.absoluteString) { result in
      XCTAssertThrowsError(try result.get())
      linked.fulfill()
    }
    wait(for: [linked], timeout: 5)
  }

  func testIOSCaptureExportCopiesBufferBoundariesAndReleasesOnlyStage() throws {
    let source = try captureCache().appendingPathComponent("source.mp4")
    let data = Data((0..<(64 * 1024 + 17)).map { UInt8($0 % 251) })
    try data.write(to: source)
    let staging = IOSCaptureExportStaging(scratch: captureStore(try captureCache()))
    let lease = try staging.stage(source, expectedBytes: Int64(data.count))
    XCTAssertEqual(try Data(contentsOf: lease.url), data)
    XCTAssertThrowsError(try staging.stage(source, expectedBytes: Int64(data.count)))
    try staging.release(lease)
    XCTAssertFalse(FileManager.default.fileExists(atPath: lease.url.path))
    XCTAssertEqual(try Data(contentsOf: source), data)
  }

  func testIOSCaptureExportRejectsWrongSizeAndSymlink() throws {
    let cache = try captureCache()
    let source = cache.appendingPathComponent("source.mp4")
    let link = cache.appendingPathComponent("link.mp4")
    try Data([1, 2]).write(to: source)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)
    let staging = IOSCaptureExportStaging(scratch: captureStore(try captureCache()))
    XCTAssertThrowsError(try staging.stage(source, expectedBytes: 0))
    XCTAssertThrowsError(try staging.stage(source, expectedBytes: 1))
    XCTAssertThrowsError(try staging.stage(link, expectedBytes: 2))
    let lease = try staging.stage(source, expectedBytes: 2)
    try staging.release(lease)
  }

  func testIOSCaptureExportFailedReleaseCanRecoverOnNextStage() throws {
    let source = try captureCache().appendingPathComponent("source.mp4")
    try Data([1]).write(to: source)
    let staging = IOSCaptureExportStaging(scratch: captureStore(try captureCache()))
    let lease = try staging.stage(source, expectedBytes: 1)
    let unexpected = lease.url.deletingLastPathComponent().appendingPathComponent("foreign")
    try Data([2]).write(to: unexpected)
    XCTAssertThrowsError(try staging.release(lease))
    XCTAssertThrowsError(try staging.stage(source, expectedBytes: 1))
    XCTAssertEqual(try Data(contentsOf: unexpected), Data([2]))
    try FileManager.default.removeItem(at: unexpected)
    let next = try staging.stage(source, expectedBytes: 1)
    XCTAssertThrowsError(try staging.release(lease))
    XCTAssertEqual(try Data(contentsOf: next.url), Data([1]))
    try staging.release(next)
  }

  func testIOSCaptureExportRejectsOversizedSource() throws {
    let source = try captureCache().appendingPathComponent("source.mp4")
    try Data().write(to: source)
    let handle = try FileHandle(forWritingTo: source)
    let size = IOSCaptureScratch.maximumFileBytes + 1
    try handle.truncate(atOffset: UInt64(size))
    try handle.close()
    let staging = IOSCaptureExportStaging(scratch: captureStore(try captureCache()))
    XCTAssertThrowsError(try staging.stage(source, expectedBytes: size))
  }

  func testIOSCaptureOwnerExportRequiresCollectedExactClientAndURI() throws {
    let request = try ownerRequest()
    let source = try captureCache().appendingPathComponent("source.mp4")
    try Data(repeating: 42, count: 100).write(to: source)
    let clip = try ownerClip(url: source)
    let queue = DispatchQueue(label: "test.capture.export")
    let run = TestOwnedCaptureRun()
    let owner = captureOwner(queue, run: run)
    let staging = IOSCaptureExportStaging(scratch: captureStore(try captureCache()))
    let client = UUID()
    let url = clip.capture.video.url
    let done = expectation(description: "Export ownership")
    queue.async {
      XCTAssertNoThrow(try owner.start(request, client: client))
      XCTAssertThrowsError(try owner.stageCollectedClip(url, client: client, staging: staging)) {
        XCTAssertEqual($0 as? IOSCaptureOwnerError, .staleClip)
      }
      run.emit(.success(clip))
      owner.collect(client: client) { result in XCTAssertNoThrow(try result.get()) }
      self.checkWrongExportOwner(owner, url: url, client: client, staging: staging)
      self.checkExportSurvivesRelease(owner, url: url, client: client, staging: staging)
      done.fulfill()
    }
    wait(for: [done], timeout: 5)
  }

  private func checkExportSurvivesRelease(_ owner: IOSCaptureOwner, url: URL, client: UUID,
    staging: IOSCaptureExportStaging
  ) {
    do {
      let lease = try owner.stageCollectedClip(url, client: client, staging: staging)
      try owner.release(url, client: client)
      try FileManager.default.removeItem(at: url)
      XCTAssertEqual(try Data(contentsOf: lease.url), Data(repeating: 42, count: 100))
      try staging.release(lease)
    } catch {
      XCTFail("Export staging or cleanup failed: \(error)")
    }
  }

  private func checkWrongExportOwner(_ owner: IOSCaptureOwner, url: URL, client: UUID,
    staging: IOSCaptureExportStaging
  ) {
    XCTAssertThrowsError(try owner.stageCollectedClip(url, client: UUID(), staging: staging)) {
      XCTAssertEqual($0 as? IOSCaptureOwnerError, .staleClient)
    }
    XCTAssertThrowsError(try owner.stageCollectedClip(URL(fileURLWithPath: "/other.mp4"),
      client: client, staging: staging)) {
      XCTAssertEqual($0 as? IOSCaptureOwnerError, .staleClip)
    }
  }

  func testIOSCaptureReplyGateCancelsOnceAndRejectsStaleTicket() {
    let gate = IOSCaptureReplyGate()
    var replies = 0
    let old = gate.begin { response in
      XCTAssertTrue(response is FlutterError)
      replies += 1
    }
    gate.cancel(FlutterError(code: "CANCELLED", message: nil, details: nil))
    XCTAssertNil(gate.take(old))
    XCTAssertEqual(replies, 1)
    let next = gate.begin { _ in replies += 1 }
    XCTAssertNil(gate.take(old))
    gate.take(next)?(nil)
    XCTAssertNil(gate.take(next))
    XCTAssertEqual(replies, 2)
  }

  func testIOSCaptureReplyGateDetachDropsPendingReply() {
    let gate = IOSCaptureReplyGate()
    let ticket = gate.begin { _ in XCTFail("Detached engine must not receive a reply") }
    gate.detach()
    XCTAssertFalse(gate.contains(ticket))
    XCTAssertNil(gate.take(ticket))
  }

  func testIOSCaptureDebugSessionCollectsAndDiscardsVerifiedEnvelope() throws {
    let clip = try evidenceClip()
    let epoch = IOSCaptureForegroundEpoch()
    let scene = NSObject()
    epoch.activate(ObjectIdentifier(scene))
    let access = IOSCaptureForegroundAccess(epoch: epoch, status: { .authorized })
    let queue = DispatchQueue(label: "test.capture.channel")
    let run = TestOwnedCaptureRun()
    let owner = captureOwner(queue, run: run)
    let scope = IOSVideoReadScope(barrier: IOSVideoReadBarrier())
    let session = IOSCaptureDebugSession(owner: owner, access: access, readScope: scope)
    let done = expectation(description: "Debug capture response")
    DispatchQueue.main.async {
      session.initialize(["cameraId": "test", "nativeFormatId": "test",
        "width": 16, "height": 8, "minimumFps": 120, "maximumFps": 120]) { XCTAssertNil($0) }
      session.start { response in
        XCTAssertNil(response)
        queue.async { run.emit(.success(clip)) }
        session.stop { value in
          let payload = value as? [String: Any]
          XCTAssertEqual(payload?["platform"] as? String, "ios")
          XCTAssertEqual(payload?["uri"] as? String, clip.capture.video.url.absoluteString)
          session.discard(clip.capture.video.url.absoluteString) { discarded in
            XCTAssertEqual(discarded as? Bool, true)
            done.fulfill()
          }
        }
      }
    }
    wait(for: [done], timeout: 5)
  }

  func testIOSCaptureDebugSessionExportFencesSourceDiscard() throws {
    let source = try captureCache().appendingPathComponent("source.mp4")
    try Data(repeating: 42, count: 100).write(to: source)
    let clip = try evidenceClip(url: source)
    let epoch = IOSCaptureForegroundEpoch()
    let scene = NSObject()
    epoch.activate(ObjectIdentifier(scene))
    let access = IOSCaptureForegroundAccess(epoch: epoch, status: { .authorized })
    let queue = DispatchQueue(label: "test.capture.export")
    let run = TestOwnedCaptureRun()
    let scope = IOSVideoReadScope(barrier: IOSVideoReadBarrier())
    let staging = IOSCaptureExportStaging(scratch: captureStore(try captureCache()))
    let session = IOSCaptureDebugSession(owner: captureOwner(queue, run: run), access: access,
      readScope: scope, exportStaging: staging)
    let done = expectation(description: "Export read and source release")
    DispatchQueue.main.async {
      session.initialize(["cameraId": "test", "nativeFormatId": "test",
        "width": 16, "height": 8, "minimumFps": 120, "maximumFps": 120]) { XCTAssertNil($0) }
      session.start { response in
        XCTAssertNil(response)
        queue.async { run.emit(.success(clip)) }
        session.stop { value in
          XCTAssertNotNil(value as? [String: Any])
          self.checkExportFence(session, scope: scope, uri: source.absoluteString, done: done)
        }
      }
    }
    wait(for: [done], timeout: 5)
  }

  private func checkExportFence(_ session: IOSCaptureDebugSession, scope: IOSVideoReadScope,
    uri: String, done: XCTestExpectation
  ) {
    session.stageClip("file:///foreign.mp4") { XCTAssertThrowsError(try $0.get()) }
    var staged: StagedFileExport?
    session.stageClip(uri) { result in
      staged = try? result.get()
      XCTAssertNotNil(staged)
    }
    session.discard(uri) { released in
      XCTAssertEqual(released as? Bool, true)
      guard let staged else { return XCTFail("No staged clip") }
      XCTAssertEqual(try? Data(contentsOf: staged.url), Data(repeating: 42, count: 100))
      staged.release { result in
        XCTAssertNoThrow(try result.get())
        done.fulfill()
      }
    }
    XCTAssertNil(scope.beginRead())
  }

  func testIOSCaptureDebugSessionRetainsAndFencesRelease() throws {
    let clip = try evidenceClip()
    let epoch = IOSCaptureForegroundEpoch()
    let scene = NSObject()
    epoch.activate(ObjectIdentifier(scene))
    let access = IOSCaptureForegroundAccess(epoch: epoch, status: { .authorized })
    let queue = DispatchQueue(label: "test.capture.channel")
    let run = TestOwnedCaptureRun()
    let owner = captureOwner(queue, run: run)
    let scope = IOSVideoReadScope(barrier: IOSVideoReadBarrier())
    let session = IOSCaptureDebugSession(owner: owner, access: access, readScope: scope)
    let done = expectation(description: "Retained preview cleanup")
    DispatchQueue.main.async {
      session.initialize(["cameraId": "test", "nativeFormatId": "test",
        "width": 16, "height": 8, "minimumFps": 120, "maximumFps": 120]) { XCTAssertNil($0) }
      session.start { response in
        XCTAssertNil(response)
        queue.async { run.emit(.success(clip)) }
        session.stop { value in
          XCTAssertNotNil(value as? [String: Any])
          self.checkPreviewRelease(session, scope: scope, uri: clip.capture.video.url.absoluteString, done: done)
        }
      }
    }
    wait(for: [done], timeout: 5)
  }

  private func checkPreviewRelease(_ session: IOSCaptureDebugSession, scope: IOSVideoReadScope,
    uri: String, done: XCTestExpectation
  ) {
    session.retain("file:///foreign.mp4") { XCTAssertEqual($0 as? Bool, false) }
    session.retain(uri) { retained in
      XCTAssertEqual(retained as? Bool, true)
      session.dispose { XCTAssertNil($0) }
      session.discard(uri) { XCTAssertEqual($0 as? Bool, false) }
      guard let reader = scope.beginRead() else { return XCTFail("Reader admission failed") }
      session.releasePreview(uri) { released in
        XCTAssertEqual(released as? Bool, true)
        done.fulfill()
      }
      XCTAssertNil(scope.beginRead())
      XCTAssertTrue(scope.endRead(reader))
    }
  }
  #endif

  func testIOSVideoReadBarrierWaitsForEveryReaderAndCleanup() {
    let done = expectation(description: "Read fence")
    DispatchQueue.main.async {
      let barrier = IOSVideoReadBarrier()
      guard let first = barrier.beginRead(), let second = barrier.beginRead() else {
        return XCTFail("Expected two reader admissions")
      }
      var completions: [() -> Void] = []
      barrier.quiesce { completions.append($0) }
      barrier.quiesce { completions.append($0) }
      XCTAssertNil(barrier.beginRead())
      barrier.endRead(first)
      barrier.endRead(first)
      XCTAssertTrue(completions.isEmpty)
      barrier.endRead(second)
      XCTAssertEqual(completions.count, 2)
      XCTAssertNil(barrier.beginRead())
      completions.first?()
      XCTAssertNil(barrier.beginRead())
      completions.last?()
      if let next = barrier.beginRead() { barrier.endRead(next) } else { XCTFail("Fence stayed closed") }
      done.fulfill()
    }
    wait(for: [done], timeout: 5)
  }

  func testIOSVideoReadScopeDetachDoesNotReleaseLiveReader() {
    let done = expectation(description: "Detached reader drain")
    DispatchQueue.main.async {
      let barrier = IOSVideoReadBarrier()
      let old = IOSVideoReadScope(barrier: barrier)
      let next = IOSVideoReadScope(barrier: barrier)
      guard let ticket = old.beginRead() else { return XCTFail("Expected admission") }
      old.detach()
      var cleanupStarted = false
      next.quiesce { finish in
        cleanupStarted = true
        finish()
      }
      XCTAssertFalse(cleanupStarted)
      XCTAssertNil(old.beginRead())
      XCTAssertNil(next.beginRead())
      XCTAssertFalse(old.endRead(ticket))
      XCTAssertTrue(cleanupStarted)
      if let fresh = next.beginRead() { XCTAssertTrue(next.endRead(fresh)) } else { XCTFail("New engine blocked") }
      done.fulfill()
    }
    wait(for: [done], timeout: 5)
  }

}


private final class TestCaptureWriter: IOSCaptureWriting {
  var admission = IOSWriterAdmission()
  var refuseAppend = false

  func append(_ sample: CMSampleBuffer) throws {
    if refuseAppend { throw IOSVideoWriterError.backpressure }
    let pts = CMSampleBufferGetPresentationTimeStamp(sample)
    try admission.validate(pts)
    admission.recordAccepted(pts)
  }

  func finish(_ completion: @escaping (Result<IOSStagedVideo, Error>) -> Void) throws {
    completion(.success(IOSStagedVideo(url: URL(fileURLWithPath: "/unused-test.mp4"),
      writerAdmission: admission)))
  }

  func abort() throws {}
}


private final class TestOwnedCaptureRun: IOSCaptureRunning {
  var terminal: IOSCaptureOwner.Terminal?
  var startError: Error?
  var releaseError: Error?
  var startCount = 0
  var stopCount = 0
  var cancelCount = 0
  var releaseCount = 0

  func start() throws {
    startCount += 1
    if let error = startError { throw error }
  }

  func stop() { stopCount += 1 }
  func cancel() { cancelCount += 1 }

  func release() throws {
    releaseCount += 1
    if let error = releaseError { throw error }
  }

  func emit(_ outcome: Result<IOSOwnedStagedCapture, Error>) {
    terminal?(outcome)
  }
}

private final class TestClipExportSource: NativeClipExportSource {
  func stageClip(_ arguments: Any?, completion: @escaping (Result<StagedFileExport, Error>) -> Void) {
    XCTFail("Request lifecycle fixture does not perform staging")
    completion(.failure(IOSCaptureScratchError.unavailable))
  }
}

private final class TestClipExportCleanup {
  private(set) var calls = 0
  private var pending: ((Result<Void, Error>) -> Void)?

  var stage: StagedFileExport {
    StagedFileExport(url: URL(fileURLWithPath: "/test-staged.mp4")) { reply in
      self.calls += 1
      self.pending = reply
    }
  }

  func complete(_ result: Result<Void, Error>) {
    let reply = pending
    pending = nil
    reply?(result)
  }
}
