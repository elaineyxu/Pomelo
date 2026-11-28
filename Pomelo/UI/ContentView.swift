import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
  @ObservedObject var coordinator: CaptureCoordinator
  @Environment(\.openSettings) private var openSettings
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      PomeloBrandLogo(width: 132)
      Text(L10n.text("capture.intro")).foregroundStyle(.secondary)
      ShortcutStatusView(coordinator: coordinator)
      HStack {
        Button(L10n.text("capture.open")) { coordinator.show() }
          .buttonStyle(.borderedProminent).accessibilityIdentifier("capture.open")
        Button(L10n.text("settings.title")) { openSettings() }
          .accessibilityIdentifier("settings.open")
        if coordinator.saveError != nil || coordinator.cleanupPending {
          Button(L10n.text("draft.retry")) { Task { await coordinator.retry() } }
        }
      }
      if let error = coordinator.saveError { Text(error).foregroundStyle(.red) }
      Text(L10n.text("capture.instructions")).modifier(SettingsHelpText())
    }.padding(28).frame(minWidth: 380, minHeight: 260)
  }
}

struct SettingsView: View {
  enum Page: String, CaseIterable, Identifiable {
    case general, destinations, voice, dictionary, archive
    var id: String { rawValue }
    var title: String { L10n.text("settings." + rawValue) }
    var icon: String {
      switch self {
      case .general: "slider.horizontal.3"
      case .destinations: "paperplane"
      case .voice: "waveform"
      case .dictionary: "character.book.closed"
      case .archive: "archivebox"
      }
    }
  }
  @ObservedObject var coordinator: CaptureCoordinator
  @Environment(\.colorScheme) private var colorScheme
  @State private var page: Page
  init(coordinator: CaptureCoordinator, page: Page = .general) {
    self.coordinator = coordinator
    _page = State(initialValue: page)
  }
  @AppStorage("pomelo.interfaceLanguage") private var language = "system"
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        PomeloBrandLogo(width: 136).padding(.bottom, 18)
        ForEach(Page.allCases) { item in
          Button { page = item } label: {
            HStack(spacing: 10) {
              Image(systemName: item.icon)
                .font(.system(size: 14))
                .frame(width: 22, height: 20)
                .accessibilityHidden(true)
              Text(item.title)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                  GeometryReader { proxy in
                    Color.clear.preference(key: SettingsSidebarTitleFrames.self,
                      value: [item.rawValue: proxy.frame(in: .named("settings.sidebar"))])
                      .allowsHitTesting(false)
                  }
                }
            }
              .font(.system(size: 15, weight: page == item ? .medium : .regular))
              .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.92) : Color.black.opacity(0.85))
              .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 10)
              .contentShape(Rectangle())
              .background(page == item ? Color.primary.opacity(0.08) : .clear,
                in: RoundedRectangle(cornerRadius: 8))
          }.buttonStyle(.plain)
            .accessibilityLabel(item.title)
            .accessibilityAddTraits(page == item ? .isSelected : [])
            .accessibilityIdentifier("settings." + item.rawValue)
        }
        Spacer()
      }.padding(14).frame(width: 230)
        .modifier(SettingsNavigationSurface()).padding(8)
        .coordinateSpace(name: "settings.sidebar")
      Divider()
      VStack(alignment: .leading, spacing: 8) {
        Text(page.title).font(.system(size: 28, weight: .medium, design: .serif))
          .padding(.horizontal, 18).padding(.top, 44)
        ScrollView {
          switch page {
          case .general:
            VStack(alignment: .leading, spacing: 12) {
              ShortcutStatusView(coordinator: coordinator)
                .padding(16).modifier(SettingsGroupSurface())
              VStack(alignment: .leading, spacing: 14) {
                Picker(L10n.text("settings.language"), selection: $language) {
                  Text(L10n.text("settings.system")).tag("system")
                  Text("English").tag("en")
                  Text("简体中文").tag("zh-Hans")
                  Text("繁體中文").tag("zh-Hant")
                }
                Text(L10n.text(language == L10n.launchLanguage ? "settings.restart_language" : "settings.language_pending"))
                  .modifier(SettingsHelpText())
              }.frame(maxWidth: .infinity, alignment: .leading)
                .padding(16).modifier(SettingsGroupSurface())
            }.padding(18)
          case .destinations: DestinationSettingsView(coordinator: coordinator)
          case .archive: CaptureArchiveSettingsView(coordinator: coordinator)
          case .voice, .dictionary:
            if let service = coordinator.recording as? VoiceCaptureService {
              VoiceSettingsView(service: service, section: page == .voice ? .provider : .dictionary)
            } else { Text(L10n.text("settings.voice_unavailable")).padding(18) }
          }
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }.padding(.top, 12)
      .frame(minWidth: 820, idealWidth: 840, minHeight: 600, idealHeight: 620)
      .font(.system(size: 15))
      .controlSize(.large)
      .tint(.primary)
      .modifier(SettingsWindowSurface())
      .ignoresSafeArea(.container, edges: .top)
      .containerBackground(.clear, for: .window)
      .background(SettingsWindowChrome())
      .toolbarBackground(.hidden, for: .windowToolbar)
  }
}

