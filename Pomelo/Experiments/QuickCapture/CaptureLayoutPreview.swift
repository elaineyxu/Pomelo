#if DEBUG
import AppKit
import SwiftUI

/// Debug-only layout experiment; production UI stays outside Experiments.
@MainActor
final class CaptureLayoutModel: ObservableObject {
    @Published var width: Double = 400 { didSet { updateFrame?() } }
    @Published var minimumHeight: Double = 56 { didSet { updateFrame?() } }
    @Published var bottomInset: Double = 24 { didSet { updateFrame?() } }
    @Published var fontSize: Double = 15 { didSet { updateFrame?() } }
    @Published var text = "" { didSet { updateFrame?() } }
    @Published var recordingAppearance = false
    @Published var isVisible = false
    @Published var actualSize = CGSize(width: 400, height: 56)
    @Published var feedback = "录音和发送仅预览按钮状态，不会录音或交付内容。"
    var updateFrame: (() -> Void)?
    var previewFormatting: (() -> Void)?
    var updateFormattingTools: (() -> Void)?
    var dismissFormattingTools: (() -> Void)?

    func usePreset(width: Double, height: Double) {
        self.width = width
        minimumHeight = height
    }

    func size(in visibleFrame: NSRect) -> CGSize {
        let fittedWidth = min(width, max(240, visibleFrame.width - 48))
        let maximumHeight = min(280, visibleFrame.height / 3)
        let height = min(maximumHeight, max(minimumHeight, textHeight(at: fittedWidth) + 24))
        return CGSize(width: fittedWidth, height: height)
    }

    var editorHeight: CGFloat {
        min(max(24, actualSize.height - 24), textHeight(at: actualSize.width))
    }

    var hasContent: Bool {
        !CaptureMarkdownCodec.render(text, fontSize: fontSize).string
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func textHeight(at width: CGFloat) -> CGFloat {
        // Leading close clearance, trailing actions, row spacing and editor insets.
        let textWidth = max(100, width - 134)
        let font = NSFont.systemFont(ofSize: fontSize)
        let content = NSMutableAttributedString(attributedString: CaptureMarkdownCodec.render(text, fontSize: fontSize))
        content.append(NSAttributedString(string: " ", attributes: [.font: font]))
        let bounds = content.boundingRect(
            with: NSSize(width: textWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        // Center the actual text lines, rather than a taller editor with top-aligned text.
        let lineHeight = NSLayoutManager().defaultLineHeight(for: font)
        return ceil(max(lineHeight, bounds.height))
    }
}

@MainActor
private final class CapturePreviewPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class CapturePreviewController: NSObject {
    private let model: CaptureLayoutModel
    private var panel: CapturePreviewPanel?
    private var screen: NSScreen?

    init(model: CaptureLayoutModel) {
        self.model = model
        super.init()
        model.updateFrame = { [weak self] in self?.resize() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(displaysChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func displaysChanged() { resize() }

    func show() {
        if model.isVisible {
            panel?.makeKeyAndOrderFront(nil)
            model.updateFormattingTools?()
            return
        }
        screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
            ?? NSScreen.main
        if panel == nil {
            let window = CapturePreviewPanel(
                contentRect: .zero,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            window.title = "Quick Capture 尺寸预览"
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            window.level = .floating
            window.hidesOnDeactivate = false
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.contentView = NSHostingView(
                rootView: CaptureBubblePreview(model: model, close: { [weak self] in self?.hide() })
            )
            panel = window
        }
        resize()
        panel?.makeKeyAndOrderFront(nil)
        model.isVisible = true
        model.updateFormattingTools?()
    }

    func hide() {
        model.dismissFormattingTools?()
        panel?.orderOut(nil)
        model.isVisible = false
    }

    private func resize() {
        guard let panel else { return }
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        let identifier = screen?.deviceDescription[key] as? NSNumber
        guard let screen = NSScreen.screens.first(where: {
            identifier != nil && $0.deviceDescription[key] as? NSNumber == identifier
        }) ?? NSScreen.main ?? NSScreen.screens.first else { return }
        self.screen = screen
        let area = screen.visibleFrame
        let size = model.size(in: area)
        model.actualSize = size
        panel.setFrame(
            NSRect(
                x: area.midX - size.width / 2,
                y: area.minY + min(model.bottomInset, max(0, area.height - size.height)),
                width: size.width,
                height: size.height
            ),
            display: true
        )
        model.updateFormattingTools?()
    }
}

struct CaptureLayoutLab: View {
    @StateObject private var model = CaptureLayoutModel()
    @State private var controller: CapturePreviewController?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("气泡尺寸实验").font(.title2.weight(.semibold))
                Text("在真实桌面底部比较大小，输入文字观察向上展开。")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("360 × 56") { model.usePreset(width: 360, height: 56) }
                Button("默认 400 × 56") { model.usePreset(width: 400, height: 56) }
                Button("440 × 56") { model.usePreset(width: 440, height: 56) }
            }
            .controlSize(.small)

            slider("宽度", value: $model.width, range: 320...520)
            slider("初始高度", value: $model.minimumHeight, range: 48...96)
            slider("底部距离", value: $model.bottomInset, range: 8...120)
            slider("字号", value: $model.fontSize, range: 12...15)

            HStack {
                Button("空白") { model.text = "" }
                Button("短句") { model.text = "记得把今天想到的产品细节整理一下。" }
                Button("长文本") {
                    model.text = Array(repeating:
                        "Quick Capture 应该像屏幕底部的一张便签。\n可以打字、检查转录，也可以先回到手头的工作。\n内容变长时向上展开，操作按钮仍然可见。",
                        count: 4
                    ).joined(separator: "\n\n")
                }
                Button("Markdown") {
                    model.text = "# 今天的想法\n**抓住重点**，也可以 *补充语气*。\n- 先把想法记下来\n- 回头再整理\n\n1. 确定优先级\n2. 发到目标应用\n\n- [ ] 检查产品细节\n- [x] 确认气泡大小"
                }
                Button("格式工具") {
                    controller?.show()
                    model.previewFormatting?()
                }
                Spacer()
                Toggle("录音外观", isOn: $model.recordingAppearance)
                    .toggleStyle(.checkbox)
            }
            .controlSize(.small)

            Divider()
            HStack {
                Text("实际气泡 \(Int(model.actualSize.width)) × \(Int(model.actualSize.height)) pt")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
                Button(model.isVisible ? "隐藏气泡" : "显示气泡") {
                    if model.isVisible { controller?.hide() } else { controller?.show() }
                }
                .buttonStyle(.borderedProminent)
            }
            Text(model.feedback)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            DisclosureGroup("Markdown 原文（仅实验用）") {
                Text(model.text.isEmpty ? "暂无内容" : model.text)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxHeight: 100, alignment: .topLeading)
            }
            .font(.caption)
        }
        .padding(24)
        .frame(width: 480)
        .onAppear {
            if controller == nil {
                controller = CapturePreviewController(model: model)
                controller?.show()
            }
        }
        .onDisappear { controller?.hide() }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack {
            Text(title).frame(width: 60, alignment: .leading)
            Slider(value: value, in: range, step: 1)
            Text("\(Int(value.wrappedValue))")
                .monospacedDigit()
                .frame(width: 36, alignment: .trailing)
        }
    }
}

private struct CaptureBubblePreview: View {
    @ObservedObject var model: CaptureLayoutModel
    let close: () -> Void
    @State private var isCloseHovered = false

    var body: some View {
        surface
            .frame(width: model.actualSize.width, height: model.actualSize.height)
    }

    @ViewBuilder
    private var surface: some View {
        if #available(macOS 26.0, *) {
            contents.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22))
        } else {
            contents.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
        }
    }

