import Darwin
import Foundation
import SQLite3

struct CaptureArchiveQuery: Equatable, Sendable {
  enum Destination: Hashable, Sendable {
    case any, none, specific(CaptureDestination)
  }

  var text = ""
  var from: Date?
  var before: Date?
  var destination: Destination = .any
  var status: CaptureArchiveEntry.Status?

  private static func foldASCII(_ text: String) -> String {
    String(decoding: text.utf8.map { (65...90).contains($0) ? $0 + 32 : $0 }, as: UTF8.self)
  }

  fileprivate var bodyMatches: (CaptureArchiveEntry) -> Bool {
    let needle = Self.foldASCII(text.trimmingCharacters(in: .whitespacesAndNewlines))
    return { entry in
      needle.isEmpty || Self.foldASCII(entry.document.text).range(of: needle, options: .literal) != nil
    }
  }
}

enum CaptureArchiveExportFormat: String, CaseIterable, Sendable {
  case markdown, csv

  var fileExtension: String { self == .markdown ? "md" : "csv" }

  fileprivate func encode(_ entry: CaptureArchiveEntry, single: Bool) -> String {
    switch self {
    case .markdown:
      if single { return entry.markdown }
      return """
        ## \(entry.date.ISO8601Format())

        ID: \(entry.id.uuidString)
        Destination: \(entry.destination?.rawValue ?? "—")

        \(entry.markdown)
        """
    case .csv:
      let body = entry.markdown
      let significant = body.drop(while: { $0.isWhitespace })
      let formula = significant.first.map { "=+-@＝＋－＠".contains($0) } ?? false
      let cells = [entry.id.uuidString, entry.date.ISO8601Format(),
        entry.destination?.rawValue ?? "", formula ? "'" + body : body]
      return cells.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        .joined(separator: ",") + "\r\n"
    }
  }
}

enum CaptureArchiveExportScope: Sendable {
  case results(CaptureArchiveQuery)
  case selected(Set<UUID>, CaptureArchiveQuery)
  case single(UUID)
}