/// Measures the actual title column for layout regression checks.
struct SettingsSidebarTitleFrames: PreferenceKey {
  static let defaultValue: [String: CGRect] = [:]
  static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
    value.merge(nextValue(), uniquingKeysWith: { _, new in new })
  }
}


struct DestinationSettingsView: View {
  private enum Route { case overview, app(CaptureDestination) }

  @ObservedObject var coordinator: CaptureCoordinator
  @State private var route = Route.overview
  @State private var noteFolders: [AppleNotesFolder] = []
  @State private var todoistProjects: [TodoistProject] = []
  @State private var todoistConnected = false
  @State private var busy: Set<CaptureDestination> = []
  @State private var checked: Set<CaptureDestination> = []
  @State private var failures: [CaptureDestination: String] = [:]
  @State private var defaultError: String?
  #if DEBUG && !POMELO_SMOKE
    @State private var todoistTestToken = ""
  #endif

  private var apps: [CaptureDestination] {
    CaptureDestination.allCases.filter { app in
      switch app {
      case .obsidian: coordinator.delivery is ObsidianDeliveryAdapter
      case .notes: coordinator.notesDelivery != nil
      case .todoist: coordinator.todoistDelivery != nil
      }
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      switch route {
      case .overview: overview
      case .app(let app): detail(app)
      }
    }
    .padding(18)
    .frame(maxWidth: .infinity, alignment: .topLeading)
  }

