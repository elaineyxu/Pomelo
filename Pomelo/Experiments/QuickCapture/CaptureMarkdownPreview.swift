#if DEBUG
import AppKit
import SwiftUI

private extension NSAttributedString.Key {
    static let captureBlock = Self("PomeloPreview.block")
    static let captureBold = Self("PomeloPreview.bold")
    static let captureItalic = Self("PomeloPreview.italic")
}

/// A deliberately limited codec for the capture formatting controls under review.
/// Nested Markdown, escaping and destination export need production validation.
@MainActor
enum CaptureMarkdownCodec {
    static func render(_ markdown: String, fontSize: CGFloat) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let lines = markdown.components(separatedBy: "\n")
        for (index, original) in lines.enumerated() {
            var line = original
            var block = "body"
            var marker = ""
            if line.hasPrefix("## ") {
                block = "h2"; line = String(line.dropFirst(3))
            } else if line.hasPrefix("# ") {
                block = "h1"; line = String(line.dropFirst(2))
            } else if line.hasPrefix("- [ ] ") {
                block = "check"; marker = "☐ "; line = String(line.dropFirst(6))
            } else if line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ") {
                block = "checked"; marker = "☑ "; line = String(line.dropFirst(6))
            } else if ["- ", "* ", "+ "].contains(where: { line.hasPrefix($0) }) {
                block = "bullet"; marker = "• "; line = String(line.dropFirst(2))
            } else if let range = line.range(of: #"^\d+\. "#, options: .regularExpression) {
                block = "number"; marker = String(line[range]); line.removeSubrange(range)
            }
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font(size: fontSize, block: block),
                .foregroundColor: NSColor.labelColor,
                .captureBlock: block
            ]
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 2
            if !marker.isEmpty { paragraph.headIndent = 18 }
            attributes[.paragraphStyle] = paragraph
            result.append(NSAttributedString(string: marker, attributes: attributes))
            let nsLine = line as NSString
            let pattern = #"\*\*\*(.+?)\*\*\*|\*\*(.+?)\*\*|\*([^*\n]+)\*"#
            let matches = try! NSRegularExpression(pattern: pattern)
                .matches(in: line, range: NSRange(location: 0, length: nsLine.length))
            var cursor = 0
            for match in matches {
                result.append(NSAttributedString(
                    string: nsLine.substring(with: NSRange(location: cursor, length: match.range.location - cursor)),
                    attributes: attributes
                ))
                let both = match.range(at: 1).location != NSNotFound
                let bold = both || match.range(at: 2).location != NSNotFound
                let italic = both || !bold
                let inner = match.range(at: both ? 1 : bold ? 2 : 3)
                var inline = attributes
                inline[.captureBold] = bold
                inline[.captureItalic] = italic
                inline[.font] = font(size: fontSize, block: block, bold: bold, italic: italic)
                result.append(NSAttributedString(string: nsLine.substring(with: inner), attributes: inline))
                cursor = NSMaxRange(match.range)
            }
            result.append(NSAttributedString(string: nsLine.substring(from: cursor), attributes: attributes))
            if index < lines.count - 1 {
                result.append(NSAttributedString(string: "\n", attributes: attributes))
            }
        }
        return result
    }

    static func serialize(_ text: NSAttributedString) -> String {
        let string = text.string as NSString
        var cursor = 0
        var output = ""
        while cursor < string.length {
            let paragraph = string.paragraphRange(for: NSRange(location: cursor, length: 0))
            var content = paragraph
            let endsInNewline = string.substring(with: paragraph).hasSuffix("\n")
            if endsInNewline { content.length -= 1 }
            let block = text.attribute(.captureBlock, at: cursor, effectiveRange: nil) as? String ?? "body"
            let line = string.substring(with: content)
            if block == "h1" { output += "# " }
            if block == "h2" { output += "## " }
            if block == "bullet" {
                output += "- "
                if line.hasPrefix("• ") { content.location += 2; content.length -= 2 }
            }
            if block == "check" || block == "checked" {
                output += block == "checked" ? "- [x] " : "- [ ] "
                if line.hasPrefix("☐ ") || line.hasPrefix("☑ ") {
                    content.location += 2; content.length -= 2
                }
            }
            if block == "number",
               let range = line.range(of: #"^\d+\. "#, options: .regularExpression) {
                let prefix = String(line[range])
                output += prefix
                content.location += (prefix as NSString).length
                content.length -= (prefix as NSString).length
            }
            text.enumerateAttributes(in: content) { attributes, range, _ in
                let bold = attributes[.captureBold] as? Bool == true
                let italic = attributes[.captureItalic] as? Bool == true
                if bold { output += "**" }
                if italic { output += "*" }
                output += string.substring(with: range)
                if italic { output += "*" }
                if bold { output += "**" }
            }
            if endsInNewline { output += "\n" }
            cursor = NSMaxRange(paragraph)
        }
        return output
    }

    static func font(size: CGFloat, block: String = "body", bold: Bool = false, italic: Bool = false) -> NSFont {
        let weight: NSFont.Weight = bold || block == "h1" ? .bold : block == "h2" ? .semibold : .regular
        let base = NSFont.systemFont(ofSize: min(15, size), weight: weight)
        return italic ? NSFontManager.shared.convert(base, toHaveTrait: .italicFontMask) : base
    }

    static func toggle(_ key: NSAttributedString.Key, in view: NSTextView, range: NSRange, size: CGFloat) {
        guard let storage = view.textStorage, range.length > 0 else { return }
        let enabled = storage.attribute(key, at: range.location, effectiveRange: nil) as? Bool != true
        storage.addAttribute(key, value: enabled, range: range)
        storage.enumerateAttributes(in: range) { attributes, run, _ in
            storage.addAttribute(.font, value: font(
                size: size,
                block: attributes[.captureBlock] as? String ?? "body",
                bold: attributes[.captureBold] as? Bool == true,
                italic: attributes[.captureItalic] as? Bool == true
            ), range: run)
        }
    }
}

