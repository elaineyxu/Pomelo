import AppKit
import Combine

@MainActor
final class PomeloRuntime: ObservableObject {
  static var isTesting: Bool {
    #if DEBUG
      ProcessInfo.processInfo.environment["POMELO_TESTING"] == "1"
    #else
      false
    #endif
  }
  let coordinator: CaptureCoordinator?
  init() {
    // Test host exits composition before constructing any production service or data path.
    if Self.isTesting {
      coordinator = nil
      return
    }
    var root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("com.elaineyxu.Pomelo")
    #if DEBUG
      if let path = ProcessInfo.processInfo.environment["POMELO_F2_TEST_ROOT"] {
        let candidate = URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath()
        let testParent = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
          .resolvingSymlinksInPath().path
        if candidate.path.hasPrefix(testParent + "/") {
          root = candidate
        }
      }
    #endif
    coordinator = CaptureCoordinator(
      root: root, shortcutService: GlobalShortcutService(),
      delivery: ObsidianDeliveryAdapter(root: root))
  }
}

@MainActor
final class PomeloAppDelegate: NSObject, NSApplicationDelegate {
  weak var coordinator: CaptureCoordinator?
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard let coordinator else { return .terminateNow }
    Task {
      while !(await coordinator.flush()) {
        let alert = NSAlert()
        alert.messageText = L10n.text("draft.unsaved")
        alert.informativeText = L10n.text("draft.quit_message")
        alert.addButton(withTitle: L10n.text("common.retry"))
        alert.addButton(withTitle: coordinator.canCopyDraft ? L10n.text("draft.copy_cancel_quit") : L10n.text("draft.cancel_quit"))
        alert.addButton(withTitle: L10n.text("draft.quit_anyway"))
        switch alert.runModal() {
        case .alertSecondButtonReturn:
          coordinator.copyDraft()
          sender.reply(toApplicationShouldTerminate: false)
          return
        case .alertThirdButtonReturn:
          coordinator.shutdown()
          sender.reply(toApplicationShouldTerminate: true)
          return
        default: continue
        }
      }
      coordinator.shutdown()
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }
}
