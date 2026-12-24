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

}
