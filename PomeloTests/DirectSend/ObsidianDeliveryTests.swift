import Foundation
import XCTest

@testable import Pomelo

@MainActor
final class ObsidianDeliveryTests: XCTestCase {
  private func vault() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
      "Pomelo-F2-IsolatedVault-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(
      at: root.appendingPathComponent(".obsidian", isDirectory: true),
      withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    return root
  }

  func testWritesUTF8MarkdownWithoutOverwritingPreviousCapture() async throws {
    let root = try vault()
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    let sentAt = try XCTUnwrap(calendar.date(
      from: DateComponents(year: 2026, month: 11, day: 23, hour: 18, minute: 52)))
    let adapter = ObsidianDeliveryAdapter(root: root, destination: root, now: { sentAt })
    let markdown = "# 周末计划\n\n- [ ] 买水果\n- [x] 整理笔记\n\n**重要**"
    let request = CaptureSendRequest(draftID: UUID(), sourceRevision: 1, markdown: markdown)
    try await adapter.send(request)
    try await adapter.send(request)
    let notes = try FileManager.default.contentsOfDirectory(
      at: root, includingPropertiesForKeys: nil).filter { $0.pathExtension == "md" }
    XCTAssertEqual(notes.count, 2)
    XCTAssertEqual(Set(notes.map(\.lastPathComponent)), Set([
      "2026-11-23 18-52.md", "2026-11-23 18-52 (2).md"
    ]))
    for note in notes {
      XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), markdown)
    }
  }

  func testMissingVaultDoesNotCreateNote() async throws {
    let root = try vault()
    let outside = root.appendingPathComponent("missing", isDirectory: true)
    let adapter = ObsidianDeliveryAdapter(root: root, destination: outside)
    do {
      try await adapter.send(CaptureSendRequest(
        draftID: UUID(), sourceRevision: 1, markdown: "hello"))
      XCTFail("Accepted a missing destination")
    } catch ObsidianDeliveryError.destinationUnavailable {}
    XCTAssertFalse(FileManager.default.fileExists(atPath: outside.path))
  }

  func testConnectionCheckDoesNotCreateFilesAndRejectsMissingFolder() throws {
    let root = try vault()
    let adapter = ObsidianDeliveryAdapter(root: root, destination: root)
    let original = try FileManager.default.contentsOfDirectory(atPath: root.path)
    try adapter.verifyDestination()
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), original)
    let missing = ObsidianDeliveryAdapter(root: root, destination: root.appendingPathComponent("missing"))
    XCTAssertThrowsError(try missing.verifyDestination()) { error in
      guard case ObsidianDeliveryError.destinationUnavailable = error else {
        return XCTFail("Unexpected error: \(error)")
      }
    }
  }

  func testExistingPathOnlyDestinationStillLoads() async throws {
    let root = try vault()
    let data = try JSONSerialization.data(withJSONObject: ["path": root.path])
    try data.write(to: root.appendingPathComponent("obsidian-destination.json"))
    let adapter = ObsidianDeliveryAdapter(root: root)
    XCTAssertEqual(adapter.destination?.path, root.path)
    try await adapter.send(CaptureSendRequest(
      draftID: UUID(), sourceRevision: 1, markdown: "旧配置仍可写入"))
    let notes = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "md" }
    XCTAssertEqual(notes.count, 1)
  }
}
