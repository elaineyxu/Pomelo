import SwiftUI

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
  private enum Page: String, CaseIterable {
    case general, destinations, voice
    var title: String { L10n.text(self == .voice ? "settings.words" : "settings." + rawValue) }
    var symbol: String {
      switch self {
      case .general: "slider.horizontal.3"
      case .destinations: "paperplane"
      case .voice: "character.book.closed"
      }
    }
  }
  @ObservedObject var coordinator: CaptureCoordinator
  @State private var page: Page = .general
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        PomeloBrandLogo(width: 136).padding(.bottom, 18)
        ForEach(Page.allCases, id: \.self) { item in
          Button { page = item } label: {
            HStack(spacing: 10) {
              Image(systemName: item.symbol).frame(width: 22).accessibilityHidden(true)
              Text(item.title).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 15, weight: page == item ? .medium : .regular))
            .padding(.horizontal, 10).padding(.vertical, 10)
            .contentShape(Rectangle())
            .background(page == item ? Color.primary.opacity(0.08) : .clear,
              in: RoundedRectangle(cornerRadius: 8))
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier("settings." + item.rawValue)
        }
        Spacer()
      }
      .padding(14).frame(width: 230)
      .padding(8)
      .background(Color(nsColor: .textBackgroundColor))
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
            }.padding(18)
          case .destinations:
            DestinationSettingsPane(coordinator: coordinator)
              .padding(16).settingsCard().padding(18)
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
    .background(Color(nsColor: .windowBackgroundColor))
    .ignoresSafeArea(.container, edges: .top)
    .background(SettingsWindowChrome())
    .toolbarBackground(.hidden, for: .windowToolbar)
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

private struct DestinationSettingsPane: View {
  @ObservedObject var coordinator: CaptureCoordinator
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
      if let error = coordinator.saveError { Text(error).font(.caption).foregroundStyle(.red) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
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
    .frame(maxWidth: .infinity, alignment: .leading)
    .onAppear(perform: reload)
  }

  private var dictionary: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(L10n.text("voice.dictionary"))
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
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
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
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
          .font(.callout)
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
      window.isMovableByWindowBackground = true
    }

    deinit { NotificationCenter.default.removeObserver(self) }
  }
}
