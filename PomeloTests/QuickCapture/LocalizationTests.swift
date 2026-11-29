import AppKit
import XCTest

@testable import Pomelo

@MainActor
final class LocalizationTests: XCTestCase {
  private func languageBundle(_ language: String) throws -> Bundle {
    let path = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj"))
    return try XCTUnwrap(Bundle(path: path))
  }

  func testAllLanguagesContainCompleteTranslationsAndMatchingPlaceholders() throws {
    var baseline: [String: String]?
    for language in ["en", "zh-Hans", "zh-Hant"] {
      let bundle = try languageBundle(language)
      let url = try XCTUnwrap(bundle.url(forResource: "Localizable", withExtension: "strings"))
      let values = try XCTUnwrap(
        PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
          as? [String: String])
      if let baseline {
        XCTAssertEqual(Set(values.keys), Set(baseline.keys), language)
        for (key, value) in values {
          XCTAssertEqual(value.components(separatedBy: "%@").count,
                         baseline[key]!.components(separatedBy: "%@").count, key)
        }
      } else { baseline = values }
      XCTAssertGreaterThanOrEqual(values.count, 70)
      for (key, value) in values {
        XCTAssertFalse(value.isEmpty, key)
        XCTAssertNotEqual(key, value)
        XCTAssertEqual(L10n.text(key, bundle: bundle), value, "\(language): \(key)")
      }
    }
  }

  func testNativeLanguageMatchingAndEnglishFallback() {
    let available = Bundle.main.localizations.filter { $0 != "Base" }
    for (preferences, expected) in [
      (["en-US"], "en"), (["zh-CN"], "zh-Hans"), (["zh-TW"], "zh-Hant"),
      (["zh-HK"], "zh-Hant"), (["fr"], "en"), (["zh-Hant", "en"], "zh-Hant"),
    ] {
      XCTAssertEqual(Bundle.preferredLocalizations(from: available, forPreferences: preferences).first,
                     expected, "\(preferences)")
    }
  }

  func testAccessibilityNamesAndUserContentAreLocalizedSeparately() throws {
    let editor = CaptureEditorController(document: MarkdownCodec.decode("- [x] 原文 English 👩🏽‍💻 %@"))
    XCTAssertEqual(editor.textView.accessibilityLabel(), L10n.text("capture.input"))
    let checkbox = try XCTUnwrap(editor.accessibilityCheckboxes.first)
    XCTAssertEqual(checkbox.accessibilityLabel(), L10n.format("checklist.item", editor.document.text))
    let original = editor.document
    for (language, expected) in [("en", "Idea input"), ("zh-Hans", "想法输入"), ("zh-Hant", "想法輸入")] {
      let bundle = try languageBundle(language)
      XCTAssertEqual(L10n.text("capture.input", bundle: bundle), expected)
      XCTAssertTrue(L10n.format("checklist.item", original.text, bundle: bundle).hasSuffix(original.text))
      XCTAssertEqual(editor.document, original)
      XCTAssertTrue(MarkdownCodec.decode(MarkdownCodec.encode(original)).semanticallyEquals(original))
    }
  }

  func testConnectionCheckAnnouncesOnlyTheFinalResult() {
    XCTAssertNil(SettingsConnectionCheck.checking.announcement)
    XCTAssertEqual(SettingsConnectionCheck.verified.announcement,
      L10n.text("settings.connection_verified_announcement"))
    let detail = L10n.text("settings.test_network")
    XCTAssertEqual(SettingsConnectionCheck.failed(detail).announcement,
      L10n.format("settings.connection_failed_announcement", detail))
  }
}
