import Foundation

enum CaptureDestination: String, Codable, CaseIterable, Sendable {
  case obsidian, notes, todoist

  var token: String { "@\(rawValue)" }
  var title: String { self == .notes ? "Apple Notes" : rawValue.capitalized }
}

struct CaptureDestinationSuggestion: Equatable {
  let range: NSRange
  let options: [CaptureDestination]

  static func atCaret(in text: String, selection: NSRange) -> Self? {
    guard selection.length == 0, let caret = Range(selection, in: text)?.lowerBound,
      caret == text.endIndex || text[caret].isWhitespace,
      let token = text[..<caret].range(of: #"(?<!\S)@[a-zA-Z]*$"#, options: .regularExpression)
    else { return nil }
    let prefix = text[token].dropFirst().lowercased()
    let options = CaptureDestination.allCases.filter { $0.rawValue.hasPrefix(prefix) }
    guard !options.isEmpty else { return nil }
    return Self(range: NSRange(token, in: text), options: options)
  }
}

enum CaptureDestinationRouteError: Error, Equatable {
  case conflictingDestinations
  case emptyContent
}

enum CaptureDestinationRoute {
  static func resolve(_ document: CaptureDocument, default destination: CaptureDestination)
    throws -> (CaptureDestination, CaptureDocument)
  {
    var payload = document
    var selected: CaptureDestination?
    payload.blocks = try document.blocks.compactMap { source in
      var block = source
      for index in block.runs.indices.reversed() {
        guard let route = block.runs[index].destination, block.runs[index].text == route.token else { continue }
        guard selected == nil || selected == route else {
          throw CaptureDestinationRouteError.conflictingDestinations
        }
        selected = route
        block.runs.remove(at: index)

        // Remove one delimiter beside the routing label and keep other spacing as entered.
        let previous = index > 0 ? block.runs[index - 1].text.last : nil
        if index < block.runs.count, block.runs[index].text.first == " ", index == 0 || previous == " " {
          block.runs[index].text.removeFirst()
          if block.runs[index].text.isEmpty { block.runs.remove(at: index) }
        } else if index == block.runs.count, previous == " " {
          block.runs[index - 1].text.removeLast()
        }
      }
      if block.runs != source.runs, block.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return nil
      }
      return block
    }
    payload.normalize()
    guard payload.hasSendableContent else { throw CaptureDestinationRouteError.emptyContent }
    return (selected ?? destination, payload)
  }
}

struct CaptureShortcut: Codable, Equatable, Sendable {
  var schemaVersion = 1
  var keyCode: UInt32
  var modifiers: UInt32
  // Stable Carbon modifier values; Domain does not import platform frameworks.
  static let command: UInt32 = 1 << 8
  static let shift: UInt32 = 1 << 9
  static let option: UInt32 = 1 << 11
  static let control: UInt32 = 1 << 12
  static let `default` = Self(keyCode: 12, modifiers: control)
  var isValid: Bool {
    schemaVersion == 1 && keyCode < 128
      && ![54, 55, 56, 57, 58, 59, 60, 61, 62, 63].contains(keyCode)
      && modifiers & (Self.command | Self.option | Self.control) != 0
      && modifiers & ~(Self.command | Self.shift | Self.option | Self.control) == 0
  }
}

enum CaptureVoiceAvailability: Equatable, Sendable {
  case unavailable
  case needsConfiguration(String)
  case ready
}
enum CaptureVoiceWorkflowPhase: Equatable, Sendable { case editing, listening, refining, ready }
enum CaptureInputPhase: Equatable, Sendable {
  case editing
  case recording(UUID)
  case transcribing(UUID)
  case sending(UUID)
}
enum CaptureRecordingMode: Sendable { case hold, continuous }

struct CaptureSendRequest: Equatable, Sendable {
  var id = UUID()
  var draftID: UUID
  var sourceRevision: UInt64
  var markdown: String
  var document: CaptureDocument? = nil
  var todoistDefaults: TodoistDefaults? = nil
}

struct CaptureArchiveEntry: Codable, Equatable, Identifiable, Sendable {
  enum Status: String, Codable, CaseIterable, Sendable { case draft, interrupted, pending, sent, failed }

  let id: UUID
  let date: Date
  let generationID: UUID
  let document: CaptureDocument
  var destination: CaptureDestination?
  var status: Status

  var markdown: String { MarkdownCodec.encode(document) }

  var markdownSection: String { "## \(date.ISO8601Format())\n\n\(markdown)" }
}

struct LegacyCaptureBackup: Decodable {
  let id: UUID
  let date: Date
  let generationID: UUID?
  let document: CaptureDocument
  let destination: CaptureDestination?

  var archiveEntry: CaptureArchiveEntry {
    CaptureArchiveEntry(id: id, date: date, generationID: generationID ?? id, document: document,
      destination: destination, status: destination == nil ? .interrupted : .failed)
  }
}

enum CaptureRecordingEvent: Sendable {
  case started(UUID)
  case partial(UUID, String)
  case final(UUID, String)
  case singleModelFallback(UUID, String)
  case provisional(UUID, String)
  case corrected(UUID, String)
  case correctionFailed(UUID, message: String? = nil)
  case failed(UUID, String)
}

@MainActor
protocol CaptureDeliveryAdapter: AnyObject {
  func send(_ request: CaptureSendRequest) async throws
}

@MainActor
protocol CaptureRecordingAdapter: AnyObject {
  var availability: CaptureVoiceAvailability { get }
  var continuesAfterClose: Bool { get }
  var onEvent: ((CaptureRecordingEvent) -> Void)? { get set }
  func start(id: UUID, mode: CaptureRecordingMode) throws
  func stop(id: UUID)
  func discard(id: UUID)
}

extension CaptureRecordingAdapter {
  var continuesAfterClose: Bool { false }
}