  private var overview: some View {
    VStack(alignment: .leading, spacing: 12) {
      if !apps.isEmpty {
        VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 16) {
            destinationLabel("settings.default_destination", detail: L10n.text("destinations.default_help"))
            Spacer(minLength: 8)
            Picker(L10n.text("settings.default_destination"), selection: Binding(
              get: { coordinator.defaultDestination },
              set: setDefaultDestination
            )) {
              ForEach(apps, id: \.self) { app in Text(app.title).tag(app) }
            }
            .labelsHidden().fixedSize()
            .accessibilityIdentifier("destinations.default")
          }
          if let defaultError { Text(defaultError).modifier(SettingsHelpText()).foregroundStyle(.red) }
        }.padding(16).modifier(SettingsGroupSurface())

        VStack(spacing: 0) {
          ForEach(apps, id: \.self) { app in
            if app != apps.first { Divider() }
            navigationRow(app.title, detail: summary(app), id: "destinations.\(app.rawValue)") {
              if app == .todoist { todoistConnected = coordinator.todoistDelivery?.connected == true }
              route = .app(app)
            }
          }
        }.padding(.horizontal, 16).modifier(SettingsGroupSurface())
      }

    }
  }

  private func navigationRow(_ title: String, detail: String, id: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 16) {
        VStack(alignment: .leading, spacing: 4) {
          Text(title).font(.system(size: 15, weight: .medium))
          Text(detail).modifier(SettingsHelpText()).lineLimit(1).truncationMode(.middle)
        }
        Spacer(minLength: 8)
        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
          .foregroundStyle(.secondary).accessibilityHidden(true)
      }
      .padding(.vertical, 15)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(id)
  }

  private func summary(_ app: CaptureDestination) -> String {
    switch app {
    case .obsidian: coordinator.destinationPath ?? L10n.text("obsidian.no_destination")
    case .notes: coordinator.notesFolder?.name ?? L10n.text("settings.notes_default_folder")
    case .todoist: coordinator.todoistDefaults.project?.name ?? L10n.text("settings.inbox")
    }
  }

  private func destinationLabel(_ key: String, detail: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(L10n.text(key)).font(.system(size: 15, weight: .medium))
      Text(detail).modifier(SettingsHelpText())
    }
  }

  private func detailHeader(_ title: String) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Button {
        route = .overview
      } label: {
        Label(L10n.text("settings.destinations"), systemImage: "chevron.left")
      }
      .buttonStyle(.plain)
      .foregroundStyle(.secondary)
      .accessibilityIdentifier("destinations.back")
      Text(title).font(.system(size: 21, weight: .semibold)).accessibilityAddTraits(.isHeader)
    }
  }

  private func detail(_ app: CaptureDestination) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      detailHeader(app.title)
      VStack(alignment: .leading, spacing: 14) {
        switch app {
        case .obsidian:
          if let adapter = coordinator.delivery as? ObsidianDeliveryAdapter { obsidianSettings(adapter) }
        case .notes:
          if let adapter = coordinator.notesDelivery { notesSettings(adapter) }
        case .todoist:
          if let adapter = coordinator.todoistDelivery { todoistSettings(adapter) }
        }
        if let failure = failures[app] {
          Text(failure).font(.system(size: 14)).foregroundStyle(.red)
        } else if checked.contains(app) {
          Label(L10n.text("destinations.access_verified"), systemImage: "checkmark.circle")
            .modifier(SettingsHelpText())
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(16).modifier(SettingsGroupSurface())
    }
  }

  private func obsidianSettings(_ adapter: ObsidianDeliveryAdapter) -> some View {
    Group {
      HStack(spacing: 16) {
        destinationLabel("destinations.obsidian_folder", detail: summary(.obsidian))
        Spacer(minLength: 8)
        Button(L10n.text("obsidian.select")) {
          checked.remove(.obsidian)
          failures[.obsidian] = coordinator.chooseObsidianDestination()
        }.accessibilityIdentifier("obsidian.select")
      }
      Divider()
      connectionCheck(.obsidian, help: "destinations.obsidian_test_help", enabled: adapter.destination != nil) {
        try adapter.verifyDestination()
      }
    }
  }

  private func notesSettings(_ adapter: AppleNotesDelivery) -> some View {
    Group {
      Picker(L10n.text("settings.notes_folder"), selection: Binding(
        get: { coordinator.notesFolder?.id },
        set: setNotesFolder
      )) {
        Text(L10n.text("settings.notes_default_folder")).tag(nil as String?)
        if let saved = coordinator.notesFolder, !noteFolders.contains(where: { $0.id == saved.id }) {
          Text(saved.name).tag(Optional(saved.id))
        }
        ForEach(noteFolders) { folder in Text(folder.name).tag(Optional(folder.id)) }
      }
      .disabled(busy.contains(.notes))
      .accessibilityIdentifier("destinations.notes.folder")
      Button(L10n.text("settings.load_folders")) {
        run(.notes) { noteFolders = try await adapter.folders() }
      }.disabled(busy.contains(.notes))
      Divider()
      connectionCheck(.notes, help: "destinations.notes_test_help") {
        noteFolders = try await adapter.verifyDestination()
      }
    }
  }

  private func todoistSettings(_ adapter: TodoistDelivery) -> some View {
    Group {
      todoistConnection(adapter)
      Divider()
      HStack(spacing: 12) {
        Picker(L10n.text("settings.todoist_project"), selection: Binding(
          get: { coordinator.todoistDefaults.project?.id },
          set: setTodoistProject
        )) {
          Text(L10n.text("settings.inbox")).tag(nil as String?)
          if let saved = coordinator.todoistDefaults.project, !todoistProjects.contains(where: { $0.id == saved.id }) {
            Text(saved.name).tag(Optional(saved.id))
          }
          ForEach(todoistProjects) { project in Text(project.name).tag(Optional(project.id)) }
        }.accessibilityIdentifier("destinations.todoist.project")
        Button(L10n.text("settings.load_projects")) {
          run(.todoist) { todoistProjects = try await adapter.projects() }
        }
      }.disabled(!todoistConnected || busy.contains(.todoist))
      Picker(L10n.text("settings.todoist_priority"), selection: Binding(
        get: { coordinator.todoistDefaults.priority },
        set: { priority in
          var defaults = coordinator.todoistDefaults
          defaults.priority = priority
          saveTodoist(defaults)
        }
      )) {
        Text(L10n.text("settings.todoist_default")).tag(nil as Int?)
        ForEach(1...4, id: \.self) { priority in Text("P\(priority)").tag(Optional(priority)) }
      }.accessibilityIdentifier("destinations.todoist.priority")
      Divider()
      connectionCheck(.todoist, help: "destinations.todoist_test_help", enabled: todoistConnected) {
        let projects = try await adapter.projects()
        todoistProjects = projects
        if let project = coordinator.todoistDefaults.project, !projects.contains(where: { $0.id == project.id }) {
          throw DestinationDeliveryError(L10n.text("destinations.todoist_project_missing"))
        }
      }
    }
  }

  private func connectionCheck(_ app: CaptureDestination, help: String, enabled: Bool = true,
    operation: @escaping @MainActor () async throws -> Void
  ) -> some View {
    HStack(spacing: 16) {
      destinationLabel("settings.connection", detail: L10n.text(help))
      Spacer(minLength: 8)
      if busy.contains(app) { ProgressView().controlSize(.small) }
      Button(L10n.text("settings.verify")) { run(app, verify: true, operation) }
        .disabled(!enabled || busy.contains(app)).fixedSize()
        .accessibilityIdentifier("destinations.\(app.rawValue).test")
    }
  }

  @ViewBuilder
  private func todoistConnection(_ todoist: TodoistDelivery) -> some View {
    #if DEBUG && !POMELO_SMOKE
      if todoist.usesTestToken && !todoistConnected {
        SecureField(L10n.text("settings.todoist_test_api_token"), text: $todoistTestToken)
          .textFieldStyle(.roundedBorder)
        Button(L10n.text("settings.connect_test_account")) {
          let token = todoistTestToken
          todoistTestToken = ""
          run(.todoist) {
            todoistProjects = try await todoist.connectTestToken(token)
            todoistConnected = true
          }
        }
        .disabled(busy.contains(.todoist) || todoistTestToken.isEmpty)
        Link(L10n.text("settings.open_todoist_developer_settings"),
          destination: URL(string: "https://app.todoist.com/app/settings/integrations/developer")!)
      } else {
        todoistOAuthButton(todoist)
      }
    #else
      todoistOAuthButton(todoist)
    #endif
  }

  private func todoistOAuthButton(_ todoist: TodoistDelivery) -> some View {
    HStack(spacing: 16) {
      destinationLabel("destinations.account", detail: L10n.text(todoistConnected
        ? "destinations.authorized" : "destinations.todoist_connect_help"))
      Spacer(minLength: 8)
      Button(L10n.text(todoistConnected ? "settings.disconnect_todoist" : "settings.connect_todoist")) {
        run(.todoist) {
          defer { todoistConnected = todoist.connected }
          if todoistConnected {
            try todoist.disconnect()
            todoistProjects = []
          } else {
            try await todoist.connect()
            todoistProjects = try await todoist.projects()
          }
        }
      }.disabled(busy.contains(.todoist))
    }
  }

  private func run(_ app: CaptureDestination, verify: Bool = false,
    _ operation: @escaping @MainActor () async throws -> Void
  ) {
    guard busy.insert(app).inserted else { return }
    failures[app] = nil
    checked.remove(app)
    Task {
      defer { busy.remove(app) }
      do {
        try await operation()
        if verify { checked.insert(app) }
      } catch { failures[app] = error.localizedDescription }
    }
  }

  private func setDefaultDestination(_ app: CaptureDestination) {
    do {
      try coordinator.configureDestination(app, folder: coordinator.notesFolder)
      defaultError = nil
    } catch { defaultError = error.localizedDescription }
  }

  private func setNotesFolder(_ id: String?) {
    let selected = noteFolders.first { $0.id == id }
      ?? coordinator.notesFolder.flatMap { $0.id == id ? $0 : nil }
    checked.remove(.notes)
    do {
      try coordinator.configureDestination(coordinator.defaultDestination, folder: selected)
      failures[.notes] = nil
    } catch { failures[.notes] = error.localizedDescription }
  }

  private func setTodoistProject(_ id: String?) {
    var defaults = coordinator.todoistDefaults
    defaults.project = todoistProjects.first { $0.id == id }
      ?? defaults.project.flatMap { $0.id == id ? $0 : nil }
    checked.remove(.todoist)
    saveTodoist(defaults)
  }

  private func saveTodoist(_ defaults: TodoistDefaults) {
    do {
      try coordinator.configureTodoist(defaults)
      failures[.todoist] = nil
    } catch { failures[.todoist] = error.localizedDescription }
  }

}

