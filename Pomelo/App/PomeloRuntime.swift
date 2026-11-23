import AppKit
import Combine
import Darwin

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
  #if DEBUG
    private(set) var startupError: String?
  #endif

  init(environment: [String: String]? = nil) {
    #if DEBUG
      let environment = environment ?? ProcessInfo.processInfo.environment
      // The XCTest host does not construct production services.
      if environment["POMELO_TESTING"] == "1" {
        coordinator = nil
        return
      }
      if let path = environment["POMELO_F2_TEST_ROOT"] {
        guard let root = Self.testDataRoot(path) else {
          startupError = "POMELO_F2_TEST_ROOT must point to an existing, writable directory under /private/tmp."
          coordinator = nil
          return
        }
        coordinator = Self.makeCoordinator(root: root)
        return
      }
    #endif
    let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("com.elaineyxu.Pomelo")
    coordinator = Self.makeCoordinator(root: root)
  }

  #if DEBUG
    static func testDataRoot(_ path: String) -> URL? {
      guard path.hasPrefix("/"), let resolved = realpath(path, nil) else { return nil }
      defer { free(resolved) }
      let candidate = String(cString: resolved)
      let files = FileManager.default
      var isDirectory: ObjCBool = false
      guard candidate.hasPrefix("/private/tmp/"),
        files.fileExists(atPath: candidate, isDirectory: &isDirectory), isDirectory.boolValue,
        files.isWritableFile(atPath: candidate)
      else { return nil }
      return URL(fileURLWithPath: candidate, isDirectory: true)
    }
  #endif

  private static func makeCoordinator(root: URL) -> CaptureCoordinator {
    CaptureCoordinator(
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
