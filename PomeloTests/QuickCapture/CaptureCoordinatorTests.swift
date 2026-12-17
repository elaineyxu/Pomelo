import SwiftUI
import AppKit
import SwiftUI
import XCTest
import Synchronization

@testable import Pomelo

@MainActor
private final class TestShortcutService: CaptureShortcutService {
  var onKey: ((Bool, TimeInterval) -> Void)?
  var onReset: (() -> Void)?
  var registered: CaptureShortcut?
  var rejected: Set<UInt32> = []
  func register(_ shortcut: CaptureShortcut) throws {
    if rejected.contains(shortcut.keyCode) { throw CocoaError(.featureUnsupported) }
    registered = shortcut
  }
  func unregister() {
    registered = nil
    onReset?()
  }
}

@MainActor
private final class TestDelivery: CaptureDeliveryAdapter {
  var requests: [CaptureSendRequest] = []
  var continuation: CheckedContinuation<Void, Error>?
  func send(_ request: CaptureSendRequest) async throws {
    requests.append(request)
    try await withCheckedThrowingContinuation { continuation = $0 }
  }
  func finish(_ result: Result<Void, Error> = .success(())) {
    continuation?.resume(with: result)
    continuation = nil
  }
}

@MainActor
private final class TestRecording: CaptureRecordingAdapter {
  var availability: CaptureVoiceAvailability = .ready
  var continuesAfterClose = false
  var onEvent: ((CaptureRecordingEvent) -> Void)?
  var started: [UUID] = [], stopped: [UUID] = [], discarded: [UUID] = []
  func start(id: UUID, mode: CaptureRecordingMode) throws { started.append(id) }
  func stop(id: UUID) { stopped.append(id) }
  func discard(id: UUID) { discarded.append(id) }
}

@MainActor
private final class WindowFocusTrace: NSObject {
  let capture: NSWindow
  let peer: NSWindow
  let editor: NSTextView
  let initialFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
  let started = ProcessInfo.processInfo.systemUptime
  var cycle = 0
  private(set) var entries: [String] = []

  init(capture: NSWindow, peer: NSWindow, editor: NSTextView) {
    self.capture = capture
    self.peer = peer
    self.editor = editor
    super.init()
    for event in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
      NotificationCenter.default.addObserver(self, selector: #selector(recordNotification), name: event, object: nil)
    }
  }

  deinit { NotificationCenter.default.removeObserver(self) }

  var state: String {
    "captureKey=\(capture.isKeyWindow), peerKey=\(peer.isKeyWindow), "
      + "editorIsResponder=\(capture.firstResponder === editor), "
      + "captureOnActiveSpace=\(capture.isOnActiveSpace), testHostActive=\(NSApp.isActive), "
      + "frontmostUnchanged=\(NSWorkspace.shared.frontmostApplication?.processIdentifier == initialFrontmost), "
      + "formattingKey=\(capture.childWindows?.contains(where: \.isKeyWindow) == true)"
  }

  func record(_ event: String) {
    let elapsed = Int((ProcessInfo.processInfo.systemUptime - started) * 1_000)
    entries.append("\(elapsed)ms cycle \(cycle): \(event) | \(state)")
  }

  @objc private func recordNotification(_ notification: Notification) {
    guard let window = notification.object as? NSWindow else { return }
    let role: String
    if window === capture { role = "capture" }
    else if window === peer { role = "peer" }
    else if window.parent === capture { role = "formatting" }
    else { return }
    record("\(notification.name.rawValue): \(role)")
  }
}