private struct CaptureArchiveSettingsView: View {
  private struct ResendSelection {
    let entry: CaptureArchiveEntry
    let destination: CaptureDestination
  }

  @ObservedObject var coordinator: CaptureCoordinator
  @State private var selection: ResendSelection?
  @State private var confirmingSend = false
  @State private var exporting = false
  @State private var feedback: String?
  @State private var failure: String?

  var body: some View {
    LazyVStack(alignment: .leading, spacing: 16) {
      HStack(alignment: .top, spacing: 16) {
        Text(L10n.text("archive.description")).modifier(SettingsHelpText())
        Spacer(minLength: 0)
        Button(L10n.text("archive.export_all")) {
          export(filename: "Pomelo-Archive")
        }
        .fixedSize()
        .disabled(exporting || coordinator.archiveEntries.isEmpty || coordinator.archiveError != nil)
        .accessibilityIdentifier("archive.export_all")
      }
      if let archiveError = coordinator.archiveError {
        HStack {
          Text(archiveError).modifier(SettingsHelpText()).foregroundStyle(.red)
          Spacer()
          Button(L10n.text("common.retry")) {
            Task { await coordinator.loadArchive() }
          }
          .disabled(coordinator.archiveLoading)
        }
      } else if let failure {
        Text(failure).modifier(SettingsHelpText()).foregroundStyle(.red)
      } else if let feedback {
        Text(feedback).modifier(SettingsHelpText())
      }
      if coordinator.archiveEntries.isEmpty && coordinator.archiveError == nil && !coordinator.archiveLoading {
        Label(L10n.text("archive.empty"), systemImage: "archivebox")
          .modifier(SettingsHelpText())
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(16).modifier(SettingsGroupSurface())
          .accessibilityIdentifier("archive.empty")
      }
      ForEach(coordinator.archiveEntries) { entry in
        entryCard(entry)
      }
      if let boundary = coordinator.archivePageBoundary, coordinator.archiveError == nil {
        ProgressView()
          .controlSize(.small)
          .task(id: boundary) { await coordinator.loadOlderArchiveEntries() }
      }
    }
    .padding(18)
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .task { await coordinator.loadArchive() }
    .alert(L10n.text("archive.confirm_title"), isPresented: $confirmingSend, presenting: selection) { selection in
      Button(L10n.text("archive.send")) {
        Task {
          do {
            try await coordinator.resendCapture(selection.entry, to: selection.destination)
            feedback = L10n.format("archive.sent_to", selection.destination.title)
          } catch {
            failure = L10n.format("send.failed", error.localizedDescription)
          }
        }
      }
      Button(L10n.text("common.cancel"), role: .cancel) {}
    } message: { selection in
      Text(L10n.format("archive.confirm_destination", selection.destination.title))
    }
  }

