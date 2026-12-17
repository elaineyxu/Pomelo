import AppKit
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
      Text(L10n.text("capture.instructions")).font(.caption).foregroundStyle(.secondary)
    }.padding(28).frame(minWidth: 380, minHeight: 260)
  }
}

struct SettingsView: View {
  enum Page: String, CaseIterable {
    case general, destinations, voice, archive
    var title: String { L10n.text(self == .voice ? "settings.words" : "settings." + rawValue) }
    var symbol: String {
      switch self {
      case .general: "slider.horizontal.3"
      case .destinations: "paperplane"
      case .voice: "character.book.closed"
      case .archive: "archivebox"
      }
    }
  }
  @ObservedObject var coordinator: CaptureCoordinator
  @State private var page: Page
  @AppStorage("pomelo.interfaceLanguage") private var language = "system"

  init(coordinator: CaptureCoordinator, page: Page = .general) {
    self.coordinator = coordinator
    _page = State(initialValue: page)
  }

  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        PomeloBrandLogo(width: 136).padding(.bottom, 18)
        ForEach(Page.allCases, id: \.self) { item in
          Button { page = item } label: {
            HStack(spacing: 10) {
              Image(systemName: item.symbol).frame(width: 22).accessibilityHidden(true)
              Text(item.title).frame(maxWidth: .infinity, alignment: .leading)
                .background {
                  GeometryReader { proxy in
                    Color.clear.preference(key: SettingsSidebarTitleFrames.self,
                      value: [item.rawValue: proxy.frame(in: .named("settings.sidebar"))])
                      .allowsHitTesting(false)
                  }
                }
            }
            .font(.system(size: 15, weight: page == item ? .medium : .regular))
            .padding(.horizontal, 10).padding(.vertical, 10)
            .contentShape(Rectangle())
            .background(page == item ? Color.primary.opacity(0.08) : .clear,
              in: RoundedRectangle(cornerRadius: 8))
          }
          .buttonStyle(.plain)
          .accessibilityLabel(item.title)
          .accessibilityAddTraits(page == item ? .isSelected : [])
          .accessibilityIdentifier("settings." + item.rawValue)
        }
        Spacer()
      }
      .padding(14).frame(width: 230)
      .padding(8)
      .background(Color(nsColor: .textBackgroundColor))
      .coordinateSpace(name: "settings.sidebar")
      Divider()
      VStack(alignment: .leading, spacing: 8) {
        Text(page.title).font(.system(size: 28, weight: .medium, design: .serif))
          .padding(.horizontal, 18).padding(.top, 44)
        ScrollView {
          switch page {
          case .general:
            VStack(alignment: .leading, spacing: 16) {
              VStack(alignment: .leading, spacing: 8) {
                ShortcutStatusView(coordinator: coordinator)
                Text(L10n.text("settings.shortcut_help"))
                  .font(.system(size: 13))
                  .foregroundStyle(.secondary)
              }
              .padding(16).settingsCard()

              if let service = coordinator.recording as? VoiceCaptureService {
                VoiceConnectionSettings(service: service)
              }

              VStack(alignment: .leading, spacing: 8) {
                Picker(L10n.text("settings.language"), selection: $language) {
                  Text(L10n.text("settings.system")).tag("system")
                  Text("English").tag("en")
                  Text("简体中文").tag("zh-Hans")
                  Text("繁體中文").tag("zh-Hant")
                }
                Text(L10n.text(language == L10n.launchLanguage ? "settings.restart_language" : "settings.language_pending"))
                  .modifier(SettingsHelpText())
              }
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(16).settingsCard()
            }.padding(18)
          case .destinations:
            DestinationSettingsView(coordinator: coordinator)
          case .archive:
            CaptureArchiveSettingsView(coordinator: coordinator)
          case .voice:
            if let service = coordinator.recording as? VoiceCaptureService {
              WordSettingsView(service: service).padding(18)
            } else { Text(L10n.text("settings.voice_unavailable")).padding(18) }
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    .padding(.top, 12)
    .frame(minWidth: 820, idealWidth: 840, minHeight: 600, idealHeight: 620)
    .font(.system(size: 15)).controlSize(.large).tint(.primary)
    .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 24))
    .ignoresSafeArea(.container, edges: .top)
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


private extension View {
  func settingsCard() -> some View {
    background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
  }
}

private struct PomeloBrandLogo: View {
  @Environment(\.colorScheme) private var colorScheme
  let width: CGFloat
  var body: some View {
    if let url = Bundle.main.url(forResource: "logo", withExtension: "svg"),
      let image = NSImage(contentsOf: url) {
      Image(nsImage: image).renderingMode(.template).resizable().scaledToFit()
        .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.92)
          : Color(red: 32 / 255, green: 33 / 255, blue: 30 / 255))
        .frame(width: width, height: width * 108 / 430).padding(8)
        .accessibilityLabel("Pomelo")
    }
  }
}

private enum SettingsStatus {
  case unconfigured, unavailable, untested, checking, verified, failed

  var title: String {
    let key = switch self {
    case .unconfigured: "settings.status_unconfigured"
    case .unavailable: "settings.status_unavailable"
    case .untested: "settings.status_untested"
    case .checking: "settings.status_checking"
    case .verified: "settings.status_verified"
    case .failed: "settings.status_failed"
    }
    return L10n.text(key)
  }

  var symbol: String {
    switch self {
    case .unconfigured, .unavailable: "exclamationmark.circle.fill"
    case .untested: "circle.dotted"
    case .checking: "clock"
    case .verified: "checkmark.circle.fill"
    case .failed: "xmark.circle.fill"
    }
  }

  var color: Color {
    switch self {
    case .unconfigured, .unavailable, .failed: Color(nsColor: .systemRed)
    case .verified: Color(nsColor: .systemGreen)
    case .untested, .checking: .secondary
    }
  }
}

private struct SettingsStatusLabel: View {
  let status: SettingsStatus
  let identifier: String

  var body: some View {
    HStack(spacing: 5) {
      Image(systemName: status.symbol).foregroundStyle(status.color).accessibilityHidden(true)
      Text(status.title).foregroundStyle(.primary).accessibilityIdentifier(identifier)
    }
    .font(.system(size: 13, weight: .medium))
    .fixedSize()
  }
}

