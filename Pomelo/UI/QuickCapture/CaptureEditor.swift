import AppKit
import SwiftUI

@MainActor
private final class CaptureClipView: NSClipView {
  var locksToTop = true
  private(set) var pendingViewportHeight: CGFloat?
  var onViewportExpansion: (() -> Void)?
  var onPreviewResize: ((NSPoint) -> Void)?
  var hasVoicePreview = false
  private var isFollowingExpansion = false

  override func setFrameSize(_ newSize: NSSize) {
    let previousBounds = bounds
    super.setFrameSize(newSize)
    followViewportChange(from: previousBounds)
  }

  override func setBoundsSize(_ newSize: NSSize) {
    let previousBounds = bounds
    super.setBoundsSize(newSize)
    followViewportChange(from: previousBounds)
  }

  func configureScrolling(_ enabled: Bool, afterViewportHeight height: CGFloat?) {
    pendingViewportHeight = enabled ? height : nil
    locksToTop = !enabled
    if let height, bounds.height >= height - 0.5 { pendingViewportHeight = nil }
  }

  private func followViewportChange(from previousBounds: NSRect) {
    let previewResized = hasVoicePreview && !locksToTop && bounds.height != previousBounds.height
    guard !isFollowingExpansion, previewResized || pendingViewportHeight != nil else { return }
    isFollowingExpansion = true
    defer { isFollowingExpansion = false }
    if previewResized {
      onPreviewResize?(previousBounds.origin)
    } else {
      onViewportExpansion?()
    }
    if let height = pendingViewportHeight, bounds.height >= height - 0.5 { pendingViewportHeight = nil }
  }
  override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
    var bounds = super.constrainBoundsRect(proposedBounds)
    if locksToTop { bounds.origin.y = 0 }
    return bounds
  }
  override func scroll(to newOrigin: NSPoint) {
    super.scroll(to: locksToTop ? .zero : newOrigin)
  }
}

extension NSAttributedString.Key {
  static let captureNode = Self("Pomelo.node")
  static let captureKind = Self("Pomelo.kind")
  static let captureMarks = Self("Pomelo.marks")
  static let captureMarker = Self("Pomelo.marker")
  static let captureChecked = Self("Pomelo.checked")
  static let captureOrdinal = Self("Pomelo.ordinal")
  static let captureList = Self("Pomelo.list")
  static let captureDestination = Self("Pomelo.destination")
}

private final class CaptureLayoutManager: NSLayoutManager {
  private static let destinationShading = NSColor(name: nil) { appearance in
    let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    return isDark ? .white.withAlphaComponent(0.22) : .black.withAlphaComponent(0.09)
  }

  override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
    defer { super.drawBackground(forGlyphRange: glyphsToShow, at: origin) }
    guard glyphsToShow.length > 0, let storage = textStorage,
      let container = textContainer(forGlyphAt: glyphsToShow.location, effectiveRange: nil)
    else { return }
    let visible = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
    let wholeText = NSRange(location: 0, length: storage.length)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    Self.destinationShading.setFill()
    storage.enumerateAttribute(.captureDestination, in: visible) { destination, range, _ in
      guard destination != nil else { return }
      // Use the full label geometry even when AppKit redraws just a few glyphs.
      var label = NSRange()
      _ = storage.attribute(.captureDestination, at: range.location, longestEffectiveRange: &label, in: wholeText)
      let glyphs = glyphRange(forCharacterRange: label, actualCharacterRange: nil)
      enumerateEnclosingRects(forGlyphRange: glyphs,
        withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container)
      { rect, _ in
        let left = max(0, rect.minX - 3)
        let right = min(container.containerSize.width, rect.maxX + 3)
        guard right > left, rect.height > 2 else { return }
        let bounds = NSRect(x: origin.x + left, y: origin.y + rect.minY + 1,
          width: right - left, height: rect.height - 2)
        NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill()
      }
    }
  }
}

struct CaptureProjection {
  struct Segment {
    var id: UUID
    var full: NSRange
    var text: NSRange
  }
  var attributed: NSAttributedString
  var segments: [Segment]

  @MainActor
  static func make(_ document: CaptureDocument) -> Self {
    let result = NSMutableAttributedString(string: "")
    var segments: [Segment] = []
    for (index, block) in document.blocks.enumerated() {
      let start = result.length
      let paragraph = NSMutableParagraphStyle()
      paragraph.lineSpacing = 2
      paragraph.headIndent = block.kind.isList ? 20 : 0
      var attributes: [NSAttributedString.Key: Any] = [
        .captureNode: block.id.uuidString, .captureKind: block.kind.rawValue,
        .captureChecked: block.checked, .captureOrdinal: block.ordinal,
        .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph,
        .font: font(block.kind, marks: []),
      ]
      if let listID = block.listID { attributes[.captureList] = listID.uuidString }
      var marker = ""
      switch block.kind {
      case .bullet: marker = "• "
      case .numbered: marker = "\(block.ordinal). "
      case .checklist:
        let cell = NSTextAttachmentCell(imageCell: NSImage(size: NSSize(width: 18, height: 18)))
        let attachment = NSTextAttachment()
        attachment.attachmentCell = cell
        let placeholder = NSMutableAttributedString(attachment: attachment)
        placeholder.addAttributes(
          attributes.merging([.captureMarker: true]) { _, new in new },
          range: NSRange(location: 0, length: placeholder.length))
        result.append(placeholder)
        marker = " "
      default: break
      }
      if !marker.isEmpty {
        result.append(
          NSAttributedString(
            string: marker, attributes: attributes.merging([.captureMarker: true]) { _, new in new }
          ))
      }
      let textStart = result.length
      for run in block.runs {
        var inline = attributes
        inline[.captureMarks] = run.marks.rawValue
        inline[.font] = font(block.kind, marks: run.marks)
        if let destination = run.destination {
          inline[.captureDestination] = destination.rawValue
          inline[.font] = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        }
        result.append(NSAttributedString(string: run.text, attributes: inline))
      }
      segments.append(
        Segment(
          id: block.id, full: NSRange(location: start, length: result.length - start),
          text: NSRange(location: textStart, length: result.length - textStart)))
      if index < document.blocks.count - 1 {
        result.append(NSAttributedString(string: "\n", attributes: attributes))
      }
    }
    return Self(attributed: result, segments: segments)
  }