  private func entryCard(_ entry: CaptureArchiveEntry) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Text(entry.date, format: .dateTime.year().month().day().hour().minute())
          .font(.system(size: 13, weight: .medium))
        Text(L10n.text("archive.status_" + entry.status.rawValue))
          .modifier(SettingsHelpText())
        if let destination = entry.destination {
          Text(destination.title).modifier(SettingsHelpText())
        }
        Spacer()
      }
      DisclosureGroup {
        Text(entry.document.text)
          .font(.system(size: 15))
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, 6)
      } label: {
        Text(entry.document.text)
          .font(.system(size: 15)).lineLimit(2)
          .accessibilityIdentifier("archive.preview")
      }
      HStack(spacing: 8) {
        Button(L10n.text("common.copy")) {
          Task {
            do {
              guard let result = try await coordinator.archiveEntry(id: entry.id) else {
                failure = L10n.text("archive.read_failed")
                return
              }
              NSPasteboard.general.clearContents()
              NSPasteboard.general.setString(result.markdown, forType: .string)
              failure = nil
              feedback = L10n.text("archive.copied")
            } catch { failure = L10n.text("archive.read_failed") }
          }
        }
        Button(L10n.text("archive.export")) {
          let date = entry.date.formatted(.iso8601.year().month().day().dateSeparator(.dash))
          export(filename: "Pomelo-" + date, entryID: entry.id)
        }
        .disabled(exporting)
        Spacer()
        Menu(L10n.text("archive.actions")) {
          Menu(L10n.text("archive.send_to")) {
            ForEach(coordinator.availableArchiveDestinations, id: \.self) { destination in
              Button(destination.title) {
                failure = nil
                feedback = nil
                selection = ResendSelection(entry: entry, destination: destination)
                confirmingSend = true
              }
            }
          }
          .disabled(!coordinator.canSendFromArchive)
          Button(L10n.text("archive.restore")) {
            Task { await coordinator.restoreCapture(entry) }
          }
          .disabled(!coordinator.canRestoreCapture)
        }
        .fixedSize()
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16).modifier(SettingsGroupSurface())
  }

  private func export(filename: String, entryID: UUID? = nil) {
    failure = nil
    feedback = nil
    let panel = NSSavePanel()
    panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
    panel.nameFieldStringValue = filename + ".md"
    panel.canCreateDirectories = true
#if POMELO_SMOKE
    if let root = ProcessInfo.processInfo.environment["POMELO_SMOKE_ROOT"] {
      panel.directoryURL = URL(fileURLWithPath: root, isDirectory: true)
    }
#endif
    guard panel.runModal() == .OK, let url = panel.url else { return }
    exporting = true
    Task {
      defer { exporting = false }
      do { try await coordinator.exportArchive(to: url, entryID: entryID) }
      catch { failure = L10n.format("archive.export_failed", error.localizedDescription) }
    }
  }
}