    private var contents: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .leading) {
                if model.text.isEmpty {
                    Text("记下此刻的想法…")
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                CaptureMarkdownEditor(model: model)
            }
            .font(.system(size: model.fontSize))
            .frame(maxWidth: .infinity)
            .frame(height: model.editorHeight)

            HStack(spacing: 4) {
                Button {
                    model.recordingAppearance.toggle()
                } label: {
                    Image(systemName: model.recordingAppearance ? "stop.fill" : "mic.fill")
                        .font(.system(size: model.recordingAppearance ? 11 : 13, weight: .regular))
                        .frame(width: 28, height: 28)
                        .foregroundStyle(model.recordingAppearance ? Color.red : Color.secondary)
                }
                .buttonStyle(.plain)
                .help("切换录音外观（不采集音频）")
                .accessibilityLabel(model.recordingAppearance ? "停止外观预览" : "录音外观预览")

                Button {
                    model.feedback = "已点击发送图标：这里只测试布局，内容没有发送。"
                } label: {
                    Image(systemName: "return")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(model.hasContent && !model.recordingAppearance
                                         ? Color.primary : Color.secondary.opacity(0.5))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!model.hasContent || model.recordingAppearance)
                .accessibilityLabel("发送")
                .help("发送位置预览，不会交付内容")
            }
            .frame(width: 60, height: 28, alignment: .trailing)
        }
        .padding(.leading, 32)
        .padding(.trailing, 16)
        .padding(.vertical, 12)
        .frame(width: model.actualSize.width, height: model.actualSize.height)
        .overlay(alignment: .topLeading) {
            Button(action: close) {
                Circle()
                    .fill(.secondary.opacity(isCloseHovered ? 0.22 : 0.13))
                    .frame(width: 10, height: 10)
                    .overlay {
                        if isCloseHovered {
                            Image(systemName: "xmark")
                                .font(.system(size: 6, weight: .bold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isCloseHovered = $0 }
            .padding(.leading, 7)
            .padding(.top, 5)
            .help("收起预览，保留文字")
            .accessibilityLabel("收起气泡")
        }
    }
}

#Preview("单行气泡 400 × 56 · 15 pt") {
    CaptureBubblePreview(model: CaptureLayoutModel(), close: {})
}
#endif
