import Foundation

enum ShortcutPreferencesError: LocalizedError {
  case unreadable, invalid
  var errorDescription: String? {
    switch self {
    case .unreadable: "快捷键配置无法读取，原文件已保留。请重新设置。"
    case .invalid: "快捷键组合无效，请重新设置。"
    }
  }
}

actor ShortcutPreferencesStore {
  let root: URL
  private let failSave: (@Sendable () throws -> Void)?
  init(root: URL, failSave: (@Sendable () throws -> Void)? = nil) {
    self.root = root
    self.failSave = failSave
  }
  func load() throws -> CaptureShortcut? {
    let url = root.appendingPathComponent("shortcut-preferences.json")
    let data: Data
    do { data = try Data(contentsOf: url) } catch {
      if CaptureAtomicFile.isMissing(error) { return nil }
      throw ShortcutPreferencesError.unreadable
    }
    let value: CaptureShortcut
    do { value = try JSONDecoder().decode(CaptureShortcut.self, from: data) } catch {
      throw ShortcutPreferencesError.unreadable
    }
    guard value.isValid else { throw ShortcutPreferencesError.unreadable }
    return value
  }
  func save(_ shortcut: CaptureShortcut) throws {
    guard shortcut.isValid else { throw ShortcutPreferencesError.invalid }
    try failSave?()
    try CaptureAtomicFile.write(
      shortcut, to: root.appendingPathComponent("shortcut-preferences.json"))
  }
}
