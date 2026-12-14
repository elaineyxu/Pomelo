import AppKit
import AuthenticationServices
import CryptoKit
import Security
import Foundation

struct DestinationDeliveryError: LocalizedError {
  let message: String
  var errorDescription: String? { message }
  let outcomeUnconfirmed: Bool

  init(_ message: String, outcomeUnconfirmed: Bool = false) {
    self.message = message
    self.outcomeUnconfirmed = outcomeUnconfirmed
  }
}

struct AppleNotesFolder: Identifiable, Codable, Hashable, Sendable {
  let id: String
  let name: String
}

@MainActor
final class AppleNotesDelivery: CaptureDeliveryAdapter {
  var folder: AppleNotesFolder?

  static func html(_ document: CaptureDocument) -> String {
    func escape(_ value: String) -> String {
      value.replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
        .replacingOccurrences(of: "\n", with: "<br>")
        .replacingOccurrences(of: "\r", with: "&#13;")
    }
    var html = ""
    var list: CaptureBlockKind?
    func closeList() {
      if let list { html += list == .numbered ? "</ol>" : "</ul>" }
    }
    for block in document.blocks {
      let kind = block.kind.isList ? block.kind : nil
      if list != kind {
        closeList()
        list = kind
        if let kind {
          html += kind == .numbered ? "<ol start=\"\(block.ordinal)\">" : "<ul>"
        }
      }
      let content = block.runs.map { run in
        var text = escape(run.text)
        if run.marks.contains(.italic) { text = "<em>\(text)</em>" }
        if run.marks.contains(.bold) { text = "<strong>\(text)</strong>" }
        return text
      }.joined()
      switch block.kind {
      case .body: html += "<div>\(content.isEmpty ? "<br>" : content)</div>"
      case .h1: html += "<h1>\(content)</h1>"
      case .h2: html += "<h2>\(content)</h2>"
      case .bullet, .numbered: html += "<li>\(content)</li>"
      case .checklist: html += "<li>\(block.checked ? "☑" : "☐") \(content)</li>"
      }
    }
    closeList()
    return html
  }

  func folders() async throws -> [AppleNotesFolder] {
    let output = try await Self.run("""
      tell application "/System/Applications/Notes.app"
        with timeout of 20 seconds
          set rows to ""
          repeat with acct in accounts
            set rows to rows & my folderRows(folders of acct, name of acct)
          end repeat
          return rows
        end timeout
      end tell
      on folderRows(itemsToRead, parentName)
        set rows to ""
        tell application "/System/Applications/Notes.app"
          repeat with f in itemsToRead
            set labelText to parentName & " / " & name of f
            set rows to rows & id of f & tab & labelText & linefeed
            set rows to rows & my folderRows(folders of f, labelText)
          end repeat
        end tell
        return rows
      end folderRows
      """, failure: "destinations.notes_load_failed")
    return Self.uniqueFolders(from: output)
  }

  static func uniqueFolders(from output: String) -> [AppleNotesFolder] {
    var seen = Set<String>()
    return output.split(separator: "\n").compactMap { row in
      let fields = row.split(separator: "\t", maxSplits: 1)
      guard fields.count == 2 else { return nil }
      let id = String(fields[0])
      guard seen.insert(id).inserted else { return nil }
      return AppleNotesFolder(id: id, name: String(fields[1]))
    }
  }

