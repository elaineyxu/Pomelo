import Foundation
import Markdown

enum MarkdownCodec {
  static func decode(_ source: String) -> CaptureDocument {
    guard !source.isEmpty else { return CaptureDocument() }
    let normalized = source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(
      of: "\r", with: "\n")
    let ast = Document(parsing: normalized)
    let lines = normalized.components(separatedBy: "\n")
    var blocks: [CaptureBlock] = []
    var previousEnd = 0
    for child in ast.children {
      let start = child.range?.lowerBound.line ?? previousEnd + 1
      let blankCount = max(0, start - previousEnd - 1)
      // One blank separates Markdown blocks; additional pairs encode empty paragraphs.
      let emptyCount = previousEnd == 0 ? blankCount / 2 : max(0, blankCount - 1) / 2
      blocks += Array(repeating: CaptureBlock(), count: emptyCount)
      blocks += decodeBlock(child, source: normalized)
      previousEnd = child.range?.upperBound.line ?? start
    }
    if blocks.isEmpty {
      return CaptureDocument(blocks: lines.map { CaptureBlock(runs: [CaptureRun(text: $0)]) })
    }
    let trailing = lines.reversed().prefix(while: \.isEmpty).count
    blocks += Array(repeating: CaptureBlock(), count: (trailing + 1) / 2)
    var document = CaptureDocument(blocks: blocks)
    document.normalize()
    return document
  }

  private static func decodeBlock(_ markup: any Markup, source: String) -> [CaptureBlock] {
    if let paragraph = markup as? Paragraph, let runs = inline(paragraph) {
      return split(runs, kind: .body)
    }
    if let heading = markup as? Heading, heading.level <= 2, let runs = inline(heading) {
      return split(runs, kind: heading.level == 1 ? .h1 : .h2)
    }
    if markup is OrderedList || markup is UnorderedList {
      let group = UUID()
      let start = (markup as? OrderedList).map { Int($0.startIndex) } ?? 1
      var result: [CaptureBlock] = []
      for (offset, child) in markup.children.enumerated() {
        guard let item = child as? ListItem else { return literal(markup, source: source) }
        if item.childCount == 0 {
          result.append(
            CaptureBlock(
              kind: item.checkbox != nil ? .checklist : markup is OrderedList ? .numbered : .bullet,
              checked: item.checkbox == .checked, ordinal: start + offset, listID: group))
          continue
        }
        guard item.childCount == 1,
          let paragraph = item.child(at: 0) as? Paragraph,
          let runs = inline(paragraph), !runs.contains(where: { $0.text.contains("\n") })
        else { return literal(markup, source: source) }
        let kind: CaptureBlockKind =
          item.checkbox != nil ? .checklist : markup is OrderedList ? .numbered : .bullet
        result.append(
          CaptureBlock(
            kind: kind, runs: runs, checked: item.checkbox == .checked,
            ordinal: start + offset, listID: group))
      }
      return result
    }
    return literal(markup, source: source)
  }

  private static func inline(_ markup: any Markup, marks: CaptureMarks = []) -> [CaptureRun]? {
    var runs: [CaptureRun] = []
    for child in markup.children {
      if let text = child as? Markdown.Text {
        runs.append(CaptureRun(text: text.string, marks: marks))
      } else if child is SoftBreak || child is LineBreak {
        runs.append(CaptureRun(text: "\n", marks: marks))
      } else if child is Strong, let nested = inline(child, marks: marks.union(.bold)) {
        runs += nested
      } else if child is Emphasis, let nested = inline(child, marks: marks.union(.italic)) {
        runs += nested
      } else if let link = child as? Link, link.destination == link.plainText {
        runs.append(CaptureRun(text: link.plainText, marks: marks))
      } else {
        return nil
      }
    }
    return runs
  }

  private static func split(_ runs: [CaptureRun], kind: CaptureBlockKind) -> [CaptureBlock] {
    var result = [CaptureBlock(kind: kind)]
    for run in runs {
      let parts = run.text.components(separatedBy: "\n")
      for (index, part) in parts.enumerated() {
        if index > 0 { result.append(CaptureBlock(kind: kind)) }
        if !part.isEmpty {
          result[result.count - 1].runs.append(CaptureRun(text: part, marks: run.marks))
        }
      }
    }
    return result
  }

