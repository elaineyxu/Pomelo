import Darwin
import Foundation

@MainActor
final class ArchiveCLIService {
  private let store: CaptureArchiveStore
  private let path: String
  private var listener: DispatchSourceRead?
  private var active: [Int32: Task<Void, Never>] = [:]
  private(set) var authorized = false

  init(store: CaptureArchiveStore, path: String = ArchiveCLISocket.path) {
    self.store = store
    self.path = path
  }

  func start() throws {
    guard listener == nil else { return }
    let directory = (path as NSString).deletingLastPathComponent
    guard mkdir(directory, 0o700) == 0 || errno == EEXIST,
      ArchiveCLISocket.privateDirectory(directory)
    else { throw ArchiveCLIError(code: "unavailable") }

    let lock = open(directory + "/server.lock", O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_RDWR, 0o600)
    guard lock >= 0 else { throw ArchiveCLIError(code: "unavailable") }
    guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
      close(lock)
      throw ArchiveCLIError(code: "unavailable")
    }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else {
      close(lock)
      throw ArchiveCLIError(code: "unavailable")
    }

    do {
      var existing = stat()
      if lstat(path, &existing) == 0 {
        guard existing.st_uid == geteuid(), existing.st_mode & S_IFMT == S_IFSOCK,
          unlink(path) == 0
        else { throw ArchiveCLIError(code: "unavailable") }
      }
      ArchiveCLISocket.configure(fd)
      guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0,
        try ArchiveCLISocket.withAddress(path: path, { bind(fd, $0, $1) }) == 0,
        chmod(path, 0o600) == 0, listen(fd, 8) == 0
      else { throw ArchiveCLIError(code: "unavailable") }
    } catch {
      close(fd)
      close(lock)
      throw error
    }

    let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
    source.setEventHandler { [weak self] in
      MainActor.assumeIsolated { self?.acceptConnection(on: fd) }
    }
    source.setCancelHandler { [path] in
      unlink(path)
      close(fd)
      close(lock)
    }
    listener = source
    source.resume()
  }

  func setAuthorized(_ enabled: Bool) {
    authorized = enabled
    if !enabled {
      for (fd, task) in active {
        task.cancel()
        shutdown(fd, SHUT_RDWR)
      }
    }
  }

  func stop() {
    setAuthorized(false)
    listener?.cancel()
    listener = nil
  }

  private func acceptConnection(on listener: Int32) {
    let fd = accept(listener, nil, nil)
    guard fd >= 0 else { return }
    guard ArchiveCLISocket.ownedPeer(fd), active.count < 4 else {
      close(fd)
      return
    }
    guard fcntl(fd, F_SETFL, 0) == 0 else {
      close(fd)
      return
    }
    ArchiveCLISocket.configure(fd)
    let canRead = authorized
    active[fd] = Task.detached(priority: .utility) { [weak self, store] in
      let response: ArchiveCLIResponse
      do {
        let data = try ArchiveCLISocket.read(fd, limit: ArchiveCLISocket.requestLimit)
        guard canRead else { throw ArchiveCLIError(code: "unauthorized") }
        let request: ArchiveCLIRequest
        do { request = try JSONDecoder().decode(ArchiveCLIRequest.self, from: data) }
        catch { throw ArchiveCLIError(code: "invalid_arguments") }
        try Task.checkCancellation()
        response = try await ArchiveCLIQuery.handle(request, store: store)
      } catch {
        response = ArchiveCLIResponse(error: (error as? ArchiveCLIError) ?? ArchiveCLIError(code: "read_failed"))
      }
      if !Task.isCancelled {
        let data = try? JSONEncoder().encode(response)
        if let data, data.count <= ArchiveCLISocket.responseLimit {
          try? ArchiveCLISocket.write(data, to: fd)
        } else if let failure = try? JSONEncoder().encode(ArchiveCLIResponse(
          error: ArchiveCLIError(code: "read_failed")
        )) {
          try? ArchiveCLISocket.write(failure, to: fd)
        }
      }
      if let self { await self.finish(fd) } else { close(fd) }
    }
  }

  private func finish(_ fd: Int32) {
    active.removeValue(forKey: fd)
    close(fd)
  }
}

enum ArchiveCLIQuery {
  private struct Cursor: Codable {
    var request: ArchiveCLIRequest
    var date: Date
    var id: UUID
    var timeZone: String
  }

  static func handle(_ request: ArchiveCLIRequest, store: CaptureArchiveStore) async throws -> ArchiveCLIResponse {
    let invalid = ArchiveCLIError(code: "invalid_arguments")
    guard request.version == 1, ["get", "list", "search"].contains(request.command),
      (1...100).contains(request.limit ?? 50)
    else { throw invalid }

    var scope = request
    scope.cursor = nil
    if request.command != "search" {
      guard request.text == nil, request.from == nil, request.through == nil,
        request.destination == nil, request.status == nil
      else { throw invalid }
    }
    if request.command == "get" {
      guard let id = request.id, request.cursor == nil, request.limit == nil else { throw invalid }
      guard let entry = try await store.entry(id: id) else { throw ArchiveCLIError(code: "not_found") }
      return ArchiveCLIResponse(record: record(entry))
    }
    guard request.id == nil else { throw invalid }

    let calendar = Calendar.current
    var query = CaptureArchiveQuery(text: request.text ?? "")
    if let from = request.from { query.from = try day(from, calendar: calendar) }
    if let to = request.through {
      let end = try day(to, calendar: calendar)
      query.before = calendar.date(byAdding: .day, value: 1, to: end)
      if let from = query.from, from > end { throw invalid }
    }
    if let destination = request.destination {
      if destination == "none" { query.destination = .none }
      else if let target = CaptureDestination(rawValue: destination) { query.destination = .specific(target) }
      else { throw invalid }
    }
    if let status = request.status {
      guard let value = CaptureArchiveEntry.Status(rawValue: status) else { throw invalid }
      query.status = value
    }

    scope.text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
    scope.limit = request.limit ?? 50
    let zone = calendar.timeZone.identifier
    var cursor: CaptureArchiveStore.Cursor?
    if let token = request.cursor {
      guard let data = Data(base64Encoded: token),
        let decoded = try? JSONDecoder().decode(Cursor.self, from: data),
        decoded.request == scope, decoded.timeZone == zone
      else { throw invalid }
      cursor = .init(date: decoded.date, id: decoded.id)
    }
    let page = try await store.page(query: query, after: cursor, limit: scope.limit ?? 50)
    let next = try page.next.map {
      try JSONEncoder().encode(Cursor(request: scope, date: $0.date, id: $0.id, timeZone: zone))
        .base64EncodedString()
    }
    return ArchiveCLIResponse(items: page.entries.map(record), nextCursor: next)
  }

  private static func day(_ value: String, calendar: Calendar) throws -> Date {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = calendar.timeZone
    formatter.dateFormat = "yyyy-MM-dd"
    guard let date = formatter.date(from: value), formatter.string(from: date) == value
    else { throw ArchiveCLIError(code: "invalid_arguments") }
    return calendar.startOfDay(for: date)
  }

  private static func record(_ entry: CaptureArchiveEntry) -> ArchiveCLIRecord {
    ArchiveCLIRecord(id: entry.id, createdAt: entry.date.ISO8601Format(),
      destination: entry.destination?.rawValue, status: entry.status.rawValue, markdown: entry.markdown)
  }
}