  func verifyDestination() async throws -> [AppleNotesFolder] {
    let selected = folder
    let available = try await folders()
    if let selected {
      guard available.contains(where: { $0.id == selected.id }) else {
        throw DestinationDeliveryError(L10n.text("destinations.notes_folder_missing"))
      }
    } else {
      let id = try await Self.run("""
        tell application "/System/Applications/Notes.app"
          with timeout of 20 seconds
            return id of default folder of default account
          end timeout
        end tell
        """, failure: "destinations.notes_folder_missing")
      guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw DestinationDeliveryError(L10n.text("destinations.notes_folder_missing"))
      }
    }
    return available
  }

  func send(_ request: CaptureSendRequest) async throws {
    let document = request.document ?? MarkdownCodec.decode(request.markdown)
    let selection = folder.map { "folder id " + Self.literal($0.id) } ?? "default folder of default account"
    if #available(macOS 26, *), document.blocks.contains(where: { $0.kind == .checklist }) {
      try await sendNativeChecklist(document, selection: selection)
      return
    }
    let html = Self.html(document)
    let id = try await Self.run("""
      tell application "/System/Applications/Notes.app"
        with timeout of 20 seconds
          set destinationFolder to \(selection)
          set createdNote to make new note at destinationFolder with properties {body:\(Self.literal(html))}
          set newID to id of createdNote
          if not (exists note id newID of destinationFolder) then error number -2700
          return newID
        end timeout
      end tell
      """)
    guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw DestinationDeliveryError(L10n.text("destinations.notes_unconfirmed"),
        outcomeUnconfirmed: true)
    }
  }

  static func checklistMarkdown(_ document: CaptureDocument) -> String {
    MarkdownCodec.encode(document)
  }

  private func sendNativeChecklist(_ document: CaptureDocument, selection: String) async throws {
    let files = FileManager.default
    let staging = files.temporaryDirectory.appendingPathComponent("Pomelo-Notes-\(UUID().uuidString)",
      isDirectory: true)
    try files.createDirectory(at: staging, withIntermediateDirectories: false,
      attributes: [.posixPermissions: 0o700])
    defer { try? files.removeItem(at: staging) }
    let file = staging.appendingPathComponent("capture.md")
    try Data(Self.checklistMarkdown(document).utf8).write(to: file, options: .atomic)
    let id = try await Self.run("""
      set importPath to \(Self.literal(file.path))
      set expectedText to \(Self.literal(document.text))
      set expectedLines to my significantLines(expectedText)
      tell application "/System/Applications/Notes.app"
        with timeout of 20 seconds
          set destinationFolder to \(selection)
          set destinationID to id of destinationFolder
          set knownFolderIDs to id of every folder
          my openMarkdown(importPath)
          repeat 20 times
            set candidateIDs to {}
            repeat with folderRef in every folder
              set candidateFolderID to id of folderRef
              if candidateFolderID is not in knownFolderIDs then
                repeat with noteRef in notes of folderRef
                  if my significantLines(plaintext of noteRef) = expectedLines then
                    set candidateID to id of noteRef
                    if candidateID is not in candidateIDs then set end of candidateIDs to candidateID
                  end if
                end repeat
              end if
            end repeat
            if (count candidateIDs) > 1 then error number -2700
            if (count candidateIDs) = 1 then
              set candidateID to item 1 of candidateIDs
              if exists note id candidateID of folder id destinationID then return candidateID
              move (note id candidateID) to (folder id destinationID)
              if not (exists note id candidateID of folder id destinationID) then error number -2700
              return candidateID
            end if
            delay 0.3
          end repeat
          error number -2700
        end timeout
      end tell
      on openMarkdown(importPath)
        do shell script "/usr/bin/open -g -a /System/Applications/Notes.app " & quoted form of importPath
      end openMarkdown
      on significantLines(bodyText)
        set outputLines to {}
        repeat with lineText in paragraphs of bodyText
          if (contents of lineText) is not "" then set end of outputLines to contents of lineText
        end repeat
        return outputLines
      end significantLines
      """)
    guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw DestinationDeliveryError(L10n.text("destinations.notes_import_unconfirmed"),
        outcomeUnconfirmed: true)
    }
  }

  private static func literal(_ text: String) -> String {
    "\"" + text.replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"") + "\""
  }

  private nonisolated static func run(_ script: String, failure: String? = nil) async throws -> String {
    try await Task.detached {
      let process = Process()
      let input = Pipe()
      let output = Pipe()
      process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
      process.standardInput = input
      process.standardOutput = output
      process.standardError = output
      try process.run()
      try input.fileHandleForWriting.write(contentsOf: Data(script.utf8))
      try input.fileHandleForWriting.close()
      let data = output.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      let reply = String(decoding: data, as: UTF8.self)
      guard process.terminationStatus == 0 else {
        if reply.contains("(-1743)") {
          throw DestinationDeliveryError(L10n.text("destinations.notes_automation_denied"))
        }
        throw DestinationDeliveryError(failure.map { L10n.text($0) }
          ?? L10n.text("destinations.notes_unconfirmed"),
          outcomeUnconfirmed: failure == nil)
      }
      return reply
    }.value
  }
}

struct TodoistProject: Codable, Hashable, Identifiable, Sendable {
  let id: String
  let name: String
}

struct TodoistDefaults: Codable, Equatable, Sendable {
  var project: TodoistProject?
  var priority: Int?
}

@MainActor
final class TodoistDelivery: NSObject, CaptureDeliveryAdapter, ASWebAuthenticationPresentationContextProviding {
  private struct Token: Codable {
    let access_token: String
    let refresh_token: String
    let expires_in: TimeInterval
    let scope: String
  }

