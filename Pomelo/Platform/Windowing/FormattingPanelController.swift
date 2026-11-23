import AppKit

@MainActor
final class CaptureFloatingPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
}

@MainActor
private func formattingTabDirection(_ event: NSEvent) -> Bool? {
  let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
  guard event.keyCode == 48, flags.subtracting(.shift).isEmpty else { return nil }
  return flags.contains(.shift)
}

@MainActor
private final class FormattingButton: NSButton {
  var moveFocus: ((Bool) -> Void)?
  override var acceptsFirstResponder: Bool { isEnabled }
  override func keyDown(with event: NSEvent) {
    if let backwards = formattingTabDirection(event) { moveFocus?(backwards) }
    else { super.keyDown(with: event) }
  }
}

@MainActor
private final class FormattingHeadingButton: NSPopUpButton {
  var moveFocus: ((Bool) -> Void)?
  override var acceptsFirstResponder: Bool { isEnabled }
  override func keyDown(with event: NSEvent) {
    if let backwards = formattingTabDirection(event) { moveFocus?(backwards) }
    else { super.keyDown(with: event) }
  }
}

@MainActor
final class FormattingPanelController: NSObject {
  private weak var editor: CaptureEditorController?
  private var panel: CaptureFloatingPanel?
  private var generation: UInt64 = 0
  private var selectionRevision: UInt64 = 0
  private var selection = NSRange(location: 0, length: 0)
  private(set) var controls: [NSControl] = []
  private(set) var isVisible = false

  init(editor: CaptureEditorController) { self.editor = editor }

  func schedule() {
    generation &+= 1
    let current = generation
    DispatchQueue.main.async { [weak self] in
      guard let self, current == self.generation else { return }
      self.update()
    }
  }

  func hide() {
    generation &+= 1
    panel?.orderOut(nil)
    isVisible = false
  }
  func focus() {
    update()
    if let panel, isVisible {
      panel.makeKey()
      panel.makeFirstResponder(controls.first)
    }
  }
  func shutdown() {
    hide()
    if let panel { panel.parent?.removeChildWindow(panel) }
    panel = nil
    controls.removeAll()
  }

  private func update() {
    guard let editor, let parent = editor.textView.window, parent.isVisible,
      !editor.textView.hasMarkedText(), editor.textView.selectedRange().length > 0,
      let layout = editor.textView.layoutManager, let container = editor.textView.textContainer
    else {
      hide()
      return
    }
    let range = editor.textView.selectedRange()
    let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
    let visibleBounds = layout.boundingRect(forGlyphRange: glyphs, in: container)
      .offsetBy(
        dx: editor.textView.textContainerOrigin.x, dy: editor.textView.textContainerOrigin.y)
    guard visibleBounds.intersects(editor.textView.visibleRect) else {
      hide()
      return
    }
    selection = range
    selectionRevision = editor.revision
    if panel == nil { panel = makePanel() }
    guard let panel else { return }
    if panel.parent !== parent {
      panel.parent?.removeChildWindow(panel)
      parent.addChildWindow(panel, ordered: .above)
    }
    panel.level = NSWindow.Level(rawValue: parent.level.rawValue + 1)
    let rect = editor.textView.firstRect(forCharacterRange: range, actualRange: nil)
    let area = parent.screen?.visibleFrame ?? parent.frame
    guard !rect.isEmpty, !rect.isInfinite else {
      hide()
      return
    }
    let width = min(232, max(1, area.width - 16))
    let x = min(max(rect.midX - width / 2, area.minX + 8), area.maxX - width - 8)
    let above = rect.maxY + 8
    let y = above + 40 <= area.maxY - 8 ? above : max(area.minY + 8, rect.minY - 48)
    panel.setFrame(NSRect(x: x, y: y, width: width, height: 40), display: true)
    panel.orderFrontRegardless()
    isVisible = true
  }

