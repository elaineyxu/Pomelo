import SwiftUI

struct ContentView: View {
  @ObservedObject var coordinator: CaptureCoordinator
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      Text("Quick Capture").font(.title2.weight(.semibold))
      Text("随时记下想法，收起后保留草稿。")
        .foregroundStyle(.secondary)
      ShortcutStatusView(coordinator: coordinator)
      HStack {
        Button("打开输入框") { coordinator.show() }.buttonStyle(.borderedProminent)
        if coordinator.saveError != nil { Button("重试恢复／保存") { Task { await coordinator.retry() } } }
      }
      Text("单按显示或收起 · Shift-Return 换行\n语音和发送暂不可用，文字会保存在本机。")
        .font(.caption).foregroundStyle(.secondary)
      if let error = coordinator.saveError { Text(error).font(.caption).foregroundStyle(.red) }
    }
    .padding(24).frame(minWidth: 360, maxWidth: .infinity, minHeight: 260, alignment: .topLeading)
  }
}