  @MainActor
  static func font(_ kind: CaptureBlockKind, marks: CaptureMarks) -> NSFont {
    let weight: NSFont.Weight =
      marks.contains(.bold) || kind == .h1 ? .bold : kind == .h2 ? .semibold : .regular
    let base = NSFont.systemFont(ofSize: 15, weight: weight)
    return marks.contains(.italic)
      ? NSFontManager.shared.convert(base, toHaveTrait: .italicFontMask) : base
  }

  func segment(at position: Int) -> Segment? {
    segments.last(where: { $0.full.location <= position }) ?? segments.first
  }

  struct Bookmark {
    var node: UUID
    var offset: Int
  }
  func bookmark(_ position: Int) -> Bookmark? {
    guard let segment = segment(at: position) else { return nil }
    return Bookmark(
      node: segment.id, offset: min(segment.text.length, max(0, position - segment.text.location)))
  }
  func position(_ bookmark: Bookmark?) -> Int {
    guard let bookmark, let segment = segments.first(where: { $0.id == bookmark.node }) else {
      return attributed.length
    }
    return segment.text.location + min(bookmark.offset, segment.text.length)
  }
}

@MainActor
final class CaptureTextView: NSTextView {
  weak var captureEditor: CaptureEditorController?
  var onAddDictionaryTerm: ((String) -> Void)?
  override func accessibilityChildren() -> [Any]? {
    let checkboxes = captureEditor?.accessibilityCheckboxes ?? []
    return checkboxes.isEmpty ? super.accessibilityChildren() : checkboxes
  }
  // NSTextView must not register a second native undo stream during storage projection.
  // Undo/Redo responder actions below route to the document transaction manager.
  override var undoManager: UndoManager? { nil }

  override func menu(for event: NSEvent) -> NSMenu? {
    let menu = super.menu(for: event)
    let position = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
    let route = captureEditor?.destinationRange(at: position)
    let term = onAddDictionaryTerm == nil ? nil : selectedDictionaryTerm
    guard route != nil || term != nil else { return menu }
    let contextualMenu = (menu?.copy() as? NSMenu) ?? NSMenu()
    if contextualMenu.numberOfItems > 0 { contextualMenu.addItem(.separator()) }
    if let route {
      let action = NSMenuItem(title: L10n.text("destination.convert_to_text"),
        action: #selector(convertDestinationToText(_:)), keyEquivalent: "")
      action.target = self
      action.representedObject = NSValue(range: route)
      contextualMenu.addItem(action)
    }
    if let term {
      let action = NSMenuItem(title: L10n.text("voice.add_dictionary_term"),
        action: #selector(addDictionaryTerm(_:)), keyEquivalent: "")
      action.target = self
      action.representedObject = term
      contextualMenu.addItem(action)
    }
    return contextualMenu
  }

  @objc private func convertDestinationToText(_ item: NSMenuItem) {
    guard let range = (item.representedObject as? NSValue)?.rangeValue else { return }
    captureEditor?.convertDestinationToText(range)
  }

  var selectedDictionaryTerm: String? {
    let range = selectedRange()
    let text = string as NSString
    guard !hasMarkedText(), range.location != NSNotFound, range.length > 0, NSMaxRange(range) <= text.length
    else { return nil }
    let term = text.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !term.isEmpty, term.unicodeScalars.count <= 100, term.rangeOfCharacter(from: .newlines) == nil
    else { return nil }
    return term
  }

  @objc private func addDictionaryTerm(_ item: NSMenuItem) {
    guard let term = item.representedObject as? String else { return }
    onAddDictionaryTerm?(term)
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if window?.isKeyWindow == true, window?.firstResponder === self,
      handleFormattingShortcut(event)
    { return true }
    return super.performKeyEquivalent(with: event)
  }

  private func handleFormattingShortcut(_ event: NSEvent) -> Bool {
    guard event.type == .keyDown,
      event.modifierFlags.intersection([.command, .shift, .control, .option]) == .command,
      let key = event.charactersIgnoringModifiers?.lowercased(),
      key == "b" || key == "i", let captureEditor
    else { return false }
    // Consume composition-time shortcuts without letting native font conversion
    // bypass the semantic document or disturb the input method's marked text.
    if !hasMarkedText(), !event.isARepeat {
      captureEditor.apply(key == "b" ? "bold" : "italic")
    }
    return true
  }

  override func keyDown(with event: NSEvent) {
    if handleFormattingShortcut(event) { return }
    let modifiers = event.modifierFlags.intersection([.command, .shift, .control, .option])
    if !hasMarkedText(), modifiers == .command, event.charactersIgnoringModifiers == "z" {
      undo(nil)
      return
    }
    if !hasMarkedText(), modifiers == [.command, .shift],
      event.charactersIgnoringModifiers?.lowercased() == "z"
    {
      redo(nil)
      return
    }
    if !hasMarkedText(), event.keyCode == 36 || event.keyCode == 76, modifiers == .shift {
      captureEditor?.insertParagraph()
      return
    }
    super.keyDown(with: event)
  }
  override func unmarkText() {
    let wasComposing = hasMarkedText()
    super.unmarkText()
    if wasComposing {
      captureEditor?.commitNativeEdit()
      captureEditor?.onCompositionEnded?()
    }
  }
  override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
    let wasComposing = hasMarkedText()
    super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    if wasComposing && !hasMarkedText() {
      captureEditor?.commitNativeEdit()
      captureEditor?.onCompositionEnded?()
    }
    captureEditor?.onSelection?()
  }
  override func paste(_ sender: Any?) { captureEditor?.paste(NSPasteboard.general) }
  override func deleteBackward(_ sender: Any?) {
    if !hasMarkedText() {
      let selection = selectedRange()
      if selection.length == 0, selection.location > 0,
        let range = captureEditor?.destinationRange(at: selection.location - 1),
        NSMaxRange(range) == selection.location
      {
        captureEditor?.convertDestinationToText(range)
        return
      }
      if captureEditor?.exitListAtStart() == true { return }
    }
    super.deleteBackward(sender)
  }
  @objc func undo(_ sender: Any?) { historyAction(redo: false) }
  @objc func redo(_ sender: Any?) { historyAction(redo: true) }
  private func historyAction(redo: Bool) {
    guard !hasMarkedText() else { return }
    if redo { captureEditor?.history.redo() } else { captureEditor?.history.undo() }
  }
  override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
    if item.action == #selector(addDictionaryTerm(_:)) { return onAddDictionaryTerm != nil }
    if item.action == #selector(undo(_:)) {
      return captureEditor?.history.canUndo == true && !hasMarkedText()
    }
    if item.action == #selector(redo(_:)) {
      return captureEditor?.history.canRedo == true && !hasMarkedText()
    }
    return super.validateUserInterfaceItem(item)
  }
}

