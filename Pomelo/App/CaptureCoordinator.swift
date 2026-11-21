import AppKit
import Combine

@MainActor
final class CaptureCoordinator: ObservableObject {
  let editor = CaptureEditorController()
  let draftStore: CaptureDraftStore
  let preferences: ShortcutPreferencesStore
  let shortcutService: any CaptureShortcutService
  let delivery: (any CaptureDeliveryAdapter)?
  let recording: (any CaptureRecordingAdapter)?
  let usesWindows: Bool
  @Published private(set) var isLoaded = false
  @Published private(set) var isVisible = false
  @Published private(set) var revision: UInt64 = 0
  @Published private(set) var persistedRevision: UInt64 = 0
  @Published private(set) var phase: CaptureInputPhase = .editing
  @Published private(set) var shortcut: CaptureShortcut?
  @Published private(set) var shortcutStatus = "正在载入快捷键…"
  @Published private(set) var isRecordingShortcut = false
  private(set) var shortcutRecordingID = UUID()
  @Published private(set) var isSavingShortcut = false
  @Published private(set) var isStarting = true
  @Published private(set) var saveError: String?
  @Published var feedback: String? {
    didSet { if usesWindows && isVisible { panelController.scheduleResize() } }
  }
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
  private var pendingFinal: CaptureRecordingEvent?
  lazy var panelController = CapturePanelController(editor: editor)

  var document: CaptureDocument { editor.document }
  var canCopyDraft: Bool { !document.text.isEmpty }
  var isRecording: Bool { if case .recording = phase { true } else { false } }
  var canSend: Bool {
    isLoaded && phase == .editing && document.hasSendableContent && delivery != nil
  }
  var editorHeight: CGFloat {
    max(20, min(measuredHeight, panelSize.height - 24 - (feedback == nil ? 0 : 36)))
  }