struct VoiceSettingsView: View {
  enum Section {
    case dictionary, provider
  }

  @ObservedObject var service: VoiceCaptureService
  let section: Section
  @State private var vocabulary = VoiceVocabulary()
  @State private var replacements: [VoiceTextReplacement] = []
  @State private var term = ""
  @State private var heard = ""
  @State private var preferred = ""
  @State private var showingReplacementRules = false
  @State private var editingKey = false
  @State private var key = ""
  @State private var keyConfigured = false
  @State private var verification: Task<Void, Never>?
  @State private var verificationMessage: String?
  @State private var verifying = false
  @State private var error: String?
  @FocusState private var focus: Field?

  private enum Field: Hashable { case term, heard, apiKey }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {

      switch section {
      case .provider:
        provider
      case .dictionary:
        dictionary
          .frame(maxWidth: .infinity, alignment: .topLeading)
          .padding(16)
          .modifier(SettingsGroupSurface())
        DisclosureGroup(L10n.text("voice.manage_replacements"), isExpanded: $showingReplacementRules) {
          replacementRules.padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(16)
        .modifier(SettingsGroupSurface())
        .accessibilityIdentifier("settings.dictionary.manage-replacements")
      }

      HStack {
        if let error {
          Text(error).font(.system(size: 14)).foregroundStyle(.red)
        }
        Spacer()

      }
    }
    .padding(18)
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .onChange(of: section) { _, _ in
      cancelVerification()
      closeKeyEditor()
      showingReplacementRules = false
      error = nil
      reload()
    }
    .onDisappear { cancelVerification(); closeKeyEditor() }
    .onAppear {
      reload()
      focus = .term
    }
  }

