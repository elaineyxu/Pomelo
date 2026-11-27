import AppKit
import OSLog
import QuartzCore
import SwiftUI

enum CapturePanelLayout {
  static let voicePreviewViewport: CGFloat = 54
  static let voicePreviewSpacing: CGFloat = 10
  static let voicePreviewTransitionDuration = 0.18

  static let destinationRowHeight: CGFloat = 27

  static func destinationSuggestionsFrame(at caret: CGRect, in screen: CGRect, rows: Int) -> CGRect {
    let area = screen.insetBy(dx: 8, dy: 8)
    let width = min(154, area.width)
    let height = CGFloat(rows) * destinationRowHeight + 10
    let x = min(max(caret.minX - 5, area.minX), area.maxX - width)
    let below = caret.minY - 5 - height
    let y = below >= area.minY ? below : min(caret.maxY + 5, area.maxY - height)
    return CGRect(x: x, y: max(area.minY, y), width: width, height: height).integral
  }

  static func voicePreviewHeight(hasPreview: Bool) -> CGFloat {
    hasPreview ? voicePreviewViewport + voicePreviewSpacing : 0
  }

  static func feedbackHeight(hasFeedback: Bool, sendFailed: Bool) -> CGFloat {
    guard hasFeedback else { return 0 }
    return sendFailed ? 64 : 36
  }

  static func frame(in area: CGRect, contentHeight: CGFloat, feedbackHeight: CGFloat = 0) -> CGRect
  {
    let width = min(400, max(1, area.width - 48))
    let limit = max(1, min(280, area.height / 3))
    let height = min(limit, max(56, max(28, contentHeight) + 24 + feedbackHeight))
    let bottom = min(24, max(0, area.height - height))
    return CGRect(x: area.midX - width / 2, y: area.minY + bottom, width: width, height: height)
  }
}

private final class CaptureDestinationPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

private final class CaptureDestinationHostingView: NSHostingView<CaptureDestinationSuggestionsView> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class CapturePanelController: NSObject {
  private(set) var panel: CaptureFloatingPanel?
  private var hadVoicePreview = false
  private(set) var pinnedScreenID: NSNumber?
  private weak var coordinator: CaptureCoordinator?
  private var previousApplication: NSRunningApplication?
  private var resizing = false
  private var targetFrame: CGRect?
  private var lastScreenFrame: CGRect?
  private var resizeGeneration: UInt64 = 0
  private var focusGeneration: UInt64 = 0
  private var announcementGeneration: UInt64 = 0
  private var lastAnnouncement: (text: String, time: TimeInterval)?
  var accessibilityEnabled: () -> Bool = {
    !PomeloRuntime.isTesting && NSWorkspace.shared.isVoiceOverEnabled
  }
  var reduceMotionEnabled: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
  var accessibilityTime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
  var notifyAccessibilityFocus: (NSTextView) -> Void = { editor in
    NSAccessibility.post(element: editor, notification: .focusedUIElementChanged)
  }
  var postAccessibilityAnnouncement: (CaptureFloatingPanel, String, NSAccessibilityPriorityLevel) -> Void = { panel, message, priority in
    NSAccessibility.post(element: panel, notification: .announcementRequested,
                         userInfo: [.announcement: message,
                                    .priority: priority.rawValue])
  }
  private let focusLog = Logger(subsystem: "com.elaineyxu.Pomelo", category: "CaptureFocus")
  let formatting: FormattingPanelController
  private var destinationPanel: CaptureDestinationPanel?
  private var destinationUpdateScheduled = false