enum SettingsConnectionCheck: Equatable {
  case checking, verified, failed(String)

  fileprivate var status: SettingsStatus {
    switch self {
    case .checking: .checking
    case .verified: .verified
    case .failed: .failed
    }
  }

  var announcement: String? {
    switch self {
    case .checking: nil
    case .verified: L10n.text("settings.connection_verified_announcement")
    case .failed(let detail): L10n.format("settings.connection_failed_announcement", detail)
    }
  }

  fileprivate func announce() {
    guard let announcement, NSWorkspace.shared.isVoiceOverEnabled,
      NSApp.isActive, let window = NSApp.keyWindow else { return }
    NSAccessibility.post(element: window, notification: .announcementRequested,
      userInfo: [.announcement: announcement, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
  }
}

struct DestinationSettingsView: View {
  private enum Route { case overview, app(CaptureDestination) }

  @ObservedObject var coordinator: CaptureCoordinator
  @State private var route = Route.overview
  @State private var noteFolders: [AppleNotesFolder] = []
  @State private var choosingNotesFolder = false
  @State private var todoistProjects: [TodoistProject] = []
  @State private var todoistConnected = false
  @State private var busy: Set<CaptureDestination> = []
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
    .onAppear { todoistConnected = coordinator.todoistDelivery?.connected == true }
  }

  private var overview: some View {
    VStack(alignment: .leading, spacing: 12) {
      if !apps.isEmpty {
        VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 16) {
            destinationLabel("settings.default_destination", detail: L10n.text("destinations.default_help"))
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
              Picker(L10n.text("settings.default_destination"), selection: Binding(
                get: { coordinator.defaultDestination },
                set: setDefaultDestination
              )) {
                ForEach(apps, id: \.self) { app in Text(app.title).tag(app) }
              }
              .labelsHidden().fixedSize()
              .accessibilityIdentifier("destinations.default")
              if apps.contains(coordinator.defaultDestination), !isConfigured(coordinator.defaultDestination) {
                SettingsStatusLabel(status: .unconfigured, identifier: "destinations.default.status")
              }
            }
          }
          if let defaultError { Text(defaultError).modifier(SettingsHelpText()).foregroundStyle(.red) }
        }.padding(16).modifier(SettingsGroupSurface())

        VStack(spacing: 0) {
          ForEach(apps, id: \.self) { app in
            if app != apps.first { Divider() }
            navigationRow(app) {
              route = .app(app)
            }
          }
        }.padding(.horizontal, 16).modifier(SettingsGroupSurface())
      }

    }
  }

  private func navigationRow(_ app: CaptureDestination, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 16) {
        VStack(alignment: .leading, spacing: 4) {
          Text(app.title).font(.system(size: 15, weight: .medium))
          if isConfigured(app) {
            Text(summary(app)).modifier(SettingsHelpText()).lineLimit(1).truncationMode(.middle)
          }
        }
        Spacer(minLength: 8)
        SettingsStatusLabel(status: status(for: app), identifier: "destinations.\(app.rawValue).overview-status")
        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
          .foregroundStyle(.secondary).accessibilityHidden(true)
      }
      .padding(.vertical, 15)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(app.title), \(status(for: app).title)")
    .accessibilityValue(isConfigured(app) ? summary(app) : "")
    .accessibilityIdentifier("destinations.\(app.rawValue)")
  }

  private func isConfigured(_ app: CaptureDestination) -> Bool {
    switch app {
    case .obsidian: coordinator.destinationPath != nil
    case .notes: true // Notes can use its own default folder.
    case .todoist: todoistConnected
    }
  }

  private func status(for app: CaptureDestination) -> SettingsStatus {
    guard isConfigured(app) else { return .unconfigured }
    return coordinator.connectionCheck(for: app)?.status ?? .untested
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
        if let failure = failures[app], coordinator.connectionCheck(for: app) != .failed(failure) {
          Text(failure).font(.system(size: 14)).foregroundStyle(.red)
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
          failures[.obsidian] = coordinator.chooseObsidianDestination()
        }.disabled(busy.contains(.obsidian)).accessibilityIdentifier("obsidian.select")
      }
      Divider()
      connectionCheck(.obsidian, help: "destinations.obsidian_test_help", enabled: adapter.destination != nil) {
        try adapter.verifyDestination()
      }
    }
  }

  private func notesSettings(_ adapter: AppleNotesDelivery) -> some View {
    Group {
      HStack(spacing: 16) {
        destinationLabel("settings.notes_folder", detail: coordinator.notesFolder?.name
          ?? L10n.text("settings.notes_default_folder"))
        Spacer(minLength: 8)
        Button(L10n.text("settings.choose_notes_folder")) {
          run(.notes) {
            noteFolders = try await adapter.folders()
            choosingNotesFolder = true
          }
        }
        .disabled(busy.contains(.notes))
        .accessibilityIdentifier("destinations.notes.folder")
        .popover(isPresented: $choosingNotesFolder) {
          ScrollView {
            VStack(alignment: .leading, spacing: 8) {
              notesFolderChoice(nil)
              ForEach(noteFolders) { folder in notesFolderChoice(folder) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
          }
          .frame(width: 320)
          .frame(maxHeight: 280)
        }
      }
      Divider()
      connectionCheck(.notes, help: "destinations.notes_test_help") {
        _ = try await adapter.verifyDestination()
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
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 16) {
        destinationLabel("settings.connection", detail: L10n.text(help))
        Spacer(minLength: 8)
        SettingsStatusLabel(status: status(for: app), identifier: "destinations.\(app.rawValue).status")
        Button(L10n.text("settings.verify")) { run(app, verify: true, operation) }
          .disabled(!enabled || busy.contains(app)).fixedSize()
          .accessibilityIdentifier("destinations.\(app.rawValue).test")
      }
      if case .failed(let detail) = coordinator.connectionCheck(for: app) {
        Text(detail).modifier(SettingsHelpText()).textSelection(.enabled)
      }
    }
    .onChange(of: coordinator.connectionCheck(for: app)) { _, check in check?.announce() }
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
            coordinator.setConnectionCheck(nil, for: .todoist)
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
    let canManageConnection = todoistConnected || todoist.signInAvailable
    return HStack(spacing: 16) {
      destinationLabel("destinations.account", detail: L10n.text(todoistConnected
        ? "destinations.authorized" : canManageConnection ? "destinations.todoist_connect_help"
          : "destinations.todoist_sign_in_unavailable"))
      Spacer(minLength: 8)
      Button(L10n.text(todoistConnected ? "settings.disconnect_todoist" : "settings.connect_todoist")) {
        run(.todoist) {
          defer { todoistConnected = todoist.connected }
          coordinator.setConnectionCheck(nil, for: .todoist)
          if todoistConnected {
            try todoist.disconnect()
            todoistProjects = []
          } else {
            try await todoist.connect()
            todoistProjects = try await todoist.projects()
          }
        }
      }.disabled(!canManageConnection || busy.contains(.todoist))
    }
  }

  private func run(_ app: CaptureDestination, verify: Bool = false,
    _ operation: @escaping @MainActor () async throws -> Void
  ) {
    guard busy.insert(app).inserted else { return }
    failures[app] = nil
    if verify { coordinator.setConnectionCheck(.checking, for: app) }
    Task {
      defer { busy.remove(app) }
      do {
        try await operation()
        if verify { coordinator.setConnectionCheck(.verified, for: app) }
      } catch {
        if verify { coordinator.setConnectionCheck(.failed(error.localizedDescription), for: app) }
        else { failures[app] = error.localizedDescription }
      }
    }
  }

  private func setDefaultDestination(_ app: CaptureDestination) {
    do {
      try coordinator.configureDestination(app, folder: coordinator.notesFolder)
      defaultError = nil
    } catch { defaultError = error.localizedDescription }
  }

  private func notesFolderChoice(_ folder: AppleNotesFolder?) -> some View {
    Button {
      do {
        try coordinator.configureDestination(coordinator.defaultDestination, folder: folder)
        failures[.notes] = nil
      } catch {
        failures[.notes] = error.localizedDescription
      }
      choosingNotesFolder = false
    } label: {
      HStack {
        Text(folder?.name ?? L10n.text("settings.notes_default_folder"))
          .frame(maxWidth: .infinity, alignment: .leading)
        if coordinator.notesFolder?.id == folder?.id {
          Image(systemName: "checkmark").accessibilityHidden(true)
        }
      }
    }
    .buttonStyle(.borderless)
    .accessibilityAddTraits(coordinator.notesFolder?.id == folder?.id ? .isSelected : [])
  }

  private func setTodoistProject(_ id: String?) {
    var defaults = coordinator.todoistDefaults
    defaults.project = todoistProjects.first { $0.id == id }
      ?? defaults.project.flatMap { $0.id == id ? $0 : nil }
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
  @State private var cliCommandCopied = false
  @State private var filtersExpanded = false

  @State private var query = CaptureArchiveQuery()
  @State private var startDate = Date()
  @State private var endDate = Date()
  @State private var selecting = false
  @State private var selectedIDs: Set<UUID> = []
  @State private var selectionLoading = false
  @State private var selectionRequest = UUID()
  @State private var format: CaptureArchiveExportFormat = .markdown

  private var activeFilterCount: Int {
    [!query.text.isEmpty, query.destination != .any, query.status != nil,
      query.from != nil || query.before != nil].filter { $0 }.count
  }

  private var filtered: Bool { activeFilterCount > 0 }
  private var filterTitle: String {
    filtered ? L10n.format("archive.filters_active", String(activeFilterCount)) : L10n.text("archive.filters")
  }
  private var exportTitle: String {
    if selecting { return L10n.format("archive.export_selected", String(selectedIDs.count)) }
    return L10n.text(filtered ? "archive.export_results" : "archive.export_all")
  }

  var body: some View {
    LazyVStack(alignment: .leading, spacing: 16) {
      if coordinator.archiveCLIAvailable { cliSection }
      archiveControls
        .padding(.top, coordinator.archiveCLIAvailable ? 12 : 0)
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
        Label(L10n.text(filtered ? "archive.no_matches" : "archive.empty"), systemImage: "archivebox")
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
    .font(.system(size: 14))
    .controlSize(.regular)
    .padding(18)
    .frame(maxWidth: .infinity, alignment: .topLeading)
    .task(id: query) {
      let current = query
      await coordinator.filterArchive(current)
      if !Task.isCancelled, current == query, !selectedIDs.isEmpty { selectResults(replacing: false) }
    }
    .onChange(of: query) { _, _ in
      selectionRequest = UUID()
      selectionLoading = false
    }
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

  private var cliSection: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 10) {
        Image(systemName: "terminal")
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
        Toggle(L10n.text("archive.cli_access"), isOn: Binding(
          get: { coordinator.archiveCLIEnabled },
          set: { coordinator.setArchiveCLIEnabled($0) }
        ))
        .toggleStyle(.switch)
        .fontWeight(.medium)
      }
      Text(L10n.text("archive.cli_help")).modifier(SettingsHelpText())
      if let error = coordinator.archiveCLIError {
        Text(error).modifier(SettingsHelpText()).foregroundStyle(.red)
      }
      if let path = coordinator.archiveCLIPath, coordinator.archiveCLIEnabled {
        HStack(spacing: 10) {
          Button(L10n.text("archive.cli_copy_command")) {
            let quoted = "'" + path.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
            NSPasteboard.general.clearContents()
            cliCommandCopied = NSPasteboard.general.setString(quoted + " --help", forType: .string)
            if cliCommandCopied {
              AccessibilityNotification.Announcement(L10n.text("archive.cli_command_copied")).post()
            }
          }
          if cliCommandCopied {
            Label(L10n.text("archive.cli_command_copied"), systemImage: "checkmark")
              .foregroundStyle(.secondary)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 4)
    .padding(.top, 4)
    .padding(.bottom, 26)
    .overlay(alignment: .bottom) { Divider() }
    .onChange(of: coordinator.archiveCLIEnabled) { _, _ in cliCommandCopied = false }
  }

  private var archiveControls: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 8) {
        Button {
          filtersExpanded.toggle()
        } label: {
          Label(filterTitle, systemImage: filtersExpanded ? "chevron.down" : "chevron.right")
        }
        .accessibilityIdentifier("archive.filters")

        Button(L10n.text(selecting ? "archive.end_selection" : "archive.select")) {
          selecting.toggle()
          selectionRequest = UUID()
          selectedIDs.removeAll()
        }
        .disabled(selectionLoading)
        .accessibilityIdentifier("archive.selection_mode")

        Spacer(minLength: 8)
        Picker(L10n.text("archive.format"), selection: $format) {
          Text("Markdown").tag(CaptureArchiveExportFormat.markdown)
          Text("CSV").tag(CaptureArchiveExportFormat.csv)
        }
        .labelsHidden()
        .fixedSize()
        Button(exportTitle) { export(filename: "Pomelo-Archive") }
          .fixedSize()
          .disabled(exporting || selectionLoading || coordinator.archiveLoading
            || coordinator.archiveError != nil
            || (selecting ? selectedIDs.isEmpty : coordinator.archiveEntries.isEmpty))
          .accessibilityIdentifier("archive.export_all")
      }

      if filtersExpanded {
        filters
      }

      if selecting {
        Button(L10n.text("archive.select_all_results")) { selectResults(replacing: true) }
          .accessibilityIdentifier("archive.select_all_results")
          .disabled(selectionLoading || coordinator.archiveLoading || coordinator.archiveEntries.isEmpty)
      }
    }
  }

  private var filters: some View {
    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
      GridRow {
        Text(L10n.text("archive.search_label"))
          .accessibilityHidden(true)
        TextField(L10n.text("archive.search_body"), text: $query.text)
          .accessibilityIdentifier("archive.search_body")
      }
      GridRow {
        Text(L10n.text("archive.destination_filter"))
          .accessibilityHidden(true)
        Picker(L10n.text("archive.destination_filter"), selection: $query.destination) {
          Text(L10n.text("archive.filter_all")).tag(CaptureArchiveQuery.Destination.any)
          Text(L10n.text("archive.no_destination")).tag(CaptureArchiveQuery.Destination.none)
          ForEach(CaptureDestination.allCases, id: \.self) { destination in
            Text(destination.title).tag(CaptureArchiveQuery.Destination.specific(destination))
          }
        }
        .labelsHidden()
        .accessibilityIdentifier("archive.destination_filter")
      }
      GridRow {
        Text(L10n.text("archive.status_filter"))
          .accessibilityHidden(true)
        Picker(L10n.text("archive.status_filter"), selection: $query.status) {
          Text(L10n.text("archive.filter_all")).tag(Optional<CaptureArchiveEntry.Status>.none)
          ForEach(CaptureArchiveEntry.Status.allCases, id: \.self) { status in
            Text(L10n.text("archive.status_" + status.rawValue)).tag(Optional(status))
          }
        }
        .labelsHidden()
        .accessibilityIdentifier("archive.status_filter")
      }
      GridRow(alignment: .top) {
        Text(L10n.text("archive.date_filter"))
        HStack(alignment: .top, spacing: 16) {
          dateFilter("archive.from_date", date: $startDate, boundary: $query.from, inclusiveEnd: false)
          dateFilter("archive.to_date", date: $endDate, boundary: $query.before, inclusiveEnd: true)
        }
      }
      if filtered {
        HStack {
          Spacer()
          Button(L10n.text("archive.clear_filters")) { query = .init() }
            .accessibilityIdentifier("archive.clear_filters")
        }
        .gridCellColumns(2)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(12)
    .modifier(SettingsGroupSurface())
  }

  private func dateFilter(_ key: String, date: Binding<Date>, boundary: Binding<Date?>,
    inclusiveEnd: Bool
  ) -> some View {
    let normalize: (Date) -> Date? = { value in
      let calendar = Calendar.current
      let day = calendar.startOfDay(for: value)
      return inclusiveEnd ? calendar.date(byAdding: .day, value: 1, to: day) : day
    }
    return VStack(alignment: .leading, spacing: 4) {
      Toggle(L10n.text(key), isOn: Binding(
        get: { boundary.wrappedValue != nil },
        set: { boundary.wrappedValue = $0 ? normalize(date.wrappedValue) : nil }
      ))
      .accessibilityIdentifier(key)
      if boundary.wrappedValue != nil {
        DatePicker(L10n.text(key), selection: date, displayedComponents: .date)
          .labelsHidden()
          .accessibilityIdentifier(key + ".picker")
          .onChange(of: date.wrappedValue) { _, value in boundary.wrappedValue = normalize(value) }
      }
    }
  }

  private func selectResults(replacing: Bool) {
    let current = query
    let request = UUID()
    selectionRequest = request
    selectionLoading = true
    Task {
      defer { if request == selectionRequest { selectionLoading = false } }
      do {
        let ids = try await coordinator.matchingArchiveIDs(current)
        guard request == selectionRequest, current == query else { return }
        if replacing { selectedIDs = ids } else { selectedIDs.formIntersection(ids) }
      } catch {
        if request == selectionRequest { failure = L10n.text("archive.read_failed") }
      }
    }
  }

  private func entryCard(_ entry: CaptureArchiveEntry) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        if selecting {
          Toggle(L10n.text("archive.select_entry"), isOn: Binding(
            get: { selectedIDs.contains(entry.id) },
            set: { checked in
              if checked { selectedIDs.insert(entry.id) } else { selectedIDs.remove(entry.id) }
            }
          ))
          .labelsHidden()
          .disabled(selectionLoading)
        }
        Text(entry.date, format: .dateTime.year().month().day().hour().minute())
          .fontWeight(.medium)
        Text(L10n.text("archive.status_" + entry.status.rawValue))
          .foregroundStyle(.secondary)
        if let destination = entry.destination {
          Text(destination.title).foregroundStyle(.secondary)
        }
        Spacer()
      }
      .font(.system(size: 13))
      ArchiveEntryPreview(text: entry.document.text)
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
        .accessibilityIdentifier("archive.export_single")
        .disabled(exporting)
        Spacer()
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
        .fixedSize()
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16).modifier(SettingsGroupSurface())
  }

  private func export(filename: String, entryID: UUID? = nil) {
    failure = nil
    feedback = nil
    let scope: CaptureArchiveExportScope
    if let entryID { scope = .single(entryID) }
    else if selecting { scope = .selected(selectedIDs, query) }
    else { scope = .results(query) }
    let chosenFormat = format
    let panel = NSSavePanel()
    panel.allowedContentTypes = [UTType(filenameExtension: chosenFormat.fileExtension) ?? .plainText]
    panel.nameFieldStringValue = filename + "." + chosenFormat.fileExtension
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
      do { try await coordinator.exportArchive(to: url, format: chosenFormat, scope: scope) }
      catch { failure = L10n.format("archive.export_failed", error.localizedDescription) }
    }
  }
}