  init(
    root: URL, shortcutService: any CaptureShortcutService,
    delivery: (any CaptureDeliveryAdapter)? = nil,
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
    self.recording = recording
    self.usesWindows = usesWindows
    self.preferences = preferences ?? ShortcutPreferencesStore(root: root)
    self.draftStore = draftStore ?? CaptureDraftStore(root: root)
    editor.textView.isEditable = false
    editor.onChange = { [weak self] _ in self?.didEdit() }
    editor.onSubmit = { [weak self] in self?.submit() }
    editor.onFeedback = { [weak self] in self?.feedback = $0 }
    editor.onMeasure = { [weak self] height in
      guard let self, abs(self.measuredHeight - height) > 0.5 else { return }
      self.measuredHeight = height
      if self.usesWindows && self.isVisible { self.panelController.scheduleResize() }
    }
    editor.onSelection = { [weak self] in
      guard let self, self.usesWindows, self.isVisible else { return }
      self.panelController.formatting.schedule()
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
    do {
      let saved = try await preferences.load()
      let desired = saved ?? .default
      shortcut = desired
      try shortcutService.register(desired)
      if saved == nil { try await preferences.save(desired) }
      shortcutStatus = "\(GlobalShortcutService.label(desired)) 已启用"
    } catch { shortcutStatus = error.localizedDescription }
  }

  private func loadDraft() async {
    guard !loading else { return }
    loading = true
    defer { loading = false }
    do {
      let loaded = try await draftStore.load()
      let snapshot = loaded.snapshot
      draftID = snapshot.draftID
      generationID = snapshot.generationID
      revision = snapshot.revision
      persistedRevision = snapshot.revision
      editor.replaceDocument(snapshot.document, resetHistory: true)
      wasEmpty = document.isEmpty
      isLoaded = true
      editor.textView.isEditable = true
      saveError = nil
      if loaded.recovered {
        feedback = "已恢复上一完整版本，请检查内容。"
        didEdit()  // Commit recovered content above the stored high-water revision.
      } else {
        feedback = loaded.cleanupPending ? "草稿已保存，旧文件清理失败，将在重试时继续。" : nil
      }
    } catch {
      saveError = error.localizedDescription
      feedback = error.localizedDescription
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
    isVisible = true
    if usesWindows { panelController.show(self) }
  }
  func toggle() {
    if hideTask != nil { show() } else if isVisible { close() } else { show() }
  }
  func close() {
    if case .recording(let id) = phase {
      phase = .editing  // Invalidate before the adapter can synchronously call back.
      recording?.discard(id: id)
    }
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
    if document.isEmpty && !wasEmpty { generationID = UUID() }
    wasEmpty = document.isEmpty
    revision += 1
    if saveError == nil { feedback = nil }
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
          let previousError = self.saveError
          self.saveError = nil
          if self.feedback == previousError { self.feedback = nil }
          if receipt.cleanupPending { self.feedback = "草稿已保存，旧文件清理失败，将在重试时继续。" }
        } catch {
          self.saveError = "草稿尚未保存：\(error.localizedDescription)"
          self.feedback = self.saveError
          break  // Keep the failed barrier and following edits in order for retry.
        }
      }
      self.saveTask = nil
    }
  }
  func flush() async -> Bool {
    guard isLoaded else { return true }  // Unknown disk data is preserved; no new edits are permitted.
    drainSaves()
    await saveTask?.value
    return saveQueue.isEmpty && saveError == nil
  }
  func retry() async {
    if !isLoaded {
      await loadDraft()
    } else if await flush(), await draftStore.retryCleanup(), feedback?.contains("旧文件清理失败") == true
    {
      feedback = nil
    }
  }
  func copyDraft() {
    guard canCopyDraft else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(MarkdownCodec.encode(document), forType: .string)
  }

  func submit() {
    guard !editor.textView.hasMarkedText() else { return }
    if case .recording = phase {
      stopRecording()
      return
    }
    guard phase == .editing else { return }
    guard isLoaded, document.hasSendableContent else { return }
    guard let delivery else {
      feedback = "发送暂不可用，文字已保留在草稿中。"
      return
    }
    let request = CaptureSendRequest(
      draftID: draftID, sourceRevision: revision, markdown: MarkdownCodec.encode(document))
    activeSend = request
    phase = .sending(request.id)
    Task { [weak self] in
      do {
        try await delivery.send(request)
        guard let self, self.activeSend?.id == request.id else { return }
        self.activeSend = nil
        self.phase = .editing
        if self.draftID == request.draftID && self.revision == request.sourceRevision
          && !self.editor.textView.hasMarkedText()
        {
          self.setDocument(CaptureDocument(), resetHistory: true)
          self.close()
        }
      } catch {
        guard let self, self.activeSend?.id == request.id else { return }
        self.activeSend = nil
        self.phase = .editing
        self.feedback = "发送失败，草稿已保留：\(error.localizedDescription)"
      }
    }
  }

  func microphone() {
    if isRecording { stopRecording() } else { startRecording(.continuous) }
  }
  private func startRecording(_ mode: CaptureRecordingMode) {
    guard isLoaded, phase == .editing else {
      machine.rejectRecording()
      return
    }
    show()
    switch recording?.availability ?? .unavailable {
    case .unavailable:
      feedback = "语音输入暂不可用，文字输入仍可使用。"
      machine.rejectRecording()
    case .needsConfiguration:
      feedback = "请先配置语音识别服务，文字输入仍可使用。"
      machine.rejectRecording()
    case .ready:
      let id = UUID()
      phase = .recording(id)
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
    recording?.stop(id: id)
  }
  private func handleRecordingEvent(_ event: CaptureRecordingEvent) {
    switch event {
    case .final(let id, let text):
      guard phase == .transcribing(id) else { return }
      if editor.textView.hasMarkedText() {
        pendingFinal = event
        return
      }
      phase = .editing
      if !text.isEmpty {
        var next = document
        let blocks = text.components(separatedBy: "\n").map {
          CaptureBlock(runs: [CaptureRun(text: $0)])
        }
        if next.isEmpty { next.blocks = blocks } else { next.blocks += blocks }
        setDocument(next)
      }
    case .failed(let id, let message):
      guard phase == .recording(id) || phase == .transcribing(id) else { return }
      phase = .editing
      feedback = message
    }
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
      feedback = "录音已中断，请检查识别结果。"
    }
  }

  func beginShortcutRecording() {
    guard !isStarting, !isSavingShortcut else { return }
    shortcutRecordingID = UUID()
    oldShortcut = shortcut
    isRecordingShortcut = true
    shortcutService.unregister()
    resetGesture()
    shortcutStatus = "请按新的组合快捷键"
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
      shortcutStatus = "请使用 Control、Option 或 Command 加一个按键。"
      return
    }
    isSavingShortcut = true
    defer { isSavingShortcut = false }
    do {
      try shortcutService.register(candidate)
      try await preferences.save(candidate)
      shortcut = candidate
      isRecordingShortcut = false
      shortcutStatus = "\(GlobalShortcutService.label(candidate)) 已启用"
    } catch {
      let message = error.localizedDescription
      shortcutService.unregister()
      isRecordingShortcut = false
      restoreShortcut(prefix: message)
    }
  }
  private func restoreShortcut(prefix: String? = nil) {
    guard let oldShortcut else {
      shortcutStatus = prefix ?? "尚未设置快捷键"
      return
    }
    do {
      try shortcutService.register(oldShortcut)
      shortcutStatus = [prefix, "\(GlobalShortcutService.label(oldShortcut)) 已恢复"].compactMap { $0 }
        .joined(separator: "\n")
    } catch {
      shortcutStatus = [prefix, "原快捷键也无法恢复，请重新设置。"].compactMap { $0 }.joined(separator: "\n")
    }
  }
  func shutdown() {
    gestureTimer?.invalidate()
    shortcutService.unregister()
    if let service = shortcutService as? GlobalShortcutService { service.shutdown() }
    recording?.onEvent = nil
    if usesWindows { panelController.shutdown() }
  }
}