  init(editor: CaptureEditorController) {
    formatting = FormattingPanelController(editor: editor)
    super.init()
    NotificationCenter.default.addObserver(
      self, selector: #selector(screenChanged),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(activeSpaceChanged),
      name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
  }
  deinit {
    NotificationCenter.default.removeObserver(self)
    NSWorkspace.shared.notificationCenter.removeObserver(self)
  }

  func show(_ coordinator: CaptureCoordinator) {
    self.coordinator = coordinator
    let wasVisible = panel?.isVisible == true
    if !wasVisible {
      previousApplication = NSWorkspace.shared.frontmostApplication
      let screen =
        NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen
        .main ?? NSScreen.screens.first
      pinnedScreenID =
        screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    }
    if panel == nil {
      let panel = CaptureFloatingPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
        defer: false)
      panel.title = "Quick Capture"
      panel.isOpaque = false
      panel.backgroundColor = .clear
      panel.hasShadow = true
      panel.level = .floating
      panel.hidesOnDeactivate = false
      panel.isReleasedWhenClosed = false
      panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]
      panel.contentView = NSHostingView(rootView: CapturePanelView(coordinator: coordinator))
      self.panel = panel
      NotificationCenter.default.addObserver(
        self, selector: #selector(resignedKey), name: NSWindow.didResignKeyNotification,
        object: panel)
      NotificationCenter.default.addObserver(
        self, selector: #selector(becameKey), name: NSWindow.didBecomeKeyNotification,
        object: panel)
      NotificationCenter.default.addObserver(
        self, selector: #selector(panelMoved), name: NSWindow.didMoveNotification, object: panel)
    }
    resize()
    focusGeneration &+= 1
    let generation = focusGeneration
    let application = NSWorkspace.shared.frontmostApplication?.processIdentifier
    if let panel, !focusEditor(in: panel) {
      // SwiftUI can finish attaching its native view after the first layout pass.
      // Retry once; hiding, resigning key, or switching apps cancels this request.
      DispatchQueue.main.async { [weak self, weak panel] in
        guard let self, let panel, generation == self.focusGeneration, panel.isVisible,
          NSWorkspace.shared.frontmostApplication?.processIdentifier == application
        else { return }
        _ = self.focusEditor(in: panel)
      }
    }
    if !wasVisible {
      coordinator.editor.textView.scrollRangeToVisible(coordinator.editor.textView.selectedRange())
    }
    formatting.schedule()
    scheduleDestinationSuggestions()
    announceFeedback(coordinator.feedback)
  }

  @discardableResult
  private func focusEditor(in panel: CaptureFloatingPanel) -> Bool {
    guard let editor = coordinator?.editor else { return false }
    panel.contentView?.layoutSubtreeIfNeeded()
    panel.initialFirstResponder = editor.textView
    // Prepare the responder before asking an inactive app's nonactivating panel to become key.
    if editor.textView.window === panel { panel.makeFirstResponder(editor.textView) }
    panel.makeKeyAndOrderFront(nil)
    if editor.textView.window === panel, panel.firstResponder !== editor.textView {
      panel.makeFirstResponder(editor.textView)
    }
    let attached = editor.textView.window === panel
    let focused = panel.firstResponder === editor.textView
    logFocus("show")
    if attached && panel.isKeyWindow && focused && accessibilityEnabled() {
      let generation = focusGeneration
      DispatchQueue.main.async { [weak self, weak panel] in
        guard let self, let panel, generation == self.focusGeneration,
          panel.isVisible, panel.isKeyWindow, panel.firstResponder === editor.textView,
          self.accessibilityEnabled()
        else { return }
        self.notifyAccessibilityFocus(editor.textView)
      }
    }
    return attached && panel.isKeyWindow && focused
  }

  func announceFeedback(_ message: String?) {
    announcementGeneration &+= 1
    let generation = announcementGeneration
    guard let message, !message.isEmpty, accessibilityEnabled() else { return }
    DispatchQueue.main.async { [weak self] in
      guard let self, generation == self.announcementGeneration,
        let panel = self.accessibleAnnouncementPanel
      else { return }
      let now = self.accessibilityTime()
      if let last = self.lastAnnouncement, last.text == message, now - last.time < 0.75 { return }
      self.lastAnnouncement = (message, now)
      self.postAccessibilityAnnouncement(panel, message, .high)
    }
  }

