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
    let adapter = ObsidianDeliveryAdapter(root: root, destination: root)
    let markdown = "# 周末计划\n\n- [ ] 买水果\n- [x] 整理笔记\n\n**重要**"
    let request = CaptureSendRequest(draftID: UUID(), sourceRevision: 1, markdown: markdown)
    try await adapter.send(request)
    try await adapter.send(request)
    let notes = try FileManager.default.contentsOfDirectory(
      at: root, includingPropertiesForKeys: nil).filter { $0.pathExtension == "md" }
    XCTAssertEqual(notes.count, 2)
    XCTAssertNotEqual(notes[0].lastPathComponent, notes[1].lastPathComponent)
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
}
