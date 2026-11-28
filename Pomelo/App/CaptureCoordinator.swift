import AppKit
import Combine

@MainActor
final class CaptureCoordinator: ObservableObject {
  let editor = CaptureEditorController()
  let draftStore: CaptureDraftStore
  let preferences: ShortcutPreferencesStore
  let shortcutService: any CaptureShortcutService
  let delivery: (any CaptureDeliveryAdapter)?
  let notesDelivery: AppleNotesDelivery?
  let todoistDelivery: TodoistDelivery?
  private let destinationSettingsURL: URL
  private let archiveStore: CaptureArchiveStore
  @Published private(set) var defaultDestination: CaptureDestination = .obsidian
  @Published private(set) var destinationSuggestion: CaptureDestinationSuggestion? {
    didSet {
      if oldValue != destinationSuggestion, usesWindows && isVisible {
        panelController.scheduleDestinationSuggestions()
      }
    }
  }
  @Published private(set) var suggestedDestinationIndex: Int?
  private var dismissedDestinationSuggestionStart: Int?

  private func updateDestinationSuggestion() {
    guard notesDelivery != nil || todoistDelivery != nil,
      isVisible, phase == .editing, !editor.textView.hasMarkedText()
    else {
      destinationSuggestion = nil
      return
    }
    let suggestion = destinationSuggestionAtCaret()
    if let dismissedDestinationSuggestionStart, suggestion?.range.location == dismissedDestinationSuggestionStart { return }
    dismissedDestinationSuggestionStart = nil
    guard suggestion != destinationSuggestion else { return }
    suggestedDestinationIndex = nil
    destinationSuggestion = suggestion
  }

  private func destinationSuggestionAtCaret() -> CaptureDestinationSuggestion? {
    let textView = editor.textView
    guard let suggestion = CaptureDestinationSuggestion.atCaret(
      in: textView.string, selection: textView.selectedRange()),
      editor.destinationRange(at: suggestion.range.location) == nil else { return nil }
    return suggestion
  }

  func chooseSuggestedDestination(_ destination: CaptureDestination) {
    guard let suggestion = destinationSuggestion, suggestion.options.contains(destination),
      !editor.textView.hasMarkedText(), destinationSuggestionAtCaret() == suggestion
    else { return }
    destinationSuggestion = nil
    suggestedDestinationIndex = nil
    editor.activateDestination(destination, replacing: suggestion.range)
    editor.textView.window?.makeFirstResponder(editor.textView)
  }

  private func handleDestinationCommand(_ command: Selector) -> Bool {
    guard let suggestion = destinationSuggestion else { return false }
    switch command {
    case #selector(NSResponder.insertNewline(_:)):
      guard let index = suggestedDestinationIndex else { return false }
      chooseSuggestedDestination(suggestion.options[index])
    case #selector(NSResponder.moveUp(_:)):
      suggestedDestinationIndex = ((suggestedDestinationIndex ?? 0) + suggestion.options.count - 1) % suggestion.options.count
    case #selector(NSResponder.moveDown(_:)):
      suggestedDestinationIndex = ((suggestedDestinationIndex ?? -1) + 1) % suggestion.options.count
    case #selector(NSResponder.cancelOperation(_:)):
      dismissedDestinationSuggestionStart = suggestion.range.location
      destinationSuggestion = nil
      suggestedDestinationIndex = nil
    default: return false
    }
    return true
  }

  @Published private(set) var notesFolder: AppleNotesFolder?
  @Published private(set) var todoistDefaults = TodoistDefaults()
  private struct DestinationSettings: Codable {
    let destination: CaptureDestination
    let notesFolder: AppleNotesFolder?
    var todoist: TodoistDefaults?
  }

  func configureDestination(_ destination: CaptureDestination, folder: AppleNotesFolder?) throws {
    try CaptureAtomicFile.write(DestinationSettings(destination: destination, notesFolder: folder, todoist: todoistDefaults),
      to: destinationSettingsURL)
    defaultDestination = destination
    notesFolder = folder
    notesDelivery?.folder = folder
  }