@MainActor
final class CaptureEditorController: NSObject, NSTextViewDelegate {
  let scrollView = NSScrollView()
  private let clipView = CaptureClipView()
  let textView: CaptureTextView
  let history = UndoManager()
  private(set) var document: CaptureDocument
  private(set) var revision: UInt64 = 0
  var onChange: ((CaptureDocument) -> Void)?
  var onSubmit: (() -> Void)?
  var onDestinationCommand: ((Selector) -> Bool)?
  var onDestinationConverted: ((NSRange) -> Void)?
  var onMeasure: ((CGFloat) -> Void)?
  var onFeedback: ((String) -> Void)?
  var onSelection: (() -> Void)?
  var onCompositionEnded: (() -> Void)?
  var onMoveFocus: (() -> Void)?
  var isRendering = false
  private var isMeasuring = false
  private var layoutWidth: CGFloat = 240
  private var maximumViewportHeight: CGFloat = 256
  private var hasMeasuredContent = false
  private var contentOverflows = false
  private var previewAnchorGeneration = 0
  private var beforeSelection = NSRange(location: 0, length: 0)
  private var checkboxButtons: [UUID: NSButton] = [:]
  var accessibilityCheckboxes: [NSButton] { document.blocks.compactMap { checkboxButtons[$0.id] } }
  var projection: CaptureProjection { CaptureProjection.make(document) }

  func setEditable(_ enabled: Bool) {
    textView.isEditable = enabled
    for button in checkboxButtons.values { button.isEnabled = enabled }
  }

  init(document: CaptureDocument = CaptureDocument()) {
    self.document = document
    // Explicitly choose TextKit 1 so layout/attachment behavior never depends on fallback.
    let storage = NSTextStorage()
    let layout = CaptureLayoutManager()
    let container = NSTextContainer(
      containerSize: NSSize(width: 240, height: CGFloat.greatestFiniteMagnitude))
    storage.addLayoutManager(layout)
    layout.addTextContainer(container)
    textView = CaptureTextView(frame: .zero, textContainer: container)
    super.init()
    history.groupsByEvent = false
    textView.captureEditor = self
    textView.delegate = self
    textView.isRichText = true
    textView.importsGraphics = false
    textView.allowsUndo = false  // Every committed edit uses the same document transaction history.
    textView.isAutomaticQuoteSubstitutionEnabled = false
    textView.isAutomaticDashSubstitutionEnabled = false
    textView.isAutomaticLinkDetectionEnabled = false
    textView.drawsBackground = false
    textView.isVerticallyResizable = true
    textView.isHorizontallyResizable = false
    textView.autoresizingMask = [.width]
    // A 15 pt system line is 18 pt high; keep it centered in the 20 pt minimum editor.
    textView.textContainerInset = NSSize(width: 0, height: 1)
    container.lineFragmentPadding = 0
    container.widthTracksTextView = true
    textView.setAccessibilityLabel(L10n.text("capture.input"))
    textView.setAccessibilityIdentifier("capture.editor")
    #if POMELO_SMOKE
      // Keep the deterministic Latin typing fixture out of the user's active IME.
      textView.inputContext?.allowedInputSourceLocales = [NSAllRomanInputSourcesLocaleIdentifier]
    #endif
    scrollView.drawsBackground = false
    clipView.drawsBackground = false
    scrollView.contentView = clipView
    clipView.onViewportExpansion = { [weak self] in
      guard let self else { return }
      self.textView.scrollRangeToVisible(self.textView.selectedRange())
    }
    clipView.onPreviewResize = { [weak self] origin in self?.anchorDraftBesidePreview(from: origin) }
    scrollView.borderType = .noBorder
    scrollView.scrollerStyle = .overlay
    scrollView.hasVerticalScroller = false
    scrollView.hasHorizontalScroller = false
    scrollView.horizontalScrollElasticity = .none
    scrollView.autohidesScrollers = true
    scrollView.documentView = textView
    scrollView.contentView.postsBoundsChangedNotifications = true
    NotificationCenter.default.addObserver(
      self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification,
      object: scrollView.contentView)
    project(selection: NSRange(location: 0, length: 0))
  }