private struct ArchiveEntryPreview: View {
  let text: String
  @State private var expanded = false
  @State private var needsExpansion = false

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(text)
        .lineLimit(expanded ? nil : 2)
        .lineSpacing(3)
        .textSelection(.enabled)
        .accessibilityLabel(text)
        .accessibilityValue(text)
        .accessibilityIdentifier("archive.preview")
      if needsExpansion {
        Button(L10n.text(expanded ? "archive.show_less" : "archive.show_more")) {
          expanded.toggle()
        }
        .buttonStyle(.plain)
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .accessibilityIdentifier("archive.expand")
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .background {
      GeometryReader { proxy in
        Color.clear
          .onAppear { needsExpansion = ArchivePreviewLayout.needsExpansion(text, width: proxy.size.width) }
          .onChange(of: proxy.size.width) { _, width in
            needsExpansion = ArchivePreviewLayout.needsExpansion(text, width: width)
          }
      }
    }
  }
}

enum ArchivePreviewLayout {
  static func needsExpansion(_ text: String, width: CGFloat) -> Bool {
    guard width > 0 else { return false }
    let font = NSFont.systemFont(ofSize: 14)
    let textStorage = NSTextStorage(string: text, attributes: [.font: font])
    let layout = NSLayoutManager()
    let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    layout.addTextContainer(container)
    textStorage.addLayoutManager(layout)
    layout.ensureLayout(for: container)
    var lines = 0
    var glyph = 0
    while glyph < layout.numberOfGlyphs {
      var range = NSRange()
      layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &range)
      lines += 1
      if lines > 2 { return true }
      glyph = NSMaxRange(range)
    }
    return false
  }
}


