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

final class E3ASRRoutingTests: XCTestCase {
  func testLegacyProviderRestoresToCurrentVoicePathAndE3QwenRegion() {
    XCTAssertEqual(ASRProviderID.restored(from: nil), .e3)
    XCTAssertEqual(ASRProviderID.restored(from: "volcengine"), .e3)
    let qwen = RealtimeASRBackend.qwen.request(key: "test", hotwords: [], region: .qwenSingapore)
    XCTAssertEqual(qwen.url?.host, "dashscope-intl.aliyuncs.com")
    XCTAssertEqual(qwen.url?.query, "model=qwen3-asr-flash-realtime")
    let eleven = RealtimeASRBackend.elevenlabs.request(key: "test", hotwords: [], region: .elevenlabs)
    XCTAssertEqual(eleven.url?.host, "api.elevenlabs.io")
    XCTAssertEqual(eleven.value(forHTTPHeaderField: "xi-api-key"), "test")
  }

  func testInlineSetupSuggestsMissingServiceThenRecommendedSonnet() {
    XCTAssertEqual(VoiceSetupTarget.next(providers: [], modelConfigured: false),
      .recognition(.qwenBeijing))
    XCTAssertEqual(VoiceSetupTarget.next(providers: [.qwenSingapore], modelConfigured: false),
      .recognition(.elevenlabs))
    XCTAssertEqual(VoiceSetupTarget.next(providers: [.soniox], modelConfigured: true),
      .recognition(.qwenBeijing))
    XCTAssertEqual(VoiceSetupTarget.next(providers: [.elevenlabs, .soniox], modelConfigured: false),
      .model(.sonnet))
    XCTAssertNil(VoiceSetupTarget.next(providers: [.qwenSingapore, .soniox], modelConfigured: true))
  }

  func testRecognitionPairUsesQwenFirstAndAcceptsAnyTwoServices() {
    typealias Provider = ASRProviderID
    let combinations: [(Set<Provider>, Provider, Provider)] = [
      ([.qwenSingapore, .elevenlabs], .qwenSingapore, .elevenlabs),
      ([.qwenSingapore, .soniox], .qwenSingapore, .soniox),
      ([.elevenlabs, .soniox], .elevenlabs, .soniox),
      ([.qwenSingapore, .elevenlabs, .soniox], .qwenSingapore, .elevenlabs),
    ]
    for (configured, first, second) in combinations {
      let pair = VoiceRecognitionPair(configured: configured)
      XCTAssertEqual(pair?.primary, first)
      XCTAssertEqual(pair?.secondary, second)
    }
    XCTAssertNil(VoiceRecognitionPair(configured: []))
    for provider in VoiceRecognitionPair.priority {
      XCTAssertNil(VoiceRecognitionPair(configured: [provider]))
    }
    XCTAssertNil(VoiceRecognitionPair(configured: [.volcengine, .soniox]))
  }