  deinit { NotificationCenter.default.removeObserver(self) }
  @objc private func scrolled() {
    resetScrollPositionIfContentFits()
    updateCheckboxes()
    onSelection?()
  }

  func replaceDocument(_ value: CaptureDocument, resetHistory: Bool = false, placeCaretAtEnd: Bool = false) {
    guard value != document else { return }
    document = value
    revision += 1
    if resetHistory { history.removeAllActions() }
    project(selection: placeCaretAtEnd ? nil : NSRange(location: 0, length: 0))
  }

  func insertTranscript(_ text: String) -> Bool {
    insertTranscriptRange(text) != nil
  }

  func insertTranscriptRange(_ text: String) -> NSRange? {
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    let existing = textView.string as NSString
    let position = min(NSMaxRange(textView.selectedRange()), existing.length)
    var insertion = text
    let incoming = text as NSString
    func isASCIIWord(_ code: UInt16) -> Bool {
      (48...57).contains(code) || (65...90).contains(code) || (97...122).contains(code)
    }
    if position > 0, isASCIIWord(existing.character(at: position - 1)), isASCIIWord(incoming.character(at: 0)) {
      insertion = " " + insertion
    }
    if position < existing.length, isASCIIWord(existing.character(at: position)),
      isASCIIWord(incoming.character(at: incoming.length - 1))
    {
      insertion += " "
    }
    textView.insertText(insertion, replacementRange: NSRange(location: position, length: 0))
    return NSRange(location: position, length: (insertion as NSString).length)
  }

  func replaceTranscript(_ text: String, at range: NSRange, expected: String) -> Bool {
    let current = textView.string as NSString
    guard range.length > 0, NSMaxRange(range) <= current.length,
      current.substring(with: range) == expected, !textView.hasMarkedText()
    else { return false }
    let leading = expected.first == " " ? " " : ""
    let trailing = expected.last == " " ? " " : ""
    textView.insertText(leading + text + trailing, replacementRange: range)
    return true
  }

  func destinationRange(at position: Int) -> NSRange? {
    let text = textView.attributedString()
    guard !textView.hasMarkedText(), position >= 0, position < text.length else { return nil }
    var range = NSRange()
    guard text.attribute(.captureDestination, at: position, longestEffectiveRange: &range,
      in: NSRange(location: 0, length: text.length)) != nil else { return nil }
    return range
  }

  func activateDestination(_ destination: CaptureDestination, replacing range: NSRange) {
    let storage = textView.attributedString()
    guard !textView.hasMarkedText(), range.length > 0, NSMaxRange(range) <= storage.length else { return }
    let text = NSMutableAttributedString(attributedString: storage)
    var attributes = storage.attributes(at: range.location, effectiveRange: nil)
    attributes[.captureDestination] = destination.rawValue
    let token = NSAttributedString(string: destination.token, attributes: attributes)
    text.replaceCharacters(in: range, with: token)
    transact(extractDocument(from: text), selection: NSRange(location: range.location + token.length, length: 0))
  }

  func convertDestinationToText(_ range: NSRange) {
    guard destinationRange(at: range.location) == range else { return }
    let text = NSMutableAttributedString(attributedString: textView.attributedString())
    text.removeAttribute(.captureDestination, range: range)
    onDestinationConverted?(range)
    transact(extractDocument(from: text), selection: NSRange(location: NSMaxRange(range), length: 0))
  }

