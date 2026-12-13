import Darwin
import Foundation

let help = """
Usage: pomelo list [--limit N] [--cursor TOKEN]
       pomelo search [--query TEXT] [--from YYYY-MM-DD] [--to YYYY-MM-DD]
                     [--destination obsidian|notes|todoist|none]
                     [--status draft|interrupted|pending|sent|failed] [--limit N] [--cursor TOKEN]
       pomelo get ID

Keep Pomelo running and enable CLI access in Archive settings. Reads return JSON.
Example: pomelo search --query 'weekly notes' --limit 20
"""

func parse(_ args: [String]) throws -> ArchiveCLIRequest {
  guard let command = args.first, ["list", "search", "get"].contains(command) else {
    throw ArchiveCLIError(code: "invalid_arguments")
  }
  var request = ArchiveCLIRequest(command: command)
  if command == "get" {
    guard args.count == 2, let id = UUID(uuidString: args[1]) else {
      throw ArchiveCLIError(code: "invalid_arguments")
    }
    request.id = id
    return request
  }
  var options = Set<String>()
  var index = 1
  while index < args.count {
    let key = args[index]
    guard index + 1 < args.count, options.insert(key).inserted else {
      throw ArchiveCLIError(code: "invalid_arguments")
    }
    let value = args[index + 1]
    switch key {
    case "--limit":
      guard let limit = Int(value), (1...100).contains(limit) else {
        throw ArchiveCLIError(code: "invalid_arguments")
      }
      request.limit = limit
    case "--cursor": request.cursor = value
    case "--query" where command == "search": request.text = value
    case "--from" where command == "search": request.from = value
    case "--to" where command == "search": request.through = value
    case "--destination" where command == "search": request.destination = value
    case "--status" where command == "search": request.status = value
    default: throw ArchiveCLIError(code: "invalid_arguments")
    }
    index += 2
  }
  return request
}

private func socketPath() -> String {
  #if DEBUG
    if let testPath = ProcessInfo.processInfo.environment["POMELO_CLI_TEST_SOCKET"],
      testPath.hasPrefix("/private/tmp/pomelo-test-"), testPath.hasSuffix("/archive.sock") {
      return testPath
    }
  #endif
  return ArchiveCLISocket.path
}

func call(_ request: ArchiveCLIRequest) throws -> Data {
  let path = socketPath()
  guard ArchiveCLISocket.privateDirectory((path as NSString).deletingLastPathComponent) else {
    throw ArchiveCLIError(code: "unavailable")
  }
  let fd = socket(AF_UNIX, SOCK_STREAM, 0)
  guard fd >= 0 else { throw ArchiveCLIError(code: "unavailable") }
  defer { close(fd) }
  ArchiveCLISocket.configure(fd)
  let connected = try ArchiveCLISocket.withAddress(path: path) {
    connect(fd, $0, $1)
  }
  guard connected == 0, ArchiveCLISocket.ownedPeer(fd) else {
    throw ArchiveCLIError(code: "unavailable")
  }
  let data = try JSONEncoder().encode(request)
  guard data.count <= ArchiveCLISocket.requestLimit else {
    throw ArchiveCLIError(code: "invalid_arguments")
  }
  try ArchiveCLISocket.write(data, to: fd)
  shutdown(fd, SHUT_WR)
  let response = try ArchiveCLISocket.read(fd, limit: ArchiveCLISocket.responseLimit)
  guard !response.isEmpty else { throw ArchiveCLIError(code: "unavailable") }
  let decoded = try JSONDecoder().decode(ArchiveCLIResponse.self, from: response)
  if let error = decoded.error { throw error }
  if let record = decoded.record { return try JSONEncoder().encode(record) }
  return response
}

let args = Array(CommandLine.arguments.dropFirst())
if args.isEmpty || args == ["--help"] || args == ["-h"] {
  print(help)
} else {
  do {
    let data = try call(parse(args))
    try FileHandle.standardOutput.write(contentsOf: data + Data([10]))
  } catch {
    let failure = (error as? ArchiveCLIError) ?? ArchiveCLIError(code: "read_failed")
    if let data = try? JSONEncoder().encode(ArchiveCLIResponse(error: failure)) {
      try? FileHandle.standardError.write(contentsOf: data + Data([10]))
    }
    exit(failure.exitCode)
  }
}