@MainActor
private final class MarkdownTextView: NSTextView {
    var onBlur: (() -> Void)?
    var onToggleChecklist: ((Int) -> Void)?
    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.shift, .control, .option, .command])
        if (event.keyCode == 36 || event.keyCode == 76),
           modifiers == .shift, !hasMarkedText() {
            insertText("\n", replacementRange: selectedRange())
            return
        }
        super.keyDown(with: event)
    }
    override func mouseDown(with event: NSEvent) {
        let index = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
        let source = string as NSString
        if index < source.length {
            let paragraph = source.paragraphRange(for: NSRange(location: index, length: 0))
            let line = source.substring(with: paragraph)
            if index <= paragraph.location + 1,
               line.hasPrefix("☐ ") || line.hasPrefix("☑ ") {
                onToggleChecklist?(paragraph.location)
                return
            }
        }
        super.mouseDown(with: event)
    }
    override func resignFirstResponder() -> Bool {
        let result = super.resignFirstResponder()
        if result { onBlur?() }
        return result
    }
}

@MainActor
private final class FormattingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

struct CaptureMarkdownEditor: NSViewRepresentable {
    @ObservedObject var model: CaptureLayoutModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let view = MarkdownTextView(frame: .zero)
        view.isRichText = true
        view.importsGraphics = false
        view.drawsBackground = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainerInset = NSSize(width: 0, height: 0)
        view.textContainer?.lineFragmentPadding = 5
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.containerSize = NSSize(width: 250, height: CGFloat.greatestFiniteMagnitude)
        view.setAccessibilityLabel("想法输入")
        view.delegate = context.coordinator
        view.onBlur = { [weak coordinator = context.coordinator] in coordinator?.scheduleToolsUpdate() }
        view.onToggleChecklist = { [weak coordinator = context.coordinator] in coordinator?.toggleChecklist(at: $0) }
        scroll.documentView = view
        context.coordinator.view = view
        model.updateFormattingTools = { [weak coordinator = context.coordinator] in coordinator?.scheduleToolsUpdate() }
        model.dismissFormattingTools = { [weak coordinator = context.coordinator] in coordinator?.hideTools() }
        model.previewFormatting = { [weak view] in
            guard let view, !view.string.isEmpty else { return }
            view.window?.makeKeyAndOrderFront(nil)
            view.window?.makeFirstResponder(view)
            view.selectAll(nil)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        let coordinator = context.coordinator
        if coordinator.lastSource != model.text || coordinator.lastFontSize != model.fontSize {
            coordinator.render(model.text, selection: NSRange(location: 0, length: 0))
        }
        view.frame.size.width = max(1, scroll.contentSize.width)
        view.minSize = NSSize(width: 0, height: scroll.contentSize.height)
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.tearDownTools()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        let model: CaptureLayoutModel
        weak var view: NSTextView?
        var lastSource: String?
        var lastFontSize: Double?
        private var rendering = false
        private var tools: FormattingPanel?
        private var toolsRevision = 0

        init(model: CaptureLayoutModel) { self.model = model }

        func render(_ source: String, selection: NSRange) {
            guard let view, !view.hasMarkedText() else { return }
            rendering = true
            let content = CaptureMarkdownCodec.render(source, fontSize: model.fontSize)
            view.textStorage?.setAttributedString(content)
            let location = min(selection.location, content.length)
            view.setSelectedRange(NSRange(location: location, length: min(selection.length, content.length - location)))
            let block: String
            if content.length > 0 {
                block = content.attribute(.captureBlock, at: min(location, content.length - 1), effectiveRange: nil) as? String ?? "body"
            } else {
                block = source.hasSuffix("## ") ? "h2" : source.hasSuffix("# ") ? "h1" : "body"
            }
            view.typingAttributes = [
                .font: CaptureMarkdownCodec.font(size: model.fontSize, block: block),
                .foregroundColor: NSColor.labelColor,
                .captureBlock: block
            ]
            lastSource = source
            lastFontSize = model.fontSize
            rendering = false
        }

        func textDidChange(_ notification: Notification) {
            guard let view, !rendering, !view.hasMarkedText(), let storage = view.textStorage else { return }
            let source = CaptureMarkdownCodec.serialize(storage)
            lastSource = source
            let rendered = CaptureMarkdownCodec.render(source, fontSize: model.fontSize)
            if rendered.string != view.string {
                // For this prototype, completed typed syntax collapses to its rendered text.
                let old = view.selectedRange()
                let wasAtEnd = NSMaxRange(old) == storage.length
                render(source, selection: NSRange(location: wasAtEnd ? rendered.length : min(old.location, rendered.length), length: 0))
            } else {
                // Normalize pasted fonts as well; the preview's 15pt cap applies to all text.
                render(source, selection: view.selectedRange())
            }
            view.scrollRangeToVisible(view.selectedRange())
            model.text = source
            hideTools()
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                model.feedback = "Return 发送仅作交互预览，内容没有交付。"
                return true
            }
            if commandSelector == #selector(NSResponder.insertLineBreak(_:))
                || commandSelector == #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)) {
                textView.insertText("\n", replacementRange: textView.selectedRange())
                return true
            }
            return false
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            scheduleToolsUpdate()
        }

        func scheduleToolsUpdate() {
            guard !rendering else { return }
            toolsRevision += 1
            let revision = toolsRevision
            // Coalesce selection/focus notifications after the current edit/layout pass.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.toolsRevision == revision else { return }
                self.updateTools()
            }
        }

        private func updateTools() {
            guard let view, let parent = view.window, parent.isVisible, model.isVisible,
                  view.selectedRange().length > 0, !view.hasMarkedText() else {
                hideTools()
                return
            }
            if tools == nil {
                let panel = FormattingPanel(
                    contentRect: NSRect(x: 0, y: 0, width: 232, height: 40),
                    styleMask: [.borderless, .nonactivatingPanel],
                    backing: .buffered, defer: false
                )
                panel.isOpaque = false
                panel.backgroundColor = .clear
                panel.hasShadow = true
                panel.hidesOnDeactivate = false
                panel.isReleasedWhenClosed = false
                panel.isFloatingPanel = true
                panel.becomesKeyOnlyIfNeeded = false
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
                panel.title = "Quick Capture 格式工具"
                panel.contentView = NSHostingView(rootView: CaptureFormattingTools { [weak self] in self?.apply($0) })
                tools = panel
            }
            guard let tools else { return }
            if tools.parent !== parent {
                tools.parent?.removeChildWindow(tools)
                parent.addChildWindow(tools, ordered: .above)
            }
            tools.level = NSWindow.Level(rawValue: parent.level.rawValue + 1)
            view.layoutSubtreeIfNeeded()
            let rect = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
            guard !rect.isEmpty, !rect.isInfinite else { return }
            let area = parent.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
            let x = min(max(rect.midX - 116, area.minX + 8), area.maxX - 240)
            let y = min(rect.maxY + 8, area.maxY - 48)
            tools.setFrameOrigin(NSPoint(x: x, y: y))
            tools.orderFrontRegardless()
        }

        func hideTools() {
            toolsRevision += 1
            tools?.orderOut(nil)
        }

        func tearDownTools() {
            hideTools()
            if let tools { tools.parent?.removeChildWindow(tools) }
            tools = nil
        }

        func toggleChecklist(at location: Int) {
            guard let view, let storage = view.textStorage, location < storage.length else { return }
            let before = NSAttributedString(attributedString: storage)
            let selection = view.selectedRange()
            let paragraph = (view.string as NSString).paragraphRange(for: NSRange(location: location, length: 0))
            let checked = storage.attribute(.captureBlock, at: location, effectiveRange: nil) as? String == "checked"
            rendering = true
            storage.replaceCharacters(in: NSRange(location: location, length: 1), with: checked ? "☐" : "☑")
            storage.addAttribute(.captureBlock, value: checked ? "check" : "checked", range: paragraph)
            rendering = false
            let after = NSAttributedString(attributedString: storage)
            view.undoManager?.registerUndo(withTarget: self) { target in
                MainActor.assumeIsolated { target.restore(before, inverse: after, selection: selection) }
            }
            let source = CaptureMarkdownCodec.serialize(storage)
            lastSource = source
            model.text = source
            model.feedback = "勾选状态已更新到当前草稿，不同步外部任务。"
            hideTools()
        }

        private func apply(_ action: String) {
            guard let view, let storage = view.textStorage, view.selectedRange().length > 0 else { return }
            let selection = view.selectedRange()
            let before = NSAttributedString(attributedString: storage)
            if action == "bold" || action == "italic" {
                CaptureMarkdownCodec.toggle(action == "bold" ? .captureBold : .captureItalic,
                                            in: view, range: selection, size: model.fontSize)
                let after = NSAttributedString(attributedString: storage)
                view.undoManager?.registerUndo(withTarget: self) { target in
                    MainActor.assumeIsolated { target.restore(before, inverse: after, selection: selection) }
                }
                let source = CaptureMarkdownCodec.serialize(storage)
                lastSource = source
                model.text = source
            } else {
                let source = CaptureMarkdownCodec.serialize(storage)
                let visible = view.string as NSString
                let startLine = visible.substring(to: selection.location).components(separatedBy: "\n").count - 1
                let endLine = visible.substring(to: NSMaxRange(selection) - 1).components(separatedBy: "\n").count - 1
                let selectedText = visible.substring(with: selection)
                var lines = source.components(separatedBy: "\n")
                for index in startLine...min(endLine, lines.count - 1) where !lines[index].isEmpty {
                    lines[index] = lines[index].replacingOccurrences(
                        of: #"^(#{1,2} |- \[[ xX]\] |[-*+] |\d+\. )"#, with: "", options: .regularExpression
                    )
                    let marker = action == "h1" ? "# " : action == "h2" ? "## "
                        : action == "bullet" ? "- " : action == "number" ? "\(index - startLine + 1). "
                        : action == "check" ? "- [ ] " : ""
                    lines[index] = marker + lines[index]
                }
                let updated = lines.joined(separator: "\n")
                render(updated, selection: NSRange(location: selection.location, length: selection.length))
                let rendered = view.string as NSString
                let renderedLines = view.string.components(separatedBy: "\n")
                let searchStart = renderedLines.prefix(startLine).reduce(0) { $0 + ($1 as NSString).length + 1 }
                let match = rendered.range(of: selectedText, range: NSRange(
                    location: min(searchStart, rendered.length),
                    length: max(0, rendered.length - searchStart)
                ))
                if match.location != NSNotFound { view.setSelectedRange(match) }
                let after = NSAttributedString(attributedString: view.attributedString())
                view.undoManager?.registerUndo(withTarget: self) { target in
                    MainActor.assumeIsolated { target.restore(before, inverse: after, selection: selection) }
                }
                model.text = updated
            }
            model.feedback = "格式已应用；选中文字可再次修改。"
            view.window?.makeKeyAndOrderFront(nil)
            view.window?.makeFirstResponder(view)
            scheduleToolsUpdate()
        }

        private func restore(_ content: NSAttributedString, inverse: NSAttributedString, selection: NSRange) {
            guard let view else { return }
            view.undoManager?.registerUndo(withTarget: self) { target in
                MainActor.assumeIsolated { target.restore(inverse, inverse: content, selection: selection) }
            }
            rendering = true
            view.textStorage?.setAttributedString(content)
            let location = min(selection.location, content.length)
            view.setSelectedRange(NSRange(location: location, length: min(selection.length, content.length - location)))
            rendering = false
            let source = CaptureMarkdownCodec.serialize(content)
            lastSource = source
            model.text = source
            hideTools()
        }
    }
}

