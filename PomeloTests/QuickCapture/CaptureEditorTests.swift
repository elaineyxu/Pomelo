import AppKit
import XCTest

@testable import Pomelo

@MainActor
final class CaptureEditorTests: XCTestCase {
  func testDestinationShadingAndMonospacedFontClearWithRouting() throws {
    func shadedPixels(in text: CaptureTextView, appearance: NSAppearance, minimumAlpha: CGFloat) throws -> Int {
      let layout = try XCTUnwrap(text.layoutManager)
      let container = try XCTUnwrap(text.textContainer)
      layout.ensureLayout(for: container)
      let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 240,
        pixelsHigh: 32, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
      let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
      NSGraphicsContext.saveGraphicsState()
      defer { NSGraphicsContext.restoreGraphicsState() }
      NSGraphicsContext.current = context
      context.cgContext.clear(CGRect(x: 0, y: 0, width: 240, height: 32))
      appearance.performAsCurrentDrawingAppearance {
        layout.drawBackground(forGlyphRange: layout.glyphRange(for: container), at: NSPoint(x: 4, y: 4))
      }
      var pixels = 0
      for y in 0..<bitmap.pixelsHigh {
        for x in 0..<bitmap.pixelsWide where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > minimumAlpha {
          pixels += 1
        }
      }
      return pixels
    }

    let appearances: [(NSAppearance.Name, CGFloat)] = [
      (.aqua, 0.07), (.darkAqua, 0.17), (.accessibilityHighContrastDarkAqua, 0.17),
    ]
    for (name, minimumAlpha) in appearances {
      let appearance = try XCTUnwrap(NSAppearance(named: name))
      let editor = CaptureEditorController(document: MarkdownCodec.decode("Send @notes"))
      let text = editor.textView
      text.appearance = appearance
      let range = (text.string as NSString).range(of: "@notes")
      let plainPixels = try shadedPixels(in: text, appearance: appearance, minimumAlpha: minimumAlpha)
      editor.activateDestination(.notes, replacing: range)
      let active = text.attributedString().attributes(at: range.location, effectiveRange: nil)
      XCTAssertEqual(active[.foregroundColor] as? NSColor, .labelColor)
      XCTAssertNil(active[.backgroundColor])
      XCTAssertEqual(active[.font] as? NSFont, .monospacedSystemFont(ofSize: 14, weight: .regular))
      XCTAssertNil(text.typingAttributes[.captureDestination])
      XCTAssertEqual(text.typingAttributes[.font] as? NSFont, CaptureProjection.font(.body, marks: []))
      XCTAssertGreaterThan(
        try shadedPixels(in: text, appearance: appearance, minimumAlpha: minimumAlpha), plainPixels + 300, name.rawValue)

      text.deleteBackward(nil)
      let plain = text.attributedString().attributes(at: range.location, effectiveRange: nil)
      XCTAssertEqual(text.string, "Send @notes")
      XCTAssertNil(plain[.captureDestination])
      XCTAssertNil(plain[.backgroundColor])
      XCTAssertEqual(plain[.foregroundColor] as? NSColor, .labelColor)
      XCTAssertEqual(plain[.font] as? NSFont, CaptureProjection.font(.body, marks: []))
      XCTAssertEqual(try shadedPixels(in: text, appearance: appearance, minimumAlpha: minimumAlpha), plainPixels, name.rawValue)
    }
  }

  func testDictionaryTermUsesSelectedTextAndRejectsMultipleLines() {
    let editor = CaptureEditorController(document: MarkdownCodec.decode("Maya 與 PatchPilot\n\n其他內容"))
    let text = editor.textView
    let source = text.string as NSString
    text.setSelectedRange(source.range(of: " PatchPilot"))
    XCTAssertEqual(text.selectedDictionaryTerm, "PatchPilot")
    text.selectAll(nil)
    XCTAssertNil(text.selectedDictionaryTerm)
    text.setSelectedRange(NSRange(location: 0, length: 0))
    XCTAssertNil(text.selectedDictionaryTerm)
  }

  func testTypingPlainTextPreservesSpacesAtNativeEditBoundaries() {
    let editor = CaptureEditorController()
    let text = editor.textView
    var prefix = ""
    for character in "Pomelo QA sample" {
      text.insertText(String(character), replacementRange: text.selectedRange())
      prefix.append(character)
      XCTAssertEqual(text.string, prefix, "Native editing changed the typed prefix")
      XCTAssertEqual(editor.document.text, prefix, "Draft did not retain the typed prefix")
    }
  }

