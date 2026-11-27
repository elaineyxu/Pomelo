import SwiftUI

struct ContentView: View {
  @ObservedObject var coordinator: CaptureCoordinator
  @State private var showsVoiceSettings = false
  @State private var noteFolders: [AppleNotesFolder] = []
  @State private var connectionMessage: String?
  @State private var connecting = false
  @State private var todoistConnected = false
  @State private var todoistProjects: [TodoistProject] = []
  #if DEBUG && !POMELO_SMOKE
    @State private var todoistTestToken = ""
  #endif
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
      if let notes = coordinator.notesDelivery, let todoist = coordinator.todoistDelivery {
        Picker("Default destination", selection: Binding(
          get: { coordinator.defaultDestination },
          set: { coordinator.configureDestination($0, folder: coordinator.notesFolder) }
        )) {
          Text("Obsidian").tag(CaptureDestination.obsidian)
          Text("Apple Notes").tag(CaptureDestination.notes)
          Text("Todoist").tag(CaptureDestination.todoist)
        }
        HStack {
          Picker("Notes folder", selection: Binding(
            get: { coordinator.notesFolder },
            set: { coordinator.configureDestination(coordinator.defaultDestination, folder: $0) }
          )) {
            Text("Notes default folder").tag(nil as AppleNotesFolder?)
            ForEach(noteFolders) { folder in Text(folder.name).tag(Optional(folder)) }
          }
          Button("Load folders") {
            Task {
              connectionMessage = nil
              do { noteFolders = try await notes.folders() }
              catch { connectionMessage = error.localizedDescription }
            }
          }
        }
        todoistConnection(todoist)
          .onAppear {
            todoistConnected = todoist.connected
            if let folder = coordinator.notesFolder { noteFolders = [folder] }
          }
        if todoistConnected {
          HStack {
            Picker("Todoist project", selection: Binding(
              get: { coordinator.todoistDefaults.project?.id },
              set: { id in
                var defaults = coordinator.todoistDefaults
                defaults.project = todoistProjects.first { $0.id == id }
                saveTodoist(defaults)
              }
            )) {
              Text("Inbox").tag(nil as String?)
              if let saved = coordinator.todoistDefaults.project,
                !todoistProjects.contains(where: { $0.id == saved.id })
              {
                Text(saved.name).tag(Optional(saved.id))
              }
              ForEach(todoistProjects) { project in Text(project.name).tag(Optional(project.id)) }
            }
            Button("Load projects") {
              Task {
                connecting = true
                connectionMessage = nil
                defer { connecting = false }
                do { todoistProjects = try await todoist.projects() }
                catch { connectionMessage = error.localizedDescription }
              }
            }
          }
          .disabled(connecting)
          Picker("Todoist priority", selection: Binding(
            get: { coordinator.todoistDefaults.priority },
            set: { priority in
              var defaults = coordinator.todoistDefaults
              defaults.priority = priority
              saveTodoist(defaults)
            }
          )) {
            Text("Todoist default").tag(nil as Int?)
            ForEach(1...4, id: \.self) { priority in
              Text("P\(priority)").tag(Optional(priority))
            }
          }
        }
        if let connectionMessage { Text(connectionMessage).font(.caption) }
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

  @ViewBuilder
  private func todoistConnection(_ todoist: TodoistDelivery) -> some View {
    #if DEBUG && !POMELO_SMOKE
      if todoist.usesTestToken {
        if todoistConnected {
          Text("Todoist test account connected")
          todoistOAuthButton(todoist)
        } else {
          SecureField("Todoist test API token", text: $todoistTestToken)
          Button("Connect test account") {
            let token = todoistTestToken
            todoistTestToken = ""
            connecting = true
            connectionMessage = nil
            Task {
              defer { connecting = false }
              do {
                todoistProjects = try await todoist.connectTestToken(token)
                todoistConnected = true
              } catch { connectionMessage = error.localizedDescription }
            }
          }
          .disabled(connecting || todoistTestToken.isEmpty)
          Link("Open Todoist Developer settings", destination: URL(string: "https://app.todoist.com/app/settings/integrations/developer")!)
        }
      } else {
        todoistOAuthButton(todoist)
      }
    #else
      todoistOAuthButton(todoist)
    #endif
  }

  private func todoistOAuthButton(_ todoist: TodoistDelivery) -> some View {
    Button(todoistConnected ? "Disconnect Todoist" : "Connect Todoist") {
      Task {
        connecting = true
        connectionMessage = nil
        defer { connecting = false }
        do {
          if todoistConnected {
            try todoist.disconnect()
            todoistProjects = []
          } else {
            try await todoist.connect()
          }
          todoistConnected = todoist.connected
          if todoistConnected { todoistProjects = try await todoist.projects() }
        } catch { connectionMessage = error.localizedDescription }
      }
    }
    .disabled(connecting)
  }

  private func saveTodoist(_ defaults: TodoistDefaults) {
    do {
      try coordinator.configureTodoist(defaults)
      connectionMessage = nil
    } catch { connectionMessage = error.localizedDescription }
  }
}

private struct VoiceSettingsView: View {
  private enum Section: String, CaseIterable {
    case dictionary = "voice.dictionary"
    case replacements = "voice.replacement_rules"
    case provider = "voice.provider_settings"
  }

  let service: VoiceCaptureService
  @Environment(\.dismiss) private var dismiss
  @State private var section = Section.dictionary
  @State private var vocabulary = VoiceVocabulary()
  @State private var replacements: [VoiceTextReplacement] = []
  @State private var term = ""
  @State private var heard = ""
  @State private var preferred = ""
  @State private var key = ""
  @State private var keyConfigured = false
  @State private var error: String?
  @FocusState private var focus: Field?