private struct CaptureFormattingTools: View {
    let apply: (String) -> Void
    var body: some View {
        HStack(spacing: 4) {
            tool("bold", title: "粗体")
            tool("italic", title: "斜体")
            Divider().frame(height: 16)
            tool("list.bullet", title: "无序列表", action: "bullet")
            tool("list.number", title: "有序列表", action: "number")
            tool("checklist", title: "待办清单", action: "check")
            CaptureHeadingMenu(apply: apply)
                .frame(width: 36, height: 28)
        }
        .padding(6)
        .frame(width: 232, height: 40)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func tool(_ symbol: String, title: String, action: String? = nil) -> some View {
        Button { apply(action ?? symbol) } label: {
            Image(systemName: symbol).font(.system(size: 13)).frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}

/// Use a native menu control in the separate AppKit panel.
@MainActor
private final class CaptureMenuButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct CaptureHeadingMenu: NSViewRepresentable {
    let apply: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(apply: apply) }

    func makeNSView(context: Context) -> NSButton {
        let button = CaptureMenuButton(frame: .zero)
        button.isBordered = false
        button.controlSize = .small
        button.font = .systemFont(ofSize: 13, weight: .semibold)
        button.title = "H ⌄"
        let menu = NSMenu(title: "标题格式")
        for (title, action) in [("正文", "body"), ("标题 H1", "h1"), ("标题 H2", "h2")] {
            let item = NSMenuItem(title: title, action: #selector(Coordinator.choose(_:)), keyEquivalent: "")
            item.representedObject = action
            item.target = context.coordinator
            menu.addItem(item)
        }
        menu.autoenablesItems = false
        button.menu = menu
        button.target = context.coordinator
        button.action = #selector(Coordinator.openMenu(_:))
        button.setAccessibilityLabel("标题格式")
        button.toolTip = "正文、标题 H1、标题 H2"
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.apply = apply
    }

    @MainActor
    final class Coordinator: NSObject {
        var apply: (String) -> Void
        init(apply: @escaping (String) -> Void) { self.apply = apply }
        @objc func openMenu(_ sender: NSButton) {
            sender.window?.makeKey()
            sender.menu?.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 4), in: sender)
        }
        @objc func choose(_ sender: NSMenuItem) {
            guard let action = sender.representedObject as? String else { return }
            apply(action)
        }
    }
}
#endif
