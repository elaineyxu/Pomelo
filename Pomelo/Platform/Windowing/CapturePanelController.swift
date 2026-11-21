import AppKit
import SwiftUI

enum CapturePanelLayout {
  static func frame(in area: CGRect, contentHeight: CGFloat, feedbackHeight: CGFloat = 0) -> CGRect
  {
    let width = min(400, max(1, area.width - 48))
    let limit = max(1, min(280, area.height / 3))
    let height = min(limit, max(56, contentHeight + 24 + feedbackHeight))
    let bottom = min(24, max(0, area.height - height))
    return CGRect(x: area.midX - width / 2, y: area.minY + bottom, width: width, height: height)
  }
}

@MainActor
final class CapturePanelController: NSObject {
  private(set) var panel: CaptureFloatingPanel?
  private(set) var pinnedScreenID: NSNumber?
  private weak var coordinator: CaptureCoordinator?
  private var previousApplication: NSRunningApplication?
  private var resizing = false
  let formatting: FormattingPanelController

  init(editor: CaptureEditorController) {
    formatting = FormattingPanelController(editor: editor)
    super.init()
    NotificationCenter.default.addObserver(
      self, selector: #selector(screenChanged),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
  }
  deinit { NotificationCenter.default.removeObserver(self) }

  func show(_ coordinator: CaptureCoordinator) {
    self.coordinator = coordinator
    if panel?.isVisible != true {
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
      panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
      panel.contentView = NSHostingView(rootView: CapturePanelView(coordinator: coordinator))
      self.panel = panel
    }
    resize()
    panel?.makeKeyAndOrderFront(nil)
    panel?.makeFirstResponder(coordinator.editor.textView)
    coordinator.editor.textView.scrollRangeToVisible(coordinator.editor.textView.selectedRange())
    formatting.schedule()
  }

  func hide() {
    let ownedFocus =
      panel?.isKeyWindow == true || panel?.childWindows?.contains(where: \.isKeyWindow) == true
    formatting.hide()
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
    formatting.shutdown()
    panel?.orderOut(nil)
    panel = nil
  }
  @objc private func screenChanged() { resize() }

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
    let frame = CapturePanelLayout.frame(
      in: screen.visibleFrame, contentHeight: coordinator.measuredHeight,
      feedbackHeight: coordinator.feedback == nil ? 0 : 36)
    if coordinator.panelSize != frame.size { coordinator.panelSize = frame.size }
    if panel.frame != frame { panel.setFrame(frame, display: true) }
    coordinator.editor.measure(width: max(1, frame.width - 120))
    formatting.schedule()
  }
}