  func configureTodoist(_ defaults: TodoistDefaults) throws {
    try CaptureAtomicFile.write(DestinationSettings(destination: defaultDestination, notesFolder: notesFolder,
      todoist: defaults), to: destinationSettingsURL)
    todoistDefaults = defaults
  }

  let recording: (any CaptureRecordingAdapter)?
  let usesWindows: Bool
  @Published private(set) var isLoaded = false
  @Published private(set) var isVisible = false
  @Published private(set) var revision: UInt64 = 0
  @Published private(set) var persistedRevision: UInt64 = 0
  @Published private(set) var phase: CaptureInputPhase = .editing {
    didSet { if phase != .editing { updateDestinationSuggestion() } }
  }
  @Published private(set) var shortcut: CaptureShortcut?
  @Published private(set) var shortcutStatus = L10n.text("shortcut.loading")
  @Published private(set) var isRecordingShortcut = false
  private(set) var shortcutRecordingID = UUID()
  @Published private(set) var isSavingShortcut = false
  @Published private(set) var isStarting = true
  @Published private(set) var destinationPath: String?
  @Published private(set) var failedDestination: CaptureDestination?
  @Published private(set) var sendFailed = false
  var showsSendFailureActions: Bool { sendFailed && saveError == nil && !cleanupPending }
  @Published private(set) var saveError: String?
  @Published private(set) var archiveEntries: [CaptureArchiveEntry] = []
  @Published private(set) var archiveLoading = false
  @Published private(set) var archivePageBoundary: UUID?
  private var archiveCursor: CaptureArchiveStore.Cursor?
  private var archiveOpened = false
  private var archiveCheckpoint: Task<Void, Never>?
  @Published private(set) var archiveError: String?
  @Published private(set) var archiveSendingID: UUID?
  @Published private(set) var cleanupPending = false
  private enum FeedbackSource { case other, saveError, cleanup }
  private var feedbackSource = FeedbackSource.other
  @Published var feedback: String? {
    didSet {
      feedbackSource = .other
      if usesWindows && isVisible {
        panelController.scheduleResize()
        panelController.announceFeedback(feedback)
      }
    }
  }
  @Published private(set) var voicePreview = "" {
    didSet {
      if oldValue.isEmpty != voicePreview.isEmpty {
        editor.setVoicePreviewVisible(!voicePreview.isEmpty)
        if usesWindows && isVisible { panelController.scheduleResize() }
      }
    }
  }
  @Published private(set) var microphoneIsCapturing = false
  @Published var panelSize = CGSize(width: 400, height: 56)
  @Published private(set) var measuredHeight: CGFloat = 20
  private(set) var draftID = UUID()
  private var generationID = UUID()
  private var wasEmpty = true
  private var started = false
  private var loadAttempted = false
  private var loading = false
  private var pendingShow = false
  private var machine = ShortcutGestureMachine()
  private var gestureTimer: Timer?
  private var timerGeneration: UInt64 = 0
  private var saveQueue: [CaptureSnapshot] = []
  private var saveTask: Task<Void, Never>?
  private var hideTask: Task<Void, Never>?
  private var oldShortcut: CaptureShortcut?
  private var activeSend: CaptureSendRequest?
  private var successFeedbackPendingClear = false
  private var pendingFinal: CaptureRecordingEvent?
  lazy var panelController = CapturePanelController(editor: editor)

  var document: CaptureDocument { editor.document }
  var canCopyDraft: Bool { !document.text.isEmpty }
  var isRecording: Bool { if case .recording = phase { true } else { false } }
  var isTranscribing: Bool { if case .transcribing = phase { true } else { false } }
  var activeRecordingID: UUID? {
    switch phase {
    case .recording(let id), .transcribing(let id): id
    default: nil
    }
  }
  var canSend: Bool {
    isLoaded && phase == .editing && archiveSendingID == nil && document.hasSendableContent && delivery != nil
  }