  func textView(
    _ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange,
    replacementString: String?
  ) -> Bool {
    if !isRendering && !textView.hasMarkedText() { beforeSelection = textView.selectedRange() }
    return true
  }
  func textDidChange(_ notification: Notification) { commitNativeEdit() }
  func textViewDidChangeSelection(_ notification: Notification) {
    guard !isRendering else { return }
    updateTypingAttributes()
    onSelection?()
  }
  func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
    guard !textView.hasMarkedText() else { return false }
    if onDestinationCommand?(commandSelector) == true { return true }
    if commandSelector == #selector(NSResponder.insertNewline(_:)) {
      onSubmit?()
      return true
    }
    if commandSelector == #selector(NSResponder.insertLineBreak(_:))
      || commandSelector == #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:))
    {
      insertParagraph()
      return true
    }
    if commandSelector == #selector(NSResponder.insertTab(_:)) {
      onMoveFocus?()
      return onMoveFocus != nil
    }
    return false
  }

  func commitNativeEdit() {
    guard !isRendering, !textView.hasMarkedText() else { return }
    var next = extractDocument()
    var selection = textView.selectedRange()
    // Capture a semantic bookmark before syntax folding changes visible offsets.
    let rawProjection = CaptureProjection.make(next)
    var start = rawProjection.bookmark(selection.location)
    var end = rawProjection.bookmark(NSMaxRange(selection))
    if selection.length == 0, let segment = rawProjection.segment(at: selection.location),
      let index = next.blocks.firstIndex(where: { $0.id == segment.id })
    {
      let block = next.blocks[index]
      let parsed = MarkdownCodec.decode(block.text)
      if parsed.blocks.count == 1, block.runs.allSatisfy({ $0.marks.isEmpty && $0.destination == nil }),
        parsed.blocks[0].kind != .body
          || parsed.blocks[0].runs.contains(where: { !$0.marks.isEmpty }),
        parsed.blocks[0].text != block.text || parsed.blocks[0].kind != block.kind
      {
        var replacement = parsed.blocks[0]
        replacement.id = block.id
        if block.kind != .body && replacement.kind == .body {
          replacement.kind = block.kind
          replacement.listID = block.listID
        }
        next.blocks[index] = replacement
        let offset = MarkdownCodec.visibleOffset(
          in: block.text, sourceOffset: max(0, selection.location - segment.text.location))
        start = .init(node: block.id, offset: offset)
        end = start
      }
    }
    next.normalize()
    let updated = CaptureProjection.make(next)
    selection = NSRange(
      location: updated.position(start),
      length: max(0, updated.position(end) - updated.position(start)))
    transact(next, selection: selection, oldSelection: beforeSelection)
  }

  private func extractDocument(from storage: NSAttributedString? = nil) -> CaptureDocument {
    let storage = storage ?? textView.attributedString()
    let string = storage.string as NSString
    let lines = storage.string.components(separatedBy: "\n")
    var blocks: [CaptureBlock] = []
    var seen = Set<UUID>()
    var location = 0
    for line in lines {
      let length = (line as NSString).length
      let attributes =
        location < storage.length
        ? storage.attributes(at: location, effectiveRange: nil) : textView.typingAttributes
      let oldID = (attributes[.captureNode] as? String).flatMap(UUID.init(uuidString:))
      let id = oldID.flatMap { seen.contains($0) ? nil : $0 } ?? UUID()
      let duplicated = oldID != nil && id != oldID
      var kind =
        (attributes[.captureKind] as? String).flatMap(CaptureBlockKind.init(rawValue:)) ?? .body
      if string.length == 0 { kind = .body }
      var block = CaptureBlock(
        id: id, kind: kind, checked: !duplicated && attributes[.captureChecked] as? Bool == true,
        ordinal: attributes[.captureOrdinal] as? Int ?? 1,
        listID: (attributes[.captureList] as? String).flatMap(UUID.init(uuidString:)))
      storage.enumerateAttributes(in: NSRange(location: location, length: length)) {
        attributes, range, _ in
        guard attributes[.captureMarker] as? Bool != true else { return }
        var text = string.substring(with: range)
        if attributes[.attachment] != nil {
          text = text.replacingOccurrences(of: "\u{fffc}", with: "")
        }
        var marks = CaptureMarks(rawValue: attributes[.captureMarks] as? Int ?? 0)
        if attributes[.captureMarks] == nil, attributes[.captureNode] == nil,
          let font = attributes[.font] as? NSFont
        {
          let traits = NSFontManager.shared.traits(of: font)
          if traits.contains(.boldFontMask) { marks.insert(.bold) }
          if traits.contains(.italicFontMask) { marks.insert(.italic) }
        }
        let destination = (attributes[.captureDestination] as? String).flatMap(CaptureDestination.init(rawValue:))
        block.runs.append(CaptureRun(text: text, marks: marks, destination: destination))
      }
      if duplicated && (kind == .h1 || kind == .h2) && line.isEmpty { block.kind = .body }
      seen.insert(id)
      blocks.append(block)
      location += length + 1
    }
    var result = CaptureDocument(blocks: blocks)
    result.normalize()
    return result
  }

  func insertParagraph() {
    guard !textView.hasMarkedText() else { return }
    if let segment = projection.segment(at: textView.selectedRange().location),
      let index = document.blocks.firstIndex(where: { $0.id == segment.id }),
      document.blocks[index].kind.isList, document.blocks[index].text.isEmpty
    {
      var next = document
      next.blocks[index].kind = .body
      next.normalize()
      let location = CaptureProjection.make(next).segments[index].text.location
      transact(next, selection: NSRange(location: location, length: 0))
      return
    }
    textView.insertText("\n", replacementRange: textView.selectedRange())
  }

  func exitListAtStart() -> Bool {
    let selection = textView.selectedRange()
    guard selection.length == 0, let segment = projection.segment(at: selection.location),
      selection.location == segment.text.location,
      let index = document.blocks.firstIndex(where: { $0.id == segment.id }),
      document.blocks[index].kind.isList
    else { return false }
    var next = document
    next.blocks[index].kind = .body
    next.normalize()
    transact(
      next,
      selection: NSRange(
        location: CaptureProjection.make(next).segments[index].text.location, length: 0))
    return true
  }

  func apply(_ action: String, expectedRevision: UInt64? = nil) {
    guard !textView.hasMarkedText(), expectedRevision == nil || expectedRevision == revision else {
      return
    }
    let range = textView.selectedRange()
    if range.length == 0 {
      guard action == "bold" || action == "italic" else { return }
      let mark: CaptureMarks = action == "bold" ? .bold : .italic
      var attributes = textView.typingAttributes
      var marks = CaptureMarks(rawValue: attributes[.captureMarks] as? Int ?? 0)
      if marks.contains(mark) { marks.remove(mark) } else { marks.insert(mark) }
      attributes[.captureMarks] = marks.rawValue
      let kind = projection.segment(at: range.location)
        .flatMap { segment in document.blocks.first { $0.id == segment.id } }?.kind ?? .body
      attributes[.font] = CaptureProjection.font(kind, marks: marks)
      textView.typingAttributes = attributes
      return
    }
    let oldProjection = projection
    let start = oldProjection.bookmark(range.location)
    let end = oldProjection.bookmark(NSMaxRange(range))
    var next = document
    if action == "bold" || action == "italic" {
      let mark: CaptureMarks = action == "bold" ? .bold : .italic
      let selected = NSMutableAttributedString(attributedString: oldProjection.attributed)
      var allSet = true
      let selectedString = selected.string as NSString
      selected.enumerateAttributes(in: range) { attrs, part, _ in
        // Markdown normalization deliberately leaves boundary whitespace unmarked.
        // It must not make an otherwise fully styled selection impossible to toggle off.
        if attrs[.captureMarker] as? Bool != true, attrs[.captureDestination] == nil,
          !selectedString.substring(with: part).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          !CaptureMarks(rawValue: attrs[.captureMarks] as? Int ?? 0).contains(mark)
        {
          allSet = false
        }
      }
      selected.enumerateAttributes(in: range) { attrs, part, _ in
        guard attrs[.captureDestination] == nil else { return }
        var marks = CaptureMarks(rawValue: attrs[.captureMarks] as? Int ?? 0)
        if allSet { marks.remove(mark) } else { marks.insert(mark) }
        selected.addAttribute(.captureMarks, value: marks.rawValue, range: part)
      }
      isRendering = true
      selected.enumerateAttribute(.captureMarks, in: range) { value, part, _ in
        textView.textStorage?.addAttribute(.captureMarks, value: value ?? 0, range: part)
      }
      isRendering = false
      next = extractDocument()
    } else if let kind = CaptureBlockKind(rawValue: action) {
      let group = UUID()
      for (index, segment) in oldProjection.segments.enumerated()
      where NSIntersectionRange(
        NSRange(location: segment.full.location, length: max(1, segment.full.length)), range
      ).length > 0 {
        next.blocks[index].kind = kind
        next.blocks[index].listID = kind.isList ? group : nil
        next.blocks[index].ordinal = 1
        next.blocks[index].checked = false
      }
    }
    next.normalize()
    let newProjection = CaptureProjection.make(next)
    let lower = newProjection.position(start)
    let upper = newProjection.position(end)
    transact(next, selection: NSRange(location: lower, length: max(0, upper - lower)))
    textView.window?.makeKeyAndOrderFront(nil)
    textView.window?.makeFirstResponder(textView)
  }

  func toggleChecklist(_ id: UUID) {
    guard textView.isEditable, let index = document.blocks.firstIndex(where: { $0.id == id }),
      document.blocks[index].kind == .checklist
    else { return }
    var next = document
    next.blocks[index].checked.toggle()
    transact(next, selection: textView.selectedRange())
  }

  func paste(_ board: NSPasteboard) {
    if let data = board.data(forType: .rtf),
      let rich = NSAttributedString(rtf: data, documentAttributes: nil)
    {
      let normalized = NSMutableAttributedString(attributedString: rich)
      rich.enumerateAttributes(in: NSRange(location: 0, length: rich.length)) {
        attributes, range, _ in
        var marks: CaptureMarks = []
        if let font = attributes[.font] as? NSFont {
          let traits = NSFontManager.shared.traits(of: font)
          if traits.contains(.boldFontMask) { marks.insert(.bold) }
          if traits.contains(.italicFontMask) { marks.insert(.italic) }
        }
        normalized.addAttributes(
          [.captureMarks: marks.rawValue, .font: CaptureProjection.font(.body, marks: marks)],
          range: range)
      }
      var attachments: [NSRange] = []
      rich.enumerateAttribute(.attachment, in: NSRange(location: 0, length: rich.length)) {
        value, range, _ in
        if value != nil { attachments.append(range) }
      }
      for range in attachments.reversed() { normalized.deleteCharacters(in: range) }
      if !attachments.isEmpty && normalized.length == 0 {
        onFeedback?(L10n.text("paste.no_attachments"))
        return
      }
      textView.insertText(normalized, replacementRange: textView.selectedRange())
      if !attachments.isEmpty { onFeedback?(L10n.text("paste.attachments_removed")) }
    } else if let source = board.string(forType: .string) {
      let imported = MarkdownCodec.decode(source)
      let fragment = NSMutableAttributedString(
        attributedString: CaptureProjection.make(imported).attributed)
      if imported.blocks.count == 1 && imported.blocks[0].kind == .body {
        // Inline paste inherits the containing paragraph, including at a heading's start.
        for key in [
          NSAttributedString.Key.captureNode, .captureKind, .captureChecked, .captureOrdinal,
          .captureList, .paragraphStyle,
        ] {
          fragment.removeAttribute(key, range: NSRange(location: 0, length: fragment.length))
        }
      }
      textView.insertText(fragment, replacementRange: textView.selectedRange())
    } else {
      onFeedback?(L10n.text("paste.text_only"))
    }
  }

  private func transact(_ next: CaptureDocument, selection: NSRange, oldSelection: NSRange? = nil) {
    let previous = document
    if next != previous {
      let undoSelection = oldSelection ?? textView.selectedRange()
      let needsGroup = history.groupingLevel == 0
      if needsGroup { history.beginUndoGrouping() }
      history.registerUndo(withTarget: self) { target in
        MainActor.assumeIsolated { target.transact(previous, selection: undoSelection) }
      }
      if needsGroup { history.endUndoGrouping() }
      document = next
      revision += 1
    }
    project(selection: selection)
    if next != previous { onChange?(next) }
  }

  private func project(selection: NSRange?) {
    isRendering = true
    let rendered = projection.attributed
    if let storage = textView.textStorage, !storage.isEqual(to: rendered) {
      // Replace only changed paragraphs; unaffected native text/layout remains in place.
      let currentRanges = paragraphRanges(storage.string)
      let nextRanges = paragraphRanges(rendered.string)
      var prefix = 0
      var suffix = 0
      while prefix < min(currentRanges.count, nextRanges.count),
        storage.attributedSubstring(from: currentRanges[prefix]).isEqual(
          to: rendered.attributedSubstring(from: nextRanges[prefix]))
      { prefix += 1 }
      while suffix < min(currentRanges.count, nextRanges.count) - prefix,
        storage.attributedSubstring(from: currentRanges[currentRanges.count - 1 - suffix]).isEqual(
          to: rendered.attributedSubstring(from: nextRanges[nextRanges.count - 1 - suffix]))
      { suffix += 1 }
      let oldStart = prefix < currentRanges.count ? currentRanges[prefix].location : storage.length
      let newStart = prefix < nextRanges.count ? nextRanges[prefix].location : rendered.length
      let oldEnd =
        suffix > 0 ? currentRanges[currentRanges.count - suffix].location : storage.length
      let newEnd = suffix > 0 ? nextRanges[nextRanges.count - suffix].location : rendered.length
      storage.replaceCharacters(
        in: NSRange(location: oldStart, length: oldEnd - oldStart),
        with: rendered.attributedSubstring(
          from: NSRange(location: newStart, length: newEnd - newStart)))
    }
    let location = min(selection?.location ?? rendered.length, rendered.length)
    textView.setSelectedRange(
      NSRange(location: location, length: min(selection?.length ?? 0, rendered.length - location)))
    updateTypingAttributes()
    isRendering = false
    measure()
    updateCheckboxes()
    onSelection?()
  }

  private func paragraphRanges(_ string: String) -> [NSRange] {
    let ns = string as NSString
    if ns.length == 0 { return [NSRange(location: 0, length: 0)] }
    var ranges: [NSRange] = []
    var cursor = 0
    while cursor < ns.length {
      let range = ns.paragraphRange(for: NSRange(location: cursor, length: 0))
      ranges.append(range)
      cursor = NSMaxRange(range)
    }
    if string.hasSuffix("\n") { ranges.append(NSRange(location: ns.length, length: 0)) }
    return ranges
  }

  private func updateTypingAttributes() {
    let position = textView.selectedRange().location
    guard let segment = projection.segment(at: position),
      let block = document.blocks.first(where: { $0.id == segment.id })
    else { return }
    var attributes = CaptureProjection.make(CaptureDocument(blocks: [block])).attributed
      .attributesSafely(at: max(0, position - segment.full.location - 1))
    attributes.removeValue(forKey: .captureMarker)
    attributes.removeValue(forKey: .attachment)
    if attributes.removeValue(forKey: .captureDestination) != nil {
      attributes[.font] = CaptureProjection.font(block.kind, marks: [])
    }
    attributes[.captureNode] = block.id.uuidString
    attributes[.captureKind] = block.kind.rawValue
    attributes[.captureChecked] = block.checked
    attributes[.captureOrdinal] = block.ordinal
    if let listID = block.listID { attributes[.captureList] = listID.uuidString }
    if attributes[.font] == nil {
      attributes[.font] = CaptureProjection.font(block.kind, marks: [])
    }
    attributes[.foregroundColor] = NSColor.labelColor
    textView.typingAttributes = attributes
  }

  func setVoicePreviewVisible(_ visible: Bool) {
    clipView.hasVoicePreview = visible
    previewAnchorGeneration += 1
    if visible { schedulePreviewEndAnchor() }
  }

  func measure(width: CGFloat? = nil, maximumViewportHeight: CGFloat? = nil) {
    guard !isMeasuring else { return }
    isMeasuring = true
    defer { isMeasuring = false }
    if let maximumViewportHeight { self.maximumViewportHeight = max(1, maximumViewportHeight) }
    // Overlay scrollers never take width from the editor while the window is growing.
    scrollView.scrollerStyle = .overlay
    if let width, width.isFinite, width > 0 {
      layoutWidth = width
    } else if scrollView.bounds.width > 0 {
      layoutWidth = scrollView.bounds.width
    }
    guard let layout = textView.layoutManager, let container = textView.textContainer else {
      return
    }
    // Even assigning the same frame can make NSTextView scroll the selection into view.
    if textView.frame.width != layoutWidth { textView.frame.size.width = layoutWidth }
    if container.containerSize.width != layoutWidth { container.containerSize.width = layoutWidth }
    layout.ensureLayout(for: container)
    // The extra fragment can overlap usedRect (including the entire empty document).
    // Measure their extent, rather than adding the same caret line twice.
    let used = layout.usedRect(for: container)
    let extra = layout.extraLineFragmentRect
    let height = ceil(max(20, max(used.maxY, extra.maxY) + textView.textContainerInset.height * 2))
    // Gate on the final expansion limit, not the previous frame's transient clip height.
    let needsScrolling = height > self.maximumViewportHeight + 0.5
    let wasLocked = clipView.locksToTop
    // Crossing the cap can happen before the window's last expansion frame.
    // Follow the caret at each real viewport size while the final expansion animates,
    // rather than revealing it once for the old viewport and correcting only at the end.
    let enteringOverflow = needsScrolling && !contentOverflows && hasMeasuredContent
    let awaitsExpansion = enteringOverflow || clipView.pendingViewportHeight != nil
    clipView.configureScrolling(
      needsScrolling, afterViewportHeight: awaitsExpansion ? self.maximumViewportHeight : nil)
    contentOverflows = needsScrolling
    hasMeasuredContent = true
    scrollView.hasVerticalScroller = needsScrolling
    scrollView.verticalScroller?.controlSize = .small
    let documentSize = NSSize(width: layoutWidth, height: max(height, scrollView.contentSize.height))
    if textView.frame.size != documentSize { textView.setFrameSize(documentSize) }
    resetScrollPositionIfContentFits()
    if wasLocked && !clipView.locksToTop {
      if clipView.hasVoicePreview {
        anchorDraftBesidePreview(from: clipView.bounds.origin)
      } else {
        textView.scrollRangeToVisible(textView.selectedRange())
      }
    }
    onMeasure?(height)
    updateCheckboxes()
  }

  private func anchorDraftBesidePreview(from origin: NSPoint) {
    let selection = textView.selectedRange()
    if selection.length > 0 {
      clipView.scroll(to: origin)
      scrollView.reflectScrolledClipView(clipView)
    } else if selection.location == textView.textStorage?.length {
      // An insertion point at the end does not always reveal the entire last line.
      scrollDraftToEnd()
      schedulePreviewEndAnchor()
    } else {
      textView.scrollRangeToVisible(selection)
    }
  }

  private func scrollDraftToEnd() {
    let bottom = max(0, textView.frame.maxY - clipView.bounds.height)
    clipView.scroll(to: NSPoint(x: 0, y: bottom))
    scrollView.reflectScrolledClipView(clipView)
  }

  private func schedulePreviewEndAnchor() {
    let selection = textView.selectedRange()
    guard selection.length == 0, selection.location == textView.textStorage?.length else { return }
    previewAnchorGeneration += 1
    let generation = previewAnchorGeneration
    DispatchQueue.main.async { [weak self] in
      guard let self, self.previewAnchorGeneration == generation, self.clipView.hasVoicePreview,
        !self.clipView.locksToTop, self.textView.selectedRange() == selection
      else { return }
      // AppKit may adjust the visible selection again while laying out the scroll view.
      self.scrollDraftToEnd()
    }
  }

  private func resetScrollPositionIfContentFits() {
    let clip = scrollView.contentView
    if clipView.locksToTop, clip.bounds.origin != .zero {
      clip.scroll(to: .zero)
      scrollView.reflectScrolledClipView(clip)
    }
  }

  private func updateCheckboxes() {
    guard let layout = textView.layoutManager, let container = textView.textContainer else {
      return
    }
    let valid = Set(document.blocks.filter { $0.kind == .checklist }.map(\.id))
    for id in Array(checkboxButtons.keys) where !valid.contains(id) {
      checkboxButtons.removeValue(forKey: id)?.removeFromSuperview()
    }
    for (index, segment) in projection.segments.enumerated()
    where document.blocks[index].kind == .checklist {
      let block = document.blocks[index]
      let button: NSButton
      if let existing = checkboxButtons[block.id] {
        button = existing
      } else {
        button = NSButton(checkboxWithTitle: "", target: self, action: #selector(checkClicked(_:)))
        button.controlSize = .small
        button.identifier = NSUserInterfaceItemIdentifier(block.id.uuidString)
        button.refusesFirstResponder = false
        button.setAccessibilityElement(true)
        button.setAccessibilityRole(.checkBox)
        button.setAccessibilityParent(textView)
        textView.addSubview(button)
        checkboxButtons[block.id] = button
      }
      let glyph = layout.glyphRange(
        forCharacterRange: NSRange(location: segment.full.location, length: 1),
        actualCharacterRange: nil)
      let rect = layout.boundingRect(forGlyphRange: glyph, in: container).offsetBy(
        dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y)
      button.frame = NSRect(x: rect.minX, y: rect.minY, width: 18, height: max(18, rect.height))
      button.state = block.checked ? .on : .off
      button.isEnabled = textView.isEditable
      button.setAccessibilityValue(block.checked ? 1 : 0)
      button.setAccessibilityLabel(L10n.format("checklist.item", block.text.isEmpty ? L10n.text("checklist.untitled") : block.text))
    }
  }
  @objc private func checkClicked(_ sender: NSButton) {
    if let value = sender.identifier?.rawValue, let id = UUID(uuidString: value) {
      toggleChecklist(id)
    }
  }
}

extension NSAttributedString {
  fileprivate func attributesSafely(at location: Int) -> [NSAttributedString.Key: Any] {
    length > 0 ? attributes(at: min(location, length - 1), effectiveRange: nil) : [:]
  }
}

struct CaptureEditor: NSViewRepresentable {
  let controller: CaptureEditorController
  func makeNSView(context: Context) -> NSScrollView { controller.scrollView }
  func updateNSView(_ view: NSScrollView, context: Context) {
    controller.measure(width: view.bounds.width)
  }
}
