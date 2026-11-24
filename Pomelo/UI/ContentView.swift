import SwiftUI

struct ContentView: View {
  @ObservedObject var coordinator: CaptureCoordinator
  @State private var showsVoiceSettings = false
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      Text("Quick Capture").font(.title2.weight(.semibold))
      Text(L10n.text("capture.intro"))
        .foregroundStyle(.secondary)
      ShortcutStatusView(coordinator: coordinator)
      if coordinator.delivery is ObsidianDeliveryAdapter {
        HStack {
          Text(coordinator.destinationPath ?? L10n.text("obsidian.no_destination"))
            .font(.caption).lineLimit(1).truncationMode(.middle)
          Button(L10n.text("obsidian.select")) { coordinator.chooseObsidianDestination() }
        }
      }
      HStack {
        Button(L10n.text("capture.open")) { coordinator.show() }.buttonStyle(.borderedProminent)
          .accessibilityIdentifier("capture.open")
        if coordinator.recording is VoiceCaptureService {
          Button(L10n.text("voice.settings")) { showsVoiceSettings = true }
        }
        if coordinator.saveError != nil || coordinator.cleanupPending {
          Button(L10n.text("draft.retry")) { Task { await coordinator.retry() } }
        }
      }
      Text(L10n.text("capture.instructions"))
        .font(.caption).foregroundStyle(.secondary)
      if let error = coordinator.saveError { Text(error).font(.caption).foregroundStyle(.red) }
    }
    .sheet(isPresented: $showsVoiceSettings) {
      if let service = coordinator.recording as? VoiceCaptureService {
        VoiceSettingsView(service: service)
      }
    }
    .padding(24).frame(minWidth: 360, maxWidth: .infinity, minHeight: 260, alignment: .topLeading)
  }
}

private struct VoiceSettingsView: View {
  let service: VoiceCaptureService
  @Environment(\.dismiss) private var dismiss
  @State private var key = ""
  @State private var words = ""
  @State private var status: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(L10n.text("voice.settings")).font(.headline)
      SecureField(L10n.text("voice.api_key"), text: $key)
      HStack {
        Button(L10n.text("voice.save_key")) {
          update {
            try service.saveKey(key)
            key = ""
            status = L10n.text("voice.key_saved")
          }
        }
        .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        Button(L10n.text("voice.remove_key")) {
          update {
            try service.saveKey("")
            key = ""
            status = L10n.text("voice.key_removed")
          }
        }
      }
      Text(L10n.text("voice.dictionary"))
      TextEditor(text: $words).frame(height: 90)
        .accessibilityLabel(L10n.text("voice.dictionary"))
      HStack {
        Button(L10n.text("voice.save_words")) {
          update {
            try service.saveVocabulary(words)
            status = L10n.text("voice.words_saved")
          }
        }
        Spacer()
        Button(L10n.text("voice.done")) { dismiss() }
      }
      if let status { Text(status).font(.caption) }
    }
    .padding(20).frame(width: 380)
    .onAppear { words = service.vocabulary.joined(separator: "\n") }
  }

  private func update(_ action: () throws -> Void) {
    do { try action() } catch { status = L10n.text("voice.settings_failed") }
  }
}