enum VoiceSetupTarget: Equatable {
  case recognition(ASRProviderID)
  case model(E3CorrectionModel)

  static func next(providers: Set<ASRProviderID>, modelConfigured: Bool, qwenRegion: ASRProviderID? = nil) -> Self? {
    let region = qwenRegion ?? VoiceRecognitionPair.defaultQwenRegion(configured: providers)
    if VoiceRecognitionPair(configured: providers, qwenRegion: region) == nil {
      return [region, .elevenlabs, .soniox].first { !providers.contains($0) }.map(Self.recognition)
    }
    return modelConfigured ? nil : .model(.sonnet)
  }

  var name: String {
    switch self {
    case .recognition(.qwenBeijing), .recognition(.qwenSingapore): L10n.text("voice.qwen_short")
    case .recognition(.elevenlabs): "ElevenLabs"
    case .recognition(.soniox): "Soniox"
    case .recognition(let provider): L10n.text(provider.titleKey)
    case .model(.sonnet): "Anthropic"
    case .model(.gemini): "Google"
    case .model(.glm): "Z.ai"
    case .model(.terra): "OpenAI"
    }
  }

  var keyIssuer: String {
    switch self {
    case .model(let model): model.credential.keyIssuer
    case .recognition(.qwenBeijing): L10n.text("voice.qwen.beijing_key")
    case .recognition(.qwenSingapore): L10n.text("voice.setup.qwen_region")
    case .recognition: name
    }
  }

