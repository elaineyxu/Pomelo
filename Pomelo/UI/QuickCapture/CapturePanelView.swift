import SwiftUI

struct CapturePanelView: View {
  @ObservedObject var coordinator: CaptureCoordinator
  @State private var hoveredClose = false
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    GeometryReader { geometry in
      let available = max(20, geometry.size.height - 24 - (coordinator.feedback == nil ? 0 : 36))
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
            Text("记下此刻的想法…").font(.system(size: 15))
              .foregroundStyle(contrast == .increased ? .secondary : .tertiary)
              .allowsHitTesting(false).accessibilityHidden(true)
          }
          CaptureEditor(controller: coordinator.editor)
        }
        .frame(maxWidth: .infinity).frame(height: editorHeight)
        HStack(spacing: 4) {
          Button {
            coordinator.microphone()
          } label: {
            Image(systemName: coordinator.isRecording ? "stop.fill" : "mic.fill")
              .font(.system(size: 13)).frame(width: 28, height: 28)
              .foregroundStyle(coordinator.isRecording ? .red : Color.secondary)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(coordinator.isRecording ? "停止录音" : "语音输入")
          .help(coordinator.isRecording ? "停止并检查转录" : "开始语音输入")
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
          .accessibilityLabel("发送")
          .help(coordinator.delivery == nil ? "发送暂不可用，草稿会保留" : "发送（Return）")
        }
        .frame(width: 60, height: 28)
      }
      if let feedback = coordinator.feedback {
        HStack(spacing: 6) {
          Text(feedback).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
          if coordinator.saveError != nil {
            Button("重试") { Task { await coordinator.retry() } }.controlSize(.mini)
            Button("复制") { coordinator.copyDraft() }.controlSize(.mini).disabled(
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
      .buttonStyle(.plain).onHover { hoveredClose = $0 }.padding(.leading, 7).padding(.top, 5)
      .accessibilityLabel(coordinator.isRecording ? "放弃本次录音并收起" : "收起气泡，保留草稿")
      .help(coordinator.isRecording ? "放弃本次录音并收起" : "收起，保留草稿")
    }
  }
}
