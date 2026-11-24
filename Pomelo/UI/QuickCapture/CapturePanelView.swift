import SwiftUI

struct CapturePanelView: View {
  @ObservedObject var coordinator: CaptureCoordinator
  @State private var hoveredClose = false
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    GeometryReader { geometry in
      let feedbackHeight = CapturePanelLayout.feedbackHeight(
        hasFeedback: coordinator.feedback != nil, sendFailed: coordinator.showsSendFailureActions)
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
      HStack(spacing: 12) {
        ZStack(alignment: .leading) {
          if coordinator.document.isEmpty {
            Text(L10n.text("capture.placeholder")).font(.system(size: 15))
              .foregroundStyle(contrast == .increased ? .secondary : .tertiary)
              .allowsHitTesting(false).accessibilityHidden(true)
          }
          CaptureEditor(controller: coordinator.editor)
        }
        .frame(maxWidth: .infinity).frame(height: editorHeight)
        .accessibilitySortPriority(1)
        HStack(spacing: 4) {
          Button {
            coordinator.microphone()
          } label: {
            Image(systemName: coordinator.isRecording ? "stop.fill" : "mic.fill")
              .font(.system(size: 13)).frame(width: 28, height: 28)
              .foregroundStyle(coordinator.isRecording ? .red : Color.secondary)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(coordinator.isRecording ? L10n.text("voice.stop") : L10n.text("voice.input"))
          .help(coordinator.isRecording ? L10n.text("voice.review") : L10n.text("voice.start"))
          Button {
            coordinator.submit()
          } label: {
            if case .sending = coordinator.phase {
              ProgressView().controlSize(.small).frame(width: 28, height: 28)
            } else {
              Image(systemName: "return").font(.system(size: 15)).frame(width: 28, height: 28)
                .foregroundStyle(coordinator.canSend ? Color.primary : Color.secondary.opacity(0.5))
            }
          }
          .buttonStyle(.plain).disabled(!coordinator.canSend)
          .accessibilityLabel(L10n.text("send.title"))
          .help(coordinator.delivery == nil ? L10n.text("send.unavailable_help") : L10n.text("send.help"))
        }
        .frame(width: 60, height: 28)
      }
      if let feedback = coordinator.feedback, coordinator.showsSendFailureActions {
        VStack(alignment: .leading, spacing: 4) {
          Text(feedback).font(.system(size: 11)).foregroundStyle(.secondary)
            .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            .help(feedback)
          HStack(spacing: 6) {
            Button(L10n.text("common.retry")) { coordinator.submit() }
            Button(L10n.text("obsidian.select")) { coordinator.chooseObsidianDestination() }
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
    .frame(maxWidth: .infinity, maxHeight: .infinity)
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
      .accessibilityLabel(coordinator.isRecording ? L10n.text("capture.discard") : L10n.text("capture.close"))
      .accessibilityIdentifier("capture.close")
      .help(coordinator.isRecording ? L10n.text("capture.discard") : L10n.text("capture.close_help"))
    }
  }
}