  var modelName: String? {
    switch self {
    case .recognition(.qwenBeijing), .recognition(.qwenSingapore): RealtimeASRBackend.qwen.model
    case .recognition(.elevenlabs): RealtimeASRBackend.elevenlabs.model
    case .recognition(.soniox): SonioxASR.model
    case .recognition: nil
    case .model(let model): model.title
    }
  }

  var keyURL: URL? {
    let address: String
    switch self {
    case .recognition(.qwenBeijing): address = "https://help.aliyun.com/zh/model-studio/get-api-key"
    case .recognition(.qwenSingapore): address = "https://modelstudio.console.alibabacloud.com/ap-southeast-1/settings/api-key"
    case .recognition(.elevenlabs): address = "https://elevenlabs.io/app/developers/api-keys"
    case .recognition(.soniox): address = "https://console.soniox.com"
    case .recognition: return nil
    case .model(.sonnet): address = "https://platform.claude.com/keys/api-keys"
    case .model(.glm): address = "https://bigmodel.cn/usercenter/proj-mgmt/apikeys"
    case .model(.gemini): address = "https://aistudio.google.com/apikey"
    case .model(.terra): address = "https://platform.openai.com/api-keys"
    }
    return URL(string: address)
  }
}

private struct VoiceConnectionSettings: View {
  let service: VoiceCaptureService
  @State private var editing: VoiceSetupTarget?
  @State private var key = ""
  @State private var qwenRegion: ASRProviderID = .qwenBeijing
  @State private var savedModels: Set<E3CorrectionModel> = []
  @State private var routerSaved = false
  @State private var routerKey = ""
  @State private var plan = VoiceCaptureService.RecordingPlan()
  @State private var configuredRecognizers: Set<VoiceCaptureService.RecordingPlan.Recognizer> = []
  @State private var planStatus: String?

  private struct CorrectionChoice: Hashable {
    let model: E3CorrectionModel
    let viaOpenRouter: Bool
  }

  private var correctionChoice: Binding<CorrectionChoice> {
    Binding(get: { CorrectionChoice(model: plan.correction, viaOpenRouter: plan.correctionViaOpenRouter) },
      set: { plan.correction = $0.model; plan.correctionViaOpenRouter = $0.viaOpenRouter })
  }
  @State private var routerStatus: String?
  @State private var status: String?
  @State private var error: String?
  @State private var test: Task<Void, Never>?