  init(
    root: URL, shortcutService: any CaptureShortcutService,
    delivery: (any CaptureDeliveryAdapter)? = nil,
    notesDelivery: AppleNotesDelivery? = nil, todoistDelivery: TodoistDelivery? = nil,
    recording: (any CaptureRecordingAdapter)? = nil, usesWindows: Bool = true,
    preferences: ShortcutPreferencesStore? = nil, draftStore: CaptureDraftStore? = nil
  ) {
    if PomeloRuntime.isTesting {
      let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path + "/"
      precondition(
        root.resolvingSymlinksInPath().path.hasPrefix(temporary),
        "Test composition requires a temporary data root")
      precondition(
        !(shortcutService is GlobalShortcutService), "Tests must inject a shortcut service")
    }
    self.shortcutService = shortcutService
    self.delivery = delivery
    self.notesDelivery = notesDelivery
    self.todoistDelivery = todoistDelivery
    let settingsURL = root.appendingPathComponent("destinations.json")
    self.destinationSettingsURL = settingsURL
    self.archiveStore = CaptureArchiveStore(root: root)
    if notesDelivery != nil, let data = try? Data(contentsOf: settingsURL),
      let settings = try? JSONDecoder().decode(DestinationSettings.self, from: data)
    {
      defaultDestination = settings.destination
      todoistDefaults = settings.todoist ?? TodoistDefaults()
      notesFolder = settings.notesFolder
      notesDelivery?.folder = settings.notesFolder
    }
    self.destinationPath = (delivery as? ObsidianDeliveryAdapter)?.destination?.path
    self.recording = recording
    self.usesWindows = usesWindows
    self.preferences = preferences ?? ShortcutPreferencesStore(root: root)
    self.draftStore = draftStore ?? CaptureDraftStore(root: root)
    editor.textView.isEditable = false
    if let voice = recording as? VoiceCaptureService {
      editor.textView.onAddDictionaryTerm = { [weak self, weak voice] term in
        guard let self, let voice else { return }
        do {
          try voice.addVocabularyTerm(term)
          if self.feedback == nil { self.feedback = L10n.text("voice.words_saved") }
        } catch {
          if self.feedback == nil { self.feedback = L10n.text("voice.settings_failed") }
        }
      }
    }
    editor.onChange = { [weak self] _ in self?.didEdit() }
    editor.onSubmit = { [weak self] in self?.submit() }
    editor.onDestinationCommand = { [weak self] in self?.handleDestinationCommand($0) ?? false }
    editor.onDestinationConverted = { [weak self] range in
      guard let self else { return }
      self.dismissedDestinationSuggestionStart = range.location
      self.destinationSuggestion = nil
      self.suggestedDestinationIndex = nil
    }
    editor.onFeedback = { [weak self] in self?.feedback = $0 }
    editor.onMeasure = { [weak self] height in
      guard let self, abs(self.measuredHeight - height) > 0.5 else { return }
      self.measuredHeight = height
      if self.usesWindows && self.isVisible { self.panelController.scheduleResize() }
    }
    editor.onSelection = { [weak self] in
      guard let self else { return }
      self.updateDestinationSuggestion()
      if self.usesWindows && self.isVisible {
        self.panelController.formatting.schedule()
        if self.destinationSuggestion != nil { self.panelController.scheduleDestinationSuggestions() }
      }
    }
    editor.onMoveFocus = { [weak self] in
      guard let self, self.usesWindows else { return }
      if self.editor.textView.selectedRange().length > 0 {
        self.panelController.formatting.focus()
      } else {
        self.editor.textView.window?.selectNextKeyView(nil)
      }
    }
    shortcutService.onKey = { [weak self] down, time in self?.handleKey(down: down, at: time) }
    shortcutService.onReset = { [weak self] in self?.resetGesture() }
    recording?.onEvent = { [weak self] in self?.handleRecordingEvent($0) }
  }

  func start() async {
    guard !started else { return }
    started = true
    defer { isStarting = false }
    await loadDraft()
    await loadArchive()
    do {
      let saved = try await preferences.load()
      let desired = saved ?? .default
      shortcut = desired
      try shortcutService.register(desired)
      if saved == nil { try await preferences.save(desired) }
      shortcutStatus = L10n.format("shortcut.enabled", GlobalShortcutService.label(desired))
    } catch { shortcutStatus = error.localizedDescription }
  }

