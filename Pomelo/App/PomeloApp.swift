import SwiftUI

@main
struct PomeloApp: App {
  @StateObject private var runtime = PomeloRuntime()
  @NSApplicationDelegateAdaptor(PomeloAppDelegate.self) private var delegate
  var body: some Scene {
    Window("Pomelo", id: "main") {
      Group {
        if let coordinator = runtime.coordinator {
          ContentView(coordinator: coordinator)
        } else {
          #if DEBUG
            if let error = runtime.startupError {
              Text(verbatim: error).padding()
            } else {
              Text("Pomelo Test Host")
            }
          #else
            EmptyView()
          #endif
        }
      }
      .task {
        delegate.coordinator = runtime.coordinator
        await runtime.coordinator?.start()
      }
    }
    .defaultSize(width: 420, height: 300)
    .commands {
      CommandGroup(after: .newItem) {
        Button(L10n.text("capture.open_menu")) { runtime.coordinator?.show() }
          .disabled(runtime.coordinator == nil)
      }
      #if DEBUG
        CaptureExperimentCommands()
      #endif
    }
    Settings {
      if let coordinator = runtime.coordinator { SettingsView(coordinator: coordinator) }
    }
    .windowStyle(.hiddenTitleBar)
    #if DEBUG
      Window("Quick Capture 实验", id: "capture-experiment") {
        if !PomeloRuntime.isTesting {
          CaptureLayoutLab()
        } else {
          EmptyView()
        }
      }
      .defaultSize(width: 480, height: 460)
      .defaultLaunchBehavior(.suppressed)
      .restorationBehavior(.disabled)
    #endif
  }
}

#if DEBUG
  private struct CaptureExperimentCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
      CommandMenu("开发") {
        Button("Quick Capture 实验") { openWindow(id: "capture-experiment") }
          .disabled(PomeloRuntime.isTesting)
      }
    }
  }
#endif