  private func formattingKey(
    _ key: String, modifiers: NSEvent.ModifierFlags = .command, repeatKey: Bool = false
  ) -> NSEvent {
    NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
      windowNumber: 0, context: nil, characters: key, charactersIgnoringModifiers: key,
      isARepeat: repeatKey, keyCode: key.lowercased() == "b" ? 11 : 34)!
  }

  func testFormattingShortcutsToggleSelectionAndShareUndoHistory() async {
    let editor = CaptureEditorController(document: MarkdownCodec.decode("中文 👩🏽‍💻"))
    let selection = NSRange(location: 0, length: editor.textView.string.utf16.count)
    editor.textView.setSelectedRange(selection)
    editor.textView.keyDown(with: formattingKey("b"))
    editor.textView.keyDown(with: formattingKey("i"))
    XCTAssertEqual(editor.document.blocks[0].runs[0].marks, [.bold, .italic])
    XCTAssertEqual(editor.textView.selectedRange(), selection)
    editor.history.undo()
    XCTAssertEqual(editor.document.blocks[0].runs[0].marks, .bold)
    editor.history.redo()
    editor.textView.keyDown(with: formattingKey("b"))
    XCTAssertEqual(editor.document.blocks[0].runs[0].marks, .italic)
    XCTAssertTrue(editor.document.semanticallyEquals(MarkdownCodec.decode(MarkdownCodec.encode(editor.document))))
  }

  func testFormattingShortcutsWithoutSelectionStyleSubsequentTyping() async {
    let editor = CaptureEditorController()
    editor.textView.keyDown(with: formattingKey("b"))
    editor.textView.keyDown(with: formattingKey("i"))
    XCTAssertTrue(editor.document.isEmpty)
    XCTAssertFalse(editor.history.canUndo)
    editor.textView.insertText("强调", replacementRange: editor.textView.selectedRange())
    XCTAssertEqual(editor.document.blocks[0].runs[0].marks, [.bold, .italic])
    editor.textView.keyDown(with: formattingKey("b"))
    editor.textView.keyDown(with: formattingKey("i"))
    editor.textView.insertText("正文", replacementRange: editor.textView.selectedRange())
    XCTAssertEqual(editor.document.blocks[0].runs, [
      CaptureRun(text: "强调", marks: [.bold, .italic]), CaptureRun(text: "正文"),
    ])
    editor.history.undo()
    XCTAssertEqual(editor.document.text, "强调")
    editor.history.redo()
    XCTAssertEqual(editor.document.text, "强调正文")
  }

  func testFormattingShortcutDoesNotChangeMarkedTextOrRepeatToggle() async {
    let editor = CaptureEditorController()
    editor.textView.setMarkedText(
      "ni", selectedRange: NSRange(location: 2, length: 0),
      replacementRange: NSRange(location: NSNotFound, length: 0))
    editor.textView.keyDown(with: formattingKey("b"))
    editor.textView.keyDown(with: formattingKey("i"))
    XCTAssertTrue(editor.textView.hasMarkedText())
    XCTAssertTrue(editor.document.isEmpty)
    editor.textView.unmarkText()
    XCTAssertTrue(editor.document.blocks[0].runs[0].marks.isEmpty)
    editor.textView.setSelectedRange(NSRange(location: 0, length: 2))
    editor.textView.keyDown(with: formattingKey("b"))
    editor.textView.keyDown(with: formattingKey("b", repeatKey: true))
    XCTAssertEqual(editor.document.blocks[0].runs[0].marks, .bold)
  }

  func testTypingFormatResetsWhenCaretMoves() async {
    let editor = CaptureEditorController(document: MarkdownCodec.decode("普通文字"))
    editor.textView.setSelectedRange(NSRange(location: 4, length: 0))
    editor.textView.keyDown(with: formattingKey("b"))
    editor.textView.setSelectedRange(NSRange(location: 0, length: 0))
    editor.textView.insertText("新", replacementRange: editor.textView.selectedRange())
    XCTAssertEqual(editor.document.blocks[0].runs, [CaptureRun(text: "新普通文字")])
  }

  func testEmptyAndTrailingLineAreMeasuredWithoutDoubleCountingCaretLine() async {
    let editor = CaptureEditorController()
    editor.scrollView.frame = NSRect(x: 0, y: 0, width: 280, height: 20)
    editor.scrollView.tile()
    var measured: CGFloat = 0
    editor.onMeasure = { measured = $0 }
    for text in ["", "Ag", "中文", "Ag 中文", "Ag\n", "\n"] {
      editor.replaceDocument(MarkdownCodec.decode(text))
      editor.measure(width: 280)
      let layout = editor.textView.layoutManager!
      let container = editor.textView.textContainer!
      let extent = max(layout.usedRect(for: container).maxY, layout.extraLineFragmentRect.maxY)
      XCTAssertEqual(measured, ceil(max(20, extent + 2)), "text: \(text.debugDescription)")
      if text.isEmpty { XCTAssertEqual(measured, 20) }
    }
  }
  func testGrowingTextDoesNotEnableScrollerBeforeExpansionLimit() async {
    let editor = CaptureEditorController()
    editor.scrollView.frame = NSRect(x: 0, y: 0, width: 280, height: 20)
    editor.scrollView.tile()
    for index in 0..<5 {
      editor.textView.insertText("第\(index)行", replacementRange: editor.textView.selectedRange())
      editor.insertParagraph()
      editor.measure(width: 280, maximumViewportHeight: 256)
      XCTAssertEqual(editor.scrollView.scrollerStyle, .overlay)
      XCTAssertFalse(editor.scrollView.hasVerticalScroller)
      XCTAssertEqual(editor.scrollView.contentSize.width, 280, accuracy: 0.5)
      XCTAssertEqual(editor.textView.frame.width, 280, accuracy: 0.5)
    }
  }

  func testCaretAutoScrollCannotClipFirstLineWhileWindowExpands() async {
    let editor = CaptureEditorController()
    editor.scrollView.frame = NSRect(x: 0, y: 0, width: 280, height: 20)
    editor.scrollView.tile()
    editor.textView.insertText("首行", replacementRange: NSRange(location: 0, length: 0))
    editor.insertParagraph()
    editor.measure(width: 280, maximumViewportHeight: 256)
    let end = NSRange(location: editor.textView.string.utf16.count, length: 0)
    for height: CGFloat in [20, 24, 30, 40] {
      editor.scrollView.setFrameSize(NSSize(width: 280, height: height))
      editor.scrollView.tile()
      editor.textView.scrollRangeToVisible(end)
      XCTAssertEqual(editor.scrollView.contentView.bounds.origin.y, 0, accuracy: 0.5)
      XCTAssertFalse(editor.scrollView.hasVerticalScroller)
    }
    editor.insertParagraph()
    editor.measure(width: 280, maximumViewportHeight: 20)
    editor.textView.scrollRangeToVisible(NSRange(location: editor.textView.string.utf16.count, length: 0))
    XCTAssertGreaterThan(editor.scrollView.contentView.bounds.origin.y, 0)
  }

  func testWordWrappingAtHeightLimitKeepsCaretAtBottomThroughoutExpansion() async {
    let editor = CaptureEditorController()
    let limit: CGFloat = 65
    editor.scrollView.frame = NSRect(x: 0, y: 0, width: 140, height: 20)
    editor.scrollView.tile()
    var measured: CGFloat = 20
    editor.onMeasure = { measured = $0 }
    editor.measure(width: 140, maximumViewportHeight: limit)
    var beforeOverflow = editor.document
    for _ in 0..<100 {
      beforeOverflow = editor.document
      editor.textView.insertText(" word", replacementRange: editor.textView.selectedRange())
      if editor.scrollView.hasVerticalScroller { break }
      editor.scrollView.setFrameSize(NSSize(width: 140, height: measured))
      editor.scrollView.tile()
    }
    XCTAssertTrue(editor.scrollView.hasVerticalScroller)
    XCTAssertGreaterThan(measured, limit)
    let previousHeight = editor.scrollView.contentSize.height
    XCTAssertLessThan(previousHeight, limit)
    let caret = editor.textView.selectedRange()
    editor.textView.scrollRangeToVisible(caret)
    let bottomGap = measured - editor.scrollView.contentView.bounds.maxY
    XCTAssertLessThanOrEqual(abs(bottomGap), 2)
    // The window has not finished its final few points of expansion yet.
    editor.scrollView.setFrameSize(NSSize(width: 140, height: (previousHeight + limit) / 2))
    editor.scrollView.tile()
    XCTAssertEqual(measured - editor.scrollView.contentView.bounds.maxY, bottomGap, accuracy: 0.5)
    editor.scrollView.setFrameSize(NSSize(width: 140, height: limit))
    editor.scrollView.tile()
    XCTAssertGreaterThan(editor.scrollView.contentView.bounds.origin.y, 0)
    XCTAssertLessThanOrEqual(editor.scrollView.contentView.bounds.origin.y, measured - limit + 0.5)
    XCTAssertEqual(editor.textView.selectedRange(), caret)
    XCTAssertEqual(editor.textView.frame.width, 140, accuracy: 0.5)
    editor.replaceDocument(beforeOverflow)
    XCTAssertFalse(editor.scrollView.hasVerticalScroller)
    XCTAssertEqual(editor.scrollView.contentView.bounds.origin.y, 0, accuracy: 0.5)
  }

  func testOverflowUsesSmallOverlayAndShrinkingRestoresTop() async {
    let source = Array(repeating: "中文 English 长文本", count: 40).joined(separator: "\n\n")
    let editor = CaptureEditorController(document: MarkdownCodec.decode(source))
    editor.scrollView.frame = NSRect(x: 0, y: 0, width: 280, height: 100)
    editor.scrollView.tile()
    editor.measure(width: 280, maximumViewportHeight: 100)
    XCTAssertTrue(editor.scrollView.hasVerticalScroller)
    XCTAssertEqual(editor.scrollView.scrollerStyle, .overlay)
    XCTAssertEqual(editor.scrollView.verticalScroller?.controlSize, .small)
    editor.textView.scrollRangeToVisible(NSRange(location: editor.textView.string.utf16.count, length: 0))
    XCTAssertGreaterThan(editor.scrollView.contentView.bounds.origin.y, 0)
    editor.replaceDocument(MarkdownCodec.decode("短句"))
    editor.measure(width: 280, maximumViewportHeight: 100)
    XCTAssertFalse(editor.scrollView.hasVerticalScroller)
    XCTAssertEqual(editor.scrollView.contentSize.width, 280, accuracy: 0.5)
    XCTAssertEqual(editor.scrollView.contentView.bounds.origin.y, 0, accuracy: 0.5)
  }

  func testViewportHeightChangesDoNotReflowMeasuredContent() async {
    let editor = CaptureEditorController(document: MarkdownCodec.decode("第一行\n\n第二行\n\n第三行"))
    var heights: [CGFloat] = []
    editor.onMeasure = { heights.append($0) }
    for height: CGFloat in [20, 32, 60, 200, 60, 20] {
      editor.scrollView.frame = NSRect(x: 0, y: 0, width: 280, height: height)
      editor.scrollView.tile()
      editor.measure(width: 280, maximumViewportHeight: 256)
    }
    XCTAssertEqual(Set(heights).count, 1)
    XCTAssertFalse(editor.scrollView.hasVerticalScroller)
  }
  func testUnicodeTypingSharesUndoHistoryWithFormatting() async {
    let editor = CaptureEditorController()
    let text = "中文 👩🏽‍💻 e\u{301}"
    editor.textView.insertText(text, replacementRange: NSRange(location: 0, length: 0))
    XCTAssertEqual(editor.document.text, text)
    editor.textView.setSelectedRange(NSRange(location: 0, length: 2))
    editor.apply("bold")
    XCTAssertTrue(editor.document.blocks[0].runs[0].marks.contains(.bold))
    editor.history.undo()
    XCTAssertEqual(editor.document.blocks[0].runs, [CaptureRun(text: text)])
    editor.history.undo()
    XCTAssertTrue(editor.document.isEmpty)
    editor.history.redo()
    editor.history.redo()
    XCTAssertEqual(editor.document.text, text)
    XCTAssertTrue(editor.document.blocks[0].runs[0].marks.contains(.bold))
  }
  func testTypedMarkdownRendersAndMapsUnicodeCaret() async {
    let editor = CaptureEditorController()
    let source = "**中文👩🏽‍💻**"
    editor.textView.insertText(source, replacementRange: NSRange(location: 0, length: 0))
    XCTAssertEqual(editor.textView.string, "中文👩🏽‍💻")
    XCTAssertEqual(editor.textView.selectedRange().location, ("中文👩🏽‍💻" as NSString).length)
    XCTAssertTrue(editor.document.blocks[0].runs[0].marks.contains(.bold))
    editor.history.undo()
    XCTAssertTrue(editor.document.isEmpty)
  }
  func testRepeatedWordsKeepExactSelectionWhenApplyingHeading() async {
    let editor = CaptureEditorController(document: MarkdownCodec.decode("重复 重复 重复"))
    editor.textView.setSelectedRange(NSRange(location: 3, length: 2))
    editor.apply("h1")
    XCTAssertEqual(editor.textView.selectedRange(), NSRange(location: 3, length: 2))
    XCTAssertEqual(editor.document.blocks[0].kind, .h1)
    editor.textView.attributedString().enumerateAttribute(
      .font, in: NSRange(location: 0, length: editor.textView.string.utf16.count)
    ) { value, _, _ in
      XCTAssertLessThanOrEqual((value as? NSFont)?.pointSize ?? 100, 15)
    }
  }
  func testChecklistNewItemExitAndUndo() async {
    let editor = CaptureEditorController(document: MarkdownCodec.decode("- [x] 第一项"))
    let first = editor.document.blocks[0].id
    editor.toggleChecklist(first)
    XCTAssertFalse(editor.document.blocks[0].checked)
    editor.history.undo()
    XCTAssertTrue(editor.document.blocks[0].checked)
    editor.textView.setSelectedRange(
      NSRange(location: editor.textView.string.utf16.count, length: 0))
    editor.insertParagraph()
    XCTAssertEqual(editor.document.blocks.count, 2)
    XCTAssertEqual(editor.document.blocks[1].kind, .checklist)
    XCTAssertFalse(editor.document.blocks[1].checked)
    editor.insertParagraph()
    XCTAssertEqual(editor.document.blocks[1].kind, .body)
    editor.history.undo()
    XCTAssertEqual(editor.document.blocks[1].kind, .checklist)
  }
  func testFrozenTranscriptAlsoDisablesChecklistControls() async throws {
    let editor = CaptureEditorController(document: MarkdownCodec.decode("- [ ] Follow up"))
    let id = editor.document.blocks[0].id
    let checkbox = try XCTUnwrap(editor.accessibilityCheckboxes.first)
    editor.setEditable(false)
    XCTAssertFalse(editor.textView.isEditable)
    XCTAssertFalse(checkbox.isEnabled)
    editor.toggleChecklist(id)
    XCTAssertFalse(editor.document.blocks[0].checked)
    editor.setEditable(true)
    XCTAssertTrue(checkbox.isEnabled)
    editor.toggleChecklist(id)
    XCTAssertTrue(editor.document.blocks[0].checked)
  }
  func testInputMethodCompositionDoesNotSubmitOrPersistUntilCommit() async {
    let editor = CaptureEditorController()
    var commits = 0
    var sends = 0
    editor.onChange = { _ in commits += 1 }
    editor.onSubmit = { sends += 1 }
    editor.textView.setMarkedText(
      "ni", selectedRange: NSRange(location: 2, length: 0),
      replacementRange: NSRange(location: NSNotFound, length: 0))
    XCTAssertTrue(editor.textView.hasMarkedText())
    editor.commitNativeEdit()
    XCTAssertTrue(editor.document.isEmpty)
    XCTAssertFalse(
      editor.textView(editor.textView, doCommandBy: #selector(NSResponder.insertNewline(_:))))
    XCTAssertEqual(sends, 0)
    editor.textView.setMarkedText(
      "你", selectedRange: NSRange(location: 1, length: 0),
      replacementRange: NSRange(location: NSNotFound, length: 0))
    editor.textView.unmarkText()
    XCTAssertEqual(editor.document.text, "你")
    XCTAssertEqual(commits, 1)
    XCTAssertTrue(
      editor.textView(editor.textView, doCommandBy: #selector(NSResponder.insertNewline(_:))))
    XCTAssertEqual(sends, 1)
  }
  func testDeletingAllIsUndoableAndDoesNotRetainListStructure() async {
    let editor = CaptureEditorController(document: MarkdownCodec.decode("- [x] 内容"))
    editor.textView.setSelectedRange(
      NSRange(location: 0, length: editor.textView.string.utf16.count))
    editor.textView.insertText("", replacementRange: editor.textView.selectedRange())
    XCTAssertTrue(editor.document.isEmpty)
    editor.history.undo()
    XCTAssertEqual(editor.document.blocks[0].kind, .checklist)
    XCTAssertTrue(editor.document.blocks[0].checked)
    editor.history.redo()
    XCTAssertTrue(editor.document.isEmpty)
  }
  func testRichPasteNormalizesFontsAndKeepsBold() async {
    let editor = CaptureEditorController()
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let rich = NSAttributedString(
      string: "大字", attributes: [.font: NSFont.boldSystemFont(ofSize: 42)])
    let data = rich.rtf(from: NSRange(location: 0, length: rich.length), documentAttributes: [:])!
    board.setData(data, forType: .rtf)
    editor.paste(board)
    XCTAssertEqual(editor.document.text, "大字")
    XCTAssertTrue(editor.document.blocks[0].runs[0].marks.contains(.bold))
    XCTAssertEqual(
      (editor.textView.attributedString().attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?
        .pointSize, 15)
  }
  func testParagraphEditPreservesOtherNodeIDsAndFormatting() async {
    let editor = CaptureEditorController(document: MarkdownCodec.decode("**第一段**\n\n第二段\n\n第三段"))
    let ids = editor.document.blocks.map(\.id)
    let range = editor.projection.segments[1].text
    editor.textView.insertText("👩🏽‍💻 修改", replacementRange: range)
    XCTAssertEqual(editor.document.blocks.map(\.id), ids)
    XCTAssertTrue(editor.document.blocks[0].runs[0].marks.contains(.bold))
    XCTAssertEqual(editor.document.blocks[2].text, "第三段")
  }
  func testChecklistExposesAccessibleNativeCheckboxes() async {
    let editor = CaptureEditorController(document: MarkdownCodec.decode("- [ ] 待办\n- [x] 完成"))
    let buttons = editor.textView.accessibilityChildren()?.compactMap { $0 as? NSButton } ?? []
    XCTAssertEqual(buttons.count, 2)
    XCTAssertEqual(buttons.first?.accessibilityRole(), .checkBox)
    XCTAssertEqual(buttons.first?.state, .off)
    buttons.first?.performClick(nil)
    XCTAssertTrue(editor.document.blocks[0].checked)
    editor.history.undo()
    XCTAssertFalse(editor.document.blocks[0].checked)
  }
  func testInlinePasteAtHeadingStartKeepsParagraphStyle() async {
    let editor = CaptureEditorController(document: MarkdownCodec.decode("# 原标题"))
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.setString("添加", forType: .string)
    editor.textView.setSelectedRange(NSRange(location: 0, length: 0))
    editor.paste(board)
    XCTAssertEqual(editor.document.blocks[0].kind, .h1)
    XCTAssertEqual(editor.document.text, "添加原标题")
  }
  func testUnsupportedAttachmentDoesNotReplaceSelectedDraft() async {
    let editor = CaptureEditorController(document: MarkdownCodec.decode("保留文字"))
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.setData(Data([0, 1, 2]), forType: .tiff)
    editor.textView.setSelectedRange(NSRange(location: 0, length: 4))
    var feedback: String?
    editor.onFeedback = { feedback = $0 }
    editor.paste(board)
    XCTAssertEqual(editor.document.text, "保留文字")
    XCTAssertNotNil(feedback)
  }

  func testLongTextUsesRealLayoutAndRemainsScrollableToEnd() async {
    let source = Array(repeating: "中文与 English 👩🏽‍💻 长文本输入", count: 80).joined(separator: "\n\n")
    let editor = CaptureEditorController(document: MarkdownCodec.decode(source))
    editor.scrollView.frame = NSRect(x: 0, y: 0, width: 260, height: 200)
    editor.scrollView.tile()
    var measured: CGFloat = 0
    editor.onMeasure = { measured = $0 }
    editor.measure(width: editor.scrollView.contentSize.width)
    XCTAssertGreaterThan(measured, 280)
    XCTAssertGreaterThan(editor.textView.frame.height, editor.scrollView.contentSize.height)
    let end = editor.textView.string.utf16.count
    editor.textView.setSelectedRange(NSRange(location: end, length: 0))
    editor.textView.scrollRangeToVisible(NSRange(location: end, length: 0))
    XCTAssertGreaterThan(editor.scrollView.contentView.bounds.origin.y, 0)
    XCTAssertEqual(editor.document.blocks.count, 80)
  }

  func testApplyingNumberedFormatInsideListKeepsContinuousNumbering() async {
    let editor = CaptureEditorController(document: MarkdownCodec.decode("1. 第一项\n2. 第二项\n3. 第三项"))
    editor.textView.setSelectedRange(editor.projection.segments[1].text)
    editor.apply("numbered")
    XCTAssertEqual(editor.document.blocks.map(\.ordinal), [1, 2, 3])
    XCTAssertTrue(
      editor.document.semanticallyEquals(
        MarkdownCodec.decode(MarkdownCodec.encode(editor.document))))
  }
}
