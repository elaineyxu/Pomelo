import SwiftUI

struct CapturePanelView: View {
  @ObservedObject var coordinator: CaptureCoordinator
  @State private var hoveredClose = false
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    GeometryReader { geometry in
      let feedbackHeight = CapturePanelLayout.feedbackHeight(
        hasFeedback: coordinator.feedback != nil, sendFailed: coordinator.showsSendFailureActions)
        + CapturePanelLayout.voicePreviewHeight(hasPreview: !coordinator.voicePreview.isEmpty)
      let available = max(20, geometry.size.height - 24 - feedbackHeight)
      surface(editorHeight: min(coordinator.measuredHeight, available))
        .overlay {
          if contrast == .increased {
            RoundedRectangle(cornerRadius: 22).strokeBorder(Color.primary, lineWidth: 1)
              .allowsHitTesting(false).accessibilityHidden(true)
          }
        }
    }
  }
  @ViewBuilder private func surface(editorHeight: CGFloat) -> some View {
    if reduceTransparency {
      contents(editorHeight: editorHeight).background(
        Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 22))
    } else if #available(macOS 26.0, *) {
      contents(editorHeight: editorHeight)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22))
    } else {
      contents(editorHeight: editorHeight)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
    }
  }
  private func contents(editorHeight: CGFloat) -> some View {
    VStack(spacing: 4) {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 0) {
          ZStack(alignment: .leading) {
            if coordinator.document.isEmpty && coordinator.activeRecordingID == nil {
              Text(L10n.text("capture.placeholder")).font(.system(size: 15))
                .foregroundStyle(contrast == .increased ? .secondary : .tertiary)
                .allowsHitTesting(false).accessibilityHidden(true)
            }
            CaptureEditor(controller: coordinator.editor)
          }
          .frame(maxWidth: .infinity).frame(height: editorHeight)
          .frame(minHeight: 28)
          .accessibilitySortPriority(1)
          if !coordinator.voicePreview.isEmpty {
            voicePreview.padding(.top, CapturePanelLayout.voicePreviewSpacing)
              .transition(.opacity.combined(with: .offset(y: 4)))
          }
        }
        .frame(maxWidth: .infinity)
        HStack(spacing: 4) {
          Button {
            coordinator.microphone()
          } label: {
            Group {
              if coordinator.isTranscribing {
                ProgressView().controlSize(.mini)
              } else if coordinator.microphoneIsCapturing {
                Image(systemName: "stop")
                  .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
                  .foregroundStyle(Color.primary)
              } else {
                Image(systemName: coordinator.isRecording ? "stop.fill" : "mic.fill")
                  .foregroundStyle(Color.secondary)
              }
            }
            .font(.system(size: 13)).frame(width: 28, height: 28)
          }
          .buttonStyle(.plain).disabled(coordinator.isTranscribing)
          .accessibilityLabel(coordinator.isTranscribing ? L10n.text("voice.finishing")
            : L10n.text(coordinator.isRecording ? "voice.stop" : "voice.input"))
          .help(coordinator.isTranscribing ? L10n.text("voice.finishing")
            : L10n.text(coordinator.isRecording ? "voice.review" : "voice.start"))
          Button {
            if coordinator.isRefining { coordinator.sendOriginalNow() }
            else { coordinator.submit() }
          } label: {
            if case .sending = coordinator.phase {
              ProgressView().controlSize(.small).frame(width: 28, height: 28)
            } else {
              Image(systemName: "return").font(.system(size: 15)).frame(width: 28, height: 28)
                .foregroundStyle(coordinator.canSend || coordinator.canSendOriginal
                  ? Color.primary : Color.secondary.opacity(0.5))
            }
          }
          .buttonStyle(.plain).disabled(!coordinator.canSend && !coordinator.canSendOriginal)
          .accessibilityLabel(L10n.text(coordinator.isRefining ? "voice.send_original" : "send.title"))
          .help(coordinator.isRefining ? L10n.text("voice.send_original")
            : coordinator.delivery == nil ? L10n.text("send.unavailable_help") : L10n.text("send.help"))
        }
        .frame(width: 60, height: 28)
      }
      if coordinator.isRefining {
        HStack(spacing: 5) {
          ProgressView().controlSize(.mini)
          TimelineView(.periodic(from: .now, by: 3)) { context in
            let index = Int(context.date.timeIntervalSince1970 / 3) % 4
            Text(L10n.text("voice.refining_\(index)"))
              .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          .accessibilityLabel(L10n.text("voice.finalizing"))
          Button { coordinator.editOriginalNow() } label: {
            Image(systemName: "pencil").font(.system(size: 11)).frame(width: 24, height: 24)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(L10n.text("voice.edit_original"))
          .help(L10n.text("voice.edit_original"))
        }
        .controlSize(.mini)
        .frame(height: 32)
      } else if let feedback = coordinator.feedback, coordinator.showsSendFailureActions {
        VStack(alignment: .leading, spacing: 4) {
          Text(feedback).font(.system(size: 11)).foregroundStyle(.secondary)
            .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            .help(feedback)
          HStack(spacing: 6) {
            Button(L10n.text("common.retry")) { coordinator.submit() }
            if coordinator.failedDestination == .obsidian {
              Button(L10n.text("obsidian.select")) { coordinator.chooseObsidianDestination() }
            }
          }
          .controlSize(.mini)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: CapturePanelLayout.feedbackHeight(hasFeedback: true, sendFailed: true) - 4)
      } else if let feedback = coordinator.feedback {
        HStack(spacing: 6) {
          Text(feedback).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
          if coordinator.saveError != nil || coordinator.cleanupPending {
            Button(L10n.text("common.retry")) { Task { await coordinator.retry() } }.controlSize(.mini)
            Button(L10n.text("common.copy")) { coordinator.copyDraft() }.controlSize(.mini).disabled(
              !coordinator.canCopyDraft)
          }
        }
        .frame(height: 32)
      }
    }
    .padding(.leading, 32).padding(.trailing, 16).padding(.vertical, 12)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .animation(reduceMotion || coordinator.panelController.reduceMotionEnabled() ? nil
      : .easeOut(duration: CapturePanelLayout.voicePreviewTransitionDuration), value: coordinator.voicePreview.isEmpty)
    .overlay(alignment: .topLeading) {
      Button {
        coordinator.close()
      } label: {
        Circle().fill(
          contrast == .increased ? Color.primary : Color.secondary.opacity(hoveredClose ? 0.28 : 0.16))
          .frame(width: 10, height: 10)
          .overlay {
            if hoveredClose {
              Image(systemName: "xmark").font(.system(size: 6, weight: .bold))
                .foregroundStyle(
                  contrast == .increased ? Color(nsColor: .windowBackgroundColor) : .secondary)
            }
          }
          .frame(width: 24, height: 24).contentShape(Rectangle())
      }
      .buttonStyle(.plain).disabled({ if case .sending = coordinator.phase { true } else { false } }())
      .onHover { hoveredClose = $0 }.padding(.leading, 7).padding(.top, 5)
      .accessibilityLabel(coordinator.activeRecordingID != nil ? L10n.text("capture.discard") : L10n.text("capture.close"))
      .accessibilityIdentifier("capture.close")
      .help(coordinator.activeRecordingID != nil ? L10n.text("capture.discard") : L10n.text("capture.close_help"))
    }
  }

  private var voicePreview: some View {
    TranscriptPreview(text: coordinator.voicePreview, highContrast: contrast == .increased)
      .frame(height: CapturePanelLayout.voicePreviewViewport)
  }
}

