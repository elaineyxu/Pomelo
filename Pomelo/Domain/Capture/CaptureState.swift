import Foundation

enum CaptureDestination: String, Codable, CaseIterable, Sendable {
  case obsidian, notes, todoist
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

struct CaptureDestinationRoute: Equatable {
  let destination: CaptureDestination
  let text: String
  private let removedOffsets: Set<Int>

  static func resolve(_ text: String, default destination: CaptureDestination, allowEmpty: Bool = false) throws -> Self {
    let pattern = #"(?<!\S)(?<!\\)@(obsidian|notes|todoist)(?!\S)"#
    let expression = try NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    let range = NSRange(text.startIndex..<text.endIndex, in: text)
    let matches = expression.matches(in: text, range: range)
    let destinations = Set(matches.compactMap { match -> CaptureDestination? in
      guard let range = Range(match.range(at: 1), in: text) else { return nil }
      return CaptureDestination(rawValue: text[range].lowercased())
    })
    guard destinations.count <= 1 else { throw CaptureDestinationRouteError.conflictingDestinations }
    var delivered = text
    var removedOffsets = Set<Int>()
    for match in matches.reversed() {
      guard let range = Range(match.range, in: delivered) else { continue }
      let previous = range.lowerBound > delivered.startIndex
        ? delivered[delivered.index(before: range.lowerBound)] : nil
      let next = range.upperBound < delivered.endIndex ? delivered[range.upperBound] : nil
      let removeNextSpace = next == " " && (previous == " " || range.lowerBound == delivered.startIndex)
      let end = removeNextSpace ? delivered.index(after: range.upperBound) : range.upperBound
      let start = previous == " " && end == delivered.endIndex
        ? delivered.index(before: range.lowerBound) : range.lowerBound
      let firstOffset = delivered.distance(from: delivered.startIndex, to: start)
      let endOffset = firstOffset + delivered.distance(from: start, to: end)
      removedOffsets.formUnion(firstOffset..<endOffset)
      delivered.removeSubrange(start..<end)
    }
    guard allowEmpty || !delivered.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw CaptureDestinationRouteError.emptyContent
    }
    return Self(destination: destinations.first ?? destination, text: delivered, removedOffsets: removedOffsets)
  }

  static func resolve(_ document: CaptureDocument, default destination: CaptureDestination)
    throws -> (CaptureDestination, CaptureDocument)
  {
    let route = try resolve(document.text, default: destination)
    var result = document
    result.blocks = try document.blocks.compactMap { block in
      let original = block.text
      let blockRoute = try resolve(original, default: destination, allowEmpty: true)
      guard !blockRoute.removedOffsets.isEmpty else { return block }
      guard !blockRoute.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
      var index = 0
      var updated = block
      updated.runs = block.runs.map { run in
        var copy = run
        copy.text = String(run.text.filter { _ in
          defer { index += 1 }
          return !blockRoute.removedOffsets.contains(index)
        })
        return copy
      }
      return updated
    }
    result.normalize()
    return (route.destination, result)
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

enum CaptureVoiceAvailability: Equatable, Sendable { case unavailable, needsConfiguration, ready }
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

enum CaptureRecordingEvent: Sendable {
  case started(UUID)
  case partial(UUID, String)
  case final(UUID, String)
  case failed(UUID, String)
}

@MainActor
protocol CaptureDeliveryAdapter: AnyObject {
  func send(_ request: CaptureSendRequest) async throws
}

@MainActor
protocol CaptureRecordingAdapter: AnyObject {
  var availability: CaptureVoiceAvailability { get }
  var onEvent: ((CaptureRecordingEvent) -> Void)? { get set }
  func start(id: UUID, mode: CaptureRecordingMode) throws
  func stop(id: UUID)
  func discard(id: UUID)
}