  private struct Credential: Codable {
    let token: Token
    let expiration: Date
  }

  private var session: ASWebAuthenticationSession?
  private var refresh: Task<Credential, Error>?
  private var authorizing = false
  #if DEBUG && !POMELO_SMOKE
    private(set) var usesTestToken = false
    private var testToken: String?
    private var testTransport: Transport?

    convenience init(testMode: Bool, transport: Transport? = nil) {
      self.init()
      usesTestToken = testMode
      testTransport = transport
    }

    func connectTestToken(_ input: String) async throws -> [TodoistProject] {
      guard usesTestToken else { throw DestinationDeliveryError("Todoist test mode is unavailable.") }
      let token = input.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !token.isEmpty, !token.contains(where: \.isWhitespace) else {
        throw DestinationDeliveryError("Enter the API token from your Todoist test account.")
      }
      let projects = try await Self.projects(token: token, transport: requestTransport)
      testToken = token
      return projects
    }
  #endif
  private var key: [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: Bundle.main.bundleIdentifier ?? "Pomelo",
     kSecAttrAccount as String: "todoist-oauth"]
  }

  private func config(_ name: String) -> String? {
    if let value = Bundle.main.object(forInfoDictionaryKey: name) as? String, !value.isEmpty {
      return value
    }
    return ProcessInfo.processInfo.environment[name]
  }

  private func read() -> Credential? {
    var query = key
    query[kSecReturnData as String] = true
    var value: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
      let data = value as? Data else { return nil }
    return try? JSONDecoder().decode(Credential.self, from: data)
  }

  var connected: Bool {
    #if DEBUG && !POMELO_SMOKE
      if usesTestToken { return testToken != nil }
    #endif
    return read() != nil
  }

  func disconnect() throws {
    #if DEBUG && !POMELO_SMOKE
      if usesTestToken {
        testToken = nil
        return
      }
    #endif
    guard refresh == nil, !authorizing else {
      throw DestinationDeliveryError("Wait for Todoist to finish connecting.")
    }
    let status = SecItemDelete(key as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw DestinationDeliveryError("Pomelo could not remove the Todoist connection from Keychain.")
    }
  }

  private func save(_ credential: Credential) throws {
    let data = try JSONEncoder().encode(credential)
    let attributes = [kSecValueData as String: data]
    var status = SecItemUpdate(key as CFDictionary, attributes as CFDictionary)
    if status == errSecItemNotFound {
      status = SecItemAdd(key.merging(attributes) { _, new in new } as CFDictionary, nil)
    }
    guard status == errSecSuccess else {
      throw DestinationDeliveryError("Pomelo could not save the Todoist connection in Keychain.")
    }
  }

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    NSApp.keyWindow ?? NSApp.mainWindow ?? ASPresentationAnchor()
  }

  var signInAvailable: Bool { oauthConfiguration != nil }

  private var oauthConfiguration: (client: String, redirect: URL, host: String)? {
    guard let client = config("PomeloTodoistClientID"), let clientURL = URL(string: client),
      clientURL.scheme == "https", clientURL.host != nil,
      let redirect = config("PomeloTodoistRedirectURI"), let redirectURL = URL(string: redirect),
      redirectURL.scheme == "https", let host = redirectURL.host, !redirectURL.path.isEmpty
    else { return nil }
    return (client, redirectURL, host)
  }

  func connect() async throws {
    guard !authorizing, refresh == nil else { return }
    authorizing = true
    defer { authorizing = false }
    guard let (client, redirectURL, host) = oauthConfiguration else {
      throw DestinationDeliveryError(L10n.text("destinations.todoist_sign_in_unavailable"))
    }

    func random() throws -> String {
      var bytes = [UInt8](repeating: 0, count: 32)
      let status = bytes.withUnsafeMutableBytes { buffer in
        SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
      }
      guard status == errSecSuccess else { throw DestinationDeliveryError("Could not start Todoist sign-in.") }
      return Self.base64URL(Data(bytes))
    }
    let state = try random()
    let verifier = try random()
    let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    var authorization = URLComponents(string: "https://app.todoist.com/oauth/authorize")!
    authorization.queryItems = [
      URLQueryItem(name: "client_id", value: client), URLQueryItem(name: "redirect_uri", value: redirectURL.absoluteString),
      URLQueryItem(name: "scope", value: "data:read_write"), URLQueryItem(name: "response_type", value: "code"),
      URLQueryItem(name: "state", value: state), URLQueryItem(name: "code_challenge", value: challenge),
      URLQueryItem(name: "code_challenge_method", value: "S256"),
    ]
    defer { session = nil }
    let callback: URL = try await withCheckedThrowingContinuation { continuation in
      let flow = ASWebAuthenticationSession(
        url: authorization.url!, callback: .https(host: host, path: redirectURL.path)
      ) { url, error in
        if let url { continuation.resume(returning: url) }
        else { continuation.resume(throwing: error ?? DestinationDeliveryError("Todoist sign-in ended.")) }
      }
      flow.presentationContextProvider = self
      guard flow.start() else {
        continuation.resume(throwing: DestinationDeliveryError("Could not open Todoist sign-in."))
        return
      }
      session = flow
    }
    let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
    guard items.filter({ $0.name == "state" }).map(\.value) == [state],
      let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty
    else { throw DestinationDeliveryError("Todoist did not grant access to Pomelo.") }
    let credential = try await exchange(["client_id": client, "grant_type": "authorization_code",
      "redirect_uri": redirectURL.absoluteString, "code": code, "code_verifier": verifier])
    try save(credential)
  }

  private static func base64URL(_ data: Data) -> String {
    data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }

  private func exchange(_ parameters: [String: String]) async throws -> Credential {
    var request = URLRequest(url: URL(string: "https://api.todoist.com/oauth/access_token")!)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    request.httpBody = Data(parameters.map { name, value in
      name + "=" + (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
    }.joined(separator: "&").utf8)
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200,
      let token = try? JSONDecoder().decode(Token.self, from: data),
      token.scope.split(whereSeparator: { $0 == "," || $0.isWhitespace }).contains("data:read_write")
    else { throw DestinationDeliveryError("Todoist did not grant read and write access. Reconnect in settings.") }
    return Credential(token: token, expiration: Date().addingTimeInterval(token.expires_in))
  }

  private func accessToken() async throws -> String {
    #if DEBUG && !POMELO_SMOKE
      if usesTestToken {
        guard let testToken else {
          throw DestinationDeliveryError("Connect the Todoist test account before sending.")
        }
        return testToken
      }
    #endif
    guard let (client, _, _) = oauthConfiguration else {
      throw DestinationDeliveryError(L10n.text("destinations.todoist_sign_in_unavailable"))
    }
    if let refresh { return try await refresh.value.token.access_token }
    guard let credential = read() else {
      throw DestinationDeliveryError("Connect Todoist in Pomelo settings before sending.")
    }
    if credential.expiration.timeIntervalSinceNow > 60 { return credential.token.access_token }
    let task = Task {
      let updated = try await exchange(["client_id": client, "grant_type": "refresh_token",
        "refresh_token": credential.token.refresh_token])
      try save(updated)
      return updated
    }
    refresh = task
    defer { refresh = nil }
    return try await task.value.token.access_token
  }

  static func quickText(_ document: CaptureDocument) throws -> String {
    var blocks = document.blocks.drop(while: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
    guard let first = blocks.popFirst() else { throw CaptureDestinationRouteError.emptyContent }
    var length = 0
    let title = first.text.prefix { character in
      length += String(character).utf16.count
      return length <= 500
    }
    guard !title.isEmpty else { throw DestinationDeliveryError("The Todoist task name is too long.") }
    var description = MarkdownCodec.encode(CaptureDocument(blocks: Array(blocks)))
    let overflow = first.text.dropFirst(title.count)
    if !overflow.isEmpty {
      description = String(overflow) + (description.isEmpty ? "" : "\n" + description)
    }
    guard description.utf16.count <= 16_383 else {
      throw DestinationDeliveryError("The Todoist description exceeds 16,383 characters. Shorten the draft and retry.")
    }
    return String(title) + (description.isEmpty ? "" : " // " + description)
  }

  func projects() async throws -> [TodoistProject] {
    try await Self.projects(token: accessToken(), transport: requestTransport)
  }

  typealias Transport = (URLRequest) async throws -> (Data, Int)

  private static func liveTransport(_ request: URLRequest) async throws -> (Data, Int) {
    let (data, response) = try await URLSession.shared.data(for: request)
    return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
  }

  private func requestTransport(_ request: URLRequest) async throws -> (Data, Int) {
    #if DEBUG && !POMELO_SMOKE
      if let testTransport { return try await testTransport(request) }
    #endif
    return try await Self.liveTransport(request)
  }

  private static func apiRequest(path: String, token: String, query: [URLQueryItem] = []) -> URLRequest {
    var url = URLComponents(string: "https://api.todoist.com/api/v1/" + path)!
    if !query.isEmpty { url.queryItems = query }
    var request = URLRequest(url: url.url!, timeoutInterval: 20)
    request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    return request
  }

  private static func projects(token: String, transport: Transport) async throws -> [TodoistProject] {
    struct Page: Decodable { let results: [TodoistProject]; let next_cursor: String? }
    var output: [TodoistProject] = []
    var cursor: String?
    var seen: Set<String> = []
    repeat {
      var query = [URLQueryItem(name: "limit", value: "200")]
      if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
      let (data, status) = try await transport(apiRequest(path: "projects", token: token, query: query))
      if status == 401 || status == 403 {
        throw DestinationDeliveryError("Todoist access was rejected. Reconnect in settings.")
      }
      guard status == 200, let page = try? JSONDecoder().decode(Page.self, from: data) else {
        throw DestinationDeliveryError("Could not load Todoist projects. Try again.")
      }
      output += page.results
      cursor = page.next_cursor
      if let cursor, !seen.insert(cursor).inserted {
        throw DestinationDeliveryError("Todoist returned an incomplete project list. Try again.")
      }
    } while cursor != nil
    return output
  }

  func send(_ request: CaptureSendRequest) async throws {
    let text = try Self.quickText(request.document ?? MarkdownCodec.decode(request.markdown))
    try await Self.submit(text, defaults: request.todoistDefaults ?? TodoistDefaults(),
      token: accessToken(), transport: requestTransport)
  }

  static func submit(_ text: String, defaults: TodoistDefaults, token: String, transport: Transport) async throws {
    let separator = text.range(of: " // ")
    var title = String(text[..<(separator?.lowerBound ?? text.endIndex)])
    let description = separator.map { String(text[$0.lowerBound...]) } ?? ""
    let hasExplicitPriority = title.range(
      of: #"(?<!\S)(?<!\\\s)(?:[pP]|!!)[1-4](?!\S)"#, options: .regularExpression) != nil
    var expectedProjectID: String?
    if let saved = defaults.project,
      title.range(of: #"(?<!\S)#[^\s]+"#, options: .regularExpression) == nil
    {
      let active = try await projects(token: token, transport: transport)
      guard let project = active.first(where: { $0.id == saved.id }) else {
        throw DestinationDeliveryError("The default Todoist project is unavailable. Choose a project in settings.")
      }
      let namesakes = active.filter {
        $0.name.compare(project.name, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) == .orderedSame
      }
      guard namesakes.count == 1,
        project.name.range(of: #"^[\p{L}\p{M}\p{N}\p{So}\p{Sk}\x{200D}_-]+(?: [\p{L}\p{M}\p{N}\p{So}\p{Sk}\x{200D}_-]+)*$"#,
          options: .regularExpression) != nil
      else {
        throw DestinationDeliveryError("Todoist cannot reliably select this project by name. Choose a different default project.")
      }
      title += " #" + project.name.replacingOccurrences(of: " ", with: #"\ "#)
      expectedProjectID = project.id
    }
    if let priority = defaults.priority, (1...4).contains(priority), !hasExplicitPriority {
      title += " p\(priority)"
    }
    var request = apiRequest(path: "tasks/quick", token: token)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(["text": title + description])
    struct Created: Decodable { let id: String; let project_id: String? }
    let reply: (Data, Int)
    do { reply = try await transport(request) }
    catch { throw DestinationDeliveryError(L10n.text("destinations.todoist_unconfirmed"),
        outcomeUnconfirmed: true) }
    if reply.1 == 401 || reply.1 == 403 {
      throw DestinationDeliveryError("Todoist access was rejected. Reconnect in settings.")
    }
    if reply.1 == 400 || reply.1 == 422 {
      throw DestinationDeliveryError("Todoist rejected the task text. Review the draft and retry.")
    }
    guard reply.1 == 200, let created = try? JSONDecoder().decode(Created.self, from: reply.0),
      !created.id.isEmpty else {
      throw DestinationDeliveryError(L10n.text("destinations.todoist_unconfirmed"),
        outcomeUnconfirmed: true)
    }
    if let expectedProjectID, created.project_id != expectedProjectID {
      throw DestinationDeliveryError(L10n.text("destinations.todoist_project_unconfirmed"),
        outcomeUnconfirmed: true)
    }
  }
}