  private func loadDraft() async {
    guard !loading else { return }
    loading = true
    defer { loading = false }
    do {
      let loaded = try await draftStore.load()
      cleanupPending = loaded.cleanupPending
      let snapshot = loaded.snapshot
      draftID = snapshot.draftID
      generationID = snapshot.generationID
      revision = snapshot.revision
      persistedRevision = snapshot.revision
      editor.replaceDocument(snapshot.document, resetHistory: true, placeCaretAtEnd: true)
      wasEmpty = document.isEmpty
      isLoaded = true
      editor.textView.isEditable = true
      saveError = nil
      if loaded.recovered {
        feedback = L10n.text("draft.recovered")
        didEdit()  // Commit recovered content above the stored high-water revision.
      } else {
        feedback = loaded.cleanupPending ? L10n.text("draft.cleanup_pending") : nil
        if loaded.cleanupPending { feedbackSource = .cleanup }
      }
      await recordCurrentCapture()?.value
    } catch {
      saveError = error.localizedDescription
      feedback = error.localizedDescription
      feedbackSource = .saveError
    }
    loadAttempted = true
    if pendingShow {
      pendingShow = false
      show()
    }
  }

  func show() {
    hideTask?.cancel()
    hideTask = nil
    guard loadAttempted else {
      pendingShow = true
      return
    }
    if successFeedbackPendingClear {
      successFeedbackPendingClear = false
      feedback = nil
    }
    isVisible = true
    if usesWindows { panelController.show(self) }
  }
  func toggle() {
    if hideTask != nil { show() } else if isVisible { close() } else { show() }
  }
  func close() {
    if case .sending = phase { return }
    cancelRecording()
    destinationSuggestion = nil
    dismissedDestinationSuggestionStart = nil
    hideTask?.cancel()
    hideTask = Task { [weak self] in
      guard let self else { return }
      let saved = await self.flush()
      guard !Task.isCancelled else { return }
      self.hideTask = nil
      guard saved else { return }
      if self.usesWindows { self.panelController.hide() }
      self.isVisible = false
    }
  }
  func screenUnavailable() { isVisible = false }

  func setDocument(_ value: CaptureDocument, resetHistory: Bool = false) {
    guard isLoaded, value != document else { return }
    editor.replaceDocument(value, resetHistory: resetHistory)
    didEdit()
  }
  private func didEdit() {
    guard isLoaded else { return }
    successFeedbackPendingClear = false
    if document.isEmpty && !wasEmpty { generationID = UUID() }
    wasEmpty = document.isEmpty
    revision += 1
    if saveError == nil && activeRecordingID == nil { feedback = nil }
    saveQueue.append(
      CaptureSnapshot(
        generationID: generationID, draftID: draftID, revision: revision, document: document))
    drainSaves()
    if let final = pendingFinal, !editor.textView.hasMarkedText() {
      pendingFinal = nil
      handleRecordingEvent(final)
    }
  }
  private func drainSaves() {
    guard saveTask == nil, !saveQueue.isEmpty else { return }
    saveTask = Task { [weak self] in
      guard let self else { return }
      while let snapshot = self.saveQueue.first {
        do {
          let receipt = try await self.draftStore.save(snapshot)
          self.persistedRevision = max(self.persistedRevision, receipt.revision)
          self.saveQueue.removeFirst()
          self.saveError = nil
          self.cleanupPending = receipt.cleanupPending
          if self.feedbackSource == .saveError || self.feedbackSource == .cleanup {
            self.feedback = nil
          }
          if receipt.cleanupPending {
            self.feedback = L10n.text("draft.cleanup_pending")
            self.feedbackSource = .cleanup
          }
        } catch {
          self.saveError = L10n.format("draft.save_failed", error.localizedDescription)
          self.feedback = self.saveError
          self.feedbackSource = .saveError
          break  // Keep the failed barrier and following edits in order for retry.
        }
      }
      self.saveTask = nil
    }
  }
  func flush(saveArchive: Bool = true) async -> Bool {
    guard isLoaded else { return true }  // Unknown disk data is preserved; no new edits are permitted.
    drainSaves()
    await saveTask?.value
    let saved = saveQueue.isEmpty && saveError == nil
    if saved && saveArchive { recordCurrentCapture() }
    await archiveCheckpoint?.value
    return saved
  }
  func retry() async {
    if !isLoaded {
      await loadDraft()
    } else if await flush(), cleanupPending {
      if await draftStore.retryCleanup() {
        cleanupPending = false
        if feedbackSource == .cleanup { feedback = nil }
      }
    }
  }
  func copyDraft() {
    guard canCopyDraft else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(MarkdownCodec.encode(document), forType: .string)
  }

