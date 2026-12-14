import AVFoundation
import Synchronization
import XCTest
import SwiftUI

@testable import Pomelo

final class CaptureDomainTests: XCTestCase {
  @MainActor
  func testConnectionTestFailuresUseActionableMessagesWithoutServerDetails() {
    let cases: [(Error, String)] = [
      (ASRFailure.provider(401), "settings.test_service_access"),
      (ASRFailure.provider(429), "settings.test_rate_limit"),
      (ASRFailure.timeout, "settings.test_timeout"),
      (ASRFailure.malformedResponse, "voice.unexpected_response"),
      (URLError(.notConnectedToInternet), "settings.test_network"),
      (NSError(domain: "server-supplied detail", code: 1), "settings.verify_failed"),
    ]
    for (failure, key) in cases {
      XCTAssertEqual(VoiceCaptureService.verificationFailureMessage(failure), L10n.text(key))
    }
  }

  func testConnectionProbeProvidesEnoughGeneratedSilenceForEachProvider() async throws {
    for provider in ASRProviderID.allCases {
      var count = 0
      for try await frame in VoiceCaptureService.connectionProbe(for: provider) {
        XCTAssertEqual(frame, Data(count: 6_400))
        count += 1
      }
      XCTAssertEqual(count, provider == .elevenlabs ? 11 : 1, provider.rawValue)
    }
  }

  @MainActor
  func testProviderSwitchPersistsWithoutSharingCredentialsAndPreservesStateOnFailure() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = TestASRCredentials()
    store.values[.volcengine] = "legacy"
    store.values[.qwen] = "beijing"
    let legacyURL = root.appendingPathComponent("asr-provider.json")
    try Data(#""qwen""#.utf8).write(to: legacyURL)
    let service = VoiceCaptureService(root: root, credentials: store)
    XCTAssertEqual(service.recordingPlan.primary, .qwenBeijing)
    XCTAssertFalse(service.recordingPlan.full)
    XCTAssertEqual(service.availability, .ready)

    var plan = service.recordingPlan
    plan.primary = .soniox
    try service.saveRecordingPlan(plan)
    XCTAssertEqual(service.availability, .needsConfiguration(L10n.format("voice.plan.capture_missing_key", "Soniox")))
    try service.saveRecognitionKey(" soniox-key ", for: .soniox)
    XCTAssertEqual(store.values[.soniox], "soniox-key")
    XCTAssertEqual(store.values[.volcengine], "legacy")
    let restored = VoiceCaptureService(root: root, credentials: store)
    XCTAssertEqual(restored.recordingPlan.primary, .soniox)
    XCTAssertEqual(restored.availability, .ready)
    store.fail = true
    XCTAssertThrowsError(try service.saveRecognitionKey("replacement", for: .soniox))
    XCTAssertEqual(store.values[.soniox], "soniox-key")
    let denied = VoiceCaptureService(root: root, credentials: store)
    XCTAssertEqual(denied.availability, .needsConfiguration(L10n.format("voice.plan.capture_missing_key", "Soniox")))
    store.fail = false
    try service.saveRecognitionKey("", for: .soniox)
    XCTAssertNil(store.values[.soniox])
    plan.primary = .qwenSingapore
    try service.saveRecordingPlan(plan)
    XCTAssertEqual(service.availability, .needsConfiguration(
      L10n.format("voice.plan.capture_missing_key", plan.primary.keyIssuer)))
    try service.saveRecognitionKey("singapore-fixture", for: .qwenSingapore)
    let singapore = VoiceCaptureService(root: root, credentials: store)
    XCTAssertEqual(singapore.recordingPlan.primary, .qwenSingapore)
    XCTAssertEqual(singapore.availability, .ready)
    XCTAssertEqual(store.values[.volcengine], "legacy")
    XCTAssertEqual(store.values[.qwenBeijing], "beijing")

    try FileManager.default.removeItem(at: root.appendingPathComponent("voice-recording-plan.json"))
    try Data("broken".utf8).write(to: legacyURL)
    let broken = VoiceCaptureService(root: root, credentials: store)
    XCTAssertEqual(broken.availability, .needsConfiguration(L10n.text("settings.configuration_failed")))
    plan.primary = .qwenBeijing
    try broken.saveRecordingPlan(plan)
    XCTAssertEqual(broken.availability, .ready)
  }

