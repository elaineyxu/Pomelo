import Foundation

struct CaptureMarks: OptionSet, Codable, Hashable, Sendable {
  let rawValue: Int
  static let bold = Self(rawValue: 1)
  static let italic = Self(rawValue: 2)
}

enum CaptureBlockKind: String, Codable, Sendable {
  case body, h1, h2, numbered, bullet, checklist
  var isList: Bool { self == .numbered || self == .bullet || self == .checklist }
}

struct CaptureRun: Codable, Equatable, Sendable {
  var text: String
  var marks: CaptureMarks = []
  var destination: CaptureDestination?
}

struct CaptureBlock: Codable, Equatable, Identifiable, Sendable {
  var id = UUID()
  var kind: CaptureBlockKind = .body
  var runs: [CaptureRun] = []
  var checked = false
  var ordinal = 1
  var listID: UUID?
  var text: String { runs.map(\.text).joined() }

  mutating func normalize() {
    var merged: [CaptureRun] = []
    var normalized: [CaptureRun] = []
    for var run in runs where !run.text.isEmpty {
      if let destination = run.destination {
        if run.text == destination.token {
          normalized.append(CaptureRun(text: run.text, destination: destination))
          continue
        }
        run.destination = nil
      }
      if run.marks.isEmpty {
        normalized.append(run)
        continue
      }
      let leading = String(run.text.prefix(while: \.isWhitespace))
      let trailing = String(
        run.text.dropFirst(leading.count).reversed().prefix(while: \.isWhitespace).reversed())
      let core = String(run.text.dropFirst(leading.count).dropLast(trailing.count))
      if !leading.isEmpty { normalized.append(CaptureRun(text: leading)) }
      if !core.isEmpty { normalized.append(CaptureRun(text: core, marks: run.marks)) }
      if !trailing.isEmpty { normalized.append(CaptureRun(text: trailing)) }
    }
    for run in normalized {
      if run.destination == nil, merged.last?.destination == nil, merged.last?.marks == run.marks {
        merged[merged.count - 1].text += run.text
      } else {
        merged.append(run)
      }
    }
    runs = merged
    if !kind.isList {
      listID = nil
      checked = false
      ordinal = 1
    }
    if kind != .checklist { checked = false }
  }
}

struct CaptureDocument: Codable, Equatable, Sendable {
  var blocks: [CaptureBlock] = [CaptureBlock()]
  var text: String { blocks.map(\.text).joined(separator: "\n") }
  var isEmpty: Bool { blocks.count == 1 && blocks[0].kind == .body && blocks[0].text.isEmpty }
  var hasSendableContent: Bool {
    !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  mutating func normalize() {
    if blocks.isEmpty { blocks = [CaptureBlock()] }
    for index in blocks.indices { blocks[index].normalize() }
    var group: UUID?
    var previousKind: CaptureBlockKind?
    var number = 1
    for index in blocks.indices {
      let kind = blocks[index].kind
      if kind.isList {
        if previousKind != kind {
          group = blocks[index].listID ?? UUID()
          number = max(1, blocks[index].ordinal)
        }
        blocks[index].listID = group
        if kind == .numbered {
          blocks[index].ordinal = number
          number += 1
        }
      } else {
        group = nil
      }
      previousKind = kind
    }
  }

  func semanticallyEquals(_ other: Self) -> Bool {
    blocks.count == other.blocks.count
      && zip(blocks, other.blocks).allSatisfy {
        $0.kind == $1.kind && $0.runs == $1.runs && $0.checked == $1.checked
          && ($0.kind != .numbered || $0.ordinal == $1.ordinal)
      }
  }
}

struct CaptureSnapshot: Codable, Equatable, Sendable {
  var schemaVersion = 1
  var generationID: UUID
  var draftID: UUID
  var revision: UInt64
  var updatedAt = Date()
  var document: CaptureDocument
}