  var canRestoreCapture: Bool {
    isLoaded && phase == .editing && document.isEmpty && !editor.textView.hasMarkedText()
  }

  var canSendFromArchive: Bool {
    archiveSendingID == nil && activeSend == nil && !availableArchiveDestinations.isEmpty
  }

  var availableArchiveDestinations: [CaptureDestination] {
    CaptureDestination.allCases.filter {
      switch $0 {
      case .obsidian: delivery != nil
      case .notes: notesDelivery != nil
      case .todoist: todoistDelivery != nil
      }
    }
  }

  func loadArchive() async {
    guard !archiveOpened || archiveError != nil else { return }
    await fetchArchivePage()
  }

  func loadOlderArchiveEntries() async {
    guard archiveCursor != nil else { return }
    await fetchArchivePage()
  }

  private func fetchArchivePage() async {
    guard !archiveLoading else { return }
    archiveLoading = true
    defer { archiveLoading = false }
    do {
      let page = try await archiveStore.page(after: archiveCursor)
      // A write may have returned while this page was loading. Keep the more recent result.
      let knownIDs = Set(archiveEntries.map(\.id))
      archiveEntries.append(contentsOf: page.entries.filter { !knownIDs.contains($0.id) })
      archiveEntries.sort(by: Self.archiveOrder)
      archiveCursor = page.next
      archivePageBoundary = page.next?.id
      archiveOpened = true
      archiveError = nil
    } catch { archiveError = L10n.text("archive.read_failed") }
  }

  private nonisolated static func archiveOrder(_ first: CaptureArchiveEntry, _ second: CaptureArchiveEntry) -> Bool {
    if first.date != second.date { return first.date > second.date }
    return first.id.uuidString > second.id.uuidString
  }

  private func presentArchiveEntry(_ entry: CaptureArchiveEntry) {
    if let index = archiveEntries.firstIndex(where: { $0.id == entry.id }) {
      archiveEntries[index] = entry
    } else {
      let position = archiveEntries.firstIndex { Self.archiveOrder(entry, $0) } ?? archiveEntries.endIndex
      archiveEntries.insert(entry, at: position)
    }
    archiveError = nil
  }

  @discardableResult
  private func recordCurrentCapture(status: CaptureArchiveEntry.Status = .draft) -> Task<Void, Never>? {
    guard isLoaded, phase == .editing, document.hasSendableContent else { return nil }
    let current = document
    let routed = try? CaptureDestinationRoute.resolve(current, default: defaultDestination)
    let hasExplicitDestination = current.blocks.contains { block in
      block.runs.contains { $0.destination != nil }
    }
    let generation = generationID
    let previous = archiveCheckpoint
    let task = Task { [weak self] in
      await previous?.value
      guard let self else { return }
      do {
        let entry = try await self.archiveStore.record(routed?.1 ?? current, generation: generation,
          destination: hasExplicitDestination ? routed?.0 : nil, status: status)
        self.presentArchiveEntry(entry)
      } catch { self.archiveError = L10n.text("archive.save_failed") }
    }
    archiveCheckpoint = task
    return task
  }

  func archiveEntry(id: UUID) async throws -> CaptureArchiveEntry? {
    try await archiveStore.entry(id: id)
  }

  func exportArchive(to url: URL, entryID: UUID? = nil) async throws {
    try await archiveStore.exportMarkdown(to: url, entryID: entryID)
  }

  private func recordDelivery(_ id: UUID, destination: CaptureDestination,
    status: CaptureArchiveEntry.Status
  ) async throws {
    do {
      presentArchiveEntry(try await archiveStore.recordDelivery(id, destination: destination, status: status))
    } catch {
      archiveError = L10n.text("archive.save_failed")
      throw error
    }
  }

