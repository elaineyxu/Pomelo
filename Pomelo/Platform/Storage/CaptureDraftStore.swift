import Darwin
import Foundation

enum CaptureStorageError: LocalizedError, Equatable {
  case unreadable, unsupportedVersion, stale, invalidSnapshot
  var errorDescription: String? {
    switch self {
    case .unreadable: L10n.text("draft.unreadable")
    case .unsupportedVersion: L10n.text("draft.newer_version")
    case .stale: L10n.text("draft.stale")
    case .invalidSnapshot: L10n.text("draft.invalid")
    }
  }
}

enum CaptureAtomicFile {
  static func isMissing(_ error: Error) -> Bool {
    let value = error as NSError
    return
      (value.domain == NSCocoaErrorDomain
      && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(value.code))
      || (value.domain == NSPOSIXErrorDomain && value.code == Int(ENOENT))
  }
  static func write<T: Encodable>(_ value: T, to url: URL) throws {
    let directory = url.deletingLastPathComponent()
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    let data = try JSONEncoder().encode(value)
    let temporary = directory.appendingPathComponent(".\(UUID().uuidString).tmp")
    defer { try? FileManager.default.removeItem(at: temporary) }
    guard
      FileManager.default.createFile(
        atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600])
    else { throw CocoaError(.fileWriteUnknown) }
    let handle = try FileHandle(forWritingTo: temporary)
    do {
      try handle.synchronize()
      try handle.close()
    } catch {
      try? handle.close()
      throw error
    }
    guard Darwin.rename(temporary.path, url.path) == 0 else {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
  }
}