  func testSonioxRevisesOnlyProvisionalTokensAndFiltersControlMarkers() throws {
    var transcript = SonioxTranscript()
    func event(_ value: String) throws -> (preview: String, finished: Bool) {
      try transcript.consume(Data(value.utf8))
    }
    XCTAssertEqual(try event(#"{"tokens":[{"text":"How're","is_final":false}]}"#).preview, "How're")
    XCTAssertEqual(try event(#"{"tokens":[{"text":"How ","is_final":true},{"text":"are","is_final":false}]}"#).preview, "How are")
    XCTAssertEqual(try event(#"{"tokens":[{"text":"are you?","is_final":true},{"text":"<end>","is_final":true}]}"#).preview, "How are you?")
    XCTAssertTrue(try event(#"{"finished":true}"#).finished)
    XCTAssertEqual(transcript.confirmed, "How are you?")
    XCTAssertThrowsError(try event(#"{"error_code":401,"error_message":"secret"}"#)) {
      XCTAssertEqual($0 as? ASRFailure, .provider(401))
    }
    XCTAssertThrowsError(try event(#"{"tokens":[{"text":"invalid"}]}"#))
  }

  func testProviderIdentitiesPreserveLegacyKeychainAndRoundTrip() throws {
    XCTAssertEqual(ASRProviderID.defaultProvider, .qwen)
    XCTAssertEqual(ASRProviderID.selectable, [.qwen, .qwenSingapore, .elevenlabs, .soniox])
    XCTAssertEqual(ASRProviderID.openai.activeProvider, .qwen)
    XCTAssertEqual(ASRProviderID.deepgram.activeProvider, .qwen)
    XCTAssertEqual(ASRProviderID.volcengine.activeProvider, .qwen)
    XCTAssertEqual(RealtimeASRBackend.qwen.request(key: "fixture", hotwords: [], qwenSingapore: true).url?.host,
                   "dashscope-intl.aliyuncs.com")
    XCTAssertEqual(Set(ASRProviderID.allCases.filter(\.isRecommended)), [.qwen])
    XCTAssertEqual(ASRProviderID.volcengine.keychainService, "com.elaineyxu.Pomelo.Volcengine")
    XCTAssertNotEqual(ASRProviderID.volcengine.keychainService, ASRProviderID.soniox.keychainService)
    XCTAssertNotEqual(ASRProviderID.qwen.keychainService, "com.elaineyxu.Pomelo.Qwen",
      "The Beijing endpoint must not read the legacy Singapore credential.")
    XCTAssertEqual(Set(ASRProviderID.allCases.map(\.keychainService)).count, ASRProviderID.allCases.count)
    for provider in ASRProviderID.allCases {
      XCTAssertEqual(try JSONDecoder().decode(ASRProviderID.self, from: JSONEncoder().encode(provider)), provider)
    }
    XCTAssertThrowsError(try JSONDecoder().decode(ASRProviderID.self, from: Data(#""unknown""#.utf8)))
  }

  func testRealtimeProviderRequestsUseTheirOwnAuthenticationAndAudioConfiguration() throws {
    for backend in RealtimeASRBackend.allCases {
      let request = backend.request(key: "fixture-secret", hotwords: ["C++", "Pomelo", "<invalid>"])
      let url = try XCTUnwrap(request.url)
      XCTAssertFalse(url.absoluteString.contains("fixture-secret"))
      switch backend {
      case .elevenlabs:
        XCTAssertEqual(url.host, "api.elevenlabs.io")
        XCTAssertEqual(request.value(forHTTPHeaderField: "xi-api-key"), "fixture-secret")
        XCTAssertTrue(url.absoluteString.contains("model_id=scribe_v3_live"))
        XCTAssertTrue(url.absoluteString.contains("multilang_mode=true"))
        XCTAssertTrue(url.absoluteString.contains("keyterms=C%2B%2B"))
      case .qwen:
        XCTAssertEqual(url.host, "dashscope.aliyuncs.com")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-secret")
        let update = try XCTUnwrap(backend.configuration(hotwords: ["Pomelo"]))
        let session = try XCTUnwrap(update["session"] as? [String: Any])
        XCTAssertEqual(session["sample_rate"] as? Int, 16_000)
        let transcription = try XCTUnwrap(session["input_audio_transcription"] as? [String: Any])
        XCTAssertNil(transcription["language"], "Qwen uses automatic language detection.")
        XCTAssertEqual(transcription["corpus"] as? [String: String], ["text": "Pomelo"])
        XCTAssertFalse(url.absoluteString.contains("Pomelo"))
      case .openai:
        XCTAssertEqual(url.absoluteString, "wss://api.openai.com/v1/realtime?intent=transcription")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-secret")
        let update = try XCTUnwrap(backend.configuration(hotwords: ["Pomelo", "<invalid>"]))
        let session = try XCTUnwrap(update["session"] as? [String: Any])
        let audio = try XCTUnwrap(session["audio"] as? [String: Any])
        let input = try XCTUnwrap(audio["input"] as? [String: Any])
        let format = try XCTUnwrap(input["format"] as? [String: Any])
        let transcription = try XCTUnwrap(input["transcription"] as? [String: Any])
        XCTAssertEqual(format["rate"] as? Int, 24_000)
        XCTAssertTrue(input["turn_detection"] is NSNull)
        XCTAssertEqual(transcription["model"] as? String, "gpt-live-transcribe")
        XCTAssertEqual(transcription["keywords"] as? [String], ["Pomelo"])
      }
    }
  }

  func testRealtimeProvidersEmitLivePreviewAndFinalizeFromTheirOwnCommitEvent() async throws {
    for backend in RealtimeASRBackend.allCases {
      let socket = RealtimeASRTestSocket(backend: backend)
      let provider = JSONRealtimeASR(backend: backend, key: "fixture")
      let input = AsyncThrowingStream<Data, Error>.makeStream()
      let previews = Mutex<[String]>([])
      let previewTimedOut = Mutex(false)
      input.continuation.yield(Data(repeating: 0, count: 6_400))
      let watchdog = Task {
        try await Task.sleep(for: .seconds(3))
        previewTimedOut.withLock { $0 = true }
        input.continuation.finish()
      }
      defer { watchdog.cancel() }
      let text = try await provider.run(socket: socket, hotwords: ["Pomelo"], audio: input.stream) { preview in
        previews.withLock { $0.append(preview) }
        // Release the simulated push-to-talk only after receiving live output.
        watchdog.cancel()
        input.continuation.finish()
      }
      XCTAssertEqual(text, backend == .qwen ? "试试 Pomelo。 再录一段。" : "试试 Pomelo。", "\(backend)")
      XCTAssertFalse(previewTimedOut.withLock { $0 }, "\(backend) did not preview before release")
      XCTAssertEqual(previews.withLock { $0.first }, "试试 Po", "\(backend)")
      let frames = socket.record.withLock { $0 }
      XCTAssertEqual(frames.events.last, backend == .elevenlabs ? "commit" : backend.finishEvent["type"] as? String)
      XCTAssertEqual(frames.audioBytes, backend == .openai ? 9_600 : 6_400)
      XCTAssertEqual(frames.closed, .normalClosure)
    }
  }

  func testRealtimeHandshakeRejectionDoesNotSendAudio() async {
    let socket = RealtimeASRTestSocket(backend: .qwen, rejectConfiguration: true)
    let provider = JSONRealtimeASR(backend: .qwen, key: "fixture")
    let input = AsyncThrowingStream<Data, Error> {
      $0.yield(Data(repeating: 0, count: 6_400))
      $0.finish()
    }
    do {
      _ = try await provider.run(socket: socket, hotwords: [], audio: input) { _ in }
      XCTFail("A rejected session must fail.")
    } catch {
      XCTAssertEqual(error as? ASRFailure, .provider(0))
      XCTAssertEqual(socket.record.withLock { $0.events }, ["session.update"])
      XCTAssertEqual(socket.record.withLock { $0.audioBytes }, 0)
    }
  }

  func testElevenLabsPreservesSegmentsCommittedBeforeUserStops() throws {
    var transcript = JSONRealtimeTranscript(backend: .elevenlabs)
    func consume(_ event: String, stopping: Bool = false) throws -> JSONRealtimeTranscript.Update? {
      try transcript.consume(Data(event.utf8), stopping: stopping)
    }
    XCTAssertEqual(try consume(#"{"message_type":"committed_transcript","text":"第一段。"}"#), .preview("第一段。"))
    XCTAssertEqual(try consume(#"{"message_type":"partial_transcript","text":"第"}"#), .preview("第一段。 第"))
    XCTAssertEqual(try consume(#"{"message_type":"committed_transcript","text":"第二段。"}"#, stopping: true),
      .finished("第一段。 第二段。"))
  }

  func testDeepgramRequestPreservesMixedLanguageHintsAndLiteralKeyterms() throws {
    let request = DeepgramASRProvider(key: "fixture-secret").request(hotwords: ["C++ & Swift", "林月宁"])
    let url = try XCTUnwrap(request.url)
    let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
    let query = try XCTUnwrap(components.queryItems)
    func values(_ name: String) -> [String] { query.filter { $0.name == name }.compactMap(\.value) }
    XCTAssertEqual(components.host, "api.deepgram.com")
    XCTAssertEqual(values("model"), ["nova-3"])
    XCTAssertEqual(values("language"), ["multi"])
    XCTAssertEqual(values("language_hint"), ["zh", "en"])
    XCTAssertEqual(values("sample_rate"), ["16000"])
    XCTAssertEqual(values("keyterm"), ["C++ & Swift", "林月宁"])
    XCTAssertTrue(url.absoluteString.contains("C%2B%2B"))
    XCTAssertFalse(url.absoluteString.contains("fixture-secret"))
    XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Token fixture-secret")
  }

  func testDeepgramReplacesInterimsAndWaitsForStreamSummary() throws {
    var transcript = DeepgramTranscript()
    func result(_ text: String, final: Bool) throws -> DeepgramTranscript.Update? {
      let data = try JSONSerialization.data(withJSONObject: [
        "type": "Results", "is_final": final, "channel": ["alternatives": [["transcript": text]]],
      ])
      return try transcript.consume(data)
    }
    XCTAssertEqual(try result("明天见", final: false), .preview("明天见"))
    XCTAssertEqual(try result("明天开会。", final: true), .preview("明天开会。"))
    XCTAssertEqual(try result("Patch", final: false), .preview("明天开会。 Patch"))
    XCTAssertEqual(try result("", final: false), .preview("明天开会。"))
    XCTAssertEqual(try result("PatchPilot", final: true), .preview("明天开会。 PatchPilot"))
    XCTAssertEqual(try transcript.consume(Data(#"{"type":"Metadata"}"#.utf8)), .finished)
    XCTAssertEqual(transcript.confirmed, "明天开会。 PatchPilot")
    XCTAssertThrowsError(try transcript.consume(Data(#"{"type":"Error","description":"private"}"#.utf8))) {
      XCTAssertEqual($0 as? ASRFailure, .provider(0))
    }
  }

  func testDeepgramReturnsEmptyForNoAudioButPropagatesInputFailure() async throws {
    let provider = DeepgramASRProvider(key: "fixture-secret")
    let empty = AsyncThrowingStream<Data, Error> { $0.finish() }
    let text = try await provider.transcribe(id: UUID(), hotwords: [], audio: empty) { _ in }
    XCTAssertEqual(text, "")
    let broken = AsyncThrowingStream<Data, Error> { $0.finish(throwing: ASRFailure.audio) }
    do {
      _ = try await provider.transcribe(id: UUID(), hotwords: [], audio: broken) { _ in }
      XCTFail("Input failure must be propagated instead of appearing as an empty transcript.")
    } catch {
      XCTAssertEqual(error as? ASRFailure, .audio)
    }
  }

  func testDestinationSuggestionMatchesOnlyStandaloneTokenAtCaret() {
    func options(_ text: String) -> [CaptureDestination] {
      CaptureDestinationSuggestion.atCaret(in: text,
        selection: NSRange(location: text.utf16.count, length: 0))?.options ?? []
    }
    XCTAssertEqual(options("中文 @"), [.obsidian, .notes, .todoist])
    XCTAssertEqual(options("補充 @To"), [.todoist])
    XCTAssertTrue(options("mail@to").isEmpty)
    XCTAssertTrue(options(#"draft \@to"#).isEmpty)
    XCTAssertTrue(options("draft @專案").isEmpty)
    XCTAssertTrue(options("draft @todoist ").isEmpty)
  }

  func testDestinationRouteUsesConfirmedLabelAnywhereAndPreservesPlainText() throws {
    func route(_ blocks: [[CaptureRun]], default destination: CaptureDestination = .obsidian)
      throws -> (CaptureDestination, String)
    {
      let document = CaptureDocument(blocks: blocks.map { CaptureBlock(runs: $0) })
      let (target, payload) = try CaptureDestinationRoute.resolve(document, default: destination)
      return (target, payload.text)
    }

    let todoist = CaptureRun(text: "@todoist", destination: .todoist)
    let notes = CaptureRun(text: "@notes", destination: .notes)
    let result = try route([
      [CaptureRun(text: "明天买牛奶 "), todoist, CaptureRun(text: " %采购")],
      [CaptureRun(text: "记得买低脂的")],
    ])
    XCTAssertEqual(result.0, .todoist)
    XCTAssertEqual(result.1, "明天买牛奶 %采购\n记得买低脂的")
    for text in ["任务 @普通标签", "任务 @todoist", #"任务 \@todoist"#, "发给 me@todoist.com"] {
      let ordinary = try route([[CaptureRun(text: text)]], default: .notes)
      XCTAssertEqual(ordinary.0, .notes)
      XCTAssertEqual(ordinary.1, text)
    }
    XCTAssertEqual(try route([[notes, CaptureRun(text: " 记录 "), notes]]).0, .notes)
    XCTAssertEqual(try route([[notes, CaptureRun(text: " 记录")]]).1, "记录")
    XCTAssertEqual(try route([[CaptureRun(text: "记录 "), notes]]).1, "记录")
    XCTAssertThrowsError(try route([[CaptureRun(text: "任务 "), notes], [todoist]])) {
      XCTAssertEqual($0 as? CaptureDestinationRouteError, .conflictingDestinations)
    }
    XCTAssertThrowsError(try route([[notes]])) {
      XCTAssertEqual($0 as? CaptureDestinationRouteError, .emptyContent)
    }
  }

  func testDestinationLabelsRoundTripAndOldRunsDecodeAsPlainText() throws {
    let legacy = Data(#"{"text":"@notes","marks":0}"#.utf8)
    XCTAssertNil(try JSONDecoder().decode(CaptureRun.self, from: legacy).destination)
    let label = CaptureRun(text: "@notes", destination: .notes)
    let document = CaptureDocument(blocks: [
      CaptureBlock(runs: [label, CaptureRun(text: " 记录 @todoist")]),
    ])
    let decoded = try JSONDecoder().decode(CaptureDocument.self, from: JSONEncoder().encode(document))
    XCTAssertEqual(decoded, document)
    XCTAssertEqual(try CaptureDestinationRoute.resolve(decoded, default: .obsidian).0, .notes)
    XCTAssertEqual(try CaptureDestinationRoute.resolve(decoded, default: .obsidian).1.text, "记录 @todoist")
  }

  @MainActor
  func testNotesPayloadPreservesRichTextAndChecklistAfterRouting() throws {
    let draft = CaptureDocument(blocks: [
      CaptureBlock(kind: .h1, runs: [CaptureRun(text: "Title & <text>", marks: .bold)]),
      CaptureBlock(runs: [CaptureRun(text: "@notes", destination: .notes)]),
      CaptureBlock(kind: .checklist, runs: [CaptureRun(text: "done", marks: .italic)], checked: true),
    ])
    let (destination, document) = try CaptureDestinationRoute.resolve(draft, default: .obsidian)
    XCTAssertEqual(destination, .notes)
    XCTAssertEqual(AppleNotesDelivery.html(document),
      "<h1><strong>Title &amp; &lt;text&gt;</strong></h1><ul><li>☑ <em>done</em></li></ul>")
  }

  @MainActor
  func testNotesChecklistImportPayloadRetainsMixedBlockOrderAndStates() throws {
    let capture = CaptureDocument(blocks: [
      CaptureBlock(kind: .h1, runs: [CaptureRun(text: "Checklist")]),
      CaptureBlock(runs: [CaptureRun(text: "Before", marks: .bold)]),
      CaptureBlock(kind: .checklist, runs: [CaptureRun(text: "未完成")]),
      CaptureBlock(kind: .checklist, runs: [CaptureRun(text: "已完成")], checked: true),
      CaptureBlock(kind: .h2, runs: [CaptureRun(text: "After")]),
    ])
    let markdown = AppleNotesDelivery.checklistMarkdown(capture)
    XCTAssertEqual(markdown, "# Checklist\n\n**Before**\n\n- [ ] 未完成\n- [x] 已完成\n\n## After")
    XCTAssertEqual(MarkdownCodec.decode(markdown).blocks.map(\.checked),
      [false, false, false, true, false])
  }

  @MainActor
  func testTodoistQuickAddMovesOverflowAndPreservesDescription() throws {
    let fullTitle = String(repeating: "字", count: 499)
    let document = CaptureDocument(blocks: [
      CaptureBlock(runs: [CaptureRun(text: fullTitle + "😀補充")]),
      CaptureBlock(runs: [CaptureRun(text: "第二行", marks: .bold)]),
    ])
    XCTAssertEqual(try TodoistDelivery.quickText(document), fullTitle + " // 😀補充\n**第二行**")
    XCTAssertThrowsError(try TodoistDelivery.quickText(CaptureDocument(blocks: [
      CaptureBlock(runs: [CaptureRun(text: "標題")]),
      CaptureBlock(runs: [CaptureRun(text: String(repeating: "字", count: 16_384))]),
    ])))
  }

  @MainActor
  func testTodoistDefaultsResolveRenamedProjectBeforePostingAndPreserveDescription() async throws {
    let defaults = TodoistDefaults(project: TodoistProject(id: "p", name: "Old"), priority: 2)
    var requests: [URLRequest] = []
    try await TodoistDelivery.submit("Buy milk tomorrow // Notes p1", defaults: defaults, token: "test") { request in
      requests.append(request)
      if request.httpMethod == "GET" {
        let page = request.url?.query?.contains("cursor=") == true
          ? #"{"results":[{"id":"p","name":"New Name🪴"}],"next_cursor":null}"#
          : #"{"results":[],"next_cursor":"second"}"#
        return (Data(page.utf8), 200)
      }
      let body = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(request.httpBody))
      XCTAssertEqual(body["text"], #"Buy milk tomorrow #New\ Name🪴 p2 // Notes p1"#)
      return (Data(#"{"id":"task","project_id":"p"}"#.utf8), 200)
    }
    XCTAssertEqual(requests.map(\.httpMethod), ["GET", "GET", "POST"])
  }

  @MainActor
  func testTodoistExplicitOverridesAndUnavailableProjectAvoidWrongDefault() async throws {
    let defaults = TodoistDefaults(project: TodoistProject(id: "p", name: "Work"), priority: 2)
    let explicit = "Task #Personal !!1"
    try await TodoistDelivery.submit(explicit, defaults: defaults, token: "test") { request in
      XCTAssertEqual(request.httpMethod, "POST")
      let body = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(request.httpBody))
      XCTAssertEqual(body["text"], explicit)
      return (Data(#"{"id":"task","project_id":"personal"}"#.utf8), 200)
    }
    try await TodoistDelivery.submit(#"Task #Work\ p1"#, defaults: defaults, token: "test") { request in
      let body = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(request.httpBody))
      XCTAssertEqual(body["text"], #"Task #Work\ p1 p2"#)
      return (Data(#"{"id":"task","project_id":"work"}"#.utf8), 200)
    }
    for projectList in [
      #"{"results":[]}"#,
      #"{"results":[{"id":"p","name":"Work"},{"id":"q","name":"work"}]}"#,
    ] {
      do {
        try await TodoistDelivery.submit("Task", defaults: defaults, token: "test") { request in
          XCTAssertEqual(request.httpMethod, "GET")
          return (Data(projectList.utf8), 200)
        }
        XCTFail("Unavailable or ambiguous project should prevent posting")
      } catch is DestinationDeliveryError {}
    }
  }

  @MainActor
  func testAppleNotesFolderListDeduplicatesIDsWithoutMergingNames() {
    let folders = AppleNotesDelivery.uniqueFolders(from: "id1\tNotes\nid1\tNotes\nid2\tNotes")
    XCTAssertEqual(folders, [
      AppleNotesFolder(id: "id1", name: "Notes"),
      AppleNotesFolder(id: "id2", name: "Notes"),
    ])
  }

  @MainActor
  func testTodoistWithoutOAuthConfigurationExplainsUnavailableSignIn() async throws {
    let todoist = TodoistDelivery()
    XCTAssertFalse(todoist.signInAvailable)
    do {
      try await todoist.connect()
      XCTFail("An unconfigured build should refuse sign-in")
    } catch let error as DestinationDeliveryError {
      XCTAssertEqual(error.message, L10n.text("destinations.todoist_sign_in_unavailable"))
    }
  }

  @MainActor
  func testTodoistPostTimeoutDoesNotRetryOrReportDefiniteFailure() async throws {
    var postCount = 0
    do {
      try await TodoistDelivery.submit("Task", defaults: TodoistDefaults(), token: "test") { request in
        XCTAssertEqual(request.httpMethod, "POST")
        postCount += 1
        throw URLError(.timedOut)
      }
      XCTFail("A timed out POST should not confirm delivery")
    } catch let error as DestinationDeliveryError {
      XCTAssertEqual(error.message, L10n.text("destinations.todoist_unconfirmed"))
      XCTAssertTrue(error.outcomeUnconfirmed)
    }
    XCTAssertEqual(postCount, 1)
  }

  @MainActor
  func testTodoistRejectedPostHasDefiniteFailure() async throws {
    for status in [401, 403, 400, 422] {
      do {
        try await TodoistDelivery.submit("Task", defaults: TodoistDefaults(), token: "test") { request in
          XCTAssertEqual(request.httpMethod, "POST")
          return (Data(), status)
        }
        XCTFail("A rejected POST should fail")
      } catch let error as DestinationDeliveryError {
        XCTAssertFalse(error.outcomeUnconfirmed, "HTTP \(status)")
      }
    }
  }

  @MainActor
  func testTodoistUnexpectedProjectReportsTaskMayExist() async throws {
    let defaults = TodoistDefaults(project: TodoistProject(id: "p", name: "Work"))
    do {
      try await TodoistDelivery.submit("Task", defaults: defaults, token: "test") { request in
        let json = request.httpMethod == "GET" ? #"{"results":[{"id":"p","name":"Work"}]}"#
          : #"{"id":"task","project_id":"inbox"}"#
        return (Data(json.utf8), 200)
      }
      XCTFail("Unexpected project should not confirm delivery")
    } catch let error as DestinationDeliveryError {
      XCTAssertEqual(error.message, L10n.text("destinations.todoist_project_unconfirmed"))
      XCTAssertTrue(error.outcomeUnconfirmed)
    }
  }

  func testExplicitVoiceReplacementRespectsBoundariesAndEscapesOutput() throws {
    let spelling = try VoiceTextReplacement.validated(trigger: " patch pilot ",
      replacement: " PatchPilot ", existing: [])
    let literal = try VoiceTextReplacement.validated(trigger: "price token",
      replacement: "$1", existing: [spelling])
    let rules = [spelling, literal]
    XCTAssertEqual(VoiceTextReplacement.apply(rules, to: "先看PATCH PILOT和price token"),
      "先看PatchPilot和$1")
    let unrelated = "PatchPal、林月明、dispatch pilot、patch pilots"
    XCTAssertEqual(VoiceTextReplacement.apply(rules, to: unrelated), unrelated)
    XCTAssertEqual(try JSONDecoder().decode([VoiceTextReplacement].self, from: JSONEncoder().encode(rules)), rules)
    XCTAssertThrowsError(try VoiceTextReplacement.validated(
      trigger: "PATCHPILOT", replacement: "Other", existing: rules)) {
      XCTAssertEqual($0 as? VoiceSettingsInputError, .duplicateReplacement)
    }
    XCTAssertThrowsError(try VoiceTextReplacement.validated(
      trigger: "patch pilot", replacement: "", existing: []))
  }

  func testE3OutputGuardRejectsIncompleteOrTruncatedGeneration() {
    XCTAssertEqual(E3OutputGuard.select(primary: "send the report", alternative: "send the reports",
                                        correction: "send the reports", stopReason: "end_turn"), "send the reports")
    XCTAssertNil(E3OutputGuard.select(primary: "send the report", alternative: "send the reports",
                                      correction: "", stopReason: "end_turn"))
    XCTAssertNil(E3OutputGuard.select(primary: "send the report", alternative: "send the reports",
                                      correction: "send the reports", stopReason: "max_tokens"))
    XCTAssertNil(E3OutputGuard.select(primary: "send the report", alternative: "send the reports",
                                      correction: "x", stopReason: "end_turn"))
  }

  func testVoiceVocabularyLoadsLegacyWordsAndSwitchesOnlyPersonalHotwords() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("voice-vocabulary.json")
    try JSONEncoder().encode([" Maya ", "maya", "PatchPilot"]).write(to: file)
    let legacy = VoiceVocabulary.load(from: file)
    let presets = ["Pomelo", "Obsidian", "Todoist"]
    XCTAssertEqual(legacy.words, ["Maya", "PatchPilot"])
    XCTAssertEqual(legacy.hotwords, presets + ["Maya", "PatchPilot"])

    let disabled = VoiceVocabulary(words: ["Maya", "PatchPilot", "林月宁"], enabled: false)
    try CaptureAtomicFile.write(disabled, to: file)
    XCTAssertEqual(VoiceVocabulary.load(from: file), disabled)
    XCTAssertEqual(disabled.hotwords, presets)

    let enabled = VoiceVocabulary(words: ["Maya", "Pomelo", String(repeating: "字", count: 100), "林月宁"])
    XCTAssertEqual(enabled.hotwords, presets + ["Maya", "林月宁"])
  }

  @MainActor
  func testMicrophoneTapConvertsAudioOnBackgroundQueue() async throws {
    let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
    let pair = AsyncThrowingStream<Data, Error>.makeStream()
    let tap = try XCTUnwrap(VoiceCaptureService.makeMicrophoneTap(format: format, continuation: pair.continuation))
    DispatchQueue.global(qos: .userInitiated).async {
      defer { pair.continuation.finish() }
      guard let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1),
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 160),
        let channel = buffer.floatChannelData?[0]
      else { return }
      buffer.frameLength = 160
      for index in 0..<160 { channel[index] = 0.25 }
      tap(buffer, AVAudioTime(sampleTime: 0, atRate: 16_000))
    }
    var iterator = pair.stream.makeAsyncIterator()
    let received = try await iterator.next()
    let pcm = try XCTUnwrap(received)
    XCTAssertEqual(pcm.count, 320)
    XCTAssertEqual(Array(pcm.prefix(2)), [0, 32])
  }

  @MainActor
  func testSilentPCMCountsAsInputButMissingFramesStall() async throws {
    let started = ContinuousClock.now
    let health = MicrophoneInputHealth(at: started)
    XCTAssertEqual(health.status(at: started), .waiting)
    XCTAssertEqual(health.status(at: started.advanced(by: .milliseconds(1500))), .stalled)

    let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
    let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 160))
    let channel = try XCTUnwrap(buffer.floatChannelData?[0])
    buffer.frameLength = 160
    for i in 0..<160 { channel[i] = 0 }
    let pair = AsyncThrowingStream<Data, Error>.makeStream()
    let firstFrame = started.advanced(by: .seconds(2))
    let tap = try XCTUnwrap(VoiceCaptureService.makeMicrophoneTap(
      format: format, continuation: pair.continuation, onPCM: { health.receivedPCM(at: firstFrame) }))
    tap(buffer, AVAudioTime(sampleTime: 0, atRate: 16_000))
    pair.continuation.finish()
    var iterator = pair.stream.makeAsyncIterator()
    let pcm = try await iterator.next()
    XCTAssertEqual(pcm, Data(count: 320))
    XCTAssertEqual(health.status(at: firstFrame.advanced(by: .seconds(1))), .receiving)
    XCTAssertEqual(health.status(at: firstFrame.advanced(by: .milliseconds(1500))), .stalled)
  }

  func testVolcResponseDistinguishesPartialFinalAndProviderError() throws {
    let payload = Data(#"{"result":{"text":"明天開會"}}"#.utf8)
    func response(flags: UInt8) -> Data {
      var packet = Data([0x11, 0x90 | flags, 0x10, 0])
      if flags & 1 != 0 { packet.append(contentsOf: [0, 0, 0, 1]) }
      packet.append(contentsOf: [0, 0, 0, UInt8(payload.count)])
      packet.append(payload)
      return packet
    }
    XCTAssertEqual(try VolcStreamingASR.response(response(flags: 1)), .init(text: "明天開會", isFinal: false))
    XCTAssertEqual(try VolcStreamingASR.response(response(flags: 3)), .init(text: "明天開會", isFinal: true))
    XCTAssertThrowsError(try VolcStreamingASR.response(response(flags: 1).dropLast()))
    XCTAssertThrowsError(try VolcStreamingASR.response(Data([0x11, 0xf0, 0, 0, 0, 0, 1, 147]))) {
      XCTAssertEqual($0 as? ASRFailure, .provider(403))
    }
  }

  func testVolcEmptyRecordingReturnsWithoutOpeningConnection() async throws {
    for _ in 0..<30 {
      let pair = AsyncThrowingStream<Data, Error>.makeStream()
      pair.continuation.finish()
      let text = try await VolcASRProvider(key: "unused").transcribe(
        id: UUID(), hotwords: [], audio: pair.stream
      ) { _ in XCTFail("An empty recording cannot produce a partial") }
      XCTAssertEqual(text, "")
    }
  }

  func testSinglePressWaitsForDoublePressWindow() {
    var machine = ShortcutGestureMachine()
    XCTAssertEqual(machine.press(at: 0), [])
    XCTAssertEqual(machine.release(at: 0.05), [])
    XCTAssertEqual(machine.advance(to: 0.299), [])
    XCTAssertEqual(machine.advance(to: 0.3), [.toggle])
    XCTAssertEqual(machine.advance(to: 1), [])
  }
  func testDoublePressDoesNotToggleFirst() {
    var machine = ShortcutGestureMachine()
    _ = machine.press(at: 0)
    _ = machine.release(at: 0.02)
    XCTAssertEqual(machine.press(at: 0.1), [])
    XCTAssertEqual(machine.release(at: 0.15), [.startContinuous])
    XCTAssertNil(machine.deadline)
  }
  func testHoldReleaseAndRepeatedKeyDown() {
    var machine = ShortcutGestureMachine()
    _ = machine.press(at: 1)
    XCTAssertEqual(machine.press(at: 1.2), [])
    XCTAssertEqual(machine.advance(to: 1.35), [.startHold])
    XCTAssertEqual(machine.advance(to: 2), [])
    XCTAssertEqual(machine.release(at: 2.1), [.stop])
    XCTAssertEqual(machine.release(at: 2.2), [])
    XCTAssertEqual(machine.advance(to: 3), [])
  }
  func testSecondPressCanBecomeHold() {
    var machine = ShortcutGestureMachine()
    _ = machine.press(at: 0)
    _ = machine.release(at: 0.01)
    _ = machine.press(at: 0.1)
    XCTAssertEqual(machine.advance(to: 0.46), [.startHold])
    XCTAssertEqual(machine.release(at: 0.5), [.stop])
  }
  func testStopConsumesReleaseAndResetInvalidatesTimer() {
    var machine = ShortcutGestureMachine()
    XCTAssertEqual(machine.press(at: 0, recording: true), [.stop])
    XCTAssertEqual(machine.release(at: 0.1), [])
    _ = machine.press(at: 1)
    machine.reset()
    XCTAssertEqual(machine.advance(to: 5), [])
    XCTAssertEqual(machine.release(at: 5), [])
  }
  func testUnavailableVoiceConsumesHoldRelease() {
    var machine = ShortcutGestureMachine()
    _ = machine.press(at: 0)
    XCTAssertEqual(machine.advance(to: 0.4), [.startHold])
    machine.rejectRecording()
    XCTAssertEqual(machine.release(at: 1), [])
    XCTAssertEqual(machine.advance(to: 2), [])
  }
  func testShortcutValidation() {
    XCTAssertTrue(CaptureShortcut.default.isValid)
    XCTAssertFalse(CaptureShortcut(keyCode: 12, modifiers: 0).isValid)
    XCTAssertFalse(CaptureShortcut(keyCode: 12, modifiers: CaptureShortcut.shift).isValid)
    XCTAssertFalse(CaptureShortcut(keyCode: 59, modifiers: CaptureShortcut.control).isValid)
    XCTAssertFalse(
      CaptureShortcut(schemaVersion: 2, keyCode: 12, modifiers: CaptureShortcut.control).isValid)
  }
  func testMarkdownSupportedFormatsAndUnicodeRoundTrip() {
    let samples = [
      "今天想到的中文与 English 👩🏽‍💻 e\u{301}", "# 标题\n\n## 小标题",
      "**重点**，*语气*，***组合***", "1. 第一项\n2. 第二项",
      "- 一个\n- 两个", "- [ ] 未完成\n- [x] 已完成",
      "正文\n\n- 清单\n\n后文", "第一段\n\n\n\n第三段\n\n",
      "\\*字面星号\\* 与 a\\_b 和 https://example.com/a?q=1", "重复 **重复** 再重复",
    ]
    for source in samples {
      let document = MarkdownCodec.decode(source)
      let encoded = MarkdownCodec.encode(document)
      let decoded = MarkdownCodec.decode(encoded)
      XCTAssertTrue(
        document.semanticallyEquals(decoded), "\(source)\n→\(encoded)\n\(document)\n\(decoded)")
    }
  }
  func testChecklistParsedAsState() {
    let document = MarkdownCodec.decode("- [ ] 待办\n- [x] 完成")
    XCTAssertEqual(document.blocks.map(\.kind), [.checklist, .checklist])
    XCTAssertEqual(document.blocks.map(\.checked), [false, true])
  }
  func testUnsupportedStructuresPreserveLiteralContent() {
    for source in ["> 引用", "```swift\nlet a = 1\n```", "- 外层\n  - 内层", "[链接](https://example.com)"]
    {
      let document = MarkdownCodec.decode(source)
      XCTAssertEqual(document.text, source)
      XCTAssertTrue(
        document.semanticallyEquals(MarkdownCodec.decode(MarkdownCodec.encode(document))), source)
    }
  }
  func testWhitespaceIsNotDeletionOrSendableContent() {
    let document = CaptureDocument(blocks: [CaptureBlock(runs: [CaptureRun(text: "  ")])])
    XCTAssertFalse(document.isEmpty)
    XCTAssertFalse(document.hasSendableContent)
    XCTAssertEqual(MarkdownCodec.decode("  ").text, "  ")
  }
  func testAdjacentInlineFormattingRoundTrips() {
    for (one, two) in [
      ("中文👩🏽‍💻", " English e\u{301}"), ("hello", "world"), ("a", "*b"), ("a!", "b"), ("a_", "b_"),
      ("(a)", "[b]"),
    ] {
      for left in 0...3 {
        for right in 0...3 {
          var document = CaptureDocument(blocks: [
            CaptureBlock(runs: [
              CaptureRun(text: one, marks: CaptureMarks(rawValue: left)),
              CaptureRun(text: two, marks: CaptureMarks(rawValue: right)),
            ])
          ])
          document.normalize()
          let encoded = MarkdownCodec.encode(document)
          XCTAssertTrue(
            document.semanticallyEquals(MarkdownCodec.decode(encoded)),
            "\(left),\(right): \(encoded)")
        }
      }
    }
  }
  func testEmptyListItemsRetainTypeAndChecklistStateOnExport() {
    for kind in [CaptureBlockKind.bullet, .numbered, .checklist] {
      for checked in [false, true] where kind == .checklist || !checked {
        var document = CaptureDocument(blocks: [CaptureBlock(kind: kind, checked: checked)])
        document.normalize()
        XCTAssertTrue(
          document.semanticallyEquals(MarkdownCodec.decode(MarkdownCodec.encode(document))))
      }
    }
  }
}


@MainActor
final class TestASRCredentials: ASRCredentialStore {
  var values: [ASRProviderID: String] = [:]
  var fail = false
  func read(for provider: ASRProviderID) throws -> String? {
    if fail { throw ASRFailure.network }
    return values[provider]
  }
  func save(_ key: String?, for provider: ASRProviderID) throws {
    if fail { throw ASRFailure.network }
    values[provider] = key
  }
}

private final class RealtimeASRTestSocket: RealtimeASRSocket {
  struct Record: Sendable {
    var events: [String] = []
    var audioBytes = 0
    var closed: URLSessionWebSocketTask.CloseCode?
  }

  let record = Mutex(Record())
  private let incoming = AsyncThrowingStream<Data, Error>.makeStream()
  private let backend: RealtimeASRBackend
  private let rejectConfiguration: Bool

  init(backend: RealtimeASRBackend, rejectConfiguration: Bool = false) {
    self.backend = backend
    self.rejectConfiguration = rejectConfiguration
  }

  func resume() {
    if backend == .elevenlabs { emit(#"{"message_type":"session_started"}"#) }
  }

  func sendText(_ text: String) async throws {
    let event = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    let type = try XCTUnwrap((event["type"] ?? event["message_type"]) as? String)
    let command = event["commit"] as? Bool == true ? "commit" : type
    let audio = ((event["audio"] ?? event["audio_base_64"]) as? String).flatMap { Data(base64Encoded: $0) }
    let firstAudio = record.withLock {
      let first = $0.audioBytes == 0
      $0.events.append(command)
      $0.audioBytes += audio?.count ?? 0
      return first && (audio?.isEmpty == false)
    }

    if type == "session.update" {
      emit(rejectConfiguration ? #"{"type":"error","error":{"code":"auth_error"}}"# : #"{"type":"session.updated"}"#)
    } else if firstAudio {
      switch backend {
      case .elevenlabs: emit(#"{"message_type":"partial_transcript","text":"试试 Po"}"#)
      case .qwen: emit(#"{"type":"conversation.item.input_audio_transcription.text","item_id":"first","text":"试试 ","stash":"Po"}"#)
      case .openai: emit(#"{"type":"conversation.item.input_audio_transcription.delta","item_id":"first","delta":"试试 Po"}"#)
      }
    } else if command == "commit" {
      emit(#"{"message_type":"committed_transcript","text":"试试 Pomelo。"}"#)
    } else if command == "session.finish" {
      emit(#"{"type":"conversation.item.input_audio_transcription.completed","item_id":"first","transcript":"试试 Pomelo。"}"#)
      emit(#"{"type":"conversation.item.input_audio_transcription.completed","item_id":"second","transcript":"再录一段。"}"#)
      emit(#"{"type":"session.finished"}"#)
    } else if command == "input_audio_buffer.commit" {
      emit(#"{"type":"conversation.item.input_audio_transcription.completed","item_id":"unrelated","transcript":"wrong item"}"#)
      emit(#"{"type":"conversation.item.input_audio_transcription.completed","item_id":"first","transcript":"试试 Pomelo。"}"#)
      emit(#"{"type":"input_audio_buffer.committed","item_id":"first"}"#)
    }
  }

  func receiveData() async throws -> Data {
    var iterator = incoming.stream.makeAsyncIterator()
    guard let event = try await iterator.next() else { throw ASRFailure.network }
    return event
  }

  func close(_ code: URLSessionWebSocketTask.CloseCode) {
    record.withLock { $0.closed = code }
    incoming.continuation.finish()
  }

  private func emit(_ event: String) { incoming.continuation.yield(Data(event.utf8)) }
}
