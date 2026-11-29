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
    view.setAccessibilityLabel(L10n.text("shortcut.record_label"))
    return view
  }
  func updateNSView(_ view: NSView, context: Context) {
    (view as? ShortcutRecordingView)?.onCandidate = onCandidate
  }
}

struct ShortcutStatusView: View {
  @ObservedObject var coordinator: CaptureCoordinator
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(L10n.text("shortcut.title")).font(.system(size: 15, weight: .medium))
        Spacer()
        if coordinator.isRecordingShortcut {
          Button(L10n.text("common.cancel")) { coordinator.cancelShortcutRecording() }.disabled(
            coordinator.isSavingShortcut)
            .accessibilityIdentifier("shortcut.cancel")
        } else {
          Button(L10n.text("shortcut.change")) { coordinator.beginShortcutRecording() }.disabled(coordinator.isStarting)
            .accessibilityIdentifier("shortcut.change")
        }
      }
      Text(coordinator.shortcutStatus).font(.system(size: 14)).lineSpacing(3).foregroundStyle(.secondary).textSelection(
        .enabled)
      if coordinator.isRecordingShortcut {
        let recordingID = coordinator.shortcutRecordingID
        ZStack {
          RoundedRectangle(cornerRadius: 8).stroke(.secondary.opacity(0.3))
          Text(coordinator.isSavingShortcut ? L10n.text("shortcut.saving") : L10n.text("shortcut.press")).foregroundStyle(.secondary)
          ShortcutRecorder { candidate in
            Task { await coordinator.changeShortcut(candidate, recordingID: recordingID) }
          }
        }
        .frame(height: 36).disabled(coordinator.isSavingShortcut)
      }
    }
  }
}