actor CaptureArchiveStore {
  struct Cursor: Sendable {
    let date: Date
    let id: UUID

    init(_ entry: CaptureArchiveEntry) {
      self.init(date: entry.date, id: entry.id)
    }

    init(date: Date, id: UUID) {
      self.date = date
      self.id = id
    }
  }

  struct Page: Sendable {
    let entries: [CaptureArchiveEntry]
    let next: Cursor?
  }

  let url: URL
  private var connection: ArchiveConnection?

  init(root: URL) {
    url = root.appendingPathComponent("capture-archive.sqlite3")
  }

  func page(query: CaptureArchiveQuery = .init(), after cursor: Cursor? = nil,
    limit: Int = 50
  ) throws -> Page {
    let database = try open()
    let limit = max(1, min(limit, 100))
    var entries: [CaptureArchiveEntry] = []
    try database.scan(query: query, after: cursor) { entry in
      entries.append(entry)
      return entries.count <= limit
    }
    guard entries.count > limit else { return Page(entries: entries, next: nil) }
    entries.removeLast()
    return Page(entries: entries, next: entries.last.map(Cursor.init))
  }

  func matchingIDs(query: CaptureArchiveQuery) throws -> Set<UUID> {
    var ids: Set<UUID> = []
    try open().scan(query: query) { entry in
      ids.insert(entry.id)
      return true
    }
    return ids
  }

  func entry(id: UUID) throws -> CaptureArchiveEntry? {
    try open().entry(id: id)
  }

  func record(_ document: CaptureDocument, generation: UUID, destination: CaptureDestination?,
    status: CaptureArchiveEntry.Status
  ) throws -> CaptureArchiveEntry {
    let database = try open()
    return try database.transaction {
      let siblings = try database.entries("""
        SELECT \(ArchiveConnection.columns) FROM captures
        WHERE generation_id = ? ORDER BY created_at DESC, id DESC
        """, [.text(generation.uuidString)])
      let matching = siblings.first { $0.document == document }
      if status == .draft, let matching { return matching }
      let current = matching ?? siblings.first { $0.status == .draft || $0.status == .interrupted }
      let entry = CaptureArchiveEntry(id: current?.id ?? UUID(), date: current?.date ?? .now,
        generationID: generation, document: document, destination: destination, status: status)
      try database.insert(entry, replacing: current != nil)
      return entry
    }
  }

  func recordDelivery(_ id: UUID, destination: CaptureDestination,
    status: CaptureArchiveEntry.Status
  ) throws -> CaptureArchiveEntry {
    let database = try open()
    return try database.transaction {
      try database.execute("UPDATE captures SET destination = ?, status = ? WHERE id = ?",
        [.text(destination.rawValue), .text(status.rawValue), .text(id.uuidString)])
      guard let entry = try database.entry(id: id) else { throw ArchiveStorageError.missingEntry }
      return entry
    }
  }

  func exportMarkdown(to destination: URL, entryID: UUID? = nil) async throws {
    _ = try open()
    let databaseURL = url
    // A separate read connection keeps the export snapshot stable while captures continue.
    try await Task.detached(priority: .utility) {
      let database = try ArchiveConnection(url: databaseURL, readOnly: true)
      try database.exportMarkdown(to: destination, entryID: entryID)
    }.value
  }

  func export(to destination: URL, format: CaptureArchiveExportFormat,
    scope: CaptureArchiveExportScope
  ) async throws {
    _ = try open()
    let databaseURL = url
    let task = Task.detached(priority: .utility) {
      let database = try ArchiveConnection(url: databaseURL, readOnly: true)
      try database.export(to: destination, format: format, scope: scope)
    }
    try await withTaskCancellationHandler {
      try await task.value
    } onCancel: {
      task.cancel()
    }
  }

  private func open() throws -> ArchiveConnection {
    if let connection { return connection }
    let root = url.deletingLastPathComponent()
    let files = FileManager.default
    try files.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
    let database = try ArchiveConnection(url: url)
    try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    let version = try database.schemaVersion()
    guard version == 0 || version == 1 else { throw ArchiveStorageError.unsupportedVersion }
    try database.execute("PRAGMA journal_mode = WAL")
    try database.execute("PRAGMA synchronous = FULL")
    if version == 0 {
      try database.transaction {
        switch try database.schemaVersion() {
        case 1: break
        case 0:
          try database.execute("""
            CREATE TABLE captures (
              id TEXT PRIMARY KEY NOT NULL,
              created_at REAL NOT NULL,
              generation_id TEXT NOT NULL,
              document BLOB NOT NULL,
              destination TEXT,
              status TEXT NOT NULL
            )
            """)
          try database.execute("CREATE INDEX captures_date ON captures(created_at DESC, id DESC)")
          try database.execute("""
            CREATE INDEX captures_generation ON captures(generation_id, created_at DESC, id DESC)
            """)
          for entry in try Self.legacyEntries(root: root) { try database.insert(entry) }
          // Schema version 1 also marks a completed import, including an empty history.
          try database.execute("PRAGMA user_version = 1")
        default: throw ArchiveStorageError.unsupportedVersion
        }
      }
    }
    connection = database
    return database
  }

  private static func legacyEntries(root: URL) throws -> [CaptureArchiveEntry] {
    do {
      let data = try Data(contentsOf: root.appendingPathComponent("capture-archive.json"))
      return try JSONDecoder().decode([CaptureArchiveEntry].self, from: data)
    } catch where CaptureAtomicFile.isMissing(error) {
      do {
        let data = try Data(contentsOf: root.appendingPathComponent("backup-inbox.json"))
        return try JSONDecoder().decode([LegacyCaptureBackup].self, from: data).map(\.archiveEntry)
      } catch where CaptureAtomicFile.isMissing(error) { return [] }
    }
  }
}

private enum ArchiveStorageError: Error {
  case sqlite(Int32, String)
  case invalidRecord
  case missingEntry
  case unsupportedVersion
}

private enum ArchiveValue {
  case text(String), real(Double), integer(Int), blob(Data), null

  func bind(to statement: OpaquePointer, at index: Int32) -> Int32 {
    // SQLite must copy values; Swift releases the temporary byte buffers after binding.
    let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    switch self {
    case .text(let value): return sqlite3_bind_text(statement, index, value, -1, transient)
    case .real(let value): return sqlite3_bind_double(statement, index, value)
    case .integer(let value): return sqlite3_bind_int64(statement, index, Int64(value))
    case .blob(let data):
      return data.withUnsafeBytes { bytes in
        sqlite3_bind_blob64(statement, index, bytes.baseAddress, UInt64(bytes.count), transient)
      }
    case .null: return sqlite3_bind_null(statement, index)
    }
  }
}

