import AppKit
import Darwin
import Foundation

enum ObsidianDeliveryError: LocalizedError {
  case destinationMissing, invalidVault, destinationUnavailable

  var errorDescription: String? {
    switch self {
    case .destinationMissing: L10n.text("obsidian.choose_destination")
    case .invalidVault: L10n.text("obsidian.invalid_vault")
    case .destinationUnavailable: L10n.text("obsidian.destination_unavailable")
    }
  }
}

private struct ObsidianDestination: Codable {
  let path: String
  let bookmark: Data?
}

@MainActor
final class ObsidianDeliveryAdapter: CaptureDeliveryAdapter {
  private let root: URL
  private let now: () -> Date
  private(set) var destination: URL?

  init(root: URL, destination override: URL? = nil, now: @escaping () -> Date = Date.init) {
    self.root = root
    self.now = now
    if let override {
      destination = override
      return
    }
    let file = root.appendingPathComponent("obsidian-destination.json")
    if let data = try? Data(contentsOf: file),
      let saved = try? JSONDecoder().decode(ObsidianDestination.self, from: data)
    {
      if let bookmark = saved.bookmark {
        var stale = false
        let resolved = try? URL(
          resolvingBookmarkData: bookmark, options: .withSecurityScope,
          relativeTo: nil, bookmarkDataIsStale: &stale)
        destination = resolved
        if stale, let resolved,
          let renewed = try? resolved.bookmarkData(
            options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        {
          try? CaptureAtomicFile.write(
            ObsidianDestination(path: resolved.path, bookmark: renewed), to: file)
        }
      } else {
        destination = URL(fileURLWithPath: saved.path, isDirectory: true)
      }
    }
  }

  func chooseDestination() throws -> Bool {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = false
    panel.prompt = L10n.text("obsidian.select")
    panel.message = L10n.text("obsidian.select_message")
    guard panel.runModal() == .OK, let selected = panel.url else { return false }
    guard Self.isInsideVault(selected) else { throw ObsidianDeliveryError.invalidVault }
    let bookmark = try selected.bookmarkData(
      options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    try CaptureAtomicFile.write(
      ObsidianDestination(path: selected.standardizedFileURL.path, bookmark: bookmark),
      to: root.appendingPathComponent("obsidian-destination.json"))
    destination = selected.standardizedFileURL
    return true
  }

  private static func isInsideVault(_ url: URL) -> Bool {
    var directory = url.standardizedFileURL
    while directory.path != "/" {
      if directory.lastPathComponent == ".obsidian" { return false }
      if FileManager.default.fileExists(
        atPath: directory.appendingPathComponent(".obsidian", isDirectory: true).path)
      { return true }
      directory.deleteLastPathComponent()
    }
    return false
  }

  func send(_ request: CaptureSendRequest) async throws {
    if destination == nil {
      guard try chooseDestination() else { throw ObsidianDeliveryError.destinationMissing }
    }
    guard let destination else { throw ObsidianDeliveryError.destinationMissing }
    try withWritableDestination(destination) {
      try ObsidianFileWriter.write(request.markdown, to: destination, at: now())
    }
  }

  func verifyDestination() throws {
    guard let destination else { throw ObsidianDeliveryError.destinationMissing }
    try withWritableDestination(destination) {}
  }

  private func withWritableDestination(_ destination: URL, perform: () throws -> Void) throws {
    let scoped = destination.startAccessingSecurityScopedResource()
    defer { if scoped { destination.stopAccessingSecurityScopedResource() } }
    guard Self.isInsideVault(destination) else { throw ObsidianDeliveryError.destinationUnavailable }
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: destination.path, isDirectory: &isDirectory),
      isDirectory.boolValue, FileManager.default.isWritableFile(atPath: destination.path)
    else { throw ObsidianDeliveryError.destinationUnavailable }
    try perform()
  }
}

private enum ObsidianFileWriter {
  static func write(_ markdown: String, to directory: URL, at date: Date) throws {
    let fm = FileManager.default
    let temporary = directory.appendingPathComponent(".pomelo-\(UUID().uuidString).tmp")
    guard fm.createFile(atPath: temporary.path, contents: nil) else {
      throw CocoaError(.fileWriteUnknown)
    }
    defer { try? fm.removeItem(at: temporary) }
    let handle = try FileHandle(forWritingTo: temporary)
    do {
      try handle.write(contentsOf: Data(markdown.utf8))
      try handle.synchronize()
      try handle.close()
    } catch {
      try? handle.close()
      throw error
    }
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = .current
    formatter.dateFormat = "yyyy-MM-dd HH-mm"
    let baseName = formatter.string(from: date)
    // Hard-link the complete file into place. link(2) fails if the target already exists.
    for number in 1...10_000 {
      let suffix = number == 1 ? "" : " (\(number))"
      let target = directory.appendingPathComponent("\(baseName)\(suffix).md")
      if Darwin.link(temporary.path, target.path) == 0 { return }
      if errno != EEXIST { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }
    throw CocoaError(.fileWriteFileExists)
  }
}
