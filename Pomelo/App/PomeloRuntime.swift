import AppKit
import Combine
import Darwin
#if POMELO_SMOKE
  import Carbon

  @MainActor
  private final class SmokeShortcutService: CaptureShortcutService {
    var onKey: ((Bool, TimeInterval) -> Void)?
    var onReset: (() -> Void)?

    func register(_ shortcut: CaptureShortcut) throws {
      if shortcut.keyCode == UInt32(kVK_ANSI_K),
        shortcut.modifiers == CaptureShortcut.control | CaptureShortcut.option
      {
        throw CaptureShortcutError(status: OSStatus(eventHotKeyExistsErr))
      }
    }

    func unregister() { onReset?() }
  }
#endif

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
    #endif
    #if POMELO_SMOKE
      guard let path = environment["POMELO_SMOKE_ROOT"], let root = Self.smokeDataRoot(path) else {
        startupError = "Smoke requires an existing, writable test directory."
        coordinator = nil
        return
      }
      coordinator = CaptureCoordinator(
        root: root, shortcutService: SmokeShortcutService(),
        delivery: ObsidianDeliveryAdapter(root: root))
    #else
      #if DEBUG
        // The XCTest host does not construct production services.
        if environment["POMELO_TESTING"] == "1" {
          coordinator = nil
          return
        }
        if let path = environment["POMELO_F4_TEST_ROOT"] {
          guard let root = Self.testDataRoot(path) else {
            startupError = "POMELO_F4_TEST_ROOT must point to an existing, writable directory under /private/tmp."
            coordinator = nil
            return
          }
          coordinator = CaptureCoordinator(
            root: root, shortcutService: GlobalShortcutService(),
            delivery: ObsidianDeliveryAdapter(root: root), notesDelivery: AppleNotesDelivery(),
            todoistDelivery: TodoistDelivery(testMode: true))
          return
        }
        if let path = environment["POMELO_F2_TEST_ROOT"] {
          guard let root = Self.testDataRoot(path) else {
            startupError = "POMELO_F2_TEST_ROOT must point to an existing, writable directory under /private/tmp."
            coordinator = nil
            return
          }
          coordinator = Self.makeCoordinator(root: root, enableVoice: false)
          return
        }
      #endif
      let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("com.elaineyxu.Pomelo")
      coordinator = Self.makeCoordinator(root: root)
      coordinator?.startArchiveCLI()
    #endif
  }

  #if DEBUG
    static func testDataRoot(_ path: String) -> URL? {
      writableDirectory(path, under: "/private/tmp")
    }

    private static func canonicalPath(_ path: String) -> String? {
      guard path.hasPrefix("/"), let resolved = realpath(path, nil) else { return nil }
      defer { free(resolved) }
      return String(cString: resolved)
    }

    private static func writableDirectory(_ path: String, under parent: String) -> URL? {
      let files = FileManager.default
      var isDirectory: ObjCBool = false
      guard let candidate = canonicalPath(path), candidate.hasPrefix(parent + "/"),
        files.fileExists(atPath: candidate, isDirectory: &isDirectory), isDirectory.boolValue,
        files.isWritableFile(atPath: candidate)
      else { return nil }
      return URL(fileURLWithPath: candidate, isDirectory: true)
    }
  #endif

  #if POMELO_SMOKE
    private static func smokeDataRoot(_ path: String) -> URL? {
      let name = URL(fileURLWithPath: path).lastPathComponent
      guard name.hasPrefix("PomeloSmoke-"), UUID(uuidString: String(name.dropFirst("PomeloSmoke-".count))) != nil
      else { return nil }
      let files = FileManager.default
      let runnerTemp = files.homeDirectoryForCurrentUser.appendingPathComponent(
        "Library/Containers/com.elaineyxu.PomeloUITests.xctrunner/Data/tmp", isDirectory: true)
      for parent in [files.temporaryDirectory, runnerTemp] {
        if let resolvedParent = canonicalPath(parent.path),
          let root = writableDirectory(path, under: resolvedParent),
          root.deletingLastPathComponent().path == resolvedParent, root.lastPathComponent == name
        {
          return root
        }
      }
      return nil
    }
  #endif

  private static func makeCoordinator(root: URL, enableVoice: Bool = true) -> CaptureCoordinator {
    CaptureCoordinator(
      root: root, shortcutService: GlobalShortcutService(),
      delivery: ObsidianDeliveryAdapter(root: root),
      notesDelivery: enableVoice ? AppleNotesDelivery() : nil,
      todoistDelivery: enableVoice ? TodoistDelivery() : nil,
      recording: enableVoice ? VoiceCaptureService(root: root) : nil)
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