private final class ArchiveConnection {
  static let columns = "id, created_at, generation_id, document, destination, status"
  private let handle: OpaquePointer

  init(url: URL, readOnly: Bool = false) throws {
    var handle: OpaquePointer?
    let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
    let result = sqlite3_open_v2(url.path, &handle, flags, nil)
    guard result == SQLITE_OK, let handle else {
      let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "Could not open archive"
      if let handle { sqlite3_close(handle) }
      throw ArchiveStorageError.sqlite(result, message)
    }
    self.handle = handle
    sqlite3_busy_timeout(handle, 2_000)
  }

  deinit { sqlite3_close(handle) }

  func transaction<T>(_ work: () throws -> T) throws -> T {
    try execute("BEGIN IMMEDIATE")
    do {
      let result = try work()
      try execute("COMMIT")
      return result
    } catch {
      try? execute("ROLLBACK")
      throw error
    }
  }

  func schemaVersion() throws -> Int32 {
    try withStatement("PRAGMA user_version", []) { statement in
      guard try next(statement) else { throw ArchiveStorageError.invalidRecord }
      return sqlite3_column_int(statement, 0)
    }
  }

  func execute(_ sql: String, _ bindings: [ArchiveValue] = []) throws {
    try withStatement(sql, bindings) { statement in
      while try next(statement) {}
    }
  }

  func entries(_ sql: String, _ bindings: [ArchiveValue]) throws -> [CaptureArchiveEntry] {
    try withStatement(sql, bindings) { statement in
      var entries: [CaptureArchiveEntry] = []
      while try next(statement) { entries.append(try decode(statement)) }
      return entries
    }
  }

  func entry(id: UUID) throws -> CaptureArchiveEntry? {
    try entries("SELECT \(Self.columns) FROM captures WHERE id = ?", [.text(id.uuidString)]).first
  }

  func insert(_ entry: CaptureArchiveEntry, replacing: Bool = false) throws {
    let update = replacing
      ? "ON CONFLICT(id) DO UPDATE SET document = excluded.document, destination = excluded.destination, status = excluded.status"
      : ""
    try execute("INSERT INTO captures (\(Self.columns)) VALUES (?, ?, ?, ?, ?, ?) \(update)", [
      .text(entry.id.uuidString), .real(entry.date.timeIntervalSinceReferenceDate), .text(entry.generationID.uuidString),
      .blob(try JSONEncoder().encode(entry.document)), entry.destination.map { .text($0.rawValue) } ?? .null,
      .text(entry.status.rawValue)
    ])
  }

  func scan(query: CaptureArchiveQuery, after cursor: CaptureArchiveStore.Cursor? = nil,
    visit: (CaptureArchiveEntry) throws -> Bool
  ) throws {
    var clauses: [String] = []
    var values: [ArchiveValue] = []
    if let cursor {
      clauses.append("(created_at, id) < (?, ?)")
      values += [.real(cursor.date.timeIntervalSinceReferenceDate), .text(cursor.id.uuidString)]
    }
    if let from = query.from {
      clauses.append("created_at >= ?")
      values.append(.real(from.timeIntervalSinceReferenceDate))
    }
    if let before = query.before {
      clauses.append("created_at < ?")
      values.append(.real(before.timeIntervalSinceReferenceDate))
    }
    switch query.destination {
    case .any: break
    case .none: clauses.append("destination IS NULL")
    case .specific(let destination):
      clauses.append("destination = ?")
      values.append(.text(destination.rawValue))
    }
    if let status = query.status {
      clauses.append("status = ?")
      values.append(.text(status.rawValue))
    }
    let filter = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
    let matches = query.bodyMatches
    try withStatement(
      "SELECT \(Self.columns) FROM captures \(filter) ORDER BY created_at DESC, id DESC", values
    ) { statement in
      while try next(statement) {
        try Task.checkCancellation()
        let entry = try decode(statement)
        if matches(entry), try !visit(entry) { break }
      }
    }
  }

  func exportMarkdown(to url: URL, entryID: UUID?) throws {
    try writeExport(to: url) { file in
      let filter = entryID == nil ? "" : "WHERE id = ?"
      let bindings = entryID.map { [ArchiveValue.text($0.uuidString)] } ?? []
      try withStatement(
        "SELECT \(Self.columns) FROM captures \(filter) ORDER BY created_at DESC, id DESC", bindings
      ) { statement in
        var first = true
        while try next(statement) {
          let entry = try decode(statement)
          if !first { try file.write(contentsOf: Data("\n\n---\n\n".utf8)) }
          let text = entryID == nil ? entry.markdownSection : entry.markdown
          try file.write(contentsOf: Data(text.utf8))
          first = false
        }
        if entryID != nil, first { throw ArchiveStorageError.missingEntry }
      }
    }
  }