@MainActor
final class CaptureCoordinatorTests: XCTestCase {
  func testDestinationVerificationSurvivesSettingsReopenUntilConfigurationChanges() throws {
    let directory = try root()
    let coordinator = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      delivery: TestDelivery(), notesDelivery: AppleNotesDelivery(), usesWindows: false)
    defer { coordinator.shutdown() }
    coordinator.setConnectionCheck(.verified, for: .notes)
    XCTAssertEqual(coordinator.connectionCheck(for: .notes), .verified)
    let restarted = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      delivery: TestDelivery(), notesDelivery: AppleNotesDelivery(), usesWindows: false)
    defer { restarted.shutdown() }
    XCTAssertEqual(restarted.connectionCheck(for: .notes), .verified)
    try coordinator.configureDestination(.notes, folder: AppleNotesFolder(id: "another", name: "Another"))
    XCTAssertNil(coordinator.connectionCheck(for: .notes))
    let changed = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      delivery: TestDelivery(), notesDelivery: AppleNotesDelivery(), usesWindows: false)
    defer { changed.shutdown() }
    XCTAssertNil(changed.connectionCheck(for: .notes))
  }

  func testArchivePreviewExpandsOnlyBeyondTwoRenderedLines() {
    XCTAssertFalse(ArchivePreviewLayout.needsExpansion("Short note", width: 360))
    XCTAssertFalse(ArchivePreviewLayout.needsExpansion("First line\nSecond line", width: 360))
    XCTAssertTrue(ArchivePreviewLayout.needsExpansion("First line\nSecond line\nThird line", width: 360))
    XCTAssertTrue(ArchivePreviewLayout.needsExpansion(String(repeating: "A longer capture sentence. ", count: 12),
      width: 360))
  }

  func testSettingsTitlebarStaysHiddenAfterNativeStyleRestoration() async throws {
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService())
    await coordinator.start()
    defer { coordinator.shutdown() }
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 840, height: 620),
      styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.title = "Pomelo Settings"
    window.contentView = NSHostingView(rootView: SettingsView(coordinator: coordinator))
    window.orderFront(nil)
    defer { window.close() }
    await waitUntil { window.titleVisibility == .hidden }

    window.orderOut(nil)
    window.titleVisibility = .visible
    window.titlebarAppearsTransparent = false
    window.titlebarSeparatorStyle = .line
    window.styleMask.remove(.fullSizeContentView)
    window.orderFront(nil)
    // Drive the activation event without depending on the user's desktop focus.
    NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
    await waitUntil { window.titleVisibility == .hidden }
    XCTAssertEqual(window.titleVisibility, .hidden)
    XCTAssertTrue(window.titlebarAppearsTransparent)
    XCTAssertEqual(window.titlebarSeparatorStyle, .none)
    XCTAssertTrue(window.styleMask.contains(.fullSizeContentView))
    XCTAssertTrue(window.isMovableByWindowBackground)
    XCTAssertEqual(window.title, "Pomelo Settings", "Keep a useful window name for accessibility")
    XCTAssertNotNil(window.standardWindowButton(.closeButton))

    // Page updates can restore chrome while the window stays active.
    window.titleVisibility = .visible
    XCTAssertEqual(window.titleVisibility, .hidden, "The native title must be hidden before the next draw")
    window.titlebarAppearsTransparent = false
    window.styleMask.remove(.fullSizeContentView)
    await waitUntil { window.titleVisibility == .hidden && window.titlebarAppearsTransparent
      && window.styleMask.contains(.fullSizeContentView) }
    XCTAssertEqual(window.titleVisibility, .hidden)
    XCTAssertTrue(window.titlebarAppearsTransparent)
    XCTAssertTrue(window.styleMask.contains(.fullSizeContentView))
  }

  func testVoiceSettingsRenderBothProvidersWithoutProductionCredentials() async throws {
    let directory = try root()
    let credentials = TestASRCredentials()
    credentials.values[.qwen] = "fixture"
    let service = VoiceCaptureService(root: directory, credentials: credentials)
    let coordinator = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      delivery: ObsidianDeliveryAdapter(root: directory), notesDelivery: AppleNotesDelivery(),
      todoistDelivery: TodoistDelivery(), recording: service)
    await coordinator.start()
    defer { coordinator.shutdown() }
    for provider in ASRProviderID.selectable {
      var plan = service.recordingPlan
      plan.primary = try XCTUnwrap(VoiceCaptureService.RecordingPlan.Recognizer(rawValue: provider.rawValue))
      try service.saveRecordingPlan(plan)
      let pages = provider == .qwen ? SettingsView.Page.allCases : [.general]
      for page in pages {
        for variant in ["light", "dark", "reduced-transparency"] {
          let dark = variant == "dark"
          let content = NSHostingView(rootView: SettingsView(coordinator: coordinator, page: page)
            .environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.settingsReduceTransparencyOverride, variant == "reduced-transparency"))
          let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 840, height: 620),
            styleMask: [.titled], backing: .buffered, defer: false)
          window.isReleasedWhenClosed = false
          window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
          window.contentView = content
          window.orderFront(nil)
          try await Task.sleep(for: .milliseconds(200))
          content.layoutSubtreeIfNeeded()
          XCTAssertFalse(window.isOpaque, "The backing stays clear for the rounded settings surface")
          XCTAssertTrue(window.styleMask.contains(.fullSizeContentView))
          XCTAssertEqual(window.titleVisibility, .hidden)
          if page == .voice {
            func containsSecureField(_ view: NSView) -> Bool {
              view is NSSecureTextField || view.subviews.contains(where: containsSecureField)
            }
            XCTAssertFalse(containsSecureField(content), "Only mount a key editor after Add or Manage.")
          }
          let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
          content.cacheDisplay(in: content.bounds, to: bitmap)
          let captured = NSImage(size: content.bounds.size)
          captured.addRepresentation(bitmap)
          let image = NSImage(size: content.bounds.size)
          image.lockFocus()
          content.effectiveAppearance.performAsCurrentDrawingAppearance {
            NSColor.windowBackgroundColor.setFill()
            NSBezierPath(rect: content.bounds).fill()
            captured.draw(in: content.bounds)
          }
          image.unlockFocus()
          let tiff = try XCTUnwrap(image.tiffRepresentation)
          let png = try XCTUnwrap(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
          let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
          attachment.name = "settings-\(provider.rawValue)-\(page.rawValue)-\(variant)"
          attachment.lifetime = .keepAlways
          add(attachment)
          window.close()
        }
      }
    }
  }


  private func root() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
      "PomeloCoordinatorTests-\(UUID())")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: url) }
    return url
  }
  private func settle() async { for _ in 0..<30 { await Task.yield() } }
  private func waitUntil(attempts: Int = 100, _ condition: () -> Bool) async {
    for _ in 0..<attempts {
      if condition() { return }
      try? await Task.sleep(for: .milliseconds(10))
    }
  }

  func testTestHostDoesNotConstructProductionServices() async {
    XCTAssertTrue(PomeloRuntime.isTesting)
    XCTAssertNil(PomeloRuntime().coordinator)
    XCTAssertFalse(
      NSApplication.shared.windows.contains { $0.title == "Quick Capture 实验" && $0.isVisible })
  }
  #if DEBUG
    func testInvalidTestRootDoesNotConstructProductionServices() throws {
      let temporary = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
      let folder = temporary.appendingPathComponent("PomeloRuntimeTests-\(UUID())")
      let file = folder.appendingPathComponent("file")
      let symlink = folder.appendingPathComponent("outside")
      let files = FileManager.default
      try files.createDirectory(at: folder, withIntermediateDirectories: false)
      defer { try? files.removeItem(at: folder) }
      try Data().write(to: file)
      try files.createSymbolicLink(at: symlink, withDestinationURL: temporary.deletingLastPathComponent())

      XCTAssertEqual(PomeloRuntime.testDataRoot(folder.path)?.path, folder.path)
      XCTAssertEqual(PomeloRuntime.testDataRoot("/tmp/\(folder.lastPathComponent)")?.path, folder.path)
      for path in ["", ".", temporary.path, file.path, symlink.path, folder.path + "/missing"] {
        let runtime = PomeloRuntime(environment: ["POMELO_F2_TEST_ROOT": path])
        XCTAssertNil(runtime.coordinator, "Invalid test root: \(path)")
        XCTAssertNotNil(runtime.startupError)
      }
    }
  #endif

  func testFirstShowAttachesEditorBeforeFocusing() async throws {
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService())
    await coordinator.start()
    coordinator.show()
    defer { coordinator.shutdown() }
    let panel = try XCTUnwrap(coordinator.panelController.panel)
    XCTAssertTrue(panel.initialFirstResponder === coordinator.editor.textView)
    XCTAssertTrue(coordinator.editor.textView.window === panel)
    XCTAssertTrue(panel.firstResponder === coordinator.editor.textView)
    XCTAssertTrue(panel.isKeyWindow)
    coordinator.panelController.hide()
    coordinator.show()
    XCTAssertTrue(coordinator.panelController.panel === panel)
    XCTAssertTrue(panel.firstResponder === coordinator.editor.textView)
    XCTAssertTrue(panel.isKeyWindow)
  }
  private func requestKeyWindow(
    _ window: NSWindow, step: String, trace: WindowFocusTrace, action: () -> Void
  ) {
    let becameKey = XCTNSNotificationExpectation(name: NSWindow.didBecomeKeyNotification, object: window)
    action()
    // MainActor yields do not wait for WindowServer events. Observe the actual
    // AppKit handoff, and fail a missing notification without issuing a new request.
    if !window.isKeyWindow {
      let result = XCTWaiter.wait(for: [becameKey], timeout: 1)
      XCTAssertEqual(result, .completed, "\(step): AppKit did not report a key-window handoff. \(trace.state)")
    }
  }

  func testRepeatedPanelFocusTransfersPreserveDraftAndWindowIdentity() async throws {
    executionTimeAllowance = 60
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService())
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.setDocument(MarkdownCodec.decode("**保留格式**\n\n- [x] 保留勾选"))
    let original = coordinator.document
    coordinator.show()
    let panel = try XCTUnwrap(coordinator.panelController.panel)
    // Keep the same-process peer nonactivating so the hosted test can run while
    // another app is frontmost. The AppKit key notification completes the handoff.
    let otherWindow = CaptureFloatingPanel(
      contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    otherWindow.isReleasedWhenClosed = false
    let otherEditor = NSTextView(frame: otherWindow.contentRect(forFrameRect: otherWindow.frame))
    otherWindow.contentView = otherEditor
    defer { otherWindow.orderOut(nil) }
    let trace = WindowFocusTrace(capture: panel, peer: otherWindow, editor: coordinator.editor.textView)
    defer {
      let attachment = XCTAttachment(string: trace.entries.joined(separator: "\n"))
      attachment.name = "window-focus-event-trace"
      attachment.lifetime = .keepAlways
      add(attachment)
    }
    for cycle in 0..<40 {
      trace.cycle = cycle + 1
      let step = "focus cycle \(cycle + 1)/40"
      let editor = coordinator.editor.textView
      editor.setSelectedRange(NSRange(location: 0, length: 4))
      coordinator.panelController.formatting.focus()
      trace.record("formatting focus requested")
      requestKeyWindow(otherWindow, step: "\(step): peer", trace: trace) {
        otherWindow.makeKeyAndOrderFront(nil)
        XCTAssertTrue(otherWindow.makeFirstResponder(otherEditor), "\(step): peer editor refused focus")
      }
      await settle()
      trace.record("peer focus checkpoint")
      XCTAssertTrue(panel.isVisible, "\(step): capture was hidden during transfer")
      XCTAssertFalse(panel.isKeyWindow, "\(step): capture retained key status. \(trace.state)")
      XCTAssertTrue(otherWindow.isKeyWindow, "\(step): peer did not become key. \(trace.state)")
      otherEditor.insertText("外部窗口", replacementRange: NSRange(location: 0, length: otherEditor.string.utf16.count))
      XCTAssertEqual(coordinator.document, original, "\(step): peer input changed the capture draft")
      requestKeyWindow(panel, step: "\(step): capture", trace: trace) {
        coordinator.show()
      }
      await settle()
      trace.record("capture focus checkpoint")
      XCTAssertTrue(coordinator.panelController.panel === panel, "\(step): capture was recreated")
      XCTAssertTrue(panel.isKeyWindow, "\(step): capture did not regain key status. \(trace.state)")
      XCTAssertTrue(panel.firstResponder === editor, "\(step): editor did not regain first responder. \(trace.state)")
      editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
      editor.insertText("临时编辑", replacementRange: editor.selectedRange())
      coordinator.editor.history.undo()
      XCTAssertEqual(coordinator.document, original, "\(step): undo did not restore the draft")
      trace.record("before hiding")
      coordinator.panelController.hide()
      await settle()
      trace.record("after hiding")
      XCTAssertFalse(panel.isVisible, "\(step): capture stayed visible after hiding")
      XCTAssertFalse(coordinator.panelController.formatting.isVisible, "\(step): formatting tools stayed visible after hiding")
      coordinator.show()
    }
    let saved = await coordinator.flush()
    XCTAssertTrue(saved)
  }

  func testAccessibilityFocusTargetsEditorAndCancelsAfterHiding() async throws {
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService())
    await coordinator.start()
    defer { coordinator.shutdown() }
    let controller = coordinator.panelController
    controller.accessibilityEnabled = { true }
    var focused: [NSTextView] = []
    controller.notifyAccessibilityFocus = { focused.append($0) }
    controller.postAccessibilityAnnouncement = { _, _, _ in XCTFail("Unexpected announcement") }
    coordinator.show()
    await settle()
    XCTAssertTrue(focused.last === coordinator.editor.textView)
    let count = focused.count
    coordinator.show()
    controller.hide()
    await settle()
    XCTAssertEqual(focused.count, count)
    controller.accessibilityEnabled = { false }
    coordinator.show()
    await settle()
    XCTAssertEqual(focused.count, count)
  }

  func testAccessibilityFeedbackCoalescesAndRejectsStaleOrBackgroundMessages() async throws {
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService())
    await coordinator.start()
    let previousApplication = NSWorkspace.shared.frontmostApplication
    defer {
      coordinator.shutdown()
      if let previousApplication, previousApplication != NSRunningApplication.current {
        previousApplication.activate()
      }
    }
    let controller = coordinator.panelController
    controller.accessibilityEnabled = { true }
    controller.notifyAccessibilityFocus = { _ in }
    var now: TimeInterval = 0
    controller.accessibilityTime = { now }
    var spoken: [String] = []
    controller.postAccessibilityAnnouncement = { _, message, _ in spoken.append(message) }

    // Feedback is delivered on DispatchQueue.main. Wait for that queue and for
    // AppKit's actual key-window changes before checking the posted messages.
    func drainAnnouncements() async {
      await withCheckedContinuation { continuation in
        DispatchQueue.main.async { continuation.resume() }
      }
    }

    // Let the first AppKit focus transaction settle before testing announcements.
    // The XCTest host can lose key during that transaction on a nonactivating panel.
    NSApp.activate()
    coordinator.show()
    let panel = try XCTUnwrap(controller.panel)
    await drainAnnouncements()
    if !panel.isKeyWindow { coordinator.show() }
    await waitUntil { panel.isKeyWindow }
    XCTAssertTrue(panel.isKeyWindow, "The capture panel must be key before it can speak")
    coordinator.feedback = "outdated"
    coordinator.feedback = L10n.text("send.unavailable")
    await waitUntil { !spoken.isEmpty }
    XCTAssertEqual(spoken, [L10n.text("send.unavailable")])
    coordinator.feedback = L10n.text("send.unavailable")
    await drainAnnouncements()
    XCTAssertEqual(spoken.count, 1)
    now = 1
    coordinator.feedback = L10n.text("send.unavailable")
    await waitUntil { spoken.count >= 2 }
    XCTAssertEqual(spoken.count, 2)
    coordinator.feedback = "cancelled"
    coordinator.feedback = nil
    await drainAnnouncements()
    XCTAssertEqual(spoken.count, 2)
    let otherWindow = CaptureFloatingPanel(
      contentRect: NSRect(x: 0, y: 0, width: 100, height: 50),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    otherWindow.isReleasedWhenClosed = false
    let otherEditor = NSTextView(frame: otherWindow.frame)
    otherWindow.contentView = otherEditor
    otherWindow.initialFirstResponder = otherEditor
    defer { otherWindow.orderOut(nil) }
    otherWindow.makeKeyAndOrderFront(nil)
    await waitUntil { otherWindow.isKeyWindow && !panel.isKeyWindow }
    XCTAssertTrue(otherWindow.isKeyWindow)
    XCTAssertFalse(panel.isKeyWindow)
    coordinator.feedback = "background"
    await drainAnnouncements()
    XCTAssertEqual(spoken.count, 2)
    coordinator.feedback = nil
    otherWindow.orderOut(nil)
    coordinator.show()
    await waitUntil { panel.isKeyWindow }
    XCTAssertTrue(panel.isKeyWindow)
    coordinator.feedback = "hidden"
    controller.hide()
    await drainAnnouncements()
    XCTAssertEqual(spoken.count, 2)
    coordinator.feedback = nil
    controller.accessibilityEnabled = { false }
    coordinator.show()
    await waitUntil { panel.isKeyWindow }
    XCTAssertTrue(panel.isKeyWindow)
    coordinator.feedback = "disabled"
    await drainAnnouncements()
    XCTAssertEqual(spoken.count, 2)
  }

  func testReachingHeightCapRetainsAnimationAndEndsWithVisibleCaret() async throws {
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService())
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.show()
    let panel = try XCTUnwrap(coordinator.panelController.panel)
    let initialHeight = panel.frame.height
    coordinator.editor.textView.insertText(
      Array(repeating: "word word word 中文", count: 80).joined(separator: " "),
      replacementRange: NSRange(location: 0, length: 0))
    coordinator.panelController.resize()
    XCTAssertGreaterThan(coordinator.panelSize.height, initialHeight)
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      XCTAssertLessThan(panel.frame.height, coordinator.panelSize.height)
    }
    // AppKit animation commits can lag behind the nominal duration in a busy desktop session.
    for _ in 0..<30 {
      if abs(panel.frame.height - coordinator.panelSize.height) <= 0.5 { break }
      try await Task.sleep(for: .milliseconds(50))
    }
    XCTAssertEqual(panel.frame.height, coordinator.panelSize.height, accuracy: 0.5)
    panel.contentView?.layoutSubtreeIfNeeded()
    await settle()
    let editor = coordinator.editor
    XCTAssertTrue(editor.scrollView.hasVerticalScroller)
    XCTAssertGreaterThan(editor.scrollView.contentView.bounds.origin.y, 0)
  }

  func testLivePreviewAndDraftSharePanelHeightWithoutOverlapping() async throws {
    let recording = TestRecording()
    let coordinator = CaptureCoordinator(
      root: try root(), shortcutService: TestShortcutService(), recording: recording)
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.panelController.reduceMotionEnabled = { true }
    coordinator.setDocument(MarkdownCodec.decode("已有草稿"))
    coordinator.show()
    let panel = try XCTUnwrap(coordinator.panelController.panel)
    let content = try XCTUnwrap(panel.contentView)
    let screen = try XCTUnwrap(panel.screen ?? NSScreen.main)
    let maximum = CapturePanelLayout.frame(in: screen.visibleFrame, contentHeight: .greatestFiniteMagnitude).height
    let editor = coordinator.editor.scrollView
    func layout() async {
      coordinator.panelController.resize()
      await settle()
      content.layoutSubtreeIfNeeded()
    }
    func scrollViews(in view: NSView) -> [NSScrollView] {
      (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap { scrollViews(in: $0) }
    }

    await layout()
    let initial = panel.frame.height
    coordinator.microphone()
    let id = try XCTUnwrap(recording.started.first)
    recording.onEvent?(.partial(id, "新的語音"))
    await layout()
    let shortWithPreview = panel.frame.height
    XCTAssertGreaterThan(shortWithPreview, initial)

    coordinator.setDocument(MarkdownCodec.decode(String(repeating: "original draft with more words ", count: 100)))
    let longPreview = String(repeating: "streaming preview with more words ", count: 36)
    recording.onEvent?(.partial(id, longPreview))
    await layout()
    let preview = try XCTUnwrap(scrollViews(in: content).first { $0 !== editor && !$0.isHiddenOrHasHiddenAncestor })
    let editorRect = editor.convert(editor.bounds, to: content)
    let previewRect = preview.convert(preview.bounds, to: content)
    let overflowHeight = panel.frame.height
    XCTAssertEqual(overflowHeight, maximum, accuracy: 0.5)
    XCTAssertTrue(content.bounds.insetBy(dx: -0.5, dy: -0.5).contains(editorRect))
    XCTAssertTrue(content.bounds.insetBy(dx: -0.5, dy: -0.5).contains(previewRect))
    XCTAssertFalse(editorRect.intersects(previewRect))
    XCTAssertEqual(editorRect.minX, previewRect.minX, accuracy: 0.5)
    XCTAssertEqual(editorRect.maxX, previewRect.maxX, accuracy: 0.5)
    let gap = max(editorRect.minY - previewRect.maxY, previewRect.minY - editorRect.maxY)
    XCTAssertEqual(gap, 10, accuracy: 0.5)
    XCTAssertTrue(editor.hasVerticalScroller)
    XCTAssertGreaterThan(try XCTUnwrap(preview.documentView).frame.height, preview.contentView.bounds.height)
    func bottomGap() -> CGFloat {
      (preview.documentView?.frame.height ?? 0) - preview.contentView.bounds.maxY
    }
    await waitUntil { abs(bottomGap()) < 2 }
    XCTAssertEqual(bottomGap(), 0, accuracy: 2)
    let oldBottom = preview.contentView.bounds.origin.y
    recording.onEvent?(.partial(id, longPreview + String(repeating: "new words after the first overflow ", count: 16)))
    await layout()
    await waitUntil { preview.contentView.bounds.origin.y > oldBottom && abs(bottomGap()) < 2 }
    XCTAssertGreaterThan(preview.contentView.bounds.origin.y, oldBottom)
    XCTAssertEqual(bottomGap(), 0, accuracy: 2, "Each streaming update must reach the new last line")

    coordinator.setDocument(MarkdownCodec.decode("已有草稿"))
    coordinator.editor.textView.setSelectedRange(NSRange(location: 4, length: 0))
    coordinator.submit()
    recording.onEvent?(.final(id, "新的語音"))
    await layout()
    XCTAssertTrue(coordinator.voicePreview.isEmpty)
    XCTAssertEqual(coordinator.document.text, "已有草稿新的語音")
    XCTAssertEqual(panel.frame.height, initial, accuracy: 0.5)
    let trace = XCTAttachment(string: "Draft only: \(initial) pt; draft + preview: \(shortWithPreview) pt; both long: \(overflowHeight) pt; final text only: \(panel.frame.height) pt")
    trace.name = "live-preview-height"
    trace.lifetime = .keepAlways
    add(trace)
    _ = await coordinator.flush()
  }

  func testCriticalWrapKeepsLineVisibleThroughWindowAnimation() async throws {
    try await verifyCriticalWrap(reducedMotion: false)
  }

  func testCappedDraftKeepsEndOrExplicitSelectionWhenLivePreviewArrives() async throws {
    let recording = TestRecording()
    let directory = try root()
    let draft = (1...80).map { "草稿第 \($0) 行" }.joined(separator: "\n")
    let writer = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(), usesWindows: false)
    await writer.start()
    writer.setDocument(MarkdownCodec.decode(draft))
    let saved = await writer.flush()
    XCTAssertTrue(saved)
    writer.shutdown()

    let coordinator = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(), recording: recording)
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.show()
    let editor = coordinator.editor
    let clip = editor.scrollView.contentView
    let end = NSRange(location: (editor.textView.string as NSString).length, length: 0)
    XCTAssertEqual(editor.textView.selectedRange(), end)
    func bottomGap() -> CGFloat { editor.textView.frame.maxY - clip.bounds.maxY }
    func startPreview() throws -> UUID {
      coordinator.microphone()
      let id = try XCTUnwrap(recording.started.last)
      recording.onEvent?(.partial(id, "新增的即時轉錄"))
      return id
    }

    await waitUntil { abs(bottomGap()) < 1 && clip.bounds.height > 180 }
    let fullHeight = clip.bounds.height
    XCTAssertLessThan(abs(bottomGap()), 1)
    let first = try startPreview()
    await waitUntil { clip.bounds.height < fullHeight - 40 && abs(bottomGap()) < 1 }
    XCTAssertLessThan(clip.bounds.height, fullHeight - 40)
    XCTAssertLessThan(abs(bottomGap()), 1, "The resized draft viewport must show the complete last line")
    XCTAssertEqual(editor.textView.selectedRange(), end)
    coordinator.submit()
    recording.onEvent?(.final(first, "完成"))
    await waitUntil { clip.bounds.height > fullHeight - 1 }

    let selection = (editor.textView.string as NSString).range(of: "草稿第 38 行")
    XCTAssertNotEqual(selection.location, NSNotFound)
    editor.textView.setSelectedRange(selection)
    let layout = try XCTUnwrap(editor.textView.layoutManager)
    let container = try XCTUnwrap(editor.textView.textContainer)
    let glyphs = layout.glyphRange(forCharacterRange: selection, actualCharacterRange: nil)
    let line = layout.boundingRect(forGlyphRange: glyphs, in: container)
      .offsetBy(dx: 0, dy: editor.textView.textContainerOrigin.y)
    clip.scroll(to: NSPoint(x: 0, y: line.midY - fullHeight / 2))
    editor.scrollView.reflectScrolledClipView(clip)
    await settle()
    let priorY = clip.bounds.minY
    XCTAssertGreaterThan(priorY, 0)
    coordinator.microphone()
    let id = try XCTUnwrap(recording.started.last)
    XCTAssertEqual(clip.bounds.minY, priorY, accuracy: 1, "Starting recording must not scroll the draft")
    recording.onEvent?(.partial(id, "新增的即時轉錄"))
    await waitUntil { clip.bounds.height <= fullHeight - CapturePanelLayout.voicePreviewHeight(hasPreview: true) + 1 }
    XCTAssertLessThan(clip.bounds.height, fullHeight - 40)
    // AppKit can adjust the clip origin by the text inset during the layout transition.
    XCTAssertEqual(clip.bounds.minY, priorY, accuracy: 2)
    let settledY = clip.bounds.minY
    recording.onEvent?(.partial(id, String(repeating: "更多文字 ", count: 80)))
    await settle()
    XCTAssertEqual(clip.bounds.minY, settledY, accuracy: 1)
    XCTAssertEqual(editor.textView.selectedRange(), selection)
  }

  func testCriticalWrapWithReduceMotionResizesWithoutAnIntermediateHeight() async throws {
    try await verifyCriticalWrap(reducedMotion: true)
  }

  private func verifyCriticalWrap(reducedMotion: Bool) async throws {
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService())
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.panelController.reduceMotionEnabled = { reducedMotion }
    coordinator.show()
    let panel = try XCTUnwrap(coordinator.panelController.panel)
    let content = try XCTUnwrap(panel.contentView)
    let screen = try XCTUnwrap(panel.screen ?? NSScreen.main)
    let cap = CapturePanelLayout.frame(in: screen.visibleFrame, contentHeight: .greatestFiniteMagnitude)
    let editor = coordinator.editor
    let clip = editor.scrollView.contentView
    let text = editor.textView
    let word = " word"
    var seed = "QA"
    let fixture = CaptureEditorController()
    var crossesLimit = false
    for _ in 0..<800 {
      fixture.replaceDocument(MarkdownCodec.decode(seed + word))
      fixture.measure(width: cap.width - 120, maximumViewportHeight: cap.height - 24)
      if fixture.scrollView.hasVerticalScroller {
        crossesLimit = true
        break
      }
      seed += word
    }
    XCTAssertTrue(crossesLimit, "Fixture did not find a one-word wrap across the height cap")
    guard crossesLimit else { return }

    var trace = ["Reduce Motion: \(reducedMotion)", "Cap: \(cap.height) pt", "Seed length: \(seed.utf16.count) UTF-16 units"]
    defer {
      let attachment = XCTAttachment(string: trace.joined(separator: "\n"))
      attachment.name = "critical-wrap-geometry"
      attachment.lifetime = .keepAlways
      add(attachment)
    }

    func capture(_ name: String) {
      guard let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) else {
        XCTFail("Could not create screenshot: \(name)")
        return
      }
      content.cacheDisplay(in: content.bounds, to: bitmap)
      // Cache captures the transparent content view, not the WindowServer backdrop.
      // Put it on the system window background so the text is readable in attachments.
      let image = NSImage(size: content.bounds.size)
      let rect = NSRect(origin: .zero, size: image.size)
      let captured = NSImage(size: image.size)
      captured.addRepresentation(bitmap)
      image.lockFocus()
      content.effectiveAppearance.performAsCurrentDrawingAppearance {
        NSColor.windowBackgroundColor.setFill()
        NSBezierPath(rect: rect).fill()
        captured.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
      }
      image.unlockFocus()
      guard let tiff = image.tiffRepresentation,
        let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
      else {
        XCTFail("Could not encode screenshot: \(name)")
        return
      }
      let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
      attachment.name = name
      attachment.lifetime = .keepAlways
      add(attachment)
    }

    func lineBounds() -> NSRect? {
      guard let layout = text.layoutManager, let container = text.textContainer else { return nil }
      layout.ensureLayout(for: container)
      guard layout.numberOfGlyphs > 0 else { return nil }
      return layout.lineFragmentRect(forGlyphAt: layout.numberOfGlyphs - 1, effectiveRange: nil)
        .offsetBy(dx: text.textContainerOrigin.x, dy: text.textContainerOrigin.y)
    }

    text.insertText(seed, replacementRange: NSRange(location: 0, length: 0))
    coordinator.panelController.resize()
    await waitUntil { abs(panel.frame.height - coordinator.panelSize.height) <= 0.5 }
    content.layoutSubtreeIfNeeded()
    let before = panel.frame.height
    let beforeVisible = text.visibleRect
    XCTAssertFalse(editor.scrollView.hasVerticalScroller, "Scroller appeared before crossing the cap")
    XCTAssertLessThan(before + 0.5, cap.height, "Fixture must leave room for the final expansion")
    capture("01-before-wrap")

    let start = ProcessInfo.processInfo.systemUptime
    text.insertText(word, replacementRange: NSRange(location: seed.utf16.count, length: 0))
    coordinator.panelController.resize()
    var intermediate = false
    for _ in 0..<100 {
      let height = panel.frame.height
      let visible = text.visibleRect
      let line = try XCTUnwrap(lineBounds())
      let elapsed = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
      trace.append("\(elapsed) ms: height=\(height) visible=\(visible) line=\(line) scroll=\(clip.bounds.origin.y)")
      // The old viewport can be sampled before the first animation update.
      if visible.height > beforeVisible.height + 0.5 || height >= cap.height - 0.5 {
        XCTAssertGreaterThanOrEqual(line.minY + 1, visible.minY, "New line clipped at top at \(elapsed) ms")
        XCTAssertLessThanOrEqual(line.maxY, visible.maxY + 1, "New line clipped at bottom at \(elapsed) ms")
      }
      if height > before + 0.5 && height < cap.height - 0.5 && !intermediate,
        visible.height > beforeVisible.height + 0.5
      {
        intermediate = true
        capture("02-intermediate-frame")
      }
      if height >= cap.height - 0.5 && visible.height >= cap.height - 25 { break }
      try await Task.sleep(for: .milliseconds(4))
    }
    XCTAssertEqual(intermediate, !reducedMotion,
                   reducedMotion ? "Reduce Motion still animated" : "Final height jumped with no intermediate viewport")
    XCTAssertEqual(panel.frame.height, cap.height, accuracy: 0.5)
    XCTAssertTrue(editor.scrollView.hasVerticalScroller, "Overflow did not enable scrolling")
    XCTAssertGreaterThan(clip.bounds.origin.y, 0, "Overflow did not reveal the current input line")
    capture("03-overflow-settled")

    text.insertText("", replacementRange: NSRange(location: seed.utf16.count, length: word.utf16.count))
    coordinator.panelController.resize()
    await waitUntil { abs(panel.frame.height - before) <= 0.5 && abs(clip.bounds.origin.y) <= 0.5 }
    XCTAssertEqual(panel.frame.height, before, accuracy: 0.5)
    XCTAssertFalse(editor.scrollView.hasVerticalScroller, "Scroller remained after shrinking")
    XCTAssertEqual(clip.bounds.origin.y, 0, accuracy: 0.5, "Shrinking did not restore the top")
    XCTAssertEqual(text.string, seed, "Shrinking changed the retained draft")
    capture("04-shrunk")
  }

  func testVisibleEditorMouseHitsAcceptKeyboardFocus() async throws {
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService())
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.show()
    let panel = try XCTUnwrap(coordinator.panelController.panel)
    let content = try XCTUnwrap(panel.contentView)
    content.layoutSubtreeIfNeeded()
    let editor = coordinator.editor.textView
    let visible = editor.visibleRect
    for point in [CGPoint(x: visible.midX, y: visible.midY), CGPoint(x: visible.minX + 2, y: visible.minY + 2)] {
      let windowPoint = editor.convert(point, to: content.superview)
      let hit = try XCTUnwrap(content.hitTest(windowPoint))
      XCTAssertTrue(hit === editor)
      XCTAssertTrue(hit.needsPanelToBecomeKey)
      XCTAssertTrue(hit.acceptsFirstResponder)
      XCTAssertTrue(editor.isEditable)
    }
  }
  func testHidingCancelsDeferredFocusAttempt() async throws {
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService())
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.editor.textView.isEditable = false
    coordinator.editor.textView.isSelectable = false
    coordinator.show()
    let panel = try XCTUnwrap(coordinator.panelController.panel)
    coordinator.panelController.hide()
    await settle()
    XCTAssertFalse(panel.isVisible)
    XCTAssertFalse(panel.isKeyWindow)
  }
  func testFormattingKeyEquivalentsApplyOnlyInFocusedCaptureEditor() async throws {
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService())
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.setDocument(MarkdownCodec.decode("快捷格式"))
    coordinator.show()
    let editor = coordinator.editor.textView
    let panel = try XCTUnwrap(editor.window)
    editor.setSelectedRange(NSRange(location: 0, length: 4))
    func event(_ key: String, modifiers: NSEvent.ModifierFlags = .command) throws -> NSEvent {
      try XCTUnwrap(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
        windowNumber: panel.windowNumber, context: nil, characters: key,
        charactersIgnoringModifiers: key, isARepeat: false, keyCode: key == "b" ? 11 : 34))
    }
    XCTAssertTrue(panel.performKeyEquivalent(with: try event("b")))
    XCTAssertTrue(panel.performKeyEquivalent(with: try event("i")))
    XCTAssertEqual(coordinator.document.blocks[0].runs[0].marks, [.bold, .italic])
    XCTAssertFalse(editor.performKeyEquivalent(with: try event("b", modifiers: [.command, .option])))
    let otherInput = NSTextField(frame: .zero)
    editor.addSubview(otherInput)
    XCTAssertTrue(panel.makeFirstResponder(otherInput))
    _ = editor.performKeyEquivalent(with: try event("b"))
    XCTAssertEqual(coordinator.document.blocks[0].runs[0].marks, [.bold, .italic])
    coordinator.panelController.hide()
    _ = editor.performKeyEquivalent(with: try event("i"))
    XCTAssertEqual(coordinator.document.blocks[0].runs[0].marks, [.bold, .italic])
  }

  func testFormattingTabVisitsEveryControlAndReturnsToEditor() async throws {
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService())
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.setDocument(MarkdownCodec.decode("键盘格式"))
    _ = await coordinator.flush()
    coordinator.show()
    let editor = coordinator.editor.textView
    let selection = NSRange(location: 0, length: editor.string.utf16.count)
    editor.setSelectedRange(selection)
    let formatting = coordinator.panelController.formatting
    formatting.focus()
    let controls = formatting.controls
    XCTAssertEqual(controls.count, 6)
    let window = try XCTUnwrap(controls.first?.window)
    func tab(_ control: NSControl, backwards: Bool = false) throws {
      let event = try XCTUnwrap(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: backwards ? .shift : [],
        timestamp: 0, windowNumber: window.windowNumber, context: nil,
        characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
      control.keyDown(with: event)
    }
    for index in 0..<5 {
      XCTAssertTrue(window.firstResponder === controls[index])
      try tab(controls[index])
    }
    XCTAssertTrue(window.firstResponder === controls[5])
    try tab(controls[5])
    XCTAssertTrue(editor.window?.firstResponder === editor)
    formatting.focus()
    try tab(controls[0])
    try tab(controls[1], backwards: true)
    XCTAssertTrue(window.firstResponder === controls[0])
    try tab(controls[0], backwards: true)
    XCTAssertTrue(editor.window?.firstResponder === editor)
    XCTAssertEqual(editor.selectedRange(), selection)
    XCTAssertEqual(coordinator.document.text, "键盘格式")
  }
  func testTextWorksWithoutVoiceOrDeliveryAndClearSurvivesRestart() async throws {
    let directory = try root()
    let coordinator = CaptureCoordinator(
      root: directory, shortcutService: TestShortcutService(), usesWindows: false)
    await coordinator.start()
    coordinator.setDocument(MarkdownCodec.decode("**文字**"))
    coordinator.submit()
    XCTAssertEqual(coordinator.document.text, "文字")
    XCTAssertNotNil(coordinator.feedback)
    coordinator.microphone()
    XCTAssertEqual(coordinator.phase, .editing)
    XCTAssertEqual(coordinator.document.text, "文字")
    coordinator.editor.textView.setSelectedRange(
      NSRange(location: 0, length: coordinator.editor.textView.string.utf16.count))
    coordinator.editor.textView.insertText(
      "", replacementRange: coordinator.editor.textView.selectedRange())
    let saved = await coordinator.flush()
    XCTAssertTrue(saved)
    let restored = try await CaptureDraftStore(root: directory).load()
    XCTAssertTrue(restored.snapshot.document.isEmpty)
    coordinator.editor.history.undo()
    XCTAssertEqual(coordinator.document.text, "文字")
    let undoneSaved = await coordinator.flush()
    XCTAssertTrue(undoneSaved)
    coordinator.shutdown()
  }

  func testVoiceNeedsConfigurationPreservesTextAndConsumesGesture() async throws {
    let recording = TestRecording()
    let setupMessage = L10n.format("voice.plan.capture_missing_key", "OpenRouter")
    recording.availability = .needsConfiguration(setupMessage)
    let coordinator = CaptureCoordinator(
      root: try root(), shortcutService: TestShortcutService(), recording: recording,
      usesWindows: false)
    await coordinator.start()
    coordinator.setDocument(MarkdownCodec.decode("已有文字"))
    let time = ProcessInfo.processInfo.systemUptime
    coordinator.handleKey(down: true, at: time)
    coordinator.handleKey(down: false, at: time + 0.01)
    coordinator.handleKey(down: true, at: time + 0.05)
    coordinator.handleKey(down: false, at: time + 0.07)
    XCTAssertTrue(coordinator.isVisible)
    XCTAssertEqual(coordinator.phase, .editing)
    XCTAssertTrue(recording.started.isEmpty)
    XCTAssertEqual(coordinator.feedback, setupMessage)
    XCTAssertEqual(coordinator.document.text, "已有文字")
    _ = await coordinator.flush()
    coordinator.shutdown()
  }
  func testVoiceInputFailuresPreserveDraftAndAllowRetry() async throws {
    let recording = TestRecording()
    let coordinator = CaptureCoordinator(
      root: try root(), shortcutService: TestShortcutService(), recording: recording,
      usesWindows: false)
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.setDocument(MarkdownCodec.decode("已有草稿"))

    for key in ["voice.permission", "voice.device"] {
      coordinator.microphone()
      let id = try XCTUnwrap(recording.started.last)
      let message = L10n.text(key)
      recording.onEvent?(.failed(id, message))
      XCTAssertEqual(coordinator.phase, .editing)
      XCTAssertTrue(coordinator.feedback?.contains(message) == true)
      XCTAssertEqual(coordinator.document.text, "已有草稿")
    }

    coordinator.editor.textView.setSelectedRange(NSRange(location: 4, length: 0))
    coordinator.microphone()
    XCTAssertEqual(Set(recording.started).count, 3)
    let retry = try XCTUnwrap(recording.started.last)
    coordinator.submit()
    recording.onEvent?(.final(retry, "补录成功"))
    XCTAssertEqual(coordinator.document.text, "已有草稿补录成功")
    _ = await coordinator.flush()
  }

  func testClosingRecordingDiscardsOnlySessionAndRejectsLateFinal() async throws {
    let recording = TestRecording()
    let coordinator = CaptureCoordinator(
      root: try root(), shortcutService: TestShortcutService(), recording: recording,
      usesWindows: false)
    await coordinator.start()
    coordinator.setDocument(MarkdownCodec.decode("保留文字"))
    coordinator.microphone()
    let id = recording.started[0]
    coordinator.close()
    recording.onEvent?(.final(id, "不应恢复"))
    XCTAssertEqual(recording.discarded, [id])
    XCTAssertEqual(coordinator.document.text, "保留文字")
    XCTAssertEqual(coordinator.phase, .editing)
    _ = await coordinator.flush()
    coordinator.shutdown()
  }
  func testStreamingPreviewDoesNotReplaceDraftAndFinalIsInsertedOnce() async throws {
    let recording = TestRecording()
    let coordinator = CaptureCoordinator(
      root: try root(), shortcutService: TestShortcutService(), recording: recording, usesWindows: false)
    await coordinator.start()
    coordinator.setDocument(MarkdownCodec.decode("**已有草稿**"))
    coordinator.editor.textView.setSelectedRange(NSRange(location: 4, length: 0))
    coordinator.microphone()
    let id = try XCTUnwrap(recording.started.first)
    recording.onEvent?(.started(id))
    XCTAssertTrue(coordinator.microphoneIsCapturing)
    XCTAssertNil(coordinator.feedback)
    recording.onEvent?(.partial(id, "今天"))
    recording.onEvent?(.partial(id, "明天开会"))
    XCTAssertEqual(coordinator.voicePreview, "明天开会")
    XCTAssertEqual(MarkdownCodec.encode(coordinator.document), "**已有草稿**")
    coordinator.submit()
    XCTAssertFalse(coordinator.microphoneIsCapturing)
    XCTAssertNil(coordinator.feedback)
    recording.onEvent?(.final(id, "明天开会"))
    recording.onEvent?(.final(id, "重复结果"))
    XCTAssertTrue(coordinator.voicePreview.isEmpty)
    XCTAssertEqual(coordinator.document.text, "已有草稿明天开会")
    await waitUntil { coordinator.archiveEntries.first?.status == .draft }
    XCTAssertEqual(coordinator.archiveEntries.first?.document.text, "已有草稿明天开会")
    XCTAssertEqual(coordinator.archiveEntries.first?.status, .draft)
    XCTAssertTrue(coordinator.document.blocks[0].runs[0].marks.contains(.bold))
    XCTAssertNil(coordinator.feedback)
    _ = await coordinator.flush()
    coordinator.shutdown()
  }

  func testFailureKeepsPartialAndClosingDuringFinalizationDiscardsLateResult() async throws {
    let recording = TestRecording()
    let coordinator = CaptureCoordinator(
      root: try root(), shortcutService: TestShortcutService(), recording: recording, usesWindows: false)
    await coordinator.start()
    coordinator.setDocument(MarkdownCodec.decode("已有草稿"))
    coordinator.editor.textView.setSelectedRange(NSRange(location: 4, length: 0))
    coordinator.microphone()
    let first = try XCTUnwrap(recording.started.first)
    recording.onEvent?(.partial(first, "保留片段"))
    recording.onEvent?(.failed(first, "网络中断"))
    XCTAssertEqual(coordinator.document.text, "已有草稿保留片段")
    await waitUntil { coordinator.archiveEntries.first?.status == .interrupted }
    XCTAssertEqual(coordinator.archiveEntries.first?.document.text, "已有草稿保留片段")
    XCTAssertEqual(coordinator.archiveEntries.first?.status, .interrupted)
    XCTAssertTrue(coordinator.voicePreview.isEmpty)
    coordinator.microphone()
    let second = try XCTUnwrap(recording.started.last)
    coordinator.submit()
    coordinator.close()
    recording.onEvent?(.partial(second, "迟到预览"))
    recording.onEvent?(.final(second, "迟到结果"))
    XCTAssertEqual(recording.discarded, [second])
    XCTAssertEqual(coordinator.document.text, "已有草稿保留片段")
    XCTAssertTrue(coordinator.voicePreview.isEmpty)
    _ = await coordinator.flush()
    coordinator.shutdown()
  }

  func testSecondRecordingInsertsAtCaretAndPreservesSurroundingDraft() async throws {
    let recording = TestRecording()
    let coordinator = CaptureCoordinator(
      root: try root(), shortcutService: TestShortcutService(), recording: recording, usesWindows: false)
    await coordinator.start()
    coordinator.microphone()
    let first = try XCTUnwrap(recording.started.last)
    coordinator.submit()
    recording.onEvent?(.final(first, "先寄報告"))
    let editor = coordinator.editor.textView
    editor.setSelectedRange(NSRange(location: 1, length: 0))
    coordinator.microphone()
    let second = try XCTUnwrap(recording.started.last)
    recording.onEvent?(.partial(second, "明天"))
    XCTAssertEqual(editor.selectedRange(), NSRange(location: 1, length: 0))
    coordinator.submit()
    recording.onEvent?(.final(second, "明天"))
    XCTAssertEqual(coordinator.document.text, "先明天寄報告")
    XCTAssertEqual(editor.selectedRange(), NSRange(location: 3, length: 0))
    _ = await coordinator.flush()
    coordinator.shutdown()
  }

  func testReturnStopsThenWaitsForFinalBeforeSending() async throws {
    let recording = TestRecording()
    let delivery = TestDelivery()
    let coordinator = CaptureCoordinator(
      root: try root(), shortcutService: TestShortcutService(), delivery: delivery,
      recording: recording, usesWindows: false)
    await coordinator.start()
    coordinator.microphone()
    let id = recording.started[0]
    coordinator.submit()
    coordinator.submit()
    XCTAssertEqual(recording.stopped, [id])
    XCTAssertTrue(delivery.requests.isEmpty)
    recording.onEvent?(.final(id, "最终文字"))
    XCTAssertEqual(coordinator.document.text, "最终文字")
    XCTAssertTrue(delivery.requests.isEmpty)
    coordinator.submit()
    coordinator.submit()
    await waitUntil { delivery.requests.count == 1 }
    XCTAssertEqual(delivery.requests.count, 1)
    delivery.finish()
    await waitUntil { coordinator.phase == .editing }
    let saved = await coordinator.flush()
    XCTAssertTrue(saved)
    XCTAssertTrue(coordinator.document.isEmpty)
    XCTAssertEqual(coordinator.feedback, L10n.text("obsidian.sent"))
    coordinator.show()
    XCTAssertNil(coordinator.feedback, "A new empty capture must not show the previous send result")
    coordinator.shutdown()
  }

  func testE3ProvisionalPersistsAndQueuedSendUsesCorrection() async throws {
    let recording = TestRecording()
    let delivery = TestDelivery()
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService(),
      delivery: delivery, recording: recording, usesWindows: false)
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.microphone()
    let id = try XCTUnwrap(recording.started.first)
    coordinator.submit()
    recording.onEvent?(.provisional(id, "send the report"))
    XCTAssertEqual(coordinator.document.text, "send the report")
    XCTAssertEqual(coordinator.voiceWorkflowPhase, .refining)
    XCTAssertFalse(coordinator.editor.textView.isEditable)
    XCTAssertFalse(coordinator.canSend)
    let saved = await coordinator.flush()
    XCTAssertTrue(saved, "The provisional transcript must be recoverable before correction")
    coordinator.submit()
    XCTAssertTrue(delivery.requests.isEmpty)
    recording.onEvent?(.corrected(id, "send the reports"))
    XCTAssertEqual(coordinator.voiceWorkflowPhase, .ready)
    XCTAssertTrue(coordinator.editor.textView.isEditable)
    await waitUntil { delivery.requests.count == 1 }
    XCTAssertEqual(delivery.requests.first?.markdown, "send the reports")
    delivery.finish()
    await waitUntil { coordinator.document.isEmpty }
  }

  func testE3FailureSendsSavedPrimaryAndLateCorrectionIsIgnored() async throws {
    let recording = TestRecording()
    let delivery = TestDelivery()
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService(),
      delivery: delivery, recording: recording, usesWindows: false)
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.microphone()
    let id = try XCTUnwrap(recording.started.first)
    coordinator.submit()
    recording.onEvent?(.provisional(id, "first transcript"))
    coordinator.submit()
    recording.onEvent?(.correctionFailed(id))
    recording.onEvent?(.corrected(id, "late model result"))
    await waitUntil { delivery.requests.count == 1 }
    XCTAssertEqual(delivery.requests.first?.markdown, "first transcript")
    delivery.finish()
    await waitUntil { coordinator.document.isEmpty }
  }

  func testE3UnavailableCorrectionRouteNamesTheConnectionAndPreservesTheOriginal() async throws {
    let recording = TestRecording()
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService(),
      recording: recording, usesWindows: false)
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.microphone()
    let id = try XCTUnwrap(recording.started.first)
    coordinator.submit()
    recording.onEvent?(.provisional(id, "First transcript"))
    let message = L10n.format("voice.correction_route_unavailable", "Claude Sonnet 5.5", "OpenRouter")
    recording.onEvent?(.correctionFailed(id, message: message))

    XCTAssertEqual(coordinator.feedback, message)
    XCTAssertEqual(coordinator.document.text, "First transcript")
    XCTAssertTrue(coordinator.editor.textView.isEditable)
  }

  func testE3PrimaryFailureUsesAlternativeSingleModelTranscript() async throws {
    let recording = TestRecording()
    let delivery = TestDelivery()
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService(),
      delivery: delivery, recording: recording, usesWindows: false)
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.microphone()
    let id = try XCTUnwrap(recording.started.first)
    coordinator.submit()
    recording.onEvent?(.singleModelFallback(id, "ElevenLabs transcript"))
    XCTAssertEqual(coordinator.document.text, "ElevenLabs transcript")
    XCTAssertEqual(coordinator.feedback, L10n.text("voice.alternative_fallback"))
    coordinator.submit()
    await waitUntil { delivery.requests.count == 1 }
    XCTAssertEqual(delivery.requests.first?.markdown, "ElevenLabs transcript")
    delivery.finish()
  }

  func testE3DeadlineFallsBackWithoutWaitingForModel() async throws {
    let recording = TestRecording()
    let delivery = TestDelivery()
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService(),
      delivery: delivery, recording: recording, usesWindows: false,
      correctionTimeout: .milliseconds(20))
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.microphone()
    let id = try XCTUnwrap(recording.started.first)
    coordinator.submit()
    recording.onEvent?(.provisional(id, "saved Qwen draft"))
    coordinator.submit()
    await waitUntil { delivery.requests.count == 1 }
    XCTAssertEqual(delivery.requests.first?.markdown, "saved Qwen draft")
    recording.onEvent?(.corrected(id, "late correction"))
    XCTAssertEqual(delivery.requests.count, 1)
    delivery.finish()
  }

  func testE3ProvisionalSurvivesRestartWithoutAutoSend() async throws {
    let directory = try root()
    let recording = TestRecording()
    let delivery = TestDelivery()
    let first = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      delivery: delivery, recording: recording, usesWindows: false)
    await first.start()
    first.microphone()
    let id = try XCTUnwrap(recording.started.first)
    first.submit()
    recording.onEvent?(.provisional(id, "recover this draft"))
    let saved = await first.flush()
    XCTAssertTrue(saved)
    first.shutdown()

    let restored = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      delivery: delivery, usesWindows: false)
    await restored.start()
    defer { restored.shutdown() }
    XCTAssertEqual(restored.document.text, "recover this draft")
    XCTAssertTrue(delivery.requests.isEmpty)
  }

  func testE3CloseDuringASRStillStoresAndFinalizesDraft() async throws {
    let recording = TestRecording()
    recording.continuesAfterClose = true
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService(),
      recording: recording, usesWindows: false)
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.microphone()
    let id = try XCTUnwrap(recording.started.first)
    coordinator.submit()
    coordinator.close()
    XCTAssertTrue(recording.discarded.isEmpty)
    recording.onEvent?(.provisional(id, "initial"))
    recording.onEvent?(.corrected(id, "final"))
    let saved = await coordinator.flush()
    XCTAssertTrue(saved)
    coordinator.show()
    XCTAssertEqual(coordinator.document.text, "final")
  }

  func testE3NeverOverwritesUserEditedProvisionalTranscript() async throws {
    let recording = TestRecording()
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService(),
      recording: recording, usesWindows: false)
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.microphone()
    let id = try XCTUnwrap(recording.started.first)
    coordinator.submit()
    recording.onEvent?(.provisional(id, "first transcript"))
    coordinator.editOriginalNow()
    XCTAssertEqual(coordinator.voiceWorkflowPhase, .editing)
    XCTAssertTrue(coordinator.editor.textView.isEditable)
    recording.onEvent?(.corrected(id, "model replacement"))
    XCTAssertEqual(coordinator.document.text, "first transcript", "Entering Editing alone must block late correction")
    coordinator.editor.textView.insertText(" corrected by user", replacementRange: NSRange(location: 16, length: 0))
    XCTAssertEqual(coordinator.document.text, "first transcript corrected by user")
  }

  func testE3SendOriginalNowCancelsLateCorrectionAndDeliversPrimary() async throws {
    let recording = TestRecording()
    let delivery = TestDelivery()
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService(),
      delivery: delivery, recording: recording, usesWindows: false)
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.microphone()
    let id = try XCTUnwrap(recording.started.first)
    coordinator.submit()
    recording.onEvent?(.provisional(id, "primary draft"))
    XCTAssertTrue(coordinator.canSendOriginal)
    coordinator.sendOriginalNow()
    recording.onEvent?(.corrected(id, "late fused draft"))
    await waitUntil { delivery.requests.count == 1 }
    XCTAssertEqual(delivery.requests.first?.markdown, "primary draft")
    delivery.finish()
  }

  func testE3SelectingFrozenTextDoesNotCancelRefining() async throws {
    let recording = TestRecording()
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService(),
      recording: recording, usesWindows: false)
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.microphone()
    let id = try XCTUnwrap(recording.started.first)
    coordinator.submit()
    recording.onEvent?(.provisional(id, "first transcript"))
    coordinator.editor.textView.setSelectedRange(NSRange(location: 0, length: 5))
    coordinator.editor.onChange?(coordinator.document)
    XCTAssertTrue(coordinator.isRefining)
    XCTAssertFalse(coordinator.editor.textView.isEditable)
    recording.onEvent?(.corrected(id, "corrected transcript"))
    XCTAssertEqual(coordinator.document.text, "corrected transcript")
  }

  func testE3CorrectionArrivingDuringInputMethodCompositionAppliesAfterCommit() async throws {
    let recording = TestRecording()
    let coordinator = CaptureCoordinator(
      root: try root(), shortcutService: TestShortcutService(), recording: recording, usesWindows: false)
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.microphone()
    let id = try XCTUnwrap(recording.started.last)
    coordinator.submit()

    let view = coordinator.editor.textView
    view.setMarkedText("你", selectedRange: NSRange(location: 1, length: 0),
      replacementRange: NSRange(location: 0, length: 0))
    XCTAssertTrue(view.hasMarkedText())
    recording.onEvent?(.provisional(id, "看看草稿"))
    recording.onEvent?(.corrected(id, "看看定稿"))
    XCTAssertTrue(view.hasMarkedText())
    XCTAssertEqual(coordinator.document.text, "")

    view.unmarkText()
    let parts = coordinator.document.text.components(separatedBy: "看看定稿")
    XCTAssertEqual(parts.count, 2)
    XCTAssertEqual(parts.joined(), "你")
    XCTAssertFalse(coordinator.isRefining)
    XCTAssertTrue(view.isEditable)
  }

  func testE3FailedCorrectionFallsBackAfterInputMethodCompositionIsCleared() async throws {
    let recording = TestRecording()
    let coordinator = CaptureCoordinator(
      root: try root(), shortcutService: TestShortcutService(), recording: recording, usesWindows: false)
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.microphone()
    let id = try XCTUnwrap(recording.started.last)
    coordinator.submit()

    let view = coordinator.editor.textView
    view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0),
      replacementRange: NSRange(location: 0, length: 0))
    XCTAssertTrue(view.hasMarkedText())
    recording.onEvent?(.provisional(id, "保留初稿"))
    recording.onEvent?(.correctionFailed(id))
    view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0),
      replacementRange: NSRange(location: NSNotFound, length: 0))
    view.unmarkText()

    XCTAssertEqual(coordinator.document.text, "保留初稿")
    XCTAssertEqual(coordinator.feedback, L10n.text("voice.correction_fallback"))
    XCTAssertFalse(coordinator.isRefining)
    XCTAssertTrue(view.isEditable)
  }

  func testE3CorrectedDraftWritesOnceAfterAnEmptyFollowUpRecording() async throws {
    let directory = try root()
    let vault = directory.appendingPathComponent("QA Vault", isDirectory: true)
    try FileManager.default.createDirectory(
      at: vault.appendingPathComponent(".obsidian", isDirectory: true), withIntermediateDirectories: true)
    let recording = TestRecording()
    let coordinator = CaptureCoordinator(
      root: directory, shortcutService: TestShortcutService(),
      delivery: ObsidianDeliveryAdapter(root: directory, destination: vault),
      recording: recording, usesWindows: false)
    await coordinator.start()
    defer { coordinator.shutdown() }

    coordinator.microphone()
    let correctedID = try XCTUnwrap(recording.started.last)
    coordinator.submit()
    recording.onEvent?(.provisional(correctedID, "Deliver the rough draft."))
    XCTAssertTrue(coordinator.isRefining)
    recording.onEvent?(.corrected(correctedID, "Deliver the final draft."))
    coordinator.microphone()
    let emptyID = try XCTUnwrap(recording.started.last)
    XCTAssertNotEqual(correctedID, emptyID)
    coordinator.submit()
    recording.onEvent?(.final(emptyID, ""))
    XCTAssertEqual(coordinator.feedback, L10n.text("voice.empty"))
    XCTAssertEqual(coordinator.document.text, "Deliver the final draft.")

    coordinator.submit()
    await waitUntil { coordinator.phase == .editing && coordinator.feedback == L10n.text("obsidian.sent") }
    let notes = try FileManager.default.contentsOfDirectory(at: vault, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "md" }
    XCTAssertEqual(notes.count, 1)
    let markdown = try String(contentsOf: XCTUnwrap(notes.first), encoding: .utf8)
    XCTAssertEqual(MarkdownCodec.decode(markdown).text, "Deliver the final draft.")
    let archived = try XCTUnwrap(coordinator.archiveEntries.first)
    XCTAssertEqual(coordinator.archiveEntries.count, 1)
    XCTAssertEqual(archived.status, .sent)
    XCTAssertEqual(archived.document.text, "Deliver the final draft.")
    let persisted = try await coordinator.archiveEntry(id: archived.id)
    XCTAssertEqual(persisted?.document.text, "Deliver the final draft.")
  }

  func testEditedVoiceDraftWritesExactlyOneNoteToObsidianVault() async throws {
    let directory = try root()
    let vault = directory.appendingPathComponent("QA Vault", isDirectory: true)
    try FileManager.default.createDirectory(
      at: vault.appendingPathComponent(".obsidian", isDirectory: true),
      withIntermediateDirectories: true)
    func notes() throws -> [URL] {
      try FileManager.default.contentsOfDirectory(at: vault, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "md" }
    }

    let recording = TestRecording()
    let coordinator = CaptureCoordinator(
      root: directory, shortcutService: TestShortcutService(),
      delivery: ObsidianDeliveryAdapter(root: directory, destination: vault),
      recording: recording, usesWindows: false)
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.setDocument(MarkdownCodec.decode("先寄報告"))
    let editor = coordinator.editor.textView
    editor.setSelectedRange(NSRange(location: 1, length: 0))
    coordinator.microphone()
    let id = try XCTUnwrap(recording.started.last)
    recording.onEvent?(.partial(id, "明"))
    coordinator.submit()
    coordinator.submit()
    XCTAssertEqual(recording.stopped, [id])
    XCTAssertTrue(try notes().isEmpty)
    recording.onEvent?(.final(id, "明天"))
    recording.onEvent?(.final(id, "明天"))
    XCTAssertEqual(coordinator.document.text, "先明天寄報告")
    XCTAssertTrue(try notes().isEmpty)

    let spoken = (editor.string as NSString).range(of: "明天")
    XCTAssertNotEqual(spoken.location, NSNotFound)
    editor.insertText("週五", replacementRange: spoken)
    coordinator.submit()
    await waitUntil { coordinator.phase == .editing && coordinator.feedback == L10n.text("obsidian.sent") }
    let delivered = try notes()
    XCTAssertEqual(delivered.count, 1)
    XCTAssertEqual(try String(contentsOf: XCTUnwrap(delivered.first), encoding: .utf8), "先週五寄報告")
    XCTAssertTrue(coordinator.document.isEmpty)

    let entry = try XCTUnwrap(coordinator.archiveEntries.first)
    XCTAssertEqual(entry.status, .sent)
    XCTAssertEqual(entry.markdown, "先週五寄報告")
    try await coordinator.resendCapture(entry, to: .obsidian)
    let afterResend = try notes()
    XCTAssertEqual(afterResend.count, 2)
    for note in afterResend {
      XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), "先週五寄報告")
    }
    let persisted = try await coordinator.archiveEntry(id: entry.id)
    XCTAssertEqual(persisted, entry)
  }

  func testVoicePostsLocalizedAccessibilityStatusAndFailure() async throws {
    let recording = TestRecording()
    let coordinator = CaptureCoordinator(
      root: try root(), shortcutService: TestShortcutService(), recording: recording)
    await coordinator.start()
    defer { coordinator.shutdown() }
    let controller = coordinator.panelController
    controller.accessibilityEnabled = { true }
    controller.notifyAccessibilityFocus = { _ in }
    var spoken: [String] = []
    var priorities: [NSAccessibilityPriorityLevel] = []
    controller.postAccessibilityAnnouncement = { [weak controller] panel, message, priority in
      XCTAssertTrue(panel === controller?.panel)
      spoken.append(message)
      priorities.append(priority)
    }
    coordinator.show()
    await waitUntil { controller.panel?.isKeyWindow == true }

    coordinator.microphone()
    let id = try XCTUnwrap(recording.started.last)
    recording.onEvent?(.started(id))
    coordinator.submit()
    recording.onEvent?(.final(id, "可以編輯"))
    XCTAssertEqual(spoken, [L10n.text("voice.recording"), L10n.text("voice.complete")])

    coordinator.microphone()
    let next = try XCTUnwrap(recording.started.last)
    recording.onEvent?(.started(next))
    coordinator.submit()
    XCTAssertEqual(spoken.count, 3)
    await waitUntil(attempts: 250) { spoken.count == 4 }
    if spoken.count != 4 {
      let details = "phase=\(coordinator.phase) visible=\(coordinator.isVisible) active=\(NSApp.isActive) key=\(controller.panel?.isKeyWindow == true) windows=\(NSApp.windows.map { "\($0.title):key=\($0.isKeyWindow),visible=\($0.isVisible)" })"
      let attachment = XCTAttachment(string: details)
      attachment.name = "voice-announcement-focus-state"
      attachment.lifetime = .keepAlways
      add(attachment)
      print(details)
    }
    XCTAssertEqual(spoken.last, L10n.text("voice.finishing"))
    recording.onEvent?(.final(next, "等了一下"))

    coordinator.microphone()
    let failed = try XCTUnwrap(recording.started.last)
    let failure = L10n.text("voice.provider_error")
    recording.onEvent?(.failed(failed, failure))
    await waitUntil { spoken.count == 6 }
    XCTAssertEqual(spoken, [
      L10n.text("voice.recording"), L10n.text("voice.complete"),
      L10n.text("voice.recording"), L10n.text("voice.finishing"),
      L10n.text("voice.complete"), failure,
    ])
    XCTAssertEqual(priorities, [.medium, .low, .medium, .medium, .low, .high])
  }

  func testSuccessfulOldSendCannotClearNewEditsAndASRIsNotRequired() async throws {
    let delivery = TestDelivery()
    let coordinator = CaptureCoordinator(
      root: try root(), shortcutService: TestShortcutService(), delivery: delivery,
      usesWindows: false)
    await coordinator.start()
    coordinator.setDocument(MarkdownCodec.decode("原内容"))
    XCTAssertTrue(coordinator.canSend)
    coordinator.submit()
    await waitUntil { delivery.requests.count == 1 }
    coordinator.setDocument(MarkdownCodec.decode("新内容"))
    delivery.finish()
    await waitUntil { coordinator.phase == .editing }
    XCTAssertEqual(coordinator.document.text, "新内容")
    XCTAssertEqual(coordinator.phase, .editing)
    _ = await coordinator.flush()
    XCTAssertEqual(coordinator.archiveEntries.map(\.document.text), ["新内容", "原内容"])
    XCTAssertEqual(coordinator.archiveEntries.map(\.status), [.draft, .sent])
    coordinator.shutdown()
  }
  func testCleanupRetryUsesStateRatherThanTranslatedFeedback() async throws {
    let directory = try root()
    let blocker = directory.appendingPathComponent("fail-cleanup")
    let store = CaptureDraftStore(root: directory, fault: { stage in
      if stage == .cleanup, FileManager.default.fileExists(atPath: blocker.path) {
        throw CocoaError(.fileWriteUnknown)
      }
    })
    let coordinator = CaptureCoordinator(
      root: directory, shortcutService: TestShortcutService(), usesWindows: false, draftStore: store)
    await coordinator.start()
    defer { coordinator.shutdown() }
    try Data().write(to: blocker)
    coordinator.setDocument(MarkdownCodec.decode("**保留格式**\n\n- [x] English 原文"))
    let saved = await coordinator.flush()
    XCTAssertTrue(saved)
    XCTAssertTrue(coordinator.cleanupPending)
    XCTAssertEqual(coordinator.feedback, L10n.text("draft.cleanup_pending"))
    // A different message must neither block cleanup nor be erased by a successful retry.
    coordinator.feedback = "Unrelated feedback"
    try FileManager.default.removeItem(at: blocker)
    await coordinator.retry()
    XCTAssertFalse(coordinator.cleanupPending)
    XCTAssertEqual(coordinator.feedback, "Unrelated feedback")
    try Data().write(to: blocker)
    coordinator.setDocument(MarkdownCodec.decode("新的文字"))
    _ = await coordinator.flush()
    XCTAssertTrue(coordinator.cleanupPending)
    try FileManager.default.removeItem(at: blocker)
    await coordinator.retry()
    XCTAssertFalse(coordinator.cleanupPending)
    XCTAssertNil(coordinator.feedback)
    let restored = try await CaptureDraftStore(root: directory).load().snapshot.document
    XCTAssertEqual(restored, coordinator.document)
  }

  func testShortcutSaveFailureRestoresOriginalRegistrationAndDisk() async throws {
    let directory = try root()
    let service = TestShortcutService()
    try await ShortcutPreferencesStore(root: directory).save(.default)
    let failing = ShortcutPreferencesStore(
      root: directory, failSave: { throw CocoaError(.fileWriteUnknown) })
    let coordinator = CaptureCoordinator(
      root: directory, shortcutService: service, usesWindows: false, preferences: failing)
    await coordinator.start()
    coordinator.beginShortcutRecording()
    await coordinator.changeShortcut(
      CaptureShortcut(keyCode: 40, modifiers: CaptureShortcut.control))
    XCTAssertEqual(service.registered, .default)
    let saved = try await ShortcutPreferencesStore(root: directory).load()
    XCTAssertEqual(saved, .default)
    XCTAssertTrue(coordinator.shortcutStatus.contains(L10n.format("shortcut.restored", GlobalShortcutService.label(.default))))
    coordinator.shutdown()
  }
  func testShortcutChangeRestartAndCancel() async throws {
    let directory = try root()
    let service = TestShortcutService()
    let coordinator = CaptureCoordinator(
      root: directory, shortcutService: service, usesWindows: false)
    await coordinator.start()
    coordinator.beginShortcutRecording()
    coordinator.cancelShortcutRecording()
    XCTAssertEqual(service.registered, .default)
    coordinator.beginShortcutRecording()
    let candidate = CaptureShortcut(
      keyCode: 40, modifiers: CaptureShortcut.control | CaptureShortcut.option)
    await coordinator.changeShortcut(candidate)
    coordinator.shutdown()
    let second = TestShortcutService()
    let restarted = CaptureCoordinator(root: directory, shortcutService: second, usesWindows: false)
    await restarted.start()
    XCTAssertEqual(second.registered, candidate)
    restarted.shutdown()
  }
  func testGeometryStaysInsideNegativeAndNarrowDisplays() async {
    for area in [
      CGRect(x: -1920, y: 0, width: 1920, height: 1080),
      CGRect(x: 0, y: -1200, width: 800, height: 1200),
      CGRect(x: -60, y: -80, width: 180, height: 150),
    ] {
      let frame = CapturePanelLayout.frame(in: area, contentHeight: 10000)
      XCTAssertTrue(area.contains(frame))
      XCTAssertEqual(frame.midX, area.midX, accuracy: 0.1)
      XCTAssertLessThanOrEqual(frame.height, min(280, area.height / 3))
    }
    XCTAssertEqual(
      CapturePanelLayout.frame(in: CGRect(x: 0, y: 0, width: 1440, height: 900), contentHeight: 20)
        .size, CGSize(width: 400, height: 56))
  }

  func testCancelledShortcutRecordingCannotApplyToANewSession() async throws {
    let service = TestShortcutService()
    let coordinator = CaptureCoordinator(
      root: try root(), shortcutService: service, usesWindows: false)
    await coordinator.start()
    coordinator.beginShortcutRecording()
    let cancelled = coordinator.shortcutRecordingID
    coordinator.cancelShortcutRecording()
    coordinator.beginShortcutRecording()
    await coordinator.changeShortcut(
      CaptureShortcut(keyCode: 40, modifiers: CaptureShortcut.control), recordingID: cancelled)
    XCTAssertTrue(coordinator.isRecordingShortcut)
    XCTAssertEqual(coordinator.shortcut, .default)
    XCTAssertNil(service.registered)
    coordinator.cancelShortcutRecording()
    XCTAssertEqual(service.registered, .default)
    coordinator.shutdown()
  }

  func testShortcutConflictPreservesConfigurationWhenRestoreAlsoFails() async throws {
    let directory = try root()
    let service = TestShortcutService()
    let coordinator = CaptureCoordinator(
      root: directory, shortcutService: service, usesWindows: false)
    await coordinator.start()
    coordinator.beginShortcutRecording()
    service.rejected = [40]
    let candidate = CaptureShortcut(keyCode: 40, modifiers: CaptureShortcut.control)
    await coordinator.changeShortcut(candidate)
    XCTAssertEqual(service.registered, .default)
    coordinator.beginShortcutRecording()
    service.rejected = [12, 40]
    await coordinator.changeShortcut(candidate)
    XCTAssertNil(service.registered)
    XCTAssertTrue(coordinator.shortcutStatus.contains(L10n.text("shortcut.restore_failed")))
    let saved = try await ShortcutPreferencesStore(root: directory).load()
    XCTAssertEqual(saved, .default)
    coordinator.show()
    XCTAssertTrue(coordinator.isVisible)
    XCTAssertTrue(coordinator.editor.textView.isEditable)
    coordinator.shutdown()
  }

  func testDestinationSuggestionConsumesFirstReturnBeforeDispatch() async throws {
    let delivery = TestDelivery()
    let coordinator = CaptureCoordinator(
      root: try root(), shortcutService: TestShortcutService(), delivery: delivery,
      notesDelivery: AppleNotesDelivery(), usesWindows: false)
    await coordinator.start()
    coordinator.show()
    let editor = coordinator.editor
    editor.textView.insertText("task @", replacementRange: NSRange(location: 0, length: 0))
    XCTAssertEqual(coordinator.destinationSuggestion?.options, [.obsidian, .notes, .todoist])
    XCTAssertNil(coordinator.suggestedDestinationIndex)
    let down = #selector(NSResponder.moveDown(_:))
    XCTAssertTrue(editor.textView(editor.textView, doCommandBy: down))
    XCTAssertEqual(coordinator.suggestedDestinationIndex, 0)
    let enter = #selector(NSResponder.insertNewline(_:))
    XCTAssertTrue(editor.textView(editor.textView, doCommandBy: enter))
    XCTAssertEqual(coordinator.document.text, "task @obsidian")
    XCTAssertEqual(coordinator.document.blocks[0].runs.last?.destination, .obsidian)
    XCTAssertTrue(delivery.requests.isEmpty)
    XCTAssertNil(coordinator.destinationSuggestion)
    XCTAssertTrue(editor.textView(editor.textView, doCommandBy: enter))
    await waitUntil { delivery.requests.count == 1 }
    XCTAssertEqual(delivery.requests.first?.document?.text, "task")
    delivery.finish(.failure(CocoaError(.fileWriteUnknown)))
    await waitUntil { coordinator.phase == .editing }
    coordinator.shutdown()
  }

  func testUnconfirmedSuggestionSendsLiteralTextAndLeavesHorizontalArrowsAlone() async throws {
    let delivery = TestDelivery()
    let coordinator = CaptureCoordinator(
      root: try root(), shortcutService: TestShortcutService(), delivery: delivery,
      notesDelivery: AppleNotesDelivery(), usesWindows: false)
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.show()
    let editor = coordinator.editor
    editor.textView.insertText("task @notes", replacementRange: NSRange(location: 0, length: 0))
    XCTAssertEqual(coordinator.destinationSuggestion?.options, [.notes])
    XCTAssertNil(coordinator.suggestedDestinationIndex)
    XCTAssertFalse(editor.textView(editor.textView, doCommandBy: #selector(NSResponder.moveLeft(_:))))
    XCTAssertFalse(editor.textView(editor.textView, doCommandBy: #selector(NSResponder.moveRight(_:))))
    XCTAssertTrue(editor.textView(editor.textView, doCommandBy: #selector(NSResponder.insertNewline(_:))))
    await waitUntil { !delivery.requests.isEmpty }
    XCTAssertEqual(delivery.requests.first?.document?.text, "task @notes")
    delivery.finish(.failure(CocoaError(.fileWriteUnknown)))
    await waitUntil { coordinator.phase == .editing }
  }

  func testBackspaceConvertsConfirmedRouteToPlainTextWithoutReopeningSuggestions() async throws {
    let directory = try root()
    let coordinator = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      notesDelivery: AppleNotesDelivery(), usesWindows: false)
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.show()
    let editor = coordinator.editor
    editor.textView.insertText("draft @no", replacementRange: NSRange(location: 0, length: 0))
    coordinator.chooseSuggestedDestination(.notes)
    XCTAssertEqual(coordinator.document.blocks[0].runs.last?.destination, .notes)
    XCTAssertNil(coordinator.destinationSuggestion)
    let savedLabel = await coordinator.flush()
    XCTAssertTrue(savedLabel)
    let confirmed = try await CaptureDraftStore(root: directory).load()
    XCTAssertEqual(confirmed.snapshot.document.blocks[0].runs.last?.destination, .notes)
    editor.textView.deleteBackward(nil)
    XCTAssertEqual(coordinator.document.text, "draft @notes")
    XCTAssertNil(coordinator.document.blocks[0].runs.last?.destination)
    XCTAssertNil(coordinator.destinationSuggestion)
    let savedConversion = await coordinator.flush()
    XCTAssertTrue(savedConversion)
    let converted = try await CaptureDraftStore(root: directory).load()
    XCTAssertNil(converted.snapshot.document.blocks[0].runs.last?.destination)
    editor.textView.deleteBackward(nil)
    XCTAssertEqual(coordinator.document.text, "draft @note")
    XCTAssertNil(coordinator.destinationSuggestion)
    editor.history.undo()
    editor.history.undo()
    XCTAssertEqual(coordinator.document.blocks[0].runs.last?.destination, .notes)
  }

  func testDestinationSuggestionsYieldToMarkedText() async throws {
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService(),
      notesDelivery: AppleNotesDelivery(), usesWindows: false)
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.show()
    let editor = coordinator.editor
    editor.textView.insertText("draft @", replacementRange: editor.textView.selectedRange())
    XCTAssertNotNil(coordinator.destinationSuggestion)
    editor.textView.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0),
      replacementRange: NSRange(location: NSNotFound, length: 0))
    XCTAssertTrue(editor.textView.hasMarkedText())
    XCTAssertNil(coordinator.destinationSuggestion)
    XCTAssertFalse(editor.textView(editor.textView, doCommandBy: #selector(NSResponder.insertNewline(_:))))
    editor.textView.unmarkText()
    XCTAssertEqual(coordinator.document.text, "draft @ni")
    XCTAssertNil(coordinator.document.blocks[0].runs.last?.destination)
  }

  func testDestinationPopupFollowsCaretWithoutTakingKeyWindowOrResizingCapture() async throws {
    let coordinator = CaptureCoordinator(root: try root(), shortcutService: TestShortcutService(),
      notesDelivery: AppleNotesDelivery())
    await coordinator.start()
    defer { coordinator.shutdown() }
    coordinator.show()
    let panel = try XCTUnwrap(coordinator.panelController.panel)
    await waitUntil { panel.isKeyWindow }
    let originalFrame = panel.frame
    let editor = coordinator.editor.textView
    editor.insertText("draft @", replacementRange: editor.selectedRange())
    let title = L10n.text("destination.suggestions")
    await waitUntil { panel.childWindows?.contains { $0.title == title && $0.isVisible } == true }
    let popup = try XCTUnwrap(panel.childWindows?.first { $0.title == title && $0.isVisible })
    XCTAssertTrue(panel.isKeyWindow)
    XCTAssertTrue(panel.firstResponder === editor)
    XCTAssertFalse(popup.canBecomeKey)
    XCTAssertEqual(panel.frame, originalFrame)
    let caret = editor.firstRect(forCharacterRange: editor.selectedRange(), actualRange: nil)
    XCTAssertEqual(popup.frame, CapturePanelLayout.destinationSuggestionsFrame(
      at: caret, in: panel.screen?.visibleFrame ?? panel.frame, rows: 3))
    XCTAssertNil(coordinator.suggestedDestinationIndex)
    editor.insertText("alice", replacementRange: editor.selectedRange())
    await waitUntil { !popup.isVisible }
    XCTAssertFalse(popup.isVisible)
    XCTAssertEqual(coordinator.document.text, "draft @alice")
  }

  func testUnconfiguredTodoistSendPreservesDraftAndOffersOtherDestinations() async throws {
    let directory = try root()
    let todoist = TodoistDelivery(testMode: false) { _ in
      XCTFail("An unconfigured build must not send a Todoist request")
      throw URLError(.badURL)
    }
    let coordinator = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      delivery: TestDelivery(), todoistDelivery: todoist, usesWindows: false)
    defer { coordinator.shutdown() }
    await coordinator.start()
    try coordinator.configureDestination(.todoist, folder: nil)
    coordinator.setDocument(MarkdownCodec.decode("Preview draft"))
    coordinator.submit()
    let message = L10n.text("destinations.todoist_sign_in_unavailable")
    await waitUntil { coordinator.feedback?.contains(message) == true }
    XCTAssertEqual(coordinator.document.text, "Preview draft")
    XCTAssertEqual(coordinator.archiveEntries.first?.status, .failed)
    let savedDraft = try await CaptureDraftStore(root: directory).load()
    XCTAssertEqual(savedDraft.snapshot.document.text, "Preview draft")
  }

  func testSendFailureKeepsDraftAndAllowsRetry() async throws {
    let delivery = TestDelivery()
    let coordinator = CaptureCoordinator(
      root: try root(), shortcutService: TestShortcutService(), delivery: delivery,
      usesWindows: false)
    await coordinator.start()
    coordinator.setDocument(MarkdownCodec.decode("保留的想法"))
    coordinator.show()
    coordinator.submit()
    await waitUntil { delivery.requests.count == 1 }
    coordinator.close()
    XCTAssertTrue(coordinator.isVisible)
    delivery.finish(.failure(CocoaError(.fileWriteUnknown)))
    await waitUntil { coordinator.phase == .editing }
    XCTAssertEqual(coordinator.document.text, "保留的想法")
    XCTAssertEqual(coordinator.phase, .editing)
    XCTAssertTrue(coordinator.canSend)
    XCTAssertTrue(coordinator.feedback?.contains(L10n.format("send.failed", "")) == true)
    XCTAssertEqual(coordinator.archiveEntries.map(\.document.text), ["保留的想法"])
    let archiveID = try XCTUnwrap(coordinator.archiveEntries.first?.id)
    XCTAssertEqual(coordinator.archiveEntries.first?.status, .failed)
    coordinator.submit()
    await waitUntil { delivery.requests.count == 2 }
    XCTAssertEqual(delivery.requests.count, 2)
    XCTAssertNotEqual(delivery.requests.first?.id, delivery.requests.last?.id)
    delivery.finish()
    await waitUntil { coordinator.archiveEntries.first?.status == .sent }
    _ = await coordinator.flush()
    XCTAssertEqual(coordinator.archiveEntries.map(\.id), [archiveID])
    XCTAssertEqual(coordinator.archiveEntries.first?.status, .sent)
    coordinator.shutdown()
  }

  func testArchiveRetainsFailedTextAndCurrentDraftAcrossRestart() async throws {
    let directory = try root()
    let delivery = TestDelivery()
    let original = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      delivery: delivery, notesDelivery: AppleNotesDelivery(), usesWindows: false)
    await original.start()
    original.setDocument(MarkdownCodec.decode("**保留的想法**"))
    original.submit()
    await waitUntil { delivery.requests.count == 1 }
    delivery.finish(.failure(CocoaError(.fileWriteUnknown)))
    await waitUntil { original.archiveEntries.first?.status == .failed }
    XCTAssertEqual(original.archiveEntries.count, 1)
    original.setDocument(MarkdownCodec.decode("当前草稿"))
    let saved = await original.flush()
    XCTAssertTrue(saved)
    original.shutdown()

    let restored = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      delivery: TestDelivery(), notesDelivery: AppleNotesDelivery(), usesWindows: false)
    defer { restored.shutdown() }
    await restored.start()
    let entries = restored.archiveEntries
    XCTAssertEqual(entries.map(\.status), [.draft, .failed])
    let entry = try XCTUnwrap(entries.first { $0.status == .failed })
    await restored.restoreCapture(entry)
    XCTAssertEqual(restored.document.text, "当前草稿")
    XCTAssertEqual(restored.archiveEntries, entries)

    restored.setDocument(CaptureDocument(), resetHistory: true)
    try restored.configureDestination(.notes, folder: nil)
    await restored.restoreCapture(entry)
    let (destination, payload) = try CaptureDestinationRoute.resolve(restored.document, default: .notes)
    XCTAssertEqual(destination, .obsidian)
    XCTAssertEqual(MarkdownCodec.encode(payload), "**保留的想法**")
    XCTAssertEqual(restored.archiveEntries, entries)
    let reopened = try await CaptureDraftStore(root: directory).load()
    XCTAssertEqual(reopened.snapshot.document, restored.document)
  }

  func testSentArchiveEntryCopiesToEmptyCaptureWithoutChangingDelivery() async throws {
    let directory = try root()
    let store = CaptureArchiveStore(root: directory)
    let entry = try await store.record(MarkdownCodec.decode("Already sent"), generation: UUID(),
      destination: .obsidian, status: .sent)
    let coordinator = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      delivery: TestDelivery(), usesWindows: false)
    defer { coordinator.shutdown() }
    await coordinator.start()

    coordinator.setDocument(MarkdownCodec.decode("Current capture"))
    XCTAssertFalse(coordinator.canRestoreCapture)
    await coordinator.restoreCapture(entry)
    XCTAssertEqual(coordinator.document.text, "Current capture")

    coordinator.setDocument(CaptureDocument(), resetHistory: true)
    XCTAssertTrue(coordinator.canRestoreCapture)
    await coordinator.restoreCapture(entry)
    XCTAssertEqual(coordinator.document.text, "Already sent")
    let retained = try await store.entry(id: entry.id)
    XCTAssertEqual(retained?.status, .sent)
  }

  func testUnconfirmedSendKeepsPendingArchiveEntryAndDraft() async throws {
    let directory = try root()
    let delivery = TestDelivery()
    let coordinator = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      delivery: delivery, usesWindows: false)
    defer { coordinator.shutdown() }
    await coordinator.start()
    coordinator.setDocument(MarkdownCodec.decode("Check destination first"))
    coordinator.submit()
    await waitUntil { delivery.requests.count == 1 }
    let warning = DestinationDeliveryError("Check the destination before retrying.", outcomeUnconfirmed: true)
    delivery.finish(.failure(warning))
    await waitUntil { coordinator.feedback == warning.localizedDescription }

    XCTAssertEqual(coordinator.document.text, "Check destination first")
    XCTAssertFalse(coordinator.showsSendFailureActions)
    let entry = try XCTUnwrap(coordinator.archiveEntries.first)
    let persisted = try await CaptureArchiveStore(root: directory).entry(id: entry.id)
    XCTAssertEqual(persisted?.status, .pending)
    XCTAssertEqual(delivery.requests.count, 1)

    coordinator.shutdown()
    let reopenedDelivery = TestDelivery()
    let reopened = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      delivery: reopenedDelivery, usesWindows: false)
    defer { reopened.shutdown() }
    await reopened.start()
    XCTAssertEqual(reopened.document.text, "Check destination first")
    XCTAssertEqual(reopened.archiveEntries.first { $0.id == entry.id }?.status, .pending)
    XCTAssertTrue(reopenedDelivery.requests.isEmpty)
  }

  func testUnconfirmedArchiveResendKeepsPendingStatusAndOpenDraft() async throws {
    let directory = try root()
    let store = CaptureArchiveStore(root: directory)
    let entry = try await store.record(MarkdownCodec.decode("Archived capture"), generation: UUID(),
      destination: .obsidian, status: .sent)
    let delivery = TestDelivery()
    let coordinator = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      delivery: delivery, usesWindows: false)
    defer { coordinator.shutdown() }
    await coordinator.start()
    coordinator.setDocument(MarkdownCodec.decode("Open draft"))
    let resend = Task { try await coordinator.resendCapture(entry, to: .obsidian) }
    await waitUntil { delivery.requests.count == 1 }
    delivery.finish(.failure(DestinationDeliveryError("Check destination first.", outcomeUnconfirmed: true)))
    do {
      try await resend.value
      XCTFail("An unconfirmed resend should surface its warning")
    } catch let error as DestinationDeliveryError {
      XCTAssertTrue(error.outcomeUnconfirmed)
    }

    let persisted = try await store.entry(id: entry.id)
    XCTAssertEqual(persisted?.status, .pending)
    XCTAssertEqual(coordinator.document.text, "Open draft")
  }

  func testArchiveRetainsSuccessfulSendAcrossRestartAndResendsWithoutTouchingDraft() async throws {
    let directory = try root()
    let delivery = TestDelivery()
    let original = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      delivery: delivery, usesWindows: false)
    await original.start()
    original.setDocument(MarkdownCodec.decode("**Original capture**"))
    original.submit()
    await waitUntil { delivery.requests.count == 1 }
    XCTAssertEqual(original.archiveEntries.first?.status, .pending)
    delivery.finish()
    await waitUntil { original.document.isEmpty }
    let entryID = try XCTUnwrap(original.archiveEntries.first?.id)
    let saved = await original.flush()
    XCTAssertTrue(saved)
    original.shutdown()

    let resend = TestDelivery()
    let restored = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      delivery: resend, usesWindows: false)
    defer { restored.shutdown() }
    await restored.start()
    let entry = try XCTUnwrap(restored.archiveEntries.first)
    XCTAssertEqual(entry.id, entryID)
    XCTAssertEqual(entry.markdown, "**Original capture**")
    XCTAssertEqual(entry.status, .sent)

    restored.setDocument(MarkdownCodec.decode("Current draft"))
    let current = await restored.flush()
    XCTAssertTrue(current)
    let exportURL = directory.appendingPathComponent("archive-export.md")
    try await restored.exportArchive(to: exportURL)
    let exported = try String(contentsOf: exportURL, encoding: .utf8)
    XCTAssertTrue(exported.contains("Current draft"))
    XCTAssertTrue(exported.contains("**Original capture**"))
    let task = Task { try await restored.resendCapture(entry, to: .obsidian) }
    await waitUntil { resend.requests.count == 1 }
    XCTAssertEqual(resend.requests.first?.markdown, "**Original capture**")
    XCTAssertFalse(restored.canSend)
    resend.finish()
    try await task.value
    XCTAssertEqual(restored.document.text, "Current draft")
    XCTAssertEqual(restored.archiveEntries.count, 2)
    XCTAssertEqual(restored.archiveEntries.first { $0.id == entryID }?.status, .sent)
  }

  #if DEBUG
  func testArchiveResendsToTodoistUsingCurrentProjectAndPriority() async throws {
    let directory = try root()
    let document = MarkdownCodec.decode("QA task title\n\n**Archived details**")
    let entry = try await CaptureArchiveStore(root: directory).record(document, generation: UUID(),
      destination: .notes, status: .sent)
    var sentTexts: [String] = []
    let todoist = TodoistDelivery(testMode: true) { request in
      switch request.url?.path {
      case "/api/v1/projects":
        return (Data(#"{"results":[{"id":"qa","name":"Archive QA"}],"next_cursor":null}"#.utf8), 200)
      case "/api/v1/tasks/quick":
        XCTAssertEqual(request.httpMethod, "POST")
        let pending = try await CaptureArchiveStore(root: directory).entry(id: entry.id)
        XCTAssertEqual(pending?.status, .pending)
        XCTAssertEqual(pending?.destination, .todoist)
        let data = try XCTUnwrap(request.httpBody)
        let payload = try JSONDecoder().decode([String: String].self, from: data)
        sentTexts.append(try XCTUnwrap(payload["text"]))
        return (Data(#"{"id":"qa-task","project_id":"qa"}"#.utf8), 200)
      default:
        return (Data(), 404)
      }
    }
    let project = try await todoist.connectTestToken("qa-fixture-token").first
    let coordinator = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      todoistDelivery: todoist, usesWindows: false)
    await coordinator.start()
    defer { coordinator.shutdown() }
    try coordinator.configureTodoist(TodoistDefaults(project: try XCTUnwrap(project), priority: 2))
    coordinator.setDocument(MarkdownCodec.decode("Current draft stays open"))
    try await coordinator.resendCapture(entry, to: .todoist)

    XCTAssertEqual(sentTexts, [#"QA task title #Archive\ QA p2 // **Archived details**"#])
    XCTAssertEqual(coordinator.document.text, "Current draft stays open")
    let persisted = try await coordinator.archiveEntry(id: entry.id)
    XCTAssertEqual(persisted?.document, document)
    XCTAssertEqual(persisted?.destination, .todoist)
    XCTAssertEqual(persisted?.status, .sent)
  }
  #endif

  func testArchiveMigratesLegacyBackupsAndKeepsOriginalFile() async throws {
    struct LegacyBackup: Encodable {
      let id: UUID
      let date: Date
      let generationID: UUID
      let document: CaptureDocument
      let destination: CaptureDestination
    }
    let directory = try root()
    let legacy = LegacyBackup(id: UUID(), date: Date(), generationID: UUID(),
      document: MarkdownCodec.decode("Prior backup"), destination: .obsidian)
    let legacyURL = directory.appendingPathComponent("backup-inbox.json")
    let bytes = try JSONEncoder().encode([legacy])
    try bytes.write(to: legacyURL)
    let coordinator = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(), usesWindows: false)
    defer { coordinator.shutdown() }
    await coordinator.start()
    let entry = try XCTUnwrap(coordinator.archiveEntries.first)
    XCTAssertEqual(entry.id, legacy.id)
    XCTAssertEqual(entry.generationID, legacy.generationID)
    XCTAssertEqual(entry.document, legacy.document)
    XCTAssertEqual(entry.destination, .obsidian)
    XCTAssertEqual(entry.status, .failed)
    XCTAssertEqual(try Data(contentsOf: legacyURL), bytes)
    XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("capture-archive.sqlite3").path))
  }

  func testUnreadableArchivePreventsSendAndPreservesExistingData() async throws {
    let directory = try root()
    let archive = directory.appendingPathComponent("capture-archive.json")
    let original = Data("Unrecognized archive".utf8)
    try original.write(to: archive)
    let delivery = TestDelivery()
    let coordinator = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      delivery: delivery, usesWindows: false)
    defer { coordinator.shutdown() }
    await coordinator.start()
    coordinator.setDocument(MarkdownCodec.decode("Current capture"))
    coordinator.submit()
    await waitUntil { coordinator.phase == .editing }
    XCTAssertTrue(delivery.requests.isEmpty)
    XCTAssertEqual(coordinator.document.text, "Current capture")
    XCTAssertEqual(coordinator.feedback, L10n.text("archive.save_failed"))
    XCTAssertEqual(try Data(contentsOf: archive), original)
  }

  func testDestinationChangesKeepOtherAppsDefaultsAcrossRestart() throws {
    let directory = try root()
    let folder = AppleNotesFolder(id: "notes-test", name: "Notes / Captures")
    let defaults = TodoistDefaults(project: TodoistProject(id: "project-test", name: "Captures"), priority: 2)
    let coordinator = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      notesDelivery: AppleNotesDelivery(), usesWindows: false)
    try coordinator.configureDestination(.notes, folder: folder)
    try coordinator.configureTodoist(defaults)
    try coordinator.configureDestination(.obsidian, folder: coordinator.notesFolder)

    let reopened = CaptureCoordinator(root: directory, shortcutService: TestShortcutService(),
      notesDelivery: AppleNotesDelivery(), usesWindows: false)
    XCTAssertEqual(reopened.defaultDestination, .obsidian)
    XCTAssertEqual(reopened.notesFolder?.id, folder.id)
    XCTAssertEqual(reopened.todoistDefaults, defaults)
  }

  func testSendReceiptCannotEraseUncommittedInputMethodText() async throws {
    let delivery = TestDelivery()
    let coordinator = CaptureCoordinator(
      root: try root(), shortcutService: TestShortcutService(), delivery: delivery,
      usesWindows: false)
    await coordinator.start()
    coordinator.setDocument(MarkdownCodec.decode("原内容"))
    coordinator.submit()
    await settle()
    let view = coordinator.editor.textView
    view.setMarkedText(
      "ni", selectedRange: NSRange(location: 2, length: 0),
      replacementRange: NSRange(location: view.string.utf16.count, length: 0))
    XCTAssertTrue(view.hasMarkedText())
    delivery.finish()
    await settle()
    XCTAssertTrue(view.hasMarkedText())
    XCTAssertEqual(coordinator.document.text, "原内容")
    view.setMarkedText(
      "你", selectedRange: NSRange(location: 1, length: 0),
      replacementRange: NSRange(location: NSNotFound, length: 0))
    view.unmarkText()
    XCTAssertEqual(coordinator.document.text, "原内容你")
    _ = await coordinator.flush()
    coordinator.shutdown()
  }
}
