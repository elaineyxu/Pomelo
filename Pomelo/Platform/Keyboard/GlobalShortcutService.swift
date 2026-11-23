import AppKit
import Carbon

@MainActor
protocol CaptureShortcutService: AnyObject {
  var onKey: ((Bool, TimeInterval) -> Void)? { get set }
  var onReset: (() -> Void)? { get set }
  func register(_ shortcut: CaptureShortcut) throws
  func unregister()
}

struct CaptureShortcutError: LocalizedError {
  var status: OSStatus
  var errorDescription: String? { L10n.text("shortcut.unavailable") }
}

@MainActor
final class GlobalShortcutService: NSObject, CaptureShortcutService {
  var onKey: ((Bool, TimeInterval) -> Void)?
  var onReset: (() -> Void)?
  private var reference: EventHotKeyRef?
  private var handler: EventHandlerRef?
  private var registrationID: UInt32 = 0
  private var current: CaptureShortcut?
  private var releaseWatchdog: Timer?
  private var down = false

  override init() {
    super.init()
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(
      self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
    center.addObserver(
      self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
  }

  func register(_ shortcut: CaptureShortcut) throws {
    guard shortcut.isValid else { throw CaptureShortcutError(status: OSStatus(paramErr)) }
    unregister()
    if handler == nil {
      var types = [
        EventTypeSpec(
          eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
        EventTypeSpec(
          eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
      ]
      let status = InstallEventHandler(
        GetEventDispatcherTarget(),
        { _, event, context in
          guard let event, let context else { return OSStatus(eventNotHandledErr) }
          return MainActor.assumeIsolated {
            Unmanaged<GlobalShortcutService>.fromOpaque(context).takeUnretainedValue().handle(event)
          }
        }, types.count, &types, Unmanaged.passUnretained(self).toOpaque(), &handler)
      guard status == noErr else { throw CaptureShortcutError(status: status) }
    }
    registrationID &+= 1
    let status = RegisterEventHotKey(
      shortcut.keyCode, shortcut.modifiers,
      EventHotKeyID(signature: 0x504f_4d4f, id: registrationID),
      GetEventDispatcherTarget(), UInt32(kEventHotKeyExclusive), &reference)
    guard status == noErr else { throw CaptureShortcutError(status: status) }
    current = shortcut
  }

  func unregister() {
    releaseWatchdog?.invalidate()
    releaseWatchdog = nil
    down = false
    if let reference { UnregisterEventHotKey(reference) }
    reference = nil
    current = nil
    onReset?()
  }

  func shutdown() {
    unregister()
    if let handler { RemoveEventHandler(handler) }
    handler = nil
    NSWorkspace.shared.notificationCenter.removeObserver(self)
  }

  private func handle(_ event: EventRef) -> OSStatus {
    var keyID = EventHotKeyID()
    guard
      GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
        MemoryLayout<EventHotKeyID>.size, nil, &keyID) == noErr,
      keyID.signature == 0x504f_4d4f, keyID.id == registrationID
    else { return OSStatus(eventNotHandledErr) }
    let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
    guard pressed != down else { return noErr }
    down = pressed
    if pressed {
      // Query only the registered physical key while it is held; no event tap or broad listener.
      let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
        MainActor.assumeIsolated {
          guard let self, let current = self.current, self.down else { return }
          if !CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(current.keyCode)) {
            self.releaseWatchdog?.invalidate()
            self.releaseWatchdog = nil
            self.down = false
            self.onReset?()
          }
        }
      }
      releaseWatchdog = timer
      RunLoop.main.add(timer, forMode: .common)
    } else {
      releaseWatchdog?.invalidate()
      releaseWatchdog = nil
    }
    onKey?(pressed, ProcessInfo.processInfo.systemUptime)
    return noErr
  }

  @objc private func willSleep() {
    releaseWatchdog?.invalidate()
    releaseWatchdog = nil
    down = false
    onReset?()
  }
  @objc private func didWake() { onReset?() }

  static func label(_ shortcut: CaptureShortcut) -> String {
    var prefix = ""
    if shortcut.modifiers & CaptureShortcut.control != 0 { prefix += "⌃" }
    if shortcut.modifiers & CaptureShortcut.option != 0 { prefix += "⌥" }
    if shortcut.modifiers & CaptureShortcut.shift != 0 { prefix += "⇧" }
    if shortcut.modifiers & CaptureShortcut.command != 0 { prefix += "⌘" }
    let names: [UInt32: String] = [
      36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 76: "⌤", 117: "⌦", 123: "←", 124: "→",
      125: "↓", 126: "↑",
      122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9",
      109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17",
      79: "F18", 80: "F19", 90: "F20", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
    ]
    if let name = names[shortcut.keyCode] { return prefix + name }
    let source = TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()
    if let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) {
      let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
      let layout = unsafeBitCast(CFDataGetBytePtr(data), to: UnsafePointer<UCKeyboardLayout>.self)
      var dead: UInt32 = 0
      var length = 0
      var characters = [UniChar](repeating: 0, count: 8)
      let status = UCKeyTranslate(
        layout, UInt16(shortcut.keyCode), UInt16(kUCKeyActionDisplay), 0,
        UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 8, &length,
        &characters)
      if status == noErr, length > 0 {
        return prefix + String(utf16CodeUnits: characters, count: length).uppercased()
      }
    }
    return prefix + "\(shortcut.keyCode)"
  }
}