  @MainActor
  func testQwenRegionDefaultAndExplicitSelection() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let service = VoiceCaptureService(root: root)
    XCTAssertEqual(VoiceRecognitionPair.defaultQwenRegion(configured: []), .qwenBeijing)
    let configured: Set<ASRProviderID> = [.qwenBeijing, .qwenSingapore, .elevenlabs]
    XCTAssertEqual(VoiceRecognitionPair(configured: configured)?.primary, .qwenBeijing)
    XCTAssertNil(VoiceRecognitionPair(configured: [.qwenBeijing, .qwenSingapore]))
    try service.selectQwenRegion(.qwenSingapore)
    let restored = VoiceCaptureService(root: root)
    XCTAssertEqual(restored.qwenRegion, .qwenSingapore)
    XCTAssertEqual(VoiceRecognitionPair(configured: configured, qwenRegion: restored.qwenRegion)?.primary,
      .qwenSingapore)
    let beijing = RealtimeASRBackend.qwen.request(key: "test", hotwords: [], region: .qwenBeijing)
    XCTAssertEqual(beijing.url?.host, "dashscope.aliyuncs.com")
  }

  @MainActor
  func testFusionRequiresTwoRecognizerKeysAndTheSelectedMergeKey() throws {
    typealias Configuration = VoiceCaptureService.FusionConfiguration
    XCTAssertNil(Configuration(keys: [.qwenSingapore: "qwen"], correctionModel: .sonnet,
      correctionKey: "merge"))
    let keys: [ASRProviderID: String] = [.elevenlabs: "eleven", .soniox: "soniox"]
    XCTAssertNil(Configuration(keys: keys, correctionModel: .gemini, correctionKey: nil))

    let configuration = try XCTUnwrap(Configuration(keys: keys, correctionModel: .gemini,
      correctionKey: "merge"))
    XCTAssertEqual(configuration.pair.primary, .elevenlabs)
    XCTAssertEqual(configuration.primaryKey, "eleven")
    XCTAssertEqual(configuration.pair.secondary, .soniox)
    XCTAssertEqual(configuration.secondaryKey, "soniox")
    XCTAssertEqual(configuration.correctionModel, .gemini)
  }

  @MainActor
  func testCorrectionModelSelectionPersistsAndUsesProviderSpecificCredentials() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let service = VoiceCaptureService(root: root)
    XCTAssertEqual(service.correctionModel, .sonnet)
    XCTAssertEqual(E3CorrectionModel.allCases.map(\.credential), [.sonnet, .google, .zhipu, .openai])
    try service.selectCorrectionModel(.glm)
    XCTAssertEqual(service.correctionModel, .glm)
    XCTAssertEqual(VoiceCaptureService(root: root).correctionModel, .glm)
  }

  @MainActor
  func testLegacyGLMMigratesToOpenRouterAndScribeUsesItsRealtimeEndpoint() throws {
    let old = try JSONEncoder().encode(E3CorrectionModel.glm)
    let restored = VoiceCaptureService.restoreRoutes(from: old)
    XCTAssertEqual(restored.correction, .glm)
    XCTAssertTrue(restored.correctionViaOpenRouter)
    XCTAssertFalse(restored.elevenLabsViaOpenRouter)
    let request = RealtimeASRBackend.elevenlabs.request(key: "test", hotwords: [], region: .elevenlabs,
      viaOpenRouter: true)
    XCTAssertEqual(request.url?.host, "openrouter.ai")
    XCTAssertEqual(request.url?.path, "/api/alpha/realtime")
    XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test")
    XCTAssertEqual(URLComponents(url: try XCTUnwrap(request.url), resolvingAgainstBaseURL: false)?
      .queryItems?.first { $0.name == "model" }?.value, "elevenlabs/scribe-v2-realtime")
  }

  @MainActor
  func testChangingCorrectionConnectionKeepsOpenRouterTranscription() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let service = VoiceCaptureService(root: root)
    try service.configureOpenRouter(transcription: true, correction: .gemini)
    try service.selectCorrectionModel(.sonnet)
    let restored = VoiceCaptureService(root: root)
    XCTAssertTrue(restored.routes.elevenLabsViaOpenRouter)
    XCTAssertFalse(restored.routes.correctionViaOpenRouter)
    XCTAssertEqual(restored.correctionModel, .sonnet)
  }

  @MainActor
  func testRecordingPlanReportsTheMissingCredentialForTheSelectedRoute() {
    typealias Recognizer = VoiceCaptureService.RecordingPlan.Recognizer
    var configured: Set<Recognizer> = [.qwenSingapore, .elevenlabs]
    var plan = VoiceCaptureService.RecordingPlan(primary: .qwenBeijing, full: true,
      secondary: .elevenlabs, correction: .sonnet, correctionViaOpenRouter: true)
    func configurationMessage() -> String? {
      plan.configurationMessage(hasRecognizer: configured.contains, hasCorrection: { $0 == .sonnet })
    }

    XCTAssertEqual(configurationMessage(),
      L10n.format("voice.plan.capture_missing_key", Recognizer.qwenBeijing.keyIssuer))
    plan.primary = .qwenSingapore
    configured.remove(.elevenlabs)
    XCTAssertEqual(configurationMessage(), L10n.format("voice.plan.capture_missing_key", "ElevenLabs"))
    configured.insert(.elevenlabs)
    XCTAssertEqual(configurationMessage(),
      L10n.format("voice.plan.capture_missing_model_key", E3CorrectionModel.sonnet.title, "OpenRouter"))
    plan.full = false
    XCTAssertNil(configurationMessage())
    plan.full = true
    plan.correctionViaOpenRouter = false
    XCTAssertNil(configurationMessage())
  }

  @MainActor
  func testRecordingPlanPersistsIndependentChoicesAndRejectsDuplicateServices() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let service = VoiceCaptureService(root: root)
    var plan = VoiceCaptureService.RecordingPlan(primary: .routerScribe, full: false,
      secondary: .elevenlabs, correction: .glm, correctionViaOpenRouter: true)
    try service.saveRecordingPlan(plan)
    XCTAssertEqual(VoiceCaptureService(root: root).recordingPlan, plan)
    plan.full = true
    XCTAssertThrowsError(try service.saveRecordingPlan(plan))
    plan.secondary = .qwenBeijing
    try service.saveRecordingPlan(plan)
    XCTAssertEqual(VoiceCaptureService(root: root).recordingPlan, plan)
  }

  func testQwenFinalWaitsForSessionFinishedAndElevenCommits() throws {
    var qwen = JSONRealtimeTranscript(backend: .qwen)
    XCTAssertEqual(try qwen.consume(Data(#"{"type":"session.updated"}"#.utf8), stopping: false), .ready)
    XCTAssertEqual(try qwen.consume(Data(#"{"type":"conversation.item.input_audio_transcription.completed","item_id":"a","transcript":"发报告"}"#.utf8), stopping: false), .preview("发报告"))
    XCTAssertEqual(try qwen.consume(Data(#"{"type":"session.finished"}"#.utf8), stopping: true), .finished("发报告"))
    var eleven = JSONRealtimeTranscript(backend: .elevenlabs)
    XCTAssertEqual(try eleven.consume(Data(#"{"message_type":"session_started"}"#.utf8), stopping: false), .ready)
    XCTAssertEqual(try eleven.consume(Data(#"{"message_type":"committed_transcript","text":"发报表"}"#.utf8), stopping: true), .finished("发报表"))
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

  func testArchiveQueryAcrossPagesAndSelectedExport() async throws {
    let root = try directory()
    let base = Date(timeIntervalSince1970: 1_700_000_000)
    let entries = (0..<110).map { index in
      CaptureArchiveEntry(id: UUID(), date: base.addingTimeInterval(Double(index)),
        generationID: UUID(), document: MarkdownCodec.decode("訪談 MATCH \(index)"),
        destination: .notes, status: index.isMultiple(of: 2) ? .interrupted : .failed)
    }
    try JSONEncoder().encode(entries).write(to: root.appendingPathComponent("capture-archive.json"))
    let store = CaptureArchiveStore(root: root)
    let query = CaptureArchiveQuery(text: " 訪談 match ", from: base,
      before: base.addingTimeInterval(108), destination: .specific(.notes), status: .interrupted)
    let expected = Array(entries.prefix(108).filter { $0.status == .interrupted }.reversed())
    let first = try await store.page(query: query)
    let second = try await store.page(query: query, after: try XCTUnwrap(first.next))
    XCTAssertEqual(first.entries + second.entries, expected)
    XCTAssertNil(second.next)
    let matching = try await store.matchingIDs(query: query)
    XCTAssertEqual(matching, Set(expected.map(\.id)))

    let url = root.appendingPathComponent("selection.md")
    let ids = Set([try XCTUnwrap(expected.first).id, try XCTUnwrap(expected.last).id])
    try await store.export(to: url, format: .markdown, scope: .selected(ids, query))
    let selected = try String(contentsOf: url, encoding: .utf8)
    for entry in entries {
      XCTAssertEqual(selected.contains(entry.id.uuidString), ids.contains(entry.id))
    }
    do {
      try await store.export(to: url, format: .markdown, scope: .selected(ids.union([UUID()]), query))
      XCTFail("A stale selection should fail")
    } catch {}
    XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), selected)
  }

  func testArchiveCSVQuotesMultilineTextAndProtectsFormulaCell() async throws {
    let root = try directory()
    let store = CaptureArchiveStore(root: root)
    let document = MarkdownCodec.decode("=1+1, \"訪談\"\n\nSecond line")
    let entry = try await store.record(document, generation: UUID(), destination: nil, status: .draft)
    let url = root.appendingPathComponent("record.csv")
    try await store.export(to: url, format: .csv, scope: .single(entry.id))
    let csv = try String(contentsOf: url, encoding: .utf8)
    let sample = XCTAttachment(contentsOfFile: url)
    sample.name = "F7 CSV compatibility sample"
    sample.lifetime = .keepAlways
    add(sample)
    XCTAssertEqual(csv, "id,created_at,destination,body\r\n"
      + "\"\(entry.id.uuidString)\",\"\(entry.date.ISO8601Format())\",\"\","
      + "\"'\(entry.markdown.replacingOccurrences(of: "\"", with: "\"\""))\"\r\n")
  }

  @MainActor
  func testArchiveCLISharedAuthorizationAndCursor() async throws {
    let root = try directory()
    let store = CaptureArchiveStore(root: root)
    for index in 1...3 {
      _ = try await store.record(MarkdownCodec.decode("Context \(index)"),
        generation: UUID(), destination: .notes, status: .sent)
    }
    _ = try await store.record(MarkdownCodec.decode("Context excluded"),
      generation: UUID(), destination: .notes, status: .failed)
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: .now)
    let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: today))
    let dayFormatter = DateFormatter()
    dayFormatter.locale = Locale(identifier: "en_US_POSIX")
    dayFormatter.calendar = Calendar(identifier: .gregorian)
    dayFormatter.timeZone = calendar.timeZone
    dayFormatter.dateFormat = "yyyy-MM-dd"
    let date = dayFormatter.string(from: today)
    let matching = try await store.matchingIDs(query: .init(text: "context",
      from: today, before: tomorrow, destination: .specific(.notes), status: .sent))
    let socketDirectory = "/private/tmp/pomelo-test-\(UUID().uuidString.prefix(12))"
    let path = socketDirectory + "/archive.sock"
    let service = ArchiveCLIService(store: store, path: path)
    try service.start()
    defer {
      service.stop()
      try? FileManager.default.removeItem(atPath: socketDirectory)
    }

    let request = ArchiveCLIRequest(command: "search", text: "context", from: date,
      through: date, destination: "notes", status: "sent", limit: 1)
    let blocked = try await Self.archiveCLICall(path, request)
    XCTAssertEqual(blocked.error?.code, "unauthorized")
    service.setAuthorized(true)
    let first = try await Self.archiveCLICall(path, request)
    let firstRecord = try XCTUnwrap(first.items?.first)
    var next = request
    next.cursor = try XCTUnwrap(first.nextCursor)
    let second = try await Self.archiveCLICall(path, next)
    let secondRecord = try XCTUnwrap(second.items?.first)
    XCTAssertNotEqual(firstRecord.id, secondRecord.id)
    next.cursor = try XCTUnwrap(second.nextCursor)
    let third = try await Self.archiveCLICall(path, next)
    let thirdRecord = try XCTUnwrap(third.items?.first)
    XCTAssertNil(third.nextCursor)
    XCTAssertEqual(matching, Set([firstRecord.id, secondRecord.id, thirdRecord.id]))
    var invalid = next
    invalid.status = "draft"
    let invalidResult = try await Self.archiveCLICall(path, invalid)
    XCTAssertEqual(invalidResult.error?.code, "invalid_arguments")
    let fetched = try await Self.archiveCLICall(path, .init(command: "get", id: firstRecord.id))
    XCTAssertEqual(fetched.record?.markdown, firstRecord.markdown)
    let executable = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/pomelo")
    let externalSearch = try await Self.archiveCLIProcess(executable, path: path,
      arguments: ["search", "--query", "Context", "--status", "sent", "--limit", "1"])
    XCTAssertEqual(externalSearch.exitCode, 0)
    let externalPage = try JSONDecoder().decode(ArchiveCLIResponse.self, from: externalSearch.output)
    XCTAssertEqual(externalPage.items?.first?.id, firstRecord.id)
    let externalGet = try await Self.archiveCLIProcess(executable, path: path,
      arguments: ["get", firstRecord.id.uuidString])
    XCTAssertEqual(externalGet.exitCode, 0)
    let externalRecord = try JSONDecoder().decode(ArchiveCLIRecord.self, from: externalGet.output)
    XCTAssertEqual(externalRecord.markdown, firstRecord.markdown)
    let absent = try await Self.archiveCLICall(path, .init(command: "get", id: UUID()))
    XCTAssertEqual(absent.error?.code, "not_found")
    let empty = try await Self.archiveCLICall(path, .init(command: "search", text: "absent"))
    XCTAssertEqual(empty.items?.count, 0)
    service.setAuthorized(false)
    let revoked = try await Self.archiveCLICall(path, request)
    XCTAssertEqual(revoked.error?.code, "unauthorized")
    XCTAssertNil(revoked.items)
    let externalRevoked = try await Self.archiveCLIProcess(executable, path: path, arguments: ["list"])
    XCTAssertEqual(externalRevoked.exitCode, 3)
    XCTAssertTrue(externalRevoked.output.isEmpty)
    let externalError = try JSONDecoder().decode(ArchiveCLIResponse.self, from: externalRevoked.error)
    XCTAssertEqual(externalError.error?.code, "unauthorized")
  }

  @MainActor
  func testArchiveCLIServiceDistinguishesReadFailureFromDisconnect() async throws {
    let root = try directory()
    try FileManager.default.createDirectory(
      at: root.appendingPathComponent("capture-archive.sqlite3"), withIntermediateDirectories: false)
    let socketDirectory = "/private/tmp/pomelo-test-\(UUID().uuidString.prefix(12))"
    let path = socketDirectory + "/archive.sock"
    defer { try? FileManager.default.removeItem(atPath: socketDirectory) }
    let service = ArchiveCLIService(store: CaptureArchiveStore(root: root), path: path)
    try service.start()
    defer { service.stop() }
    service.setAuthorized(true)

    let executable = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/pomelo")
    let failure = try await Self.archiveCLIProcess(executable, path: path, arguments: ["list"])
    XCTAssertEqual(failure.exitCode, 6)
    XCTAssertTrue(failure.output.isEmpty)
    let response = try JSONDecoder().decode(ArchiveCLIResponse.self, from: failure.error)
    XCTAssertEqual(response.error?.code, "read_failed")

    service.stop()
    let detachedPath = socketDirectory + "/unavailable/archive.sock"
    let disconnect = try await Self.archiveCLIProcess(executable, path: detachedPath, arguments: ["list"])
    XCTAssertEqual(disconnect.exitCode, 5)
    XCTAssertTrue(disconnect.output.isEmpty)
  }

  private static func archiveCLIProcess(_ executable: URL, path: String, arguments: [String])
    async throws -> (exitCode: Int32, output: Data, error: Data)
  {
    try await Task.detached {
      let process = Process()
      let output = Pipe()
      let error = Pipe()
      process.executableURL = executable
      process.arguments = arguments
      process.environment = ["POMELO_CLI_TEST_SOCKET": path]
      process.standardOutput = output
      process.standardError = error
      try process.run()
      let data = output.fileHandleForReading.readDataToEndOfFile()
      let diagnostic = error.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      return (process.terminationStatus, data, diagnostic)
    }.value
  }

  private static func archiveCLICall(_ path: String, _ request: ArchiveCLIRequest) async throws -> ArchiveCLIResponse {
    try await Task.detached {
      let fd = socket(AF_UNIX, SOCK_STREAM, 0)
      guard fd >= 0 else { throw ArchiveCLIError(code: "unavailable") }
      defer { close(fd) }
      ArchiveCLISocket.configure(fd)
      let result = try ArchiveCLISocket.withAddress(path: path) { connect(fd, $0, $1) }
      guard result == 0 else { throw ArchiveCLIError(code: "unavailable") }
      try ArchiveCLISocket.write(JSONEncoder().encode(request), to: fd)
      shutdown(fd, SHUT_WR)
      let data = try ArchiveCLISocket.read(fd, limit: ArchiveCLISocket.responseLimit)
      return try JSONDecoder().decode(ArchiveCLIResponse.self, from: data)
    }.value
  }

}