  private let credentialColumns = [
    GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      planSettings.padding(16).settingsCard()
      VStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 4) {
          cardTitle(L10n.text("voice.plan.keys"))
          Text(L10n.text("voice.plan.keys_help")).foregroundStyle(.secondary)
        }
        Text(L10n.text("voice.plan.direct_keys")).fontWeight(.semibold)
        Text(L10n.text("voice.direct.transcribe")).foregroundStyle(.secondary)
        LazyVGrid(columns: credentialColumns, alignment: .leading, spacing: 8) {
          ForEach(VoiceRecognitionPair.priority) { provider in
            choice(.recognition(provider.isQwen ? qwenRegion : provider))
          }
        }
        if case .recognition = editing, let editing { editor(editing) }
        Divider()
        Text(L10n.text("voice.direct.review")).foregroundStyle(.secondary)
        LazyVGrid(columns: credentialColumns, alignment: .leading, spacing: 8) {
          ForEach(E3CorrectionModel.allCases) { item in choice(.model(item)) }
        }
        if case .model = editing, let editing { editor(editing) }
        Divider()
        openRouterSettings
      }
      .padding(16).settingsCard()
    }
    .font(.system(size: 13))
    .controlSize(.regular)
    .onAppear {
      plan = service.recordingPlan
      reload()
    }
    .onDisappear { test?.cancel() }
  }

  private var planSettings: some View {
    VStack(alignment: .leading, spacing: 10) {
      cardTitle(L10n.text("voice.plan.title"))
      Picker(L10n.text("voice.plan.title"), selection: $plan.full) {
        Text(L10n.text("voice.plan.basic")).tag(false)
        Text(L10n.text("voice.plan.full")).tag(true)
      }
      .labelsHidden()
      .pickerStyle(.segmented)
      Text(L10n.text(plan.full ? "voice.plan.full_help" : "voice.plan.basic_help"))
        .foregroundStyle(.secondary)
      Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
        recognizerChoice("voice.plan.primary", selection: $plan.primary,
          recommended: plan.full && plan.secondary.family == .qwenBeijing ? .elevenlabs : .qwenBeijing)
        if plan.full {
          recognizerChoice("voice.plan.secondary", selection: $plan.secondary,
            recommended: plan.primary.family == .elevenlabs ? .qwenBeijing : .elevenlabs)
          if !plan.distinctRecognizers {
            warningRow("voice.plan.distinct")
          }
          GridRow {
            Text(L10n.text("voice.direct.review"))
            planMenu("voice.direct.review", value: correctionName(correctionChoice.wrappedValue)) {
              ForEach(E3CorrectionModel.allCases) { model in
                correctionOption(CorrectionChoice(model: model, viaOpenRouter: false))
              }
              Divider()
              ForEach(E3CorrectionModel.allCases) { model in
                correctionOption(CorrectionChoice(model: model, viaOpenRouter: true))
              }
            }
          }
          if !(plan.correctionViaOpenRouter ? routerSaved : savedModels.contains(plan.correction)) {
            missingKeyRow(.model(plan.correction), viaOpenRouter: plan.correctionViaOpenRouter)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      HStack {
        if let planStatus {
          Text(L10n.text(planStatus == "voice.plan.saved" && planHasMissingKey
            ? "voice.plan.saved_missing_key" : planStatus))
            .foregroundStyle(.secondary)
        }
        Spacer()
        Button(L10n.text("voice.key_save_short")) {
          do {
            try service.saveRecordingPlan(plan)
            planStatus = "voice.plan.saved"
          } catch {
            planStatus = "voice.settings_failed"
          }
        }
        .disabled(plan.full && !plan.distinctRecognizers)
      }
    }
    .onChange(of: plan) { _, _ in planStatus = nil }
  }

  private var planHasMissingKey: Bool {
    !configuredRecognizers.contains(plan.primary) || (plan.full
      && (!configuredRecognizers.contains(plan.secondary)
        || !(plan.correctionViaOpenRouter ? routerSaved : savedModels.contains(plan.correction))))
  }

  @ViewBuilder
  private func recognizerChoice(_ title: String,
    selection: Binding<VoiceCaptureService.RecordingPlan.Recognizer>,
    recommended: VoiceCaptureService.RecordingPlan.Recognizer
  ) -> some View {
    GridRow {
      Text(L10n.text(title))
      planMenu(title, value: recognizerName(selection.wrappedValue)) {
        ForEach(VoiceCaptureService.RecordingPlan.Recognizer.allCases) { item in
          Button {
            selection.wrappedValue = item
          } label: {
            planOption(recognizerName(item), selected: item == selection.wrappedValue,
              recommended: item == recommended, configured: configuredRecognizers.contains(item))
          }
        }
      }
    }
    if !configuredRecognizers.contains(selection.wrappedValue) {
      let choice = selection.wrappedValue
      missingKeyRow(.recognition(choice.provider), viaOpenRouter: choice.viaOpenRouter)
    }
  }

  private func planMenu<Content: View>(_ title: String, value: String,
    @ViewBuilder content: () -> Content
  ) -> some View {
    Menu(content: content) {
      HStack(spacing: 8) {
        Text(value).lineLimit(1)
        Spacer(minLength: 0)
        Image(systemName: "chevron.up.chevron.down")
          .font(.system(size: 10, weight: .semibold))
      }
      .padding(.horizontal, 9)
      .frame(width: 280, height: 26)
      .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .accessibilityLabel(L10n.text(title))
    .accessibilityValue(value)
  }

  private func correctionName(_ choice: CorrectionChoice) -> String {
    let connection = choice.viaOpenRouter ? "OpenRouter" : L10n.text("voice.provider.direct")
    return choice.model.title + " · " + connection
  }

  private func correctionOption(_ choice: CorrectionChoice) -> some View {
    Button {
      correctionChoice.wrappedValue = choice
    } label: {
      planOption(correctionName(choice), selected: correctionChoice.wrappedValue == choice,
        recommended: choice.model == .sonnet,
        configured: choice.viaOpenRouter ? routerSaved : savedModels.contains(choice.model))
    }
  }

  @ViewBuilder
  private func planOption(_ name: String, selected: Bool, recommended: Bool, configured: Bool) -> some View {
    let recommendation = recommended ? " · " + L10n.text("voice.direct.recommended") : ""
    let missingKey = configured ? "" : " · " + L10n.text("voice.plan.key_required")
    let title = name + recommendation + missingKey
    if selected {
      Label(title, systemImage: "checkmark")
    } else {
      Text(title)
    }
  }

  private func warningRow(_ key: String) -> some View {
    GridRow {
      Color.clear.frame(width: 0, height: 0)
      planWarning(L10n.text(key)).frame(width: 280, alignment: .leading)
    }
  }

  private let openRouterKeyURL = URL(string: "https://openrouter.ai/settings/keys")!

  private func missingKeyRow(_ target: VoiceSetupTarget, viaOpenRouter: Bool) -> some View {
    let issuer = viaOpenRouter ? "OpenRouter" : target.keyIssuer
    let url = viaOpenRouter ? openRouterKeyURL : target.keyURL
    return GridRow {
      Color.clear.frame(width: 0, height: 0)
      VStack(alignment: .leading, spacing: 3) {
        planWarning(L10n.format("voice.plan.missing_key", issuer))
        if let url {
          Link(L10n.format("voice.direct.get_key", issuer), destination: url)
        }
      }
      .frame(width: 280, alignment: .leading)
    }
  }

  private func recognizerName(_ item: VoiceCaptureService.RecordingPlan.Recognizer) -> String {
    switch item {
    case .qwenBeijing: L10n.text("voice.qwen.beijing_key")
    case .qwenSingapore: L10n.text("voice.setup.qwen_region")
    case .elevenlabs: "ElevenLabs · " + L10n.text("voice.provider.direct")
    case .soniox: "Soniox"
    case .routerScribe: "ElevenLabs Scribe v2 · OpenRouter"
    }
  }

  private func planWarning(_ message: String) -> some View {
    Label(message, systemImage: "exclamationmark.triangle")
      .font(.system(size: 12))
      .foregroundStyle(.secondary)
      .symbolRenderingMode(.multicolor)
      .gridCellUnsizedAxes(.horizontal)
  }

  private var openRouterSettings: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(L10n.text("voice.router.key_heading")).fontWeight(.semibold)
        Spacer()
        Link(L10n.text("voice.router.get_key"),
          destination: openRouterKeyURL)
      }
      Text(L10n.text("voice.router.shared_key"))
        .foregroundStyle(.secondary)
      HStack {
        SecureField(L10n.format(routerSaved ? "voice.setup.replace_key" : "voice.setup.key", "OpenRouter"),
          text: $routerKey)
          .textFieldStyle(.roundedBorder)
          .accessibilityIdentifier("settings.openRouterKey")
        Button(L10n.text("voice.router.test")) {
          runTest(for: nil) { try await service.testOpenRouterKey() }
        }
        .disabled(!routerSaved)
        Button(L10n.text("voice.key_save_short"), action: saveOpenRouter)
          .disabled(routerKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      if let routerStatus { Text(L10n.text(routerStatus)).foregroundStyle(.secondary) }
    }
    .disabled(test != nil)
  }

  private func cardTitle(_ title: String) -> some View {
    Text(title).font(.system(size: 14, weight: .semibold))
  }

  private func saveOpenRouter() {
    guard !routerKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    do {
      try service.saveE3Key(routerKey, for: .openrouter)
      routerKey = ""
      reload()
      routerStatus = "voice.credential_configured"
    } catch {
      routerStatus = "voice.settings_failed"
    }
  }

  private func isSaved(_ target: VoiceSetupTarget) -> Bool {
    switch target {
    case .recognition(let provider): service.directRecognitionConfigured(provider)
    case .model(let item): savedModels.contains(item)
    }
  }

  private func choice(_ target: VoiceSetupTarget) -> some View {
    let expanded: Bool
    if case .recognition(let item) = target, item.isQwen,
      case .recognition(let edited) = editing, edited.isQwen {
      expanded = true
    } else {
      expanded = editing == target
    }
    return Button {
      edit(expanded ? nil : target)
    } label: {
      HStack(spacing: 5) {
        Text(target.name).lineLimit(1)
        if target == .model(.sonnet) {
          Text(L10n.text("voice.direct.recommended")).foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        if isSaved(target) {
          Image(systemName: "checkmark.circle")
            .accessibilityLabel(L10n.text("voice.credential_configured"))
        }
      }
      .padding(.horizontal, 9).frame(minHeight: 34)
      .background(Color.primary.opacity(expanded ? 0.1 : 0.035), in: RoundedRectangle(cornerRadius: 7))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(test != nil)
  }

  private func editor(_ target: VoiceSetupTarget) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 8) {
        if let name = target.modelName {
          Text(L10n.format("voice.provider.model_detail", name))
            .foregroundStyle(.secondary)
        }
        Spacer()
        if case .recognition(let region) = target, region.isQwen {
          Picker(L10n.text("voice.qwen.region"), selection: Binding(
            get: { region }, set: { edit(.recognition($0)) }
          )) {
            Text(L10n.text("voice.qwen.beijing")).tag(ASRProviderID.qwenBeijing)
            Text(L10n.text("voice.qwen.singapore")).tag(ASRProviderID.qwenSingapore)
          }
          .labelsHidden()
          .controlSize(.small)
          .fixedSize()
        }
      }
      .frame(minHeight: 26)
      HStack {
        SecureField(L10n.format(isSaved(target) ? "voice.setup.replace_key" : "voice.setup.key",
          target.keyIssuer), text: $key)
          .textFieldStyle(.roundedBorder)
          .accessibilityIdentifier("settings.voiceKeyInput")
          .onSubmit { save(target) }
        Button(L10n.text("voice.router.test")) {
          runTest(for: target) {
            switch target {
            case .recognition(let provider):
              try await service.testRecognition(provider, viaOpenRouter: false)
            case .model(let item):
              try await service.testCorrection(item, viaOpenRouter: false)
            }
          }
        }
        .disabled(!isSaved(target))
        Button(L10n.text("voice.key_save_short")) { save(target) }
          .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        if isSaved(target) {
          Button { remove(target) } label: { Image(systemName: "minus.circle") }
            .buttonStyle(.borderless)
            .accessibilityLabel(L10n.text("voice.remove_key")).help(L10n.text("voice.remove_key"))
        }
      }
      keyLink(target)
      if let error { Text(error).foregroundStyle(.red) }
      if let status { Text(L10n.text(status)).foregroundStyle(.secondary) }
    }
    .disabled(test != nil)
  }

  private func keyLink(_ target: VoiceSetupTarget) -> some View {
    Group {
      if let url = target.keyURL {
        Link(L10n.format("voice.direct.get_key", target.keyIssuer), destination: url)
      }
    }
  }

  private func edit(_ target: VoiceSetupTarget?) {
    editing = target
    key = ""
    error = nil
    status = nil
  }

  private func save(_ target: VoiceSetupTarget) {
    guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    do {
      switch target {
      case .recognition(let provider): try service.saveRecognitionKey(key, for: provider)
      case .model(let choice): try service.saveE3Key(key, for: choice.credential)
      }
      reload()
      edit(target)
    } catch {
      self.error = L10n.text("voice.settings_failed")
    }
  }

  private func remove(_ target: VoiceSetupTarget) {
    do {
      switch target {
      case .recognition(let provider): try service.saveRecognitionKey("", for: provider)
      case .model(let choice): try service.saveE3Key("", for: choice.credential)
      }
      reload()
      edit(target)
    } catch {
      self.error = L10n.text("voice.settings_failed")
    }
  }

  private func reload() {
    routerSaved = service.e3KeyConfigured(.openrouter)
    configuredRecognizers = Set(VoiceCaptureService.RecordingPlan.Recognizer.allCases.filter { service.recognizerConfigured($0) })
    qwenRegion = service.qwenRegion
    savedModels = Set(E3CorrectionModel.allCases.filter { service.e3KeyConfigured($0.credential) })
  }

  private func runTest(for target: VoiceSetupTarget?, action: @escaping @MainActor () async throws -> Void) {
    if target == nil { routerStatus = "voice.connection_testing" }
    else { status = "voice.connection_testing"; error = nil }
    test = Task { @MainActor in
      defer { test = nil }
      let result: String
      do {
        try await action()
        result = "voice.connection_passed"
      } catch {
        guard !Task.isCancelled else { return }
        if target != nil {
          status = nil
          self.error = VoiceCaptureService.verificationFailureMessage(error)
          return
        }
        result = "voice.connection_test_failed"
      }
      guard !Task.isCancelled else { return }
      if target == nil { routerStatus = result } else { status = result }
    }
  }
}

