import SwiftUI

struct ContentView: View {
  @ObservedObject var coordinator: CaptureCoordinator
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
        if coordinator.saveError != nil || coordinator.cleanupPending {
          Button(L10n.text("draft.retry")) { Task { await coordinator.retry() } }
        }
      }
      Text(L10n.text("capture.instructions"))
        .font(.caption).foregroundStyle(.secondary)
      if let error = coordinator.saveError { Text(error).font(.caption).foregroundStyle(.red) }
    }
    .padding(24).frame(minWidth: 360, maxWidth: .infinity, minHeight: 260, alignment: .topLeading)
  }
}