  func restoreCapture(_ selected: CaptureArchiveEntry) async {
    guard canRestoreCapture else { return }
    guard let entry = try? await archiveStore.entry(id: selected.id), canRestoreCapture else { return }
    var restored = entry.document
    if let destination = entry.destination, notesDelivery != nil || todoistDelivery != nil {
      restored.blocks.insert(CaptureBlock(runs: [CaptureRun(text: destination.token, destination: destination)]), at: 0)
    }
    setDocument(restored, resetHistory: true)
    show()
    _ = await flush(saveArchive: false)
  }

  /// A manual archive send is isolated from the open editor and uses the chosen app's current settings.
  func resendCapture(_ selected: CaptureArchiveEntry, to destination: CaptureDestination) async throws {
    guard canSendFromArchive, let adapter = deliveryAdapter(for: destination) else {
      throw DestinationDeliveryError(L10n.text("archive.send_unavailable"))
    }
    archiveSendingID = selected.id
    defer { archiveSendingID = nil }
    await archiveCheckpoint?.value
    guard let entry = try await archiveStore.entry(id: selected.id) else {
      throw DestinationDeliveryError(L10n.text("archive.send_unavailable"))
    }
    let request = CaptureSendRequest(draftID: entry.id, sourceRevision: 0, markdown: entry.markdown,
      document: entry.document, todoistDefaults: destination == .todoist ? todoistDefaults : nil)
    try await recordDelivery(entry.id, destination: destination, status: .pending)
    do {
      try await adapter.send(request)
    } catch {
      try? await recordDelivery(entry.id, destination: destination, status: .failed)
      throw error
    }
    // A receipt failure may leave a pending entry. Preserve it for the user to verify.
    try? await recordDelivery(entry.id, destination: destination, status: .sent)
  }

  private func deliveryAdapter(for destination: CaptureDestination) -> (any CaptureDeliveryAdapter)? {
    switch destination {
    case .obsidian: return delivery
    case .notes:
      guard let notesDelivery else { return nil }
      let frozen = AppleNotesDelivery()
      frozen.folder = notesDelivery.folder
      return frozen
    case .todoist: return todoistDelivery
    }
  }

  @discardableResult
  func chooseObsidianDestination() -> String? {
    guard let adapter = delivery as? ObsidianDeliveryAdapter else { return nil }
    do {
      if try adapter.chooseDestination() {
        destinationPath = adapter.destination?.path
        sendFailed = false
        feedback = nil
      }
    } catch {
      feedback = error.localizedDescription
      return error.localizedDescription
    }
    return nil
  }

  func submit() {
    guard !editor.textView.hasMarkedText() else { return }
    if case .recording = phase {
      stopRecording()
      return
    }
    guard phase == .editing, archiveSendingID == nil else { return }
    guard isLoaded, document.hasSendableContent else { return }
    let destination: CaptureDestination
    let payload: CaptureDocument
    if notesDelivery != nil || todoistDelivery != nil {
      do {
        (destination, payload) = try CaptureDestinationRoute.resolve(document, default: defaultDestination)
      } catch {
        feedback = (error as? CaptureDestinationRouteError) == .conflictingDestinations
          ? "Choose one destination per capture." : "Enter some text before sending."
        return
      }
    } else {
      destination = .obsidian
      payload = document
    }
    guard let adapter = deliveryAdapter(for: destination) else {
      feedback = L10n.text("send.unavailable")
      return
    }
    let request = CaptureSendRequest(
      draftID: draftID, sourceRevision: revision, markdown: MarkdownCodec.encode(payload),
      document: notesDelivery == nil && todoistDelivery == nil ? nil : payload,
      todoistDefaults: destination == .todoist ? todoistDefaults : nil)
    let sendingGeneration = generationID
    destinationSuggestion = nil
    activeSend = request
    sendFailed = false
    phase = .sending(request.id)
    Task { [weak self] in
      guard let self else { return }
      guard await self.flush(saveArchive: false) else {
        self.activeSend = nil
        self.phase = .editing
        return
      }
      let archiveID: UUID
      do {
        let entry = try await self.archiveStore.record(payload, generation: sendingGeneration,
          destination: destination, status: .pending)
        self.presentArchiveEntry(entry)
        archiveID = entry.id
      } catch {
        self.activeSend = nil
        self.phase = .editing
        self.archiveError = L10n.text("archive.save_failed")
        self.feedback = self.archiveError
        return
      }
      do {
        try await adapter.send(request)
        guard self.activeSend?.id == request.id else { return }
        try? await self.recordDelivery(archiveID, destination: destination, status: .sent)
        self.destinationPath = (delivery as? ObsidianDeliveryAdapter)?.destination?.path
        self.activeSend = nil
        self.phase = .editing
        if self.draftID == request.draftID && self.revision == request.sourceRevision
          && !self.editor.textView.hasMarkedText()
        {
          self.setDocument(CaptureDocument(), resetHistory: true)
          switch destination {
          case .obsidian: self.feedback = L10n.text("obsidian.sent")
          case .notes: self.feedback = "Sent to Apple Notes"
          case .todoist: self.feedback = "Sent to Todoist"
          }
          self.successFeedbackPendingClear = true
          try? await Task.sleep(for: .milliseconds(500))
          if self.document.isEmpty { self.close() }
        }
      } catch {
        guard self.activeSend?.id == request.id else { return }
        try? await self.recordDelivery(archiveID, destination: destination, status: .failed)
        self.activeSend = nil
        self.phase = .editing
        self.failedDestination = destination
        self.sendFailed = true
        self.feedback = L10n.format("send.failed", error.localizedDescription)
      }
    }
  }