private struct WordSettingsView: View {
  let service: VoiceCaptureService
  @State private var vocabulary = VoiceVocabulary()
  @State private var replacements: [VoiceTextReplacement] = []
  @State private var term = ""
  @State private var heard = ""
  @State private var preferred = ""
  @State private var error: String?
  @FocusState private var focus: Field?

  private enum Field: Hashable { case term, heard }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      dictionary.padding(16).settingsCard()
      replacementRules.padding(16).settingsCard()
      if let error { Text(error).font(.caption).foregroundStyle(.red) }
    }
    .font(.system(size: 14))
    .controlSize(.regular)
    .frame(maxWidth: .infinity, alignment: .leading)
    .onAppear(perform: reload)
  }

  private var dictionary: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(L10n.text("voice.dictionary"))
        .font(.system(size: 15, weight: .semibold))
        .accessibilityAddTraits(.isHeader)
      Toggle(L10n.text("voice.use_dictionary"), isOn: Binding(
        get: { vocabulary.enabled },
        set: { enabled in update { try service.setVocabularyEnabled(enabled) } }
      ))
      Text(L10n.text("voice.dictionary_help"))
        .font(.system(size: 13))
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

      entries(count: vocabulary.words.count, emptyMessage: "voice.no_terms") {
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
      Text(L10n.text("voice.replacement_rules"))
        .font(.system(size: 15, weight: .semibold))
        .accessibilityAddTraits(.isHeader)
      Text(L10n.text("voice.replacement_help"))
        .font(.system(size: 13))
        .foregroundStyle(.secondary)
      HStack(alignment: .bottom, spacing: 8) {
        VStack(alignment: .leading, spacing: 4) {
          Text(L10n.text("voice.rule_heard")).font(.system(size: 13))
          TextField(L10n.text("voice.rule_heard"), text: $heard, prompt: Text("patch pilot"))
            .focused($focus, equals: .heard)
        }
        VStack(alignment: .leading, spacing: 4) {
          Text(L10n.text("voice.rule_preferred")).font(.system(size: 13))
          TextField(L10n.text("voice.rule_preferred"), text: $preferred, prompt: Text("PatchPilot"))
            .onSubmit(addRule)
        }
        Button(L10n.text("voice.add_item"), action: addRule)
          .disabled(heard.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || preferred.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      .textFieldStyle(.roundedBorder)

      entries(count: replacements.count, emptyMessage: "voice.no_replacements") {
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

  private func entries<Content: View>(count: Int, emptyMessage: String,
    @ViewBuilder content: () -> Content
  ) -> some View {
    Group {
      if count == 0 {
        Text(L10n.text(emptyMessage))
          .font(.system(size: 13))
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 6)
      } else if count <= 3 {
        VStack(spacing: 4, content: content).padding(4)
      } else {
        ScrollView {
          LazyVStack(spacing: 4, content: content).padding(4)
        }
        .frame(height: 100)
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
    private var hidingTitle = false

    private func hideTitleImmediately() {
      guard let window, !hidingTitle, window.titleVisibility != .hidden else { return }
      hidingTitle = true
      window.titleVisibility = .hidden
      hidingTitle = false
    }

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
        window.observe(\.titleVisibility, options: [.new]) { [weak self] _, _ in
          self?.hideTitleImmediately()
        },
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
      hideTitleImmediately()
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