  func announceVoiceStatus(_ message: String, priority: NSAccessibilityPriorityLevel) {
    guard let panel = accessibleAnnouncementPanel else { return }
    // Status transitions are ordered events. A fast final can arrive before the next main-queue turn.
    postAccessibilityAnnouncement(panel, message, priority)
  }

  private var accessibleAnnouncementPanel: CaptureFloatingPanel? {
    guard let panel, panel.isVisible, accessibilityEnabled(),
      panel.isKeyWindow || panel.childWindows?.contains(where: \.isKeyWindow) == true
    else { return nil }
    return panel
  }

  private func logFocus(_ source: String) {
    guard let panel, let editor = coordinator?.editor else { return }
    let attached = editor.textView.window === panel
    let focused = panel.firstResponder === editor.textView
    focusLog.debug("Capture focus \(source, privacy: .public): attached=\(attached), key=\(panel.isKeyWindow), editor=\(focused), active=\(NSApp.isActive), space=\(panel.isOnActiveSpace)")
  }
  @objc private func resignedKey() {
    focusGeneration &+= 1
    announcementGeneration &+= 1
    destinationPanel?.orderOut(nil)
    logFocus("resigned-key")
  }
  @objc private func becameKey() {
    scheduleDestinationSuggestions()
    logFocus("became-key")
  }
  @objc private func panelMoved() { scheduleDestinationSuggestions() }
  @objc private func activeSpaceChanged() { logFocus("space-changed") }

  func hide() {
    focusGeneration &+= 1
    announcementGeneration &+= 1
    lastAnnouncement = nil
    resizeGeneration &+= 1
    let ownedFocus =
      panel?.isKeyWindow == true || panel?.childWindows?.contains(where: \.isKeyWindow) == true
    formatting.hide()
    destinationPanel?.orderOut(nil)
    panel?.orderOut(nil)
    if ownedFocus, let previousApplication, !previousApplication.isTerminated,
      previousApplication.processIdentifier != ProcessInfo.processInfo.processIdentifier
    {
      previousApplication.activate()
    }
    self.previousApplication = nil
    pinnedScreenID = nil
  }
  func shutdown() {
    focusGeneration &+= 1
    announcementGeneration &+= 1
    lastAnnouncement = nil
    resizeGeneration &+= 1
    if let panel {
      NotificationCenter.default.removeObserver(
        self, name: NSWindow.didResignKeyNotification, object: panel)
      NotificationCenter.default.removeObserver(
        self, name: NSWindow.didBecomeKeyNotification, object: panel)
      NotificationCenter.default.removeObserver(self, name: NSWindow.didMoveNotification, object: panel)
    }
    formatting.shutdown()
    if let destinationPanel {
      destinationPanel.orderOut(nil)
      destinationPanel.parent?.removeChildWindow(destinationPanel)
    }
    destinationPanel = nil
    panel?.orderOut(nil)
    panel = nil
    targetFrame = nil
    lastScreenFrame = nil
  }
  @objc private func screenChanged() { scheduleResize() }

