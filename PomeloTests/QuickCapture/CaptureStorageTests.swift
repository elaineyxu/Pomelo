import Darwin
import XCTest

@testable import Pomelo

private final class StorageFault: @unchecked Sendable {
  private let lock = NSLock()
  private var active: CaptureDraftStore.Stage?
  func set(_ value: CaptureDraftStore.Stage?) {
    lock.lock()
    active = value
    lock.unlock()
  }
  func check(_ value: CaptureDraftStore.Stage) throws {
    lock.lock()
    let fail = active == value
    lock.unlock()
    if fail { throw CocoaError(.fileWriteUnknown) }
  }
}

final class CaptureStorageTests: XCTestCase {
  private func directory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("PomeloTests-\(UUID())")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: url) }
    return url
  }
  private func edited(_ snapshot: CaptureSnapshot, _ source: String, clear: Bool = false)
    -> CaptureSnapshot
  {
    var result = snapshot
    result.revision += 1
    result.document = MarkdownCodec.decode(source)
    if clear { result.generationID = UUID() }
    return result
  }
  func testPersistFormatsAndChecklistAcrossRestart() async throws {
    let root = try directory()
    let store = CaptureDraftStore(root: root)
    let initial = try await store.load().snapshot
    let content = edited(initial, "# 今天\n\n**内容**\n\n- [x] 完成")
    _ = try await store.save(content)
    let reopened = try await CaptureDraftStore(root: root).load()
    XCTAssertEqual(reopened.snapshot.document, content.document)
    XCTAssertFalse(reopened.recovered)
  }
  func testClearBoundaryRejectsOldWritesAndNeverRecoversOldBackup() async throws {
    let root = try directory()
    let fault = StorageFault()
    let store = CaptureDraftStore(root: root, fault: { try fault.check($0) })
    let initial = try await store.load().snapshot
    let first = edited(initial, "旧文字")
    _ = try await store.save(first)
    let second = edited(first, "旧备份")
    _ = try await store.save(second)
    fault.set(.cleanup)
    let empty = edited(second, "", clear: true)
    let receipt = try await store.save(empty)
    XCTAssertTrue(receipt.cleanupPending)
    let repeatedClear = try await store.save(empty)
    XCTAssertEqual(repeatedClear.revision, empty.revision)
    do {
      _ = try await store.save(second)
      XCTFail("old snapshot accepted")
    } catch CaptureStorageError.stale {}
    let restarted = try await CaptureDraftStore(root: root, fault: { try fault.check($0) }).load()
    XCTAssertTrue(restarted.snapshot.document.isEmpty)
    // Even corrupt control metadata must not cause a scan of old, still-present files.
    try Data("broken".utf8).write(to: root.appendingPathComponent("capture-draft.json"))
    do {
      _ = try await CaptureDraftStore(root: root).load()
      XCTFail("old content recovered")
    } catch CaptureStorageError.unreadable {}
  }
  func testUndoAfterClearIsANewSavedRevision() async throws {
    let root = try directory()
    let store = CaptureDraftStore(root: root)
    let first = edited(try await store.load().snapshot, "想法")
    _ = try await store.save(first)
    let empty = edited(first, "", clear: true)
    _ = try await store.save(empty)
    let undo = edited(empty, "想法")
    _ = try await store.save(undo)
    let restarted = try await CaptureDraftStore(root: root).load().snapshot
    XCTAssertEqual(restarted.document.text, "想法")
    XCTAssertEqual(restarted.generationID, empty.generationID)
    XCTAssertEqual(restarted.revision, undo.revision)
  }
  func testFailedClearDoesNotClaimCommit() async throws {
    let root = try directory()
    let fault = StorageFault()
    let store = CaptureDraftStore(root: root, fault: { try fault.check($0) })
    let content = edited(try await store.load().snapshot, "保留")
    _ = try await store.save(content)
    fault.set(.control)
    let empty = edited(content, "", clear: true)
    do {
      _ = try await store.save(empty)
      XCTFail("clear falsely succeeded")
    } catch {}
    let restarted = try await CaptureDraftStore(root: root).load()
    XCTAssertEqual(restarted.snapshot.document.text, "保留")
    fault.set(nil)
    _ = try await store.save(empty)
    let cleared = try await CaptureDraftStore(root: root).load()
    XCTAssertTrue(cleared.snapshot.document.isEmpty)
  }
  func testCorruptHeadRecoversOnlyCurrentGenerationPrevious() async throws {
    let root = try directory()
    let store = CaptureDraftStore(root: root)
    let first = edited(try await store.load().snapshot, "完整版本")
    _ = try await store.save(first)
    let second = edited(first, "新版本")
    _ = try await store.save(second)
    let file = root.appendingPathComponent(
      "capture-drafts/\(second.generationID.uuidString)/\(second.revision).json")
    try Data("bad".utf8).write(to: file)
    let recovered = try await CaptureDraftStore(root: root).load()
    XCTAssertTrue(recovered.recovered)
    XCTAssertEqual(recovered.snapshot.document.text, first.document.text)
    XCTAssertEqual(recovered.snapshot.revision, second.revision)
  }
  func testSnapshotWriteFailureLeavesCommittedHead() async throws {
    let root = try directory()
    let fault = StorageFault()
    let store = CaptureDraftStore(root: root, fault: { try fault.check($0) })
    let initial = try await store.load().snapshot
    fault.set(.snapshot)
    do {
      _ = try await store.save(edited(initial, "未保存"))
      XCTFail("save falsely succeeded")
    } catch {}
    let reloaded = try await CaptureDraftStore(root: root).load()
    XCTAssertTrue(reloaded.snapshot.document.isEmpty)
  }
  func testShortcutPreferencesPersistAndProtectUnknownVersion() async throws {
    let root = try directory()
    let store = ShortcutPreferencesStore(root: root)
    let absent = try await store.load()
    XCTAssertNil(absent)
    let shortcut = CaptureShortcut(
      keyCode: 40, modifiers: CaptureShortcut.control | CaptureShortcut.option)
    try await store.save(shortcut)
    let restored = try await ShortcutPreferencesStore(root: root).load()
    XCTAssertEqual(restored, shortcut)
    let file = root.appendingPathComponent("shortcut-preferences.json")
    let unknown = Data("{\"schemaVersion\":9,\"keyCode\":12,\"modifiers\":4096}".utf8)
    try unknown.write(to: file)
    do {
      _ = try await store.load()
      XCTFail("unknown version accepted")
    } catch {}
    XCTAssertEqual(try Data(contentsOf: file), unknown)
  }

  func testCleanupPreservesFilesOutsideGenerationNamespace() async throws {
    let root = try directory()
    let store = CaptureDraftStore(root: root)
    let initial = try await store.load().snapshot
    let manual = root.appendingPathComponent("capture-drafts/manual-notes")
    try FileManager.default.createDirectory(at: manual, withIntermediateDirectories: true)
    let note = manual.appendingPathComponent("note.txt")
    try Data("keep".utf8).write(to: note)
    let content = edited(initial, "草稿")
    _ = try await store.save(content)
    _ = try await store.save(edited(content, "", clear: true))
    XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), "keep")
    try FileManager.default.removeItem(at: root.appendingPathComponent("capture-draft.json"))
    // A missing control record with residual data remains a recovery error, never an implicit wipe.
    do {
      _ = try await CaptureDraftStore(root: root).load()
      XCTFail("Residual data was silently reset")
    } catch CaptureStorageError.unreadable {}
    XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), "keep")
  }

  func testPermissionFailureIsNotTreatedAsMissingDraftOrPreferences() async throws {
    guard geteuid() != 0 else {
      throw XCTSkip("Permission-denial test requires an unprivileged account")
    }
    let root = try directory()
    let store = CaptureDraftStore(root: root)
    let content = edited(try await store.load().snapshot, "保留草稿")
    _ = try await store.save(content)
    try await ShortcutPreferencesStore(root: root).save(.default)
    let control = root.appendingPathComponent("capture-draft.json")
    let before = try Data(contentsOf: control)
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: root.path)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
    }
    do {
      _ = try await CaptureDraftStore(root: root).load()
      XCTFail("Unreadable draft was initialized as empty")
    } catch CaptureStorageError.unreadable {}
    do {
      _ = try await ShortcutPreferencesStore(root: root).load()
      XCTFail("Unreadable preferences became defaults")
    } catch ShortcutPreferencesError.unreadable {}
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
    XCTAssertEqual(try Data(contentsOf: control), before)
  }

  func testUnreadableOrNewerPrimaryCannotBeReplacedByOlderBackup() async throws {
    guard geteuid() != 0 else { throw XCTSkip("Requires an unprivileged account") }
    let root = try directory()
    let store = CaptureDraftStore(root: root)
    let first = edited(try await store.load().snapshot, "旧版本")
    _ = try await store.save(first)
    let latest = edited(first, "最新内容")
    _ = try await store.save(latest)
    let control = root.appendingPathComponent("capture-draft.json")
    let before = try Data(contentsOf: control)
    let file = root.appendingPathComponent(
      "capture-drafts/\(latest.generationID.uuidString)/\(latest.revision).json")
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
    do {
      _ = try await CaptureDraftStore(root: root).load()
      XCTFail("Permission failure restored old content")
    } catch CaptureStorageError.unreadable {}
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    var newer = latest
    newer.schemaVersion = 2
    let future = try JSONEncoder().encode(newer)
    try future.write(to: file)
    do {
      _ = try await CaptureDraftStore(root: root).load()
      XCTFail("Newer schema restored old content")
    } catch CaptureStorageError.unsupportedVersion {}
    XCTAssertEqual(try Data(contentsOf: control), before)
    XCTAssertEqual(try Data(contentsOf: file), future)
  }

  func testSQLiteArchivePrefersCurrentJSONAndMigratesOnlyOnce() async throws {
    let root = try directory()
    let source = root.appendingPathComponent("capture-archive.json")
    let legacy = root.appendingPathComponent("backup-inbox.json")
    try Data("Unused legacy data".utf8).write(to: legacy)
    let saved = CaptureArchiveEntry(id: UUID(), date: Date(), generationID: UUID(),
      document: MarkdownCodec.decode("# 旧档\n\n- [x] **完成**"), destination: .notes, status: .sent)
    let original = try JSONEncoder().encode([saved])
    try original.write(to: source)
    let store = CaptureArchiveStore(root: root)
    let first = try await store.page()
    XCTAssertEqual(first.entries, [saved])
    XCTAssertEqual(try Data(contentsOf: source), original)
    _ = try await store.recordDelivery(saved.id, destination: .todoist, status: .failed)
    try Data("Stale source".utf8).write(to: source)
    let reopened = try await CaptureArchiveStore(root: root).page()
    XCTAssertEqual(reopened.entries.map(\.id), [saved.id])
    XCTAssertEqual(reopened.entries.first?.status, .failed)
    XCTAssertEqual(reopened.entries.first?.destination, .todoist)
  }

  func testSQLiteArchiveRollsBackPartialMigrationAndRetries() async throws {
    let root = try directory()
    let source = root.appendingPathComponent("capture-archive.json")
    let entry = CaptureArchiveEntry(id: UUID(), date: Date(), generationID: UUID(),
      document: MarkdownCodec.decode("Migration fixture"), destination: .obsidian, status: .pending)
    let invalid = try JSONEncoder().encode([entry, entry])
    try invalid.write(to: source)
    let store = CaptureArchiveStore(root: root)
    do {
      _ = try await store.page()
      XCTFail("A duplicate row should abort the entire import")
    } catch {
      XCTAssertEqual(try Data(contentsOf: source), invalid)
    }
    try JSONEncoder().encode([entry]).write(to: source, options: .atomic)
    let retried = try await store.page()
    XCTAssertEqual(retried.entries, [entry])
  }

  func testSQLiteArchiveBlockedDatabasePathIsRecoverable() async throws {
    let root = try directory()
    let blocked = root.appendingPathComponent("capture-archive.sqlite3")
    try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: false)
    let store = CaptureArchiveStore(root: root)
    let document = MarkdownCodec.decode("Still in the editor")
    let generation = UUID()
    do {
      _ = try await store.record(document, generation: generation, destination: .notes, status: .pending)
      XCTFail("Opening the blocked archive should fail")
    } catch {}
    try FileManager.default.removeItem(at: blocked)
    let recovered = try await store.record(document, generation: generation, destination: .notes, status: .pending)
    XCTAssertEqual(recovered.document, document)
    XCTAssertEqual(recovered.status, .pending)
  }

  func testSQLiteArchivePaginatesTiedDatesAndExportsBeyondFirstPage() async throws {
    let root = try directory()
    let date = Date()
    let entries = (0..<105).map { index in
      CaptureArchiveEntry(id: UUID(), date: date, generationID: UUID(),
        document: MarkdownCodec.decode("**Capture \(index)**"), destination: nil, status: .draft)
    }
    let expected = entries.sorted { $0.id.uuidString > $1.id.uuidString }
    try JSONEncoder().encode(entries).write(to: root.appendingPathComponent("capture-archive.json"))
    let store = CaptureArchiveStore(root: root)
    let first = try await store.page()
    let second = try await store.page(after: try XCTUnwrap(first.next))
    let third = try await store.page(after: try XCTUnwrap(second.next))
    XCTAssertEqual(first.entries.count, 50)
    XCTAssertEqual(second.entries.count, 50)
    XCTAssertEqual(third.entries.count, 5)
    XCTAssertNil(third.next)
    XCTAssertEqual(first.entries + second.entries + third.entries, expected)

    let url = root.appendingPathComponent("export.md")
    try await store.exportMarkdown(to: url)
    let markdown = try String(contentsOf: url, encoding: .utf8)
    XCTAssertEqual(markdown, expected.map(\.markdownSection).joined(separator: "\n\n---\n\n"))
    try await store.exportMarkdown(to: url, entryID: try XCTUnwrap(expected.last?.id))
    XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), expected.last?.markdown)
  }

}