struct CaptureDestinationSuggestionsView: View {
  @ObservedObject var coordinator: CaptureCoordinator
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    VStack(spacing: 0) {
      if let options = coordinator.destinationSuggestion?.options {
        ForEach(Array(options.enumerated()), id: \.element) { index, destination in
          let selected = index == coordinator.suggestedDestinationIndex
          Button {
            coordinator.chooseSuggestedDestination(destination)
          } label: {
            HStack(spacing: 8) {
              Image(systemName: "arrow.turn.down.right").font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary).accessibilityHidden(true)
              Text(destination.title).font(.system(size: 12, weight: .medium))
              Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(height: CapturePanelLayout.destinationRowHeight)
            .background(selected ? Color.accentColor.opacity(contrast == .increased ? 0.32 : 0.18) : .clear,
              in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(selected ? .isSelected : [])
        }
      }
    }
    .padding(5)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background {
      let shape = RoundedRectangle(cornerRadius: 10)
      if reduceTransparency { shape.fill(Color(nsColor: .windowBackgroundColor)) }
      else { shape.fill(.regularMaterial) }
    }
    .overlay {
      RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(contrast == .increased ? 0.6 : 0.13))
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(L10n.text("destination.suggestions"))
  }
}

private struct TranscriptPreview: NSViewRepresentable {
  let text: String
  let highContrast: Bool

  func makeNSView(context: Context) -> TranscriptPreviewScrollView { TranscriptPreviewScrollView() }

  func updateNSView(_ view: TranscriptPreviewScrollView, context: Context) {
    view.update(text, highContrast: highContrast)
  }
}

private final class TranscriptPreviewScrollView: NSScrollView {
  private let transcript: NSTextView
  private var measuredViewport = NSSize.zero
  private var needsFollow = true

  init() {
    let container = NSTextContainer(size: .zero)
    container.lineFragmentPadding = 0
    let layout = NSLayoutManager()
    layout.addTextContainer(container)
    let storage = NSTextStorage()
    storage.addLayoutManager(layout)
    transcript = NSTextView(frame: .zero, textContainer: container)
    super.init(frame: .zero)
    drawsBackground = false
    hasVerticalScroller = true
    autohidesScrollers = true
    scrollerStyle = .overlay
    transcript.drawsBackground = false
    transcript.isEditable = false
    transcript.isSelectable = false
    transcript.textContainerInset = NSSize(width: 0, height: 1)
    transcript.font = .systemFont(ofSize: 15)
    documentView = transcript
  }

  required init?(coder: NSCoder) { nil }

  func update(_ text: String, highContrast: Bool) {
    if transcript.string != text {
      transcript.string = text
      transcript.setAccessibilityValue(text)
      needsFollow = true
      needsLayout = true
    }
    transcript.textColor = highContrast ? .labelColor : .secondaryLabelColor
  }

  override func layout() {
    super.layout()
    let viewport = contentView.bounds.size
    guard viewport.width > 0, viewport.height > 0,
      needsFollow || viewport != measuredViewport,
      let container = transcript.textContainer, let layout = transcript.layoutManager
    else { return }
    measuredViewport = viewport
    needsFollow = false
    container.size = NSSize(width: viewport.width, height: .greatestFiniteMagnitude)
    layout.ensureLayout(for: container)
    let height = max(viewport.height, ceil(layout.usedRect(for: container).maxY + 2))
    transcript.setFrameSize(NSSize(width: viewport.width, height: height))
    contentView.scroll(to: NSPoint(x: 0, y: height - viewport.height))
    reflectScrolledClipView(contentView)
  }
}
