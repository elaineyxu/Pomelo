// Pattern matching and ordered application adapted from Type4Me's
// Sources/Type4MeTransferCore/SnippetPattern.swift (f21339e).
//
// MIT License
//
// Copyright (c) 2026 Type4Me Contributors
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

import Foundation

struct VoiceTextReplacement: Codable, Equatable {
  let trigger: String
  let replacement: String

  static func validated(trigger: String, replacement: String, existing: [Self]) throws -> Self {
    let trigger = trigger.trimmingCharacters(in: .whitespacesAndNewlines)
    let replacement = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trigger.isEmpty, !replacement.isEmpty,
      trigger.rangeOfCharacter(from: .newlines) == nil,
      replacement.rangeOfCharacter(from: .newlines) == nil
    else { throw VoiceSettingsInputError.invalidReplacement }
    let pattern = flexPattern(for: trigger).lowercased()
    guard !existing.contains(where: { flexPattern(for: $0.trigger).lowercased() == pattern }) else {
      throw VoiceSettingsInputError.duplicateReplacement
    }
    return Self(trigger: trigger, replacement: replacement)
  }

  private static func flexPattern(for trigger: String) -> String {
    let chars = trigger.filter { !$0.isWhitespace }
    guard !chars.isEmpty else { return NSRegularExpression.escapedPattern(for: trigger) }
    let core = chars.map { NSRegularExpression.escapedPattern(for: String($0)) }
      .joined(separator: "\\s*")
    return "(?<![a-zA-Z0-9])" + core + "(?![a-zA-Z0-9])"
  }

  static func apply(_ rules: [Self], to text: String) -> String {
    rules.reduce(text) { result, rule in
      guard !rule.trigger.isEmpty,
        let regex = try? NSRegularExpression(pattern: flexPattern(for: rule.trigger), options: [.caseInsensitive])
      else { return result }
      let range = NSRange(result.startIndex..., in: result)
      return regex.stringByReplacingMatches(
        in: result, range: range,
        withTemplate: NSRegularExpression.escapedTemplate(for: rule.replacement))
    }
  }
}

enum VoiceSettingsInputError: LocalizedError {
  case invalidTerm, invalidReplacement, duplicateReplacement

  var errorDescription: String? {
    switch self {
    case .invalidTerm: L10n.text("voice.invalid_term")
    case .invalidReplacement: L10n.text("voice.replacements_invalid")
    case .duplicateReplacement: L10n.text("voice.duplicate_replacement")
    }
  }
}