  private static func literal(_ markup: any Markup, source: String) -> [CaptureBlock] {
    let lines = source.components(separatedBy: "\n")
    guard let range = markup.range else { return [CaptureBlock(runs: [CaptureRun(text: source)])] }
    let lower = max(0, range.lowerBound.line - 1)
    let upper = min(lines.count, range.upperBound.line)
    guard lower < upper else { return [] }
    return lines[lower..<upper].map { CaptureBlock(runs: [CaptureRun(text: $0)]) }
  }

  static func encode(_ document: CaptureDocument) -> String {
    var document = document
    document.normalize()
    if document.isEmpty { return "" }
    var result = ""
    var previous: CaptureBlock?
    for block in document.blocks {
      if let previous {
        let sameList =
          previous.kind.isList && previous.kind == block.kind && previous.listID == block.listID
        result += sameList ? "\n" : "\n\n"
      }
      switch block.kind {
      case .body: break
      case .h1: result += "# "
      case .h2: result += "## "
      case .bullet: result += "- "
      case .numbered: result += "\(block.ordinal). "
      case .checklist: result += block.checked ? "- [x] " : "- [ ] "
      }
      var inline = encodeRuns(block.runs, encodeBoundaries: false)
      let parsed = decode(inline)
      if parsed.blocks.count != 1 || parsed.blocks[0].runs != block.runs {
        // CommonMark delimiter flanking can reject emphasis adjacent to punctuation.
        // Entities preserve the exact characters while making those boundaries unambiguous.
        inline = encodeRuns(block.runs, encodeBoundaries: true)
      }
      result += inline
      previous = block
    }
    return result
  }

  private static func encodeRuns(_ runs: [CaptureRun], encodeBoundaries: Bool) -> String {
    runs.map { run in
      let marker =
        run.marks.contains([.bold, .italic])
        ? "***" : run.marks.contains(.bold) ? "**" : run.marks.contains(.italic) ? "*" : ""
      let characters = Array(run.text)
      let escaped: String
      if encodeBoundaries, let first = characters.first {
        func entity(_ character: Character) -> String {
          character.unicodeScalars.map { "&#\($0.value);" }.joined()
        }
        escaped =
          entity(first)
          + (characters.count > 1
            ? escape(String(characters.dropFirst().dropLast())) + entity(characters.last!) : "")
      } else {
        escaped = escape(run.text)
      }
      return marker + escaped + marker
    }.joined()
  }

  /// Translate parser UTF-8 source coordinates into AppKit's UTF-16 visible selection.
  /// Node ranges, rather than a search for the selected word, disambiguate repeated text.
  static func visibleOffset(in source: String, sourceOffset: Int) -> Int {
    let lines = source.components(separatedBy: "\n")
    func utf16Offset(_ location: SourceLocation) -> Int {
      let preceding = lines.prefix(max(0, location.line - 1)).reduce(0) { $0 + $1.utf8.count + 1 }
      let count = min(source.utf8.count, preceding + max(0, location.column - 1))
      return String(decoding: source.utf8.prefix(count), as: UTF8.self).utf16.count
    }
    var visible = 0
    var answer: Int?
    func visit(_ node: any Markup) {
      guard answer == nil else { return }
      if let text = node as? Markdown.Text, let range = text.range {
        let lower = utf16Offset(range.lowerBound)
        let upper = utf16Offset(range.upperBound)
        if sourceOffset <= lower {
          answer = visible
          return
        }
        if sourceOffset < upper {
          let part = (source as NSString).substring(
            with: NSRange(location: lower, length: sourceOffset - lower))
          answer = visible + min(text.string.utf16.count, decode(part).text.utf16.count)
          return
        }
        visible += text.string.utf16.count
      } else if node is SoftBreak || node is LineBreak {
        visible += 1
      } else {
        for child in node.children { visit(child) }
      }
    }
    visit(Document(parsing: source))
    return answer ?? visible
  }

  private static func escape(_ string: String) -> String {
    let characters = Array(string)
    let leading = characters.prefix(while: \.isWhitespace).count
    let trailingStart = characters.count - characters.reversed().prefix(while: \.isWhitespace).count
    return characters.enumerated().reduce(into: "") { result, pair in
      let (index, character) = pair
      if character == "&" {
        result += "&amp;"
        return
      }
      if (index < leading || index >= trailingStart) && character == " " {
        result += "&#32;"
        return
      }
      if character == "\t" {
        result += "&#9;"
        return
      }
      if "\\`*_{}[]<>()#+-.!|>~".contains(character) { result += "\\" }
      result.append(character)
    }
  }
}
