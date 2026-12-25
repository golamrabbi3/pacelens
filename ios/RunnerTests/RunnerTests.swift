import AVFoundation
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
}