  private enum Field: Hashable { case term, heard }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(L10n.text("voice.settings")).font(.title3.weight(.semibold))
      Picker(L10n.text("voice.settings"), selection: $section) {
        ForEach(Section.allCases, id: \.self) { item in
          Text(L10n.text(item.rawValue)).tag(item)
        }
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .onChange(of: section) { _, _ in
        error = nil
        reload()
      }

      Group {
        switch section {
        case .dictionary: dictionary
        case .replacements: replacementRules
        case .provider: provider
        }
      }
      .frame(maxHeight: .infinity, alignment: .topLeading)

      HStack {
        if let error {
          Text(error).font(.caption).foregroundStyle(.red)
        }
        Spacer()
        Button(L10n.text("voice.done")) { dismiss() }
          .keyboardShortcut(.cancelAction)
      }
    }
    .padding(20)
    .frame(width: 500, height: 360)
    .onAppear {
      reload()
      focus = .term
    }
  }

  private var dictionary: some View {
    VStack(alignment: .leading, spacing: 10) {
      Toggle(L10n.text("voice.use_dictionary"), isOn: Binding(
        get: { vocabulary.enabled },
        set: { enabled in update { try service.setVocabularyEnabled(enabled) } }
      ))
      Text(L10n.text("voice.dictionary_help"))
        .font(.callout)
        .foregroundStyle(.secondary)
      HStack {
        TextField(L10n.text("voice.new_term"), text: $term,
          prompt: Text(L10n.text("voice.term_example")))
          .focused($focus, equals: .term)
          .onSubmit(addTerm)
        Button(L10n.text("voice.add_item"), action: addTerm)
          .disabled(term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      .textFieldStyle(.roundedBorder)

      entries(isEmpty: vocabulary.words.isEmpty, emptyMessage: "voice.no_terms") {
        ForEach(vocabulary.words, id: \.self) { word in
          row(removalLabel: L10n.format("voice.remove_entry", word), remove: {
            update { try service.removeVocabularyTerm(word) }
          }) {
            Text(word)
          }
        }
      }
    }
  }

  private var replacementRules: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(L10n.text("voice.replacement_help"))
        .font(.callout)
        .foregroundStyle(.secondary)
      HStack(alignment: .bottom, spacing: 8) {
        VStack(alignment: .leading, spacing: 4) {
          Text(L10n.text("voice.rule_heard")).font(.caption)
          TextField(L10n.text("voice.rule_heard"), text: $heard, prompt: Text("patch pilot"))
            .focused($focus, equals: .heard)
        }
        VStack(alignment: .leading, spacing: 4) {
          Text(L10n.text("voice.rule_preferred")).font(.caption)
          TextField(L10n.text("voice.rule_preferred"), text: $preferred, prompt: Text("PatchPilot"))
            .onSubmit(addRule)
        }
        Button(L10n.text("voice.add_item"), action: addRule)
          .disabled(heard.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || preferred.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      .textFieldStyle(.roundedBorder)

      entries(isEmpty: replacements.isEmpty, emptyMessage: "voice.no_replacements") {
        ForEach(replacements, id: \.trigger) { rule in
          row(removalLabel: L10n.format("voice.remove_entry", rule.trigger), remove: {
            update { try service.removeReplacement(rule) }
          }) {
            Text(rule.trigger)
            Image(systemName: "arrow.right").foregroundStyle(.secondary)
              .accessibilityHidden(true)
            Text(rule.replacement).fontWeight(.medium)
          }
          .accessibilityElement(children: .contain)
        }
      }
    }
  }

  private var provider: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(L10n.text("voice.provider_volcengine")).font(.headline)
      Text(L10n.text(keyConfigured ? "voice.key_saved" : "voice.key_missing"))
        .font(.callout)
        .foregroundStyle(.secondary)
      SecureField(L10n.text("voice.api_key"), text: $key)
        .textFieldStyle(.roundedBorder)
      HStack {
        Button(L10n.text("voice.save_key")) {
          update {
            try service.saveKey(key)
            key = ""
          }
        }
        .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        Button(L10n.text("voice.remove_key")) {
          update {
            try service.saveKey("")
            key = ""
          }
        }
        .disabled(!keyConfigured)
      }
    }
  }

  private func entries<Content: View>(isEmpty: Bool, emptyMessage: String,
    @ViewBuilder content: () -> Content
  ) -> some View {
    Group {
      if isEmpty {
        Text(L10n.text(emptyMessage))
          .font(.callout)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVStack(spacing: 4, content: content).padding(4)
        }
      }
    }
    .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
  }

  private func row<Content: View>(removalLabel: String, remove: @escaping () -> Void,
    @ViewBuilder content: () -> Content
  ) -> some View {
    HStack(spacing: 8) {
      content()
      Spacer(minLength: 8)
      Button(action: remove) {
        Image(systemName: "minus.circle")
      }
      .buttonStyle(.borderless)
      .accessibilityLabel(removalLabel)
      .help(removalLabel)
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 5)
  }

  private func addTerm() {
    guard !term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    update {
      try service.addVocabularyTerm(term)
      term = ""
      focus = .term
    }
  }

  private func addRule() {
    guard !heard.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      !preferred.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return }
    update {
      try service.addReplacement(trigger: heard, replacement: preferred)
      heard = ""
      preferred = ""
      focus = .heard
    }
  }

  private func reload() {
    vocabulary = service.vocabulary
    replacements = service.replacements
    keyConfigured = service.availability == .ready
  }

  private func update(_ action: () throws -> Void) {
    do {
      try action()
      reload()
      error = nil
    } catch let inputError as VoiceSettingsInputError {
      error = inputError.localizedDescription
    } catch {
      self.error = L10n.text("voice.settings_failed")
    }
  }
}