  func microphone() {
    if isRecording { stopRecording() } else { startRecording(.continuous, fromPanel: true) }
  }
  private func startRecording(_ mode: CaptureRecordingMode, fromPanel: Bool = false) {
    guard isLoaded, phase == .editing else {
      machine.rejectRecording()
      return
    }
    if hideTask != nil || !isVisible || (!fromPanel && usesWindows && panelController.panel?.isKeyWindow != true) {
      show()
    }
    switch recording?.availability ?? .unavailable {
    case .unavailable:
      feedback = L10n.text("voice.unavailable")
      machine.rejectRecording()
    case .needsConfiguration:
      feedback = L10n.text("voice.configure")
      machine.rejectRecording()
    case .ready:
      let id = UUID()
      phase = .recording(id)
      voicePreview = ""
      feedback = nil
      do { try recording?.start(id: id, mode: mode) } catch {
        phase = .editing
        feedback = error.localizedDescription
        machine.rejectRecording()
      }
    }
  }
  private func stopRecording() {
    guard case .recording(let id) = phase else { return }
    phase = .transcribing(id)
    microphoneIsCapturing = false
    if usesWindows, isVisible, panelController.accessibilityEnabled() {
      Task { [weak self] in
        try? await Task.sleep(for: .seconds(1))
        guard let self, self.phase == .transcribing(id), self.pendingFinal == nil else { return }
        self.announceVoiceStatus("voice.finishing")
      }
    }
    recording?.stop(id: id)
  }
  private func cancelRecording() {
    guard let id = activeRecordingID else { return }
    phase = .editing
    pendingFinal = nil
    microphoneIsCapturing = false
    voicePreview = ""
    feedback = nil
    recording?.discard(id: id)
  }

  private func handleRecordingEvent(_ event: CaptureRecordingEvent) {
    switch event {
    case .started(let id):
      guard phase == .recording(id) else { return }
      microphoneIsCapturing = true
      announceVoiceStatus("voice.recording")
    case .partial(let id, let text):
      guard activeRecordingID == id, pendingFinal == nil else { return }
      voicePreview = text
    case .final(let id, let text):
      guard phase == .transcribing(id) else { return }
      if editor.textView.hasMarkedText() {
        if pendingFinal == nil { pendingFinal = event }
        return
      }
      phase = .editing
      voicePreview = ""
      if editor.insertTranscript(text) {
        recordCurrentCapture()
        // Queue completion behind the finishing announcement without delaying the text.
        announceVoiceStatus("voice.complete", priority: .low)
      } else {
        feedback = L10n.text("voice.empty")
      }
    case .failed(let id, let message):
      guard activeRecordingID == id, pendingFinal == nil else { return }
      if !voicePreview.isEmpty && editor.textView.hasMarkedText() {
        pendingFinal = event
        return
      }
      phase = .editing
      microphoneIsCapturing = false
      let partial = voicePreview
      voicePreview = ""
      if editor.insertTranscript(partial) {
        recordCurrentCapture(status: .interrupted)
        feedback = L10n.format("voice.partial_failure", message)
      } else {
        feedback = message
      }
      machine.rejectRecording()
    }
  }

