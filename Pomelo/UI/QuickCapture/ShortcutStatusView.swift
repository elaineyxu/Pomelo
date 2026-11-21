import AppKit
import SwiftUI

private final class ShortcutRecordingView: NSView {
  var onCandidate: ((CaptureShortcut) -> Void)?
  override var acceptsFirstResponder: Bool { true }
  override func keyDown(with event: NSEvent) {
    var modifiers: UInt32 = 0
    if event.modifierFlags.contains(.control) { modifiers |= CaptureShortcut.control }
    if event.modifierFlags.contains(.option) { modifiers |= CaptureShortcut.option }
    if event.modifierFlags.contains(.command) { modifiers |= CaptureShortcut.command }
    if event.modifierFlags.contains(.shift) { modifiers |= CaptureShortcut.shift }
    onCandidate?(CaptureShortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers))
  }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    window?.makeFirstResponder(self)
  }
}

private struct ShortcutRecorder: NSViewRepresentable {
  let onCandidate: (CaptureShortcut) -> Void
  func makeNSView(context: Context) -> NSView {
    let view = ShortcutRecordingView()
    view.onCandidate = onCandidate
    view.setAccessibilityElement(true)
    view.setAccessibilityRole(.textField)
    view.setAccessibilityLabel("按下新的组合快捷键")
    return view
  }
  func updateNSView(_ view: NSView, context: Context) {
    (view as? ShortcutRecordingView)?.onCandidate = onCandidate
  }
}

struct ShortcutStatusView: View {
  @ObservedObject var coordinator: CaptureCoordinator
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("快捷键").font(.headline)
        Spacer()
        if coordinator.isRecordingShortcut {
          Button("取消") { coordinator.cancelShortcutRecording() }.disabled(
            coordinator.isSavingShortcut)
        } else {
          Button("修改") { coordinator.beginShortcutRecording() }.disabled(coordinator.isStarting)
        }
      }
      Text(coordinator.shortcutStatus).font(.callout).foregroundStyle(.secondary).textSelection(
        .enabled)
      if coordinator.isRecordingShortcut {
        let recordingID = coordinator.shortcutRecordingID
        ZStack {
          RoundedRectangle(cornerRadius: 8).stroke(.secondary.opacity(0.3))
          Text(coordinator.isSavingShortcut ? "正在保存…" : "按下组合快捷键").foregroundStyle(.secondary)
          ShortcutRecorder { candidate in
            Task { await coordinator.changeShortcut(candidate, recordingID: recordingID) }
          }
        }
        .frame(height: 36).disabled(coordinator.isSavingShortcut)
      }
    }
  }
}