  private var dictionary: some View {
    VStack(alignment: .leading, spacing: 16) {
      Toggle(L10n.text("voice.use_dictionary"), isOn: Binding(
        get: { vocabulary.enabled },
        set: { enabled in update { try service.setVocabularyEnabled(enabled) } }
      ))
      Text(L10n.text("voice.dictionary_help"))
        .modifier(SettingsHelpText())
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
    VStack(alignment: .leading, spacing: 16) {
      Text(L10n.text("voice.replacement_help"))
        .modifier(SettingsHelpText())
      HStack(alignment: .bottom, spacing: 8) {
        VStack(alignment: .leading, spacing: 6) {
          Text(L10n.text("voice.rule_heard")).font(.system(size: 14, weight: .medium))
          TextField(L10n.text("voice.rule_heard"), text: $heard, prompt: Text("patch pilot"))
            .focused($focus, equals: .heard)
        }
        VStack(alignment: .leading, spacing: 6) {
          Text(L10n.text("voice.rule_preferred")).font(.system(size: 14, weight: .medium))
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
    VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 16) {
          rowText("settings.recognition_service", detail: service.providerID.model)
          Spacer()
          Picker(L10n.text("settings.provider"), selection: Binding(
            get: { service.providerID }, set: selectProvider
          )) {
            ForEach(ASRProviderID.allCases, id: \.self) { provider in
              Text(providerTitle(provider)).tag(provider)
            }
          }.labelsHidden().fixedSize()
        }.padding(.vertical, 16)
        if service.configurationError {
          Text(L10n.text("settings.configuration_failed")).foregroundStyle(.red)
          Button(L10n.text("settings.restore_provider")) { selectProvider(.volcengine) }.padding(.bottom, 12)
        }
        Divider()
        VStack(alignment: .leading, spacing: 12) {
          HStack(spacing: 16) {
            rowText("voice.api_key", detail: L10n.text(service.credentialError ? "voice.keychain_failed"
              : keyConfigured ? "settings.key_stored" : "settings.key_needed"))
            Spacer()
            if !editingKey {
              Button(L10n.text(keyConfigured ? "settings.manage" : "voice.add_item")) {
                editingKey = true
                focus = .apiKey
              }.accessibilityIdentifier("settings.edit-key")
            }
          }
          if editingKey {
            SecureField(L10n.text("voice.api_key"), text: $key)
              .textFieldStyle(.roundedBorder).focused($focus, equals: .apiKey)
            HStack {
              if keyConfigured {
                Button(L10n.text("voice.remove_key")) { saveKey("") }
              }
              Spacer()
              Button(L10n.text("common.cancel"), action: closeKeyEditor)
              Button(L10n.text("voice.save_key")) { saveKey(key) }
                .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
          }
        }.padding(.vertical, 16)
        Divider()
        HStack(spacing: 16) {
          rowText("settings.connection", detail: L10n.text("settings.test_detail"))
          Spacer(minLength: 0)
          if verifying { ProgressView().controlSize(.small) }
          Button(L10n.text("settings.verify"), action: verify)
            .disabled(!keyConfigured || verifying).fixedSize()
        }.padding(.vertical, 16)
        if let verificationMessage {
          Text(verificationMessage).modifier(SettingsHelpText()).textSelection(.enabled).padding(.bottom, 16)
        }
      }.padding(.horizontal, 16).modifier(SettingsGroupSurface())
      Text(L10n.text(privacyCopy)).modifier(SettingsHelpText())
    }
  }

  private func rowText(_ title: String, detail: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(L10n.text(title)).font(.system(size: 15, weight: .medium))
      Text(detail).modifier(SettingsHelpText())
    }
  }

  private func providerTitle(_ provider: ASRProviderID) -> String {
    switch provider {
    case .volcengine: L10n.text("voice.provider_volcengine")
    case .deepgram: L10n.text("settings.deepgram_evaluation")
    case .elevenlabs: L10n.text("settings.elevenlabs_evaluation")
    case .qwen: L10n.text("settings.qwen_evaluation")
    case .openai: L10n.text("settings.openai_evaluation")
    case .soniox: L10n.text("settings.soniox_evaluation")
    }
  }

  private var privacyCopy: String {
    switch service.providerID {
    case .qwen: "settings.qwen_privacy"
    case .elevenlabs: "settings.elevenlabs_privacy"
    default: "settings.audio_privacy"
    }
  }

  private func closeKeyEditor() {
    key = ""
    editingKey = false
    if focus == .apiKey { focus = nil }
  }

  private func selectProvider(_ provider: ASRProviderID) {
    cancelVerification()
    closeKeyEditor()
    update { try service.selectProvider(provider) }
  }

  private func saveKey(_ value: String) {
    cancelVerification()
    update {
      try service.saveKey(value)
      closeKeyEditor()
    }
  }

  private func verify() {
    verifying = true
    verificationMessage = nil
    verification = Task { @MainActor in
      do {
        try await service.verifyConnection()
        guard !Task.isCancelled else { return }
        verificationMessage = L10n.text("settings.verified")
      } catch {
        guard !Task.isCancelled else { return }
        verificationMessage = L10n.text("settings.verify_failed")
      }
      verifying = false
    }
  }

  private func entries<Content: View>(isEmpty: Bool, emptyMessage: String,
    @ViewBuilder content: () -> Content
  ) -> some View {
    Group {
      if isEmpty {
        Text(L10n.text(emptyMessage))
          .modifier(SettingsHelpText())
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVStack(spacing: 4, content: content).padding(4)
        }
      }
    }
    .frame(height: 180)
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
    .padding(.vertical, 8)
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

  private func cancelVerification() {
    verification?.cancel()
    verification = nil
    verifying = false
    verificationMessage = nil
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


/// Preserve the supplied lockup silhouette without adding a separate background.
private struct PomeloBrandLogo: View {
  @Environment(\.colorScheme) private var colorScheme
  let width: CGFloat
  var body: some View {
    if let url = Bundle.main.url(forResource: "logo", withExtension: "svg"),
      let image = NSImage(contentsOf: url) {
      Image(nsImage: image).renderingMode(.template).resizable().scaledToFit()
        .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.92)
          : Color(red: 32 / 255, green: 33 / 255, blue: 30 / 255))
        .frame(width: width, height: width * 108 / 430)
        .padding(8)
        .accessibilityLabel("Pomelo")
    }
  }
}


/// Neutral, opaque appearance keeps the settings independent of desktop content.
private struct SettingsWindowSurface: ViewModifier {
  func body(content: Content) -> some View {
    content.background(Color(nsColor: .windowBackgroundColor),
      in: RoundedRectangle(cornerRadius: 24))
  }
}

private struct SettingsNavigationSurface: ViewModifier {
  func body(content: Content) -> some View {
    content.background(Color.primary.opacity(0.015), in: RoundedRectangle(cornerRadius: 20))
  }
}

/// Shared secondary typography across all settings pages.
private struct SettingsHelpText: ViewModifier {
  func body(content: Content) -> some View {
    content.font(.system(size: 14)).foregroundStyle(.secondary)
      .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
  }
}

private struct SettingsGroupSurface: ViewModifier {
  @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
  @Environment(\.settingsReduceTransparencyOverride) private var reduceTransparencyOverride
  private var reduceTransparency: Bool { reduceTransparencyOverride ?? systemReduceTransparency }
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.colorScheme) private var colorScheme
  func body(content: Content) -> some View {
    content
      .background(reduceTransparency
        ? AnyShapeStyle(Color(nsColor: .controlBackgroundColor))
        : AnyShapeStyle(Color.white.opacity(colorScheme == .dark ? 0.045 : 0.7)),
        in: RoundedRectangle(cornerRadius: 14))
      .overlay {
        RoundedRectangle(cornerRadius: 14)
          .strokeBorder(Color.primary.opacity(contrast == .increased ? 0.45 : 0.06), lineWidth: 1)
          .allowsHitTesting(false).accessibilityHidden(true)
      }
  }
}