  private func announceVoiceStatus(_ key: String, priority: NSAccessibilityPriorityLevel = .medium) {
    if usesWindows && isVisible { panelController.announceVoiceStatus(L10n.text(key), priority: priority) }
  }

  func handleKey(down: Bool, at time: TimeInterval) {
    guard !isRecordingShortcut else { return }
    let intents = down ? machine.press(at: time, recording: isRecording) : machine.release(at: time)
    perform(intents)
    scheduleGestureTimer()
  }
  private func perform(_ intents: [ShortcutGestureMachine.Intent]) {
    for intent in intents {
      switch intent {
      case .toggle: toggle()
      case .startHold: startRecording(.hold)
      case .startContinuous: startRecording(.continuous)
      case .stop: stopRecording()
      }
    }
  }
  private func scheduleGestureTimer() {
    gestureTimer?.invalidate()
    timerGeneration &+= 1
    guard let deadline = machine.deadline else { return }
    let generation = timerGeneration
    let timer = Timer(
      timeInterval: max(0, deadline - ProcessInfo.processInfo.systemUptime), repeats: false
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, self.timerGeneration == generation else { return }
        self.perform(self.machine.advance(to: ProcessInfo.processInfo.systemUptime))
        self.scheduleGestureTimer()
      }
    }
    gestureTimer = timer
    RunLoop.main.add(timer, forMode: .common)
  }
  private func resetGesture() {
    gestureTimer?.invalidate()
    timerGeneration &+= 1
    machine.reset()
    if isRecording {
      stopRecording()
      feedback = L10n.text("voice.interrupted")
    }
  }

  func beginShortcutRecording() {
    guard !isStarting, !isSavingShortcut else { return }
    shortcutRecordingID = UUID()
    oldShortcut = shortcut
    isRecordingShortcut = true
    shortcutService.unregister()
    resetGesture()
    shortcutStatus = L10n.text("shortcut.record_prompt")
  }
  func cancelShortcutRecording() {
    guard isRecordingShortcut, !isSavingShortcut else { return }
    shortcutRecordingID = UUID()
    isRecordingShortcut = false
    restoreShortcut()
  }
  func changeShortcut(_ candidate: CaptureShortcut, recordingID: UUID? = nil) async {
    guard isRecordingShortcut, !isSavingShortcut else { return }
    guard recordingID == nil || recordingID == shortcutRecordingID else { return }
    guard candidate.isValid else {
      shortcutStatus = L10n.text("shortcut.invalid_modifiers")
      return
    }
    isSavingShortcut = true
    defer { isSavingShortcut = false }
    do {
      try shortcutService.register(candidate)
      try await preferences.save(candidate)
      shortcut = candidate
      isRecordingShortcut = false
      shortcutStatus = L10n.format("shortcut.enabled", GlobalShortcutService.label(candidate))
    } catch {
      let message = error.localizedDescription
      shortcutService.unregister()
      isRecordingShortcut = false
      restoreShortcut(prefix: message)
    }
  }
  private func restoreShortcut(prefix: String? = nil) {
    guard let oldShortcut else {
      shortcutStatus = prefix ?? L10n.text("shortcut.not_set")
      return
    }
    do {
      try shortcutService.register(oldShortcut)
      shortcutStatus = [prefix, L10n.format("shortcut.restored", GlobalShortcutService.label(oldShortcut))].compactMap { $0 }
        .joined(separator: "\n")
    } catch {
      shortcutStatus = [prefix, L10n.text("shortcut.restore_failed")].compactMap { $0 }.joined(separator: "\n")
    }
  }
  func shutdown() {
    gestureTimer?.invalidate()
    shortcutService.unregister()
    if let service = shortcutService as? GlobalShortcutService { service.shutdown() }
    recording?.onEvent = nil
    cancelRecording()
    if usesWindows { panelController.shutdown() }
  }
}
