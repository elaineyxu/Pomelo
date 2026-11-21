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
    let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("com.elaineyxu.Pomelo")
    coordinator = CaptureCoordinator(root: root, shortcutService: GlobalShortcutService())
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
        alert.messageText = "草稿尚未保存"
        alert.informativeText = "可以重试保存、复制文字，或仍然退出。未保存的更改可能无法恢复。"
        alert.addButton(withTitle: "重试")
        alert.addButton(withTitle: coordinator.canCopyDraft ? "复制并取消退出" : "取消退出")
        alert.addButton(withTitle: "仍然退出")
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