// Allows isolated visual QA without changing the user's system accessibility settings.
private struct SettingsReduceTransparencyOverride: EnvironmentKey {
  static let defaultValue: Bool? = nil
}

extension EnvironmentValues {
  var settingsReduceTransparencyOverride: Bool? {
    get { self[SettingsReduceTransparencyOverride.self] }
    set { self[SettingsReduceTransparencyOverride.self] = newValue }
  }
}


/// Settings scenes keep a separate titlebar unless the underlying native window opts in.
private struct SettingsWindowChrome: NSViewRepresentable {
  func makeNSView(context: Context) -> NSView { ChromeView() }
  func updateNSView(_ view: NSView, context: Context) {
    (view as? ChromeView)?.configureWindow()
  }

  private final class ChromeView: NSView {
    private weak var observedWindow: NSWindow?
    private var styleObservations: [NSKeyValueObservation] = []
    private var refreshPending = false

    private func scheduleRefresh() {
      guard !refreshPending else { return }
      refreshPending = true
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.refreshPending = false
        self.configureWindow()
      }
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if let observedWindow {
        NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification,
          object: observedWindow)
      }
      styleObservations.removeAll()
      observedWindow = window
      guard let window else { return }
      NotificationCenter.default.addObserver(self, selector: #selector(windowBecameKey(_:)),
        name: NSWindow.didBecomeKeyNotification, object: window)
      // SwiftUI can reapply scene chrome while switching pages without a key-window event.
      styleObservations = [
        window.observe(\.titleVisibility, options: [.new]) { [weak self] _, _ in self?.scheduleRefresh() },
        window.observe(\.titlebarAppearsTransparent, options: [.new]) { [weak self] _, _ in self?.scheduleRefresh() },
        window.observe(\.styleMask, options: [.new]) { [weak self] _, _ in self?.scheduleRefresh() }
      ]
      configureWindow()
      // SwiftUI can restore the Settings scene's native titlebar after attachment.
      DispatchQueue.main.async { [weak self] in self?.configureWindow() }
    }

    @objc private func windowBecameKey(_ notification: Notification) {
      configureWindow()
      DispatchQueue.main.async { [weak self] in self?.configureWindow() }
    }

    func configureWindow() {
      guard let window else { return }
      if !window.styleMask.contains(.fullSizeContentView) {
        window.styleMask.insert(.fullSizeContentView)
      }
      if window.titleVisibility != .hidden { window.titleVisibility = .hidden }
      if !window.titlebarAppearsTransparent { window.titlebarAppearsTransparent = true }
      if window.titlebarSeparatorStyle != .none { window.titlebarSeparatorStyle = .none }
      if window.toolbar?.isVisible == true { window.toolbar?.isVisible = false }
      if window.isOpaque { window.isOpaque = false }
      if window.backgroundColor != .clear { window.backgroundColor = .clear }
      window.isMovableByWindowBackground = true
    }

    deinit { NotificationCenter.default.removeObserver(self) }
  }
}
