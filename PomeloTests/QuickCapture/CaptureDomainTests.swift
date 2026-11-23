import XCTest

@testable import Pomelo

final class CaptureDomainTests: XCTestCase {
  func testSinglePressWaitsForDoublePressWindow() {
    var machine = ShortcutGestureMachine()
    XCTAssertEqual(machine.press(at: 0), [])
    XCTAssertEqual(machine.release(at: 0.05), [])
    XCTAssertEqual(machine.advance(to: 0.299), [])
    XCTAssertEqual(machine.advance(to: 0.3), [.toggle])
    XCTAssertEqual(machine.advance(to: 1), [])
  }
  func testDoublePressDoesNotToggleFirst() {
    var machine = ShortcutGestureMachine()
    _ = machine.press(at: 0)
    _ = machine.release(at: 0.02)
    XCTAssertEqual(machine.press(at: 0.1), [])
    XCTAssertEqual(machine.release(at: 0.15), [.startContinuous])
    XCTAssertNil(machine.deadline)
  }
  func testHoldReleaseAndRepeatedKeyDown() {
    var machine = ShortcutGestureMachine()
    _ = machine.press(at: 1)
    XCTAssertEqual(machine.press(at: 1.2), [])
    XCTAssertEqual(machine.advance(to: 1.35), [.startHold])
    XCTAssertEqual(machine.advance(to: 2), [])
    XCTAssertEqual(machine.release(at: 2.1), [.stop])
    XCTAssertEqual(machine.release(at: 2.2), [])
    XCTAssertEqual(machine.advance(to: 3), [])
  }
  func testSecondPressCanBecomeHold() {
    var machine = ShortcutGestureMachine()
    _ = machine.press(at: 0)
    _ = machine.release(at: 0.01)
    _ = machine.press(at: 0.1)
    XCTAssertEqual(machine.advance(to: 0.46), [.startHold])
    XCTAssertEqual(machine.release(at: 0.5), [.stop])
  }
  func testStopConsumesReleaseAndResetInvalidatesTimer() {
    var machine = ShortcutGestureMachine()
    XCTAssertEqual(machine.press(at: 0, recording: true), [.stop])
    XCTAssertEqual(machine.release(at: 0.1), [])
    _ = machine.press(at: 1)
    machine.reset()
    XCTAssertEqual(machine.advance(to: 5), [])
    XCTAssertEqual(machine.release(at: 5), [])
  }
  func testUnavailableVoiceConsumesHoldRelease() {
    var machine = ShortcutGestureMachine()
    _ = machine.press(at: 0)
    XCTAssertEqual(machine.advance(to: 0.4), [.startHold])
    machine.rejectRecording()
    XCTAssertEqual(machine.release(at: 1), [])
    XCTAssertEqual(machine.advance(to: 2), [])
  }
  func testShortcutValidation() {
    XCTAssertTrue(CaptureShortcut.default.isValid)
    XCTAssertFalse(CaptureShortcut(keyCode: 12, modifiers: 0).isValid)
    XCTAssertFalse(CaptureShortcut(keyCode: 12, modifiers: CaptureShortcut.shift).isValid)
    XCTAssertFalse(CaptureShortcut(keyCode: 59, modifiers: CaptureShortcut.control).isValid)
    XCTAssertFalse(
      CaptureShortcut(schemaVersion: 2, keyCode: 12, modifiers: CaptureShortcut.control).isValid)
  }
  func testMarkdownSupportedFormatsAndUnicodeRoundTrip() {
    let samples = [
      "今天想到的中文与 English 👩🏽‍💻 e\u{301}", "# 标题\n\n## 小标题",
      "**重点**，*语气*，***组合***", "1. 第一项\n2. 第二项",
      "- 一个\n- 两个", "- [ ] 未完成\n- [x] 已完成",
      "正文\n\n- 清单\n\n后文", "第一段\n\n\n\n第三段\n\n",
      "\\*字面星号\\* 与 a\\_b 和 https://example.com/a?q=1", "重复 **重复** 再重复",
    ]
    for source in samples {
      let document = MarkdownCodec.decode(source)
      let encoded = MarkdownCodec.encode(document)
      let decoded = MarkdownCodec.decode(encoded)
      XCTAssertTrue(
        document.semanticallyEquals(decoded), "\(source)\n→\(encoded)\n\(document)\n\(decoded)")
    }
  }
  func testChecklistParsedAsState() {
    let document = MarkdownCodec.decode("- [ ] 待办\n- [x] 完成")
    XCTAssertEqual(document.blocks.map(\.kind), [.checklist, .checklist])
    XCTAssertEqual(document.blocks.map(\.checked), [false, true])
  }
  func testUnsupportedStructuresPreserveLiteralContent() {
    for source in ["> 引用", "```swift\nlet a = 1\n```", "- 外层\n  - 内层", "[链接](https://example.com)"]
    {
      let document = MarkdownCodec.decode(source)
      XCTAssertEqual(document.text, source)
      XCTAssertTrue(
        document.semanticallyEquals(MarkdownCodec.decode(MarkdownCodec.encode(document))), source)
    }
  }
  func testWhitespaceIsNotDeletionOrSendableContent() {
    let document = CaptureDocument(blocks: [CaptureBlock(runs: [CaptureRun(text: "  ")])])
    XCTAssertFalse(document.isEmpty)
    XCTAssertFalse(document.hasSendableContent)
    XCTAssertEqual(MarkdownCodec.decode("  ").text, "  ")
  }
  func testAdjacentInlineFormattingRoundTrips() {
    for (one, two) in [
      ("中文👩🏽‍💻", " English e\u{301}"), ("hello", "world"), ("a", "*b"), ("a!", "b"), ("a_", "b_"),
      ("(a)", "[b]"),
    ] {
      for left in 0...3 {
        for right in 0...3 {
          var document = CaptureDocument(blocks: [
            CaptureBlock(runs: [
              CaptureRun(text: one, marks: CaptureMarks(rawValue: left)),
              CaptureRun(text: two, marks: CaptureMarks(rawValue: right)),
            ])
          ])
          document.normalize()
          let encoded = MarkdownCodec.encode(document)
          XCTAssertTrue(
            document.semanticallyEquals(MarkdownCodec.decode(encoded)),
            "\(left),\(right): \(encoded)")
        }
      }
    }
  }
  func testEmptyListItemsRetainTypeAndChecklistStateOnExport() {
    for kind in [CaptureBlockKind.bullet, .numbered, .checklist] {
      for checked in [false, true] where kind == .checklist || !checked {
        var document = CaptureDocument(blocks: [CaptureBlock(kind: kind, checked: checked)])
        document.normalize()
        XCTAssertTrue(
          document.semanticallyEquals(MarkdownCodec.decode(MarkdownCodec.encode(document))))
      }
    }
  }
}