actor CaptureDraftStore {
  private struct SchemaHeader: Decodable { var schemaVersion: Int }
  enum Stage: Sendable { case snapshot, control, cleanup }
  struct Loaded: Sendable {
    var snapshot: CaptureSnapshot
    var recovered: Bool
    var cleanupPending = false
  }
  struct Receipt: Sendable {
    var revision: UInt64
    var cleanupPending: Bool
  }
  private struct Reference: Codable, Equatable {
    var revision: UInt64
    var fileName: String?
  }
  private struct Control: Codable {
    var schemaVersion = 1
    var generationID: UUID
    var draftID: UUID
    var head: Reference
    var previous: Reference?
  }
  let root: URL
  private let fault: (@Sendable (Stage) throws -> Void)?
  private var control: Control?
  private var lastGood: Reference?
  private var controlURL: URL { root.appendingPathComponent("capture-draft.json") }

  init(root: URL, fault: (@Sendable (Stage) throws -> Void)? = nil) {
    self.root = root
    self.fault = fault
  }

  func load() throws -> Loaded {
    let fm = FileManager.default
    let data: Data
    do { data = try Data(contentsOf: controlURL) } catch {
      guard CaptureAtomicFile.isMissing(error) else { throw CaptureStorageError.unreadable }
      let snapshots = root.appendingPathComponent("capture-drafts")
      let residual: [String]
      do { residual = try fm.contentsOfDirectory(atPath: snapshots.path) } catch {
        guard CaptureAtomicFile.isMissing(error) else { throw CaptureStorageError.unreadable }
        residual = []
      }
      guard residual.isEmpty else { throw CaptureStorageError.unreadable }
      let initial = Control(
        generationID: UUID(), draftID: UUID(), head: Reference(revision: 0, fileName: nil))
      try CaptureAtomicFile.write(initial, to: controlURL)
      control = initial
      lastGood = initial.head
      return Loaded(snapshot: try read(initial.head, using: initial), recovered: false)
    }
    let stored: Control
    do { stored = try JSONDecoder().decode(Control.self, from: data) } catch {
      throw CaptureStorageError.unreadable
    }
    guard stored.schemaVersion == 1 else { throw CaptureStorageError.unsupportedVersion }
    control = stored
    do {
      let snapshot = try read(stored.head, using: stored)
      lastGood = stored.head
      return Loaded(snapshot: snapshot, recovered: false, cleanupPending: !cleanup(stored))
    } catch {
      if error as? CaptureStorageError == .unsupportedVersion {
        throw CaptureStorageError.unsupportedVersion
      }
      guard
        error is DecodingError || error as? CaptureStorageError == .invalidSnapshot
          || CaptureAtomicFile.isMissing(error)
      else { throw CaptureStorageError.unreadable }
      guard let previous = stored.previous, previous.revision < stored.head.revision,
        var snapshot = try? read(previous, using: stored)
      else { throw CaptureStorageError.unreadable }
      lastGood = previous
      // Keep the high-water revision even when content is recovered from the previous snapshot.
      snapshot.revision = stored.head.revision
      return Loaded(snapshot: snapshot, recovered: true, cleanupPending: !cleanup(stored))
    }
  }

  func retryCleanup() -> Bool { control.map(cleanup) ?? true }

  func save(_ snapshot: CaptureSnapshot) throws -> Receipt {
    guard let current = control else { throw CaptureStorageError.unreadable }
    guard snapshot.schemaVersion == 1, !snapshot.document.blocks.isEmpty else {
      throw CaptureStorageError.invalidSnapshot
    }
    guard snapshot.draftID == current.draftID, snapshot.revision >= current.head.revision else {
      throw CaptureStorageError.stale
    }
    if snapshot.revision == current.head.revision {
      guard snapshot.generationID == current.generationID,
        let existing = try? read(current.head, using: current),
        existing.document == snapshot.document
          || (existing.document.isEmpty && snapshot.document.isEmpty)
      else { throw CaptureStorageError.stale }
      return Receipt(revision: snapshot.revision, cleanupPending: !cleanup(current))
    }
    guard snapshot.generationID == current.generationID || snapshot.document.isEmpty else {
      throw CaptureStorageError.stale
    }
    let reference = Reference(
      revision: snapshot.revision,
      fileName: snapshot.document.isEmpty ? nil : "\(snapshot.revision).json")
    let next = Control(
      generationID: snapshot.generationID, draftID: snapshot.draftID,
      head: reference, previous: snapshot.document.isEmpty ? nil : lastGood)
    if let fileName = reference.fileName {
      try fault?(.snapshot)
      try CaptureAtomicFile.write(
        snapshot, to: snapshotURL(fileName, generation: next.generationID))
    }
    try fault?(.control)
    try CaptureAtomicFile.write(next, to: controlURL)
    control = next
    lastGood = next.head
    return Receipt(revision: snapshot.revision, cleanupPending: !cleanup(next))
  }

  private func read(_ reference: Reference, using control: Control) throws -> CaptureSnapshot {
    guard let fileName = reference.fileName else {
      return CaptureSnapshot(
        generationID: control.generationID, draftID: control.draftID,
        revision: reference.revision, document: CaptureDocument())
    }
    guard fileName == "\(reference.revision).json" else {
      throw CaptureStorageError.invalidSnapshot
    }
    let data = try Data(contentsOf: snapshotURL(fileName, generation: control.generationID))
    guard try JSONDecoder().decode(SchemaHeader.self, from: data).schemaVersion == 1
    else { throw CaptureStorageError.unsupportedVersion }
    let snapshot = try JSONDecoder().decode(CaptureSnapshot.self, from: data)
    guard snapshot.schemaVersion == 1, snapshot.generationID == control.generationID,
      snapshot.draftID == control.draftID, snapshot.revision == reference.revision,
      !snapshot.document.blocks.isEmpty,
      snapshot.document.blocks.allSatisfy({ !$0.text.contains("\n") && $0.ordinal > 0 })
    else { throw CaptureStorageError.invalidSnapshot }
    return snapshot
  }

  private func snapshotURL(_ fileName: String, generation: UUID) -> URL {
    root.appendingPathComponent("capture-drafts").appendingPathComponent(generation.uuidString)
      .appendingPathComponent(fileName)
  }

  private func cleanup(_ current: Control) -> Bool {
    do {
      try fault?(.cleanup)
      let base = root.appendingPathComponent("capture-drafts")
      guard FileManager.default.fileExists(atPath: base.path) else { return true }
      let keep = Set([current.head.fileName, current.previous?.fileName].compactMap { $0 })
      for directory in try FileManager.default.contentsOfDirectory(
        at: base, includingPropertiesForKeys: nil)
      {
        guard UUID(uuidString: directory.lastPathComponent) != nil else { continue }
        if directory.lastPathComponent != current.generationID.uuidString {
          try FileManager.default.removeItem(at: directory)
        } else {
          for file in try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)
          where !keep.contains(file.lastPathComponent) {
            try FileManager.default.removeItem(at: file)
          }
        }
      }
      return true
    } catch { return false }
  }
}