  func export(to url: URL, format: CaptureArchiveExportFormat, scope: CaptureArchiveExportScope) throws {
    try writeExport(to: url) { file in
      if format == .csv {
        try file.write(contentsOf: Data("id,created_at,destination,body\r\n".utf8))
      }
      if case .single(let id) = scope {
        guard let entry = try entry(id: id) else { throw ArchiveStorageError.missingEntry }
        try file.write(contentsOf: Data(format.encode(entry, single: true).utf8))
        return
      }

      let query: CaptureArchiveQuery
      var remaining: Set<UUID>?
      switch scope {
      case .results(let conditions): query = conditions
      case .selected(let ids, let conditions):
        query = conditions
        remaining = ids
      case .single: return
      }

      var wroteRecord = false
      try scan(query: query) { entry in
        if remaining != nil, remaining?.remove(entry.id) == nil { return true }
        if wroteRecord, format == .markdown {
          try file.write(contentsOf: Data("\n\n---\n\n".utf8))
        }
        try file.write(contentsOf: Data(format.encode(entry, single: false).utf8))
        wroteRecord = true
        return remaining?.isEmpty != true
      }
      guard wroteRecord, remaining?.isEmpty != false else { throw ArchiveStorageError.missingEntry }
    }
  }

  private func writeExport(to url: URL, write: (FileHandle) throws -> Void) throws {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let files = FileManager.default
    let temporary = url.deletingLastPathComponent().appendingPathComponent(".pomelo-\(UUID()).tmp")
    guard files.createFile(atPath: temporary.path, contents: nil, attributes: [.posixPermissions: 0o600])
    else { throw CocoaError(.fileWriteUnknown) }
    defer { try? files.removeItem(at: temporary) }
    let file = try FileHandle(forWritingTo: temporary)
    defer { try? file.close() }
    try write(file)
    try Task.checkCancellation()
    try file.synchronize()
    try file.close()
    guard Darwin.rename(temporary.path, url.path) == 0 else {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
  }

  private func withStatement<T>(_ sql: String, _ bindings: [ArchiveValue],
    _ work: (OpaquePointer) throws -> T
  ) throws -> T {
    var prepared: OpaquePointer?
    let result = sqlite3_prepare_v2(handle, sql, -1, &prepared, nil)
    guard result == SQLITE_OK, let statement = prepared else { throw error(result) }
    defer { sqlite3_finalize(statement) }
    for (index, value) in bindings.enumerated() {
      let result = value.bind(to: statement, at: Int32(index + 1))
      guard result == SQLITE_OK else { throw error(result) }
    }
    return try work(statement)
  }

  private func next(_ statement: OpaquePointer) throws -> Bool {
    let result = sqlite3_step(statement)
    switch result {
    case SQLITE_ROW: return true
    case SQLITE_DONE: return false
    default: throw error(result)
    }
  }

  private func decode(_ statement: OpaquePointer) throws -> CaptureArchiveEntry {
    func text(_ index: Int32) -> String? {
      sqlite3_column_text(statement, index).map { String(cString: $0) }
    }
    guard let id = text(0).flatMap(UUID.init(uuidString:)),
      let generation = text(2).flatMap(UUID.init(uuidString:)),
      let bytes = sqlite3_column_blob(statement, 3),
      let status = text(5).flatMap(CaptureArchiveEntry.Status.init(rawValue:))
    else { throw ArchiveStorageError.invalidRecord }
    let rawDestination = text(4)
    let destination = rawDestination.flatMap(CaptureDestination.init(rawValue:))
    guard rawDestination == nil || destination != nil else { throw ArchiveStorageError.invalidRecord }
    let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 3)))
    return CaptureArchiveEntry(id: id, date: Date(timeIntervalSinceReferenceDate: sqlite3_column_double(statement, 1)),
      generationID: generation, document: try JSONDecoder().decode(CaptureDocument.self, from: data),
      destination: destination, status: status)
  }

  private func error(_ code: Int32) -> ArchiveStorageError {
    .sqlite(code, String(cString: sqlite3_errmsg(handle)))
  }
}