  func scheduleDestinationSuggestions() {
    guard !destinationUpdateScheduled,
      coordinator?.destinationSuggestion != nil || destinationPanel?.isVisible == true
    else { return }
    destinationUpdateScheduled = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.destinationUpdateScheduled = false
      self.updateDestinationSuggestions()
    }
  }

  private func updateDestinationSuggestions() {
    guard let coordinator, let suggestion = coordinator.destinationSuggestion,
      let parent = panel, parent.isVisible, parent.isKeyWindow,
      parent.firstResponder === coordinator.editor.textView,
      !coordinator.editor.textView.hasMarkedText()
    else {
      destinationPanel?.orderOut(nil)
      return
    }
    let textView = coordinator.editor.textView
    let caret = textView.firstRect(
      forCharacterRange: NSRange(location: NSMaxRange(suggestion.range), length: 0), actualRange: nil)
    let viewport = parent.convertToScreen(textView.convert(textView.visibleRect, to: nil))
    guard caret.height > 0, viewport.intersects(caret.insetBy(dx: -1, dy: 0)) else {
      destinationPanel?.orderOut(nil)
      return
    }
    let frame = CapturePanelLayout.destinationSuggestionsFrame(
      at: caret, in: parent.screen?.visibleFrame ?? parent.frame, rows: suggestion.options.count)
    if let destinationPanel {
      destinationPanel.setFrame(frame, display: true)
      if !destinationPanel.isVisible { destinationPanel.orderFrontRegardless() }
      return
    }
    let suggestions = CaptureDestinationPanel(contentRect: frame,
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    suggestions.title = L10n.text("destination.suggestions")
    suggestions.isOpaque = false
    suggestions.backgroundColor = .clear
    suggestions.hasShadow = true
    suggestions.hidesOnDeactivate = false
    suggestions.isReleasedWhenClosed = false
    suggestions.collectionBehavior = parent.collectionBehavior
    suggestions.level = NSWindow.Level(rawValue: parent.level.rawValue + 1)
    let content = CaptureDestinationHostingView(rootView: CaptureDestinationSuggestionsView(coordinator: coordinator))
    content.sizingOptions = []
    suggestions.contentView = content
    parent.addChildWindow(suggestions, ordered: .above)
    suggestions.orderFrontRegardless()
    destinationPanel = suggestions
  }

  func scheduleResize() {
    resizeGeneration &+= 1
    let generation = resizeGeneration
    // TextKit measurements can arrive from a SwiftUI/Core Animation layout commit.
    // Change the window frame after that commit, and coalesce obsolete measurements.
    DispatchQueue.main.async { [weak self] in
      guard let self, generation == self.resizeGeneration, self.panel?.isVisible == true else {
        return
      }
      self.resize()
    }
  }

  func resize() {
    guard !resizing, let coordinator, let panel else { return }
    guard
      let screen = NSScreen.screens.first(where: {
        $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
          == pinnedScreenID
      }) ?? NSScreen.main ?? NSScreen.screens.first
    else {
      formatting.hide()
      panel.orderOut(nil)
      coordinator.screenUnavailable()
      return
    }
    resizing = true
    defer { resizing = false }
    pinnedScreenID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    let hasVoicePreview = !coordinator.voicePreview.isEmpty
    let previewChanged = hasVoicePreview != hadVoicePreview
    hadVoicePreview = hasVoicePreview
    let feedbackHeight = CapturePanelLayout.feedbackHeight(
      hasFeedback: coordinator.feedback != nil, sendFailed: coordinator.showsSendFailureActions)
      + CapturePanelLayout.voicePreviewHeight(hasPreview: hasVoicePreview)
    let maximum = CapturePanelLayout.frame(
      in: screen.visibleFrame, contentHeight: .greatestFiniteMagnitude, feedbackHeight: feedbackHeight)
    // Measure at the final width before choosing a height. Old clip widths must not reflow text.
    coordinator.editor.measure(
      width: max(1, maximum.width - 120),
      maximumViewportHeight: max(1, maximum.height - 24 - feedbackHeight))
    let frame = CapturePanelLayout.frame(
      in: screen.visibleFrame, contentHeight: coordinator.measuredHeight,
      feedbackHeight: feedbackHeight)
    let shouldMove = targetFrame != frame || !panel.isVisible
    let animate = panel.isVisible && lastScreenFrame == screen.visibleFrame
      && targetFrame?.width == frame.width
      && !reduceMotionEnabled()
    targetFrame = frame
    lastScreenFrame = screen.visibleFrame
    if coordinator.panelSize != frame.size { coordinator.panelSize = frame.size }
    if shouldMove {
      NSAnimationContext.runAnimationGroup { context in
        context.duration = animate ? (previewChanged ? CapturePanelLayout.voicePreviewTransitionDuration : 0.12) : 0
        context.timingFunction = CAMediaTimingFunction(name: .easeOut)
        panel.animator().setFrame(frame, display: true)
      }
    }
    formatting.schedule()
    scheduleDestinationSuggestions()
  }
}
