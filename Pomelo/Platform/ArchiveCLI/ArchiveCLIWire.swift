import Darwin
import Foundation

struct ArchiveCLIRequest: Codable, Equatable, Sendable {
  var version = 1
  var command: String
  var id: UUID?
  var text: String?
  var from: String?
  var through: String?
  var destination: String?
  var status: String?
  var limit: Int?
  var cursor: String?
}

struct ArchiveCLIRecord: Codable, Sendable {
  let id: UUID
  let createdAt: String
  let destination: String?
  let status: String
  let markdown: String

  func encode(to encoder: Encoder) throws {
    var fields = encoder.container(keyedBy: CodingKeys.self)
    try fields.encode(id, forKey: .id)
    try fields.encode(createdAt, forKey: .createdAt)
    try fields.encode(destination, forKey: .destination)
    try fields.encode(status, forKey: .status)
    try fields.encode(markdown, forKey: .markdown)
  }
}

struct ArchiveCLIResponse: Codable, Sendable {
  var items: [ArchiveCLIRecord]?
  var nextCursor: String?
  var record: ArchiveCLIRecord?
  var error: ArchiveCLIError?
}

struct ArchiveCLIError: Codable, Error, Sendable {
  let code: String

  var exitCode: Int32 {
    switch code {
    case "invalid_arguments": 2
    case "unauthorized": 3
    case "not_found": 4
    case "unavailable": 5
    default: 6
    }
  }
}

enum ArchiveCLISocket {
  static let requestLimit = 64 * 1024
  static let responseLimit = 64 * 1024 * 1024

  static var directory: String { "/private/tmp/pomelo-archive-\(geteuid())" }
  static var path: String { directory + "/archive.sock" }

  static func withAddress<T>(path: String, _ perform: (UnsafePointer<sockaddr>, socklen_t) -> T) throws -> T {
    var address = sockaddr_un()
    let utf8 = Array(path.utf8CString)
    let capacity = MemoryLayout.size(ofValue: address.sun_path)
    guard utf8.count <= capacity else { throw ArchiveCLIError(code: "unavailable") }
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    withUnsafeMutableBytes(of: &address.sun_path) { target in
      target.copyBytes(from: utf8.map { UInt8(bitPattern: $0) })
    }
    let length = socklen_t(address.sun_len)
    return withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        perform($0, length)
      }
    }
  }

  static func configure(_ fd: Int32) {
    var enabled: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size))
    var timeout = timeval(tv_sec: 10, tv_usec: 0)
    for option in [SO_RCVTIMEO, SO_SNDTIMEO] {
      setsockopt(fd, SOL_SOCKET, option, &timeout, socklen_t(MemoryLayout<timeval>.size))
    }
    _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
  }

  static func read(_ fd: Int32, limit: Int) throws -> Data {
    var result = Data()
    var buffer = [UInt8](repeating: 0, count: 16 * 1024)
    while true {
      let count = buffer.withUnsafeMutableBytes { recv(fd, $0.baseAddress, $0.count, 0) }
      if count == 0 { return result }
      if count < 0, errno == EINTR { continue }
      guard count > 0, result.count <= limit - count else {
        throw ArchiveCLIError(code: "invalid_arguments")
      }
      result.append(contentsOf: buffer.prefix(count))
    }
  }

  static func write(_ data: Data, to fd: Int32) throws {
    try data.withUnsafeBytes { buffer in
      var offset = 0
      while offset < buffer.count {
        let written = send(fd, buffer.baseAddress?.advanced(by: offset), buffer.count - offset, 0)
        if written < 0, errno == EINTR { continue }
        guard written > 0 else { throw ArchiveCLIError(code: "unavailable") }
        offset += written
      }
    }
  }

  static func ownedPeer(_ fd: Int32) -> Bool {
    var uid: uid_t = 0
    var gid: gid_t = 0
    return getpeereid(fd, &uid, &gid) == 0 && uid == geteuid()
  }

  static func privateDirectory(_ path: String) -> Bool {
    var info = stat()
    return lstat(path, &info) == 0 && info.st_uid == geteuid()
      && info.st_mode & S_IFMT == S_IFDIR && info.st_mode & 0o777 == 0o700
  }
}