  private func makePanel() -> CaptureFloatingPanel {
    let window = CaptureFloatingPanel(
      contentRect: NSRect(x: 0, y: 0, width: 232, height: 40),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    window.title = L10n.text("format.title")
    window.hidesOnDeactivate = false
    window.isReleasedWhenClosed = false
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = true
    window.isFloatingPanel = true
    window.becomesKeyOnlyIfNeeded = false
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]
    let material = NSVisualEffectView()
    material.material = .popover
    material.blendingMode = .behindWindow
    material.state = .active
    material.wantsLayer = true
    material.layer?.cornerRadius = 12
    let stack = NSStackView()
    stack.orientation = .horizontal
    stack.spacing = 4
    stack.alignment = .centerY
    for (action, symbol, title) in [
      ("bold", "bold", L10n.text("format.bold")), ("italic", "italic", L10n.text("format.italic")),
      ("numbered", "list.number", L10n.text("format.numbered")), ("bullet", "list.bullet", L10n.text("format.bullet")),
      ("checklist", "checklist", L10n.text("format.checklist")),
    ] {
      let button = FormattingButton(
        image: NSImage(systemSymbolName: symbol, accessibilityDescription: title)!, target: self,
        action: #selector(applyButton(_:)))
      button.identifier = NSUserInterfaceItemIdentifier(action)
      button.isBordered = false
      button.toolTip = action == "bold" ? L10n.text("format.bold_help") : action == "italic" ? L10n.text("format.italic_help") : title
      button.setAccessibilityLabel(title)
      button.refusesFirstResponder = false
      button.widthAnchor.constraint(equalToConstant: 28).isActive = true
      button.heightAnchor.constraint(equalToConstant: 28).isActive = true
      stack.addArrangedSubview(button)
      controls.append(button)
      button.moveFocus = { [weak self, weak button] backwards in
        guard let button else { return }
        self?.moveFocus(from: button, backwards: backwards)
      }
    }
    let heading = FormattingHeadingButton(frame: .zero, pullsDown: true)
    heading.isBordered = false
    heading.refusesFirstResponder = false
    heading.font = .systemFont(ofSize: 12)
    heading.addItem(withTitle: "H")
    for (title, action) in [(L10n.text("format.body"), "body"), (L10n.text("format.h1"), "h1"), (L10n.text("format.h2"), "h2")] {
      let item = NSMenuItem(title: title, action: #selector(applyMenu(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = action
      heading.menu?.addItem(item)
    }
    heading.setAccessibilityLabel(L10n.text("format.heading"))
    heading.toolTip = L10n.text("format.heading_help")
    heading.widthAnchor.constraint(equalToConstant: 28).isActive = true
    stack.addArrangedSubview(heading)
    controls.append(heading)
    heading.moveFocus = { [weak self, weak heading] backwards in
      guard let heading else { return }
      self?.moveFocus(from: heading, backwards: backwards)
    }
    stack.translatesAutoresizingMaskIntoConstraints = false
    material.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: material.centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: material.centerYAnchor),
    ])
    window.contentView = material
    return window
  }

  private func moveFocus(from control: NSControl, backwards: Bool) {
    guard let index = controls.firstIndex(where: { $0 === control }) else { return }
    let next = index + (backwards ? -1 : 1)
    if controls.indices.contains(next) {
      panel?.makeFirstResponder(controls[next])
    } else if let editor, let parent = editor.textView.window {
      parent.makeKey()
      parent.makeFirstResponder(editor.textView)
    }
  }

  @objc private func applyButton(_ sender: NSButton) { apply(sender.identifier?.rawValue) }
  @objc private func applyMenu(_ sender: NSMenuItem) { apply(sender.representedObject as? String) }
  private func apply(_ action: String?) {
    guard let editor, let action, editor.revision == selectionRevision,
      NSMaxRange(selection) <= editor.textView.string.utf16.count
    else {
      hide()
      return
    }
    editor.textView.setSelectedRange(selection)
    editor.apply(action, expectedRevision: selectionRevision)
    schedule()
  }
}
