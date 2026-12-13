import AVFoundation
import Foundation
import OSLog
import Security
import Synchronization

@MainActor
final class VoiceCaptureService: CaptureRecordingAdapter {
  var onEvent: ((CaptureRecordingEvent) -> Void)?
  private let credentials: any ASRCredentialStore
  private var legacyProvider: ASRProviderID?
  private var legacyPlanUnreadable = false
  private let vocabularyURL: URL
  private let replacementsURL: URL
  private let correctionModelURL: URL
  private let qwenRegionURL: URL
  private let planURL: URL
  private var savedPlan: RecordingPlan?
  private var preferredQwenRegion: ASRProviderID?
  struct VoiceRoutes: Codable {
    var correction: E3CorrectionModel = .sonnet
    var correctionViaOpenRouter = false
    var elevenLabsViaOpenRouter = false
  }
  struct RecordingPlan: Codable, Equatable {
    enum Recognizer: String, Codable, CaseIterable, Identifiable {
      case qwenBeijing, qwenSingapore, elevenlabs, routerScribe, soniox
      var id: Self { self }
      var provider: ASRProviderID {
        switch self {
        case .qwenBeijing: .qwenBeijing
        case .qwenSingapore: .qwenSingapore
        case .elevenlabs, .routerScribe: .elevenlabs
        case .soniox: .soniox
        }
      }
      var viaOpenRouter: Bool { self == .routerScribe }
      var keyIssuer: String {
        switch self {
        case .qwenBeijing: L10n.text("voice.qwen.beijing_key")
        case .qwenSingapore: L10n.text("voice.setup.qwen_region")
        case .elevenlabs: "ElevenLabs"
        case .routerScribe: "OpenRouter"
        case .soniox: "Soniox"
        }
      }
      var family: ASRProviderID { provider.isQwen ? .qwenBeijing : provider }
    }

    var primary: Recognizer = .qwenBeijing
    var full = false
    var secondary: Recognizer = .elevenlabs
    var correction: E3CorrectionModel = .sonnet
    var correctionViaOpenRouter = false
    var distinctRecognizers: Bool { primary.family != secondary.family }
    var correctionCredential: E3Credential { correctionViaOpenRouter ? .openrouter : correction.credential }

    func configurationMessage(
      hasRecognizer: (Recognizer) -> Bool, hasCorrection: (E3Credential) -> Bool
    ) -> String? {
      if full && !distinctRecognizers { return L10n.text("voice.plan.distinct") }
      if !hasRecognizer(primary) { return L10n.format("voice.plan.capture_missing_key", primary.keyIssuer) }
      guard full else { return nil }
      if !hasRecognizer(secondary) { return L10n.format("voice.plan.capture_missing_key", secondary.keyIssuer) }
      if !hasCorrection(correctionCredential) {
        return L10n.format("voice.plan.capture_missing_model_key", correction.title, correctionCredential.keyIssuer)
      }
      return nil
    }
  }

  var recordingPlan: RecordingPlan {
    if let savedPlan { return savedPlan }
    let configured = configuredRecognitionProviders
    let region = qwenRegion
    let ordered = [region, .elevenlabs, .soniox].filter { configured.contains($0) }
    func recognize(_ provider: ASRProviderID) -> RecordingPlan.Recognizer {
      if provider == .elevenlabs, routes.elevenLabsViaOpenRouter { return .routerScribe }
      return RecordingPlan.Recognizer(rawValue: provider.rawValue) ?? .qwenBeijing
    }
    let primary = recognize(legacyProvider ?? ordered.first ?? region)
    let secondary = ordered.map(recognize).first { $0.family != primary.family } ?? (primary.family == .elevenlabs ? .soniox : .elevenlabs)
    return RecordingPlan(primary: primary,
      full: legacyProvider == nil && ordered.count >= 2 && e3KeyConfigured(correctionCredential),
      secondary: secondary, correction: correctionModel,
      correctionViaOpenRouter: routes.correctionViaOpenRouter)
  }

  func saveRecordingPlan(_ plan: RecordingPlan) throws {
    guard !plan.full || plan.distinctRecognizers else { throw VoiceConfigurationError.missingKey }
    try CaptureAtomicFile.write(plan, to: planURL)
    savedPlan = plan
  }

  func recognizerConfigured(_ recognizer: RecordingPlan.Recognizer) -> Bool {
    recognizer.viaOpenRouter ? e3KeyConfigured(.openrouter) : directRecognitionConfigured(recognizer.provider)
  }

  private func recognitionKey(_ provider: ASRProviderID, viaOpenRouter: Bool) throws -> String? {
    if viaOpenRouter { return Self.readKey(service: E3Credential.openrouter.service) }
    return try credentials.read(for: provider)
  }

  private(set) var routes: VoiceRoutes
  var correctionModel: E3CorrectionModel { routes.correction }
  var correctionCredential: E3Credential {
    routes.correctionViaOpenRouter ? .openrouter : correctionModel.credential
  }
  private(set) var vocabulary: VoiceVocabulary
  private(set) var replacements: [VoiceTextReplacement]
  private var activeID: UUID?
  private var work: Task<Void, Never>?
  private var correctionWork: Task<Void, Never>?
  private var correctionWorkID: UUID?
  private var alternativeWork: Task<String, Error>?
  private var alternativeWorkID: UUID?
  private var microphone: AVAudioEngine?
  private var inputHealth: MicrophoneInputHealth?
  private var microphoneMonitor: Task<Void, Never>?
  private var input: AsyncThrowingStream<Data, Error>.Continuation?
  private var stopping = false
  private static let logger = Logger(subsystem: "com.elaineyxu.Pomelo", category: "VoiceCapture")

  init(root: URL, credentials: any ASRCredentialStore = KeychainASRCredentialStore()) {
    self.credentials = credentials
    let oldPlanURL = root.appendingPathComponent("asr-provider.json")
    if FileManager.default.fileExists(atPath: oldPlanURL.path) {
      do {
        let data = try Data(contentsOf: oldPlanURL)
        legacyProvider = try JSONDecoder().decode(ASRProviderID.self, from: data).activeProvider
      } catch {
        legacyPlanUnreadable = true
      }
    }
    planURL = root.appendingPathComponent("voice-recording-plan.json")
    savedPlan = (try? Data(contentsOf: planURL)).flatMap {
      try? JSONDecoder().decode(RecordingPlan.self, from: $0)
    }
    vocabularyURL = root.appendingPathComponent("voice-vocabulary.json")
    replacementsURL = root.appendingPathComponent("voice-replacements.json")
    vocabulary = VoiceVocabulary.load(from: vocabularyURL)
    replacements = (try? JSONDecoder().decode(
      [VoiceTextReplacement].self, from: Data(contentsOf: replacementsURL))) ?? []
    qwenRegionURL = root.appendingPathComponent("voice-qwen-region.json")
    if let data = try? Data(contentsOf: qwenRegionURL),
      let raw = try? JSONDecoder().decode(String.self, from: data),
      let region = ASRProviderID(rawValue: raw), region.isQwen {
      preferredQwenRegion = region
    }
    correctionModelURL = root.appendingPathComponent("voice-correction-model.json")
    let data = try? Data(contentsOf: correctionModelURL)
    routes = Self.restoreRoutes(from: data)
  }

  static func verificationFailureMessage(_ error: Error) -> String {
    if let configuration = error as? VoiceConfigurationError { return configuration.localizedDescription }
    if let failure = error as? ASRFailure {
      switch failure {
      case .timeout: return L10n.text("settings.test_timeout")
      case .network: return L10n.text("settings.test_network")
      case .malformedResponse: return L10n.text("voice.unexpected_response")
      case .provider(429): return L10n.text("settings.test_rate_limit")
      case .provider: return L10n.text("settings.test_service_access")
      default: break
      }
    }
    if let networkError = error as? URLError {
      switch networkError.code {
      case .timedOut: return L10n.text("settings.test_timeout")
      case .userAuthenticationRequired, .badServerResponse: return L10n.text("settings.test_service_access")
      default: return L10n.text("settings.test_network")
      }
    }
    return L10n.text("settings.verify_failed")
  }

  nonisolated static func connectionProbe(for provider: ASRProviderID) -> AsyncThrowingStream<Data, Error> {
    // ElevenLabs starts processing after two seconds of audio.
    let frameCount = provider == .elevenlabs ? 11 : 1
    let frame = Data(count: 6_400) // 200 ms of 16 kHz mono PCM16.
    return AsyncThrowingStream { continuation in
      for _ in 0..<frameCount { continuation.yield(frame) }
      continuation.finish()
    }
  }

  static func restoreRoutes(from data: Data?) -> VoiceRoutes {
    guard let data else { return VoiceRoutes() }
    let decoder = JSONDecoder()
    if let saved = try? decoder.decode(VoiceRoutes.self, from: data) { return saved }
    let legacy = (try? decoder.decode(E3CorrectionModel.self, from: data)) ?? .sonnet
    return VoiceRoutes(correction: legacy, correctionViaOpenRouter: legacy == .glm)
  }

  var availability: CaptureVoiceAvailability {
    if savedPlan == nil && legacyPlanUnreadable {
      return .needsConfiguration(L10n.text("settings.configuration_failed"))
    }
    if let message = recordingPlan.configurationMessage(
      hasRecognizer: recognizerConfigured, hasCorrection: e3KeyConfigured)
    {
      return .needsConfiguration(message)
    }
    return .ready
  }
  var continuesAfterClose: Bool { true }

  var configuredRecognitionProviders: Set<ASRProviderID> {
    Set(VoiceRecognitionPair.supported.filter { provider in
      provider == .elevenlabs && routes.elevenLabsViaOpenRouter
        ? e3KeyConfigured(.openrouter) : directRecognitionConfigured(provider)
    })
  }

  var qwenRegion: ASRProviderID {
    if let preferredQwenRegion { return preferredQwenRegion }
    if let legacyProvider, legacyProvider.isQwen { return legacyProvider }
    return VoiceRecognitionPair.defaultQwenRegion(configured: configuredRecognitionProviders)
  }

  func selectQwenRegion(_ region: ASRProviderID) throws {
    precondition(region.isQwen)
    guard region != preferredQwenRegion else { return }
    try CaptureAtomicFile.write(region.rawValue, to: qwenRegionURL)
    preferredQwenRegion = region
  }

  func directRecognitionConfigured(_ provider: ASRProviderID) -> Bool {
    credentials.isConfigured(for: provider)
  }

  func saveRecognitionKey(_ value: String, for provider: ASRProviderID) throws {
    precondition(VoiceRecognitionPair.supported.contains(provider))
    if savedPlan == nil { try saveRecordingPlan(recordingPlan) }
    let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
    try credentials.save(key.isEmpty ? nil : key, for: provider)
  }

  struct FusionConfiguration {
    let pair: VoiceRecognitionPair
    let primaryKey: String
    let secondaryKey: String
    let correctionModel: E3CorrectionModel
    let correctionKey: String
    var correctionViaOpenRouter = false
    var elevenLabsViaOpenRouter = false

    init(pair: VoiceRecognitionPair, primaryKey: String, secondaryKey: String,
      correctionModel: E3CorrectionModel, correctionKey: String) {
      self.pair = pair
      self.primaryKey = primaryKey
      self.secondaryKey = secondaryKey
      self.correctionModel = correctionModel
      self.correctionKey = correctionKey
    }

    init?(keys: [ASRProviderID: String], correctionModel: E3CorrectionModel, correctionKey: String?) {
      guard let pair = VoiceRecognitionPair(configured: Set(keys.keys)),
        let primaryKey = keys[pair.primary], let secondaryKey = keys[pair.secondary],
        let correctionKey
      else { return nil }
      self.pair = pair
      self.primaryKey = primaryKey
      self.secondaryKey = secondaryKey
      self.correctionModel = correctionModel
      self.correctionKey = correctionKey
    }
  }

  private func fusionConfiguration() -> FusionConfiguration? {
    let plan = recordingPlan
    let credential = plan.correctionCredential
    guard plan.full, plan.distinctRecognizers,
      let primaryKey = try? recognitionKey(plan.primary.provider, viaOpenRouter: plan.primary.viaOpenRouter),
      let secondaryKey = try? recognitionKey(plan.secondary.provider, viaOpenRouter: plan.secondary.viaOpenRouter),
      let correctionKey = Self.readKey(service: credential.service)
    else { return nil }
    let pair = VoiceRecognitionPair(primary: plan.primary.provider, secondary: plan.secondary.provider)
    var configuration = FusionConfiguration(pair: pair, primaryKey: primaryKey, secondaryKey: secondaryKey,
      correctionModel: plan.correction, correctionKey: correctionKey)
    configuration.correctionViaOpenRouter = plan.correctionViaOpenRouter
    configuration.elevenLabsViaOpenRouter = plan.primary.viaOpenRouter || plan.secondary.viaOpenRouter
    return configuration
  }

  enum E3Credential: String, CaseIterable {
    case sonnet, google, zhipu, openrouter, openai
    var keyIssuer: String {
      switch self {
      case .sonnet: "Anthropic"
      case .google: "Google AI Studio"
      case .zhipu: "Z.ai"
      case .openrouter: "OpenRouter"
      case .openai: "OpenAI"
      }
    }
    var service: String {
      switch self {
      case .sonnet: "com.elaineyxu.Pomelo.Anthropic"
      case .google: "com.elaineyxu.Pomelo.Google"
      case .zhipu: "com.elaineyxu.Pomelo.Zhipu"
      case .openrouter: "com.elaineyxu.Pomelo.OpenRouter"
      case .openai: "com.elaineyxu.Pomelo.OpenAI"
      }
    }
  }

  func selectCorrectionModel(_ model: E3CorrectionModel) throws {
    try saveRoutes(VoiceRoutes(correction: model, correctionViaOpenRouter: false,
      elevenLabsViaOpenRouter: routes.elevenLabsViaOpenRouter))
  }

  func configureOpenRouter(transcription: Bool, correction: E3CorrectionModel?) throws {
    try saveRoutes(VoiceRoutes(correction: correction ?? (routes.correction == .glm ? .sonnet : routes.correction),
      correctionViaOpenRouter: correction != nil,
      elevenLabsViaOpenRouter: transcription))
  }

  private func saveRoutes(_ value: VoiceRoutes) throws {
    try CaptureAtomicFile.write(value, to: correctionModelURL)
    routes = value
  }

  func testOpenRouterKey() async throws {
    guard let key = Self.readKey(service: E3Credential.openrouter.service)
    else { throw VoiceConfigurationError.missingKey }
    var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/key")!)
    request.timeoutInterval = 15
    request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    let (_, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw E3CorrectionError.invalidResponse }
    guard (200..<300).contains(http.statusCode) else { throw E3CorrectionError.http(http.statusCode) }
  }

  func testRecognition(_ provider: ASRProviderID, viaOpenRouter: Bool) async throws {
    guard let key = try recognitionKey(provider, viaOpenRouter: viaOpenRouter) else { throw VoiceConfigurationError.missingKey }
    _ = try await provider.makeProvider(key: key, viaOpenRouter: viaOpenRouter).transcribe(
      id: UUID(), hotwords: [], audio: Self.connectionProbe(for: provider)) { _ in }
  }

  func testCorrection(_ model: E3CorrectionModel, viaOpenRouter: Bool) async throws {
    let credential = viaOpenRouter ? E3Credential.openrouter : model.credential
    guard let key = Self.readKey(service: credential.service) else { throw VoiceConfigurationError.missingKey }
    _ = try await E3CorrectionClient().correct(primary: "Hello.", alternative: "Hello.",
      key: key, model: model, viaOpenRouter: viaOpenRouter)
  }

  func e3KeyConfigured(_ credential: E3Credential) -> Bool {
    Self.hasKey(service: credential.service)
  }

  func saveE3Key(_ value: String, for credential: E3Credential) throws {
    if savedPlan == nil { try saveRecordingPlan(recordingPlan) }
    try Self.saveKey(value, service: credential.service)
  }

  func testConnection() async throws {
    guard let configuration = fusionConfiguration() else { throw VoiceConfigurationError.missingKey }
    try await configuration.pair.primary.testConnection(key: configuration.primaryKey,
      viaOpenRouter: configuration.elevenLabsViaOpenRouter)
    try await configuration.pair.secondary.testConnection(key: configuration.secondaryKey,
      viaOpenRouter: configuration.elevenLabsViaOpenRouter)
    _ = try await E3CorrectionClient().correct(primary: "test", alternative: "test",
      key: configuration.correctionKey, model: configuration.correctionModel, viaOpenRouter: configuration.correctionViaOpenRouter)
  }

  private static func saveKey(_ value: String, service: String) throws {
    let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
    let query = keychainQuery(service: service)
    let status: OSStatus
    if key.isEmpty {
      status = SecItemDelete(query as CFDictionary)
      guard status == errSecSuccess || status == errSecItemNotFound else { throw VoiceConfigurationError.keychain }
    } else {
      let data = Data(key.utf8)
      let attributes = [kSecValueData as String: data]
      let updated = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
      status = updated == errSecItemNotFound
        ? SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
        : updated
      guard status == errSecSuccess else { throw VoiceConfigurationError.keychain }
    }
  }

  func setVocabularyEnabled(_ enabled: Bool) throws {
    try saveVocabulary(VoiceVocabulary(words: vocabulary.words, enabled: enabled))
  }

  func addVocabularyTerm(_ term: String) throws {
    let word = term.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !word.isEmpty, word.unicodeScalars.count <= 100,
      word.rangeOfCharacter(from: .newlines) == nil
    else { throw VoiceSettingsInputError.invalidTerm }
    try saveVocabulary(VoiceVocabulary(words: vocabulary.words + [word], enabled: vocabulary.enabled))
  }

  func removeVocabularyTerm(_ term: String) throws {
    let words = vocabulary.words.filter { $0 != term }
    try saveVocabulary(VoiceVocabulary(words: words, enabled: vocabulary.enabled))
  }

  private func saveVocabulary(_ value: VoiceVocabulary) throws {
    guard value != vocabulary else { return }
    try CaptureAtomicFile.write(value, to: vocabularyURL)
    vocabulary = value
  }

  func addReplacement(trigger: String, replacement: String) throws {
    let rule = try VoiceTextReplacement.validated(trigger: trigger, replacement: replacement, existing: replacements)
    try saveReplacements(replacements + [rule])
  }

  func removeReplacement(_ rule: VoiceTextReplacement) throws {
    try saveReplacements(replacements.filter { $0 != rule })
  }

  private func saveReplacements(_ value: [VoiceTextReplacement]) throws {
    guard value != replacements else { return }
    try CaptureAtomicFile.write(value, to: replacementsURL)
    replacements = value
  }

  func start(id: UUID, mode: CaptureRecordingMode) throws {
    guard activeID == nil else { return }
    let plan = recordingPlan
    if plan.full {
      guard let configuration = fusionConfiguration() else { throw VoiceConfigurationError.missingKey }
      startE3(id: id, configuration: configuration)
    } else {
      guard let key = try recognitionKey(plan.primary.provider, viaOpenRouter: plan.primary.viaOpenRouter)
      else { throw VoiceConfigurationError.missingKey }
      startSingle(id: id, recognizer: plan.primary, key: key)
    }
  }

  private func startSingle(id: UUID, recognizer: RecordingPlan.Recognizer, key: String) {
    activeID = id
    stopping = false
    let provider = recognizer.provider.makeProvider(key: key, viaOpenRouter: recognizer.viaOpenRouter)
    let hotwords = vocabulary.hotwords
    let replacements = replacements
    let previous = work
    work = Task { [weak self] in
      guard let self else { return }
      await previous?.value
      guard self.activeID == id, !Task.isCancelled else { return }
      let allowed = await AVCaptureDevice.requestAccess(for: .audio)
      guard self.activeID == id, !Task.isCancelled else { return }
      guard allowed else {
        self.finish(id, event: .failed(id, L10n.text("voice.permission")))
        return
      }
      do {
        if self.stopping {
          self.finish(id, event: .final(id, ""))
          return
        }
        guard let audio = try await self.openMicrophone(id: id) else {
          self.finish(id, event: .final(id, ""))
          return
        }
        guard self.activeID == id, !Task.isCancelled else { return }
        self.onEvent?(.started(id))
        let final = try await provider.transcribe(id: id, hotwords: hotwords, audio: audio) { [weak self] text in
          await self?.emitPartial(id: id, text: text)
        }
        guard self.activeID == id, !Task.isCancelled else { return }
        guard self.stopping else { throw ASRFailure.network }
        self.finish(id, event: .final(id, VoiceTextReplacement.apply(replacements, to: final)))
      } catch {
        guard self.activeID == id, !Task.isCancelled else { return }
        self.finish(id, event: .failed(id, L10n.text("voice.connection_failed")))
      }
    }
  }

  private func startE3(id: UUID, configuration: FusionConfiguration) {
    activeID = id
    stopping = false
    let hotwords = vocabulary.hotwords
    let replacements = replacements
    let previous = work
    work = Task { [weak self] in
      guard let self else { return }
      await previous?.value
      guard self.activeID == id, !Task.isCancelled else { return }
      let allowed = await AVCaptureDevice.requestAccess(for: .audio)
      guard self.activeID == id, !Task.isCancelled else { return }
      guard allowed else {
        self.finish(id, event: .failed(id, L10n.text("voice.permission")))
        return
      }
      if self.stopping {
        self.finish(id, event: .final(id, ""))
        return
      }
      do {
        guard let microphone = try await self.openMicrophone(id: id) else {
          self.finish(id, event: .final(id, ""))
          return
        }
        guard self.activeID == id, !Task.isCancelled else { return }
        self.onEvent?(.started(id))
        let primaryAudio = AsyncThrowingStream<Data, Error>.makeStream(bufferingPolicy: .bufferingOldest(64))
        let secondaryAudio = AsyncThrowingStream<Data, Error>.makeStream(bufferingPolicy: .bufferingOldest(64))
        let fanout = Task {
          do {
            for try await frame in microphone {
              if case .dropped = primaryAudio.continuation.yield(frame) { throw ASRFailure.bufferOverflow }
              if case .dropped = secondaryAudio.continuation.yield(frame) { throw ASRFailure.bufferOverflow }
            }
            primaryAudio.continuation.finish()
            secondaryAudio.continuation.finish()
          } catch {
            primaryAudio.continuation.finish(throwing: error)
            secondaryAudio.continuation.finish(throwing: error)
          }
        }
        let primaryProvider = configuration.pair.primary.makeProvider(key: configuration.primaryKey,
          viaOpenRouter: configuration.elevenLabsViaOpenRouter)
        let secondaryProvider = configuration.pair.secondary.makeProvider(key: configuration.secondaryKey,
          viaOpenRouter: configuration.elevenLabsViaOpenRouter)
        let primaryTask = Task { [weak self] in
          try await primaryProvider.transcribe(id: id, hotwords: hotwords, audio: primaryAudio.stream) { [weak self] text in
            await self?.emitPartial(id: id, text: text)
          }
        }
        let alternativeTask = Task {
          try await secondaryProvider.transcribe(id: id, hotwords: [], audio: secondaryAudio.stream) { _ in }
        }
        self.alternativeWork = alternativeTask
        self.alternativeWorkID = id
        var primary: String?
        do {
          primary = try await withTaskCancellationHandler {
            try await primaryTask.value
          } onCancel: {
            primaryTask.cancel()
            alternativeTask.cancel()
            fanout.cancel()
          }
        } catch {
          Self.logger.error("Primary transcription failed: \(String(describing: error), privacy: .public)")
        }
        guard self.activeID == id, !Task.isCancelled else {
          fanout.cancel(); primaryTask.cancel(); alternativeTask.cancel()
          if self.alternativeWorkID == id {
            self.alternativeWork = nil
            self.alternativeWorkID = nil
          }
          return
        }
        guard self.stopping else {
          fanout.cancel(); alternativeTask.cancel()
          throw ASRFailure.network
        }
        let alternative: String?
        if let primary, !primary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          let provisional = VoiceTextReplacement.apply(replacements, to: primary)
          self.finish(id, event: .provisional(id, provisional))
          self.correctionWorkID = id
          self.correctionWork = Task { [weak self] in
            guard let self else { return }
            defer {
              if self.correctionWorkID == id { self.correctionWork = nil; self.correctionWorkID = nil }
              if self.alternativeWorkID == id { self.alternativeWork = nil; self.alternativeWorkID = nil }
            }
            do {
              let alternative = try await alternativeTask.value
              await fanout.value
              guard !Task.isCancelled, !alternative.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              else { self.onEvent?(.correctionFailed(id)); return }
              let corrected = try await E3CorrectionClient().correct(
                primary: primary, alternative: alternative, key: configuration.correctionKey,
                model: configuration.correctionModel, viaOpenRouter: configuration.correctionViaOpenRouter)
              guard !Task.isCancelled else { return }
              self.onEvent?(.corrected(id, VoiceTextReplacement.apply(replacements, to: corrected)))
            } catch {
              Self.logger.error("E3 correction failed: \(String(describing: error), privacy: .public)")
              guard !Task.isCancelled else { return }
              let message: String?
              switch error as? E3CorrectionError {
              case .http(401), .http(403), .http(404):
                let issuer = configuration.correctionViaOpenRouter
                  ? E3Credential.openrouter.keyIssuer : configuration.correctionModel.credential.keyIssuer
                message = L10n.format("voice.correction_route_unavailable", configuration.correctionModel.title, issuer)
              default:
                message = nil
              }
              self.onEvent?(.correctionFailed(id, message: message))
            }
          }
          return
        }
        do { alternative = try await alternativeTask.value } catch { alternative = nil }
        self.alternativeWork = nil
        self.alternativeWorkID = nil
        await fanout.value
        if let alternative, !alternative.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          self.finish(id, event: .singleModelFallback(id, VoiceTextReplacement.apply(replacements, to: alternative)))
        } else if primary != nil {
          self.finish(id, event: .final(id, ""))
        } else {
          self.finish(id, event: .failed(id, L10n.text("voice.connection_failed")))
        }
      } catch {
        guard self.activeID == id, !Task.isCancelled else { return }
        self.finish(id, event: .failed(id, L10n.text("voice.connection_failed")))
      }
    }
  }

  func stop(id: UUID) {
    guard activeID == id else { return }
    stopping = true
    stopMicrophone()
  }

  func discard(id: UUID) {
    guard activeID == id else { return }
    activeID = nil
    stopMicrophone()
    work?.cancel()
    alternativeWork?.cancel()
    alternativeWork = nil
    alternativeWorkID = nil
  }

  func cancelCorrection() {
    correctionWork?.cancel()
    correctionWork = nil
    correctionWorkID = nil
    alternativeWork?.cancel()
    alternativeWork = nil
    alternativeWorkID = nil
  }

  private func emitPartial(id: UUID, text: String) {
    guard activeID == id else { return }
    onEvent?(.partial(id, text))
  }

  private func finish(_ id: UUID, event: CaptureRecordingEvent) {
    guard activeID == id else { return }
    activeID = nil
    stopMicrophone()
    work = nil
    onEvent?(event)
  }

  private func openMicrophone(id: UUID) async throws -> AsyncThrowingStream<Data, Error>? {
    let pair = AsyncThrowingStream<Data, Error>.makeStream(bufferingPolicy: .bufferingOldest(64))
    do {
      try startEngine(input: pair.continuation)
    } catch ASRFailure.audio {
      // Core Audio can briefly report an unusable input during a device handoff.
      try await Task.sleep(for: .milliseconds(150))
      guard activeID == id, !stopping else { return nil }
      try startEngine(input: pair.continuation)
    }
    input = pair.continuation
    microphoneMonitor = Task { [weak self] in
      await self?.monitorMicrophone(id: id, input: pair.continuation)
    }
    return pair.stream
  }

  private func startEngine(input: AsyncThrowingStream<Data, Error>.Continuation) throws {
    let engine = AVAudioEngine()
    let source = engine.inputNode
    let format = source.outputFormat(forBus: 0)
    let health = MicrophoneInputHealth()
    guard let tap = Self.makeMicrophoneTap(
      format: format, continuation: input, onPCM: { health.receivedPCM() })
    else {
      Self.logger.error("Microphone input format is unavailable")
      throw ASRFailure.audio
    }
    source.installTap(onBus: 0, bufferSize: 2048, format: format, block: tap)
    do { try engine.start() } catch {
      source.removeTap(onBus: 0)
      let details = error as NSError
      Self.logger.error("Microphone startup failed: \(details.domain, privacy: .public) [\(details.code)]")
      throw ASRFailure.audio
    }
    microphone = engine
    inputHealth = health
  }

  private func monitorMicrophone(id: UUID, input: AsyncThrowingStream<Data, Error>.Continuation) async {
    var recoveredWithoutFrames = false
    while !Task.isCancelled {
      do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
      guard activeID == id, !stopping, let microphone, let inputHealth else { return }
      let health = inputHealth.status()
      if health == .receiving { recoveredWithoutFrames = false }
      // Core Audio can stop the engine when the input format changes, even after start succeeded.
      guard !microphone.isRunning || health == .stalled else { continue }
      let reason = microphone.isRunning ? "no PCM frames" : "audio engine stopped"
      if !recoveredWithoutFrames {
        recoveredWithoutFrames = true
        Self.logger.notice("Reopening microphone: \(reason, privacy: .public)")
        stopEngine()
        do {
          try await Task.sleep(for: .milliseconds(150))
          guard activeID == id, !stopping else { return }
          try startEngine(input: input)
          continue
        } catch {
          guard !Task.isCancelled, activeID == id, !stopping else { return }
        }
      }
      Self.logger.error("Microphone recovery failed: \(reason, privacy: .public)")
      input.finish(throwing: ASRFailure.audio)
      stopMicrophone()
      return
    }
  }

  // AVAudioEngine delivers input on its audio queue, not on the main actor.
  nonisolated static func makeMicrophoneTap(
    format: AVAudioFormat, continuation: AsyncThrowingStream<Data, Error>.Continuation,
    onPCM: @escaping @Sendable () -> Void = {}
  ) -> (@Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void)? {
    guard format.sampleRate > 0, format.channelCount > 0,
      let converter = CapturePCMConverter(format)
    else { return nil }
    return { buffer, _ in
      guard let data = converter.convert(buffer) else {
        continuation.finish(throwing: ASRFailure.audio)
        return
      }
      guard !data.isEmpty else { return }
      onPCM()
      if case .dropped = continuation.yield(data) {
        continuation.finish(throwing: ASRFailure.bufferOverflow)
      }
    }
  }

  private func stopMicrophone() {
    microphoneMonitor?.cancel()
    microphoneMonitor = nil
    stopEngine()
    input?.finish()
    input = nil
  }

  private func stopEngine() {
    microphone?.inputNode.removeTap(onBus: 0)
    microphone?.stop()
    microphone = nil
    inputHealth = nil
  }

  private static func keychainQuery(service: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: "api-key",
    ]
  }

  private static func hasKey(service: String) -> Bool {
    let query = keychainQuery(service: service)
    return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
  }

  private static func readKey(service: String) -> String? {
    let query = keychainQuery(service: service).merging([kSecReturnData as String: true]) { _, new in new }
    var result: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
      let data = result as? Data
    else { return nil }
    return String(data: data, encoding: .utf8)
  }
}

struct VoiceVocabulary: Codable, Equatable {
  private(set) var words: [String]
  let enabled: Bool

  init(words: [String] = [], enabled: Bool = true) {
    var seen = Set<String>()
    self.words = words
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    self.enabled = enabled
  }

  static func load(from url: URL) -> Self {
    guard let data = try? Data(contentsOf: url) else { return Self() }
    let decoder = JSONDecoder()
    if let value = try? decoder.decode(Self.self, from: data) { return value }
    let legacy = (try? decoder.decode([String].self, from: data)) ?? []
    return Self(words: legacy)
  }

  var hotwords: [String] {
    var remaining = 100
    var seen = Set<String>()
    let presets = ["Pomelo", "Obsidian", "Todoist"]
    return (presets + (enabled ? words : [])).filter { word in
      let cost = word.unicodeScalars.count
      guard cost > 0, cost <= remaining, seen.insert(word.lowercased()).inserted else { return false }
      remaining -= cost
      return true
    }
  }
}

final class MicrophoneInputHealth: Sendable {
  enum Status: Equatable { case waiting, receiving, stalled }
  private let started: ContinuousClock.Instant
  private let lastPCM = Mutex<ContinuousClock.Instant?>(nil)

  init(at started: ContinuousClock.Instant = .now) { self.started = started }

  func receivedPCM(at time: ContinuousClock.Instant = .now) {
    lastPCM.withLock { $0 = time }
  }

  func status(at time: ContinuousClock.Instant = .now) -> Status {
    let lastPCM = lastPCM.withLock { $0 }
    if (lastPCM ?? started).duration(to: time) >= .milliseconds(1500) { return .stalled }
    return lastPCM == nil ? .waiting : .receiving
  }
}

private enum VoiceConfigurationError: LocalizedError {
  case keychain, missingKey
  var errorDescription: String? { L10n.text(self == .keychain ? "voice.keychain_failed" : "voice.configure") }
}

// The converter is owned by the serial audio tap and never used by the UI thread.
private final class CapturePCMConverter: @unchecked Sendable {
  private let converter: AVAudioConverter
  private let format: AVAudioFormat

  init?(_ input: AVAudioFormat) {
    guard let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true),
      let converter = AVAudioConverter(from: input, to: format)
    else { return nil }
    self.converter = converter
    self.format = format
  }

  func convert(_ input: AVAudioPCMBuffer) -> Data? {
    let size = AVAudioFrameCount(ceil(Double(input.frameLength) * format.sampleRate / input.format.sampleRate)) + 64
    guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: size) else { return nil }
    var supplied = false
    let result = converter.convert(to: output, error: nil) { _, status in
      status.pointee = supplied ? .noDataNow : .haveData
      defer { supplied = true }
      return supplied ? nil : input
    }
    guard result != .error, let samples = output.int16ChannelData?[0] else { return nil }
    return Data(bytes: samples, count: Int(output.frameLength) * MemoryLayout<Int16>.size)
  }
}

@MainActor
protocol ASRCredentialStore {
  func isConfigured(for provider: ASRProviderID) -> Bool
  func read(for provider: ASRProviderID) throws -> String?
  func save(_ key: String?, for provider: ASRProviderID) throws
}

extension ASRCredentialStore {
  func isConfigured(for provider: ASRProviderID) -> Bool {
    (try? read(for: provider)) != nil
  }
}

struct KeychainASRCredentialStore: ASRCredentialStore {
  func isConfigured(for provider: ASRProviderID) -> Bool {
    SecItemCopyMatching(query(provider) as CFDictionary, nil) == errSecSuccess
  }

  private func query(_ provider: ASRProviderID) -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: provider.keychainService, kSecAttrAccount as String: "api-key"]
  }
  func read(for provider: ASRProviderID) throws -> String? {
    var result: CFTypeRef?
    let request = query(provider).merging([kSecReturnData as String: true]) { _, new in new }
    let status = SecItemCopyMatching(request as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = result as? Data,
      let key = String(data: data, encoding: .utf8), !key.isEmpty else { throw VoiceConfigurationError.keychain }
    return key
  }
  func save(_ key: String?, for provider: ASRProviderID) throws {
    let request = query(provider)
    guard let key else {
      let status = SecItemDelete(request as CFDictionary)
      guard status == errSecSuccess || status == errSecItemNotFound else { throw VoiceConfigurationError.keychain }
      return
    }
    let attributes = [kSecValueData as String: Data(key.utf8)]
    let updated = SecItemUpdate(request as CFDictionary, attributes as CFDictionary)
    let status = updated == errSecItemNotFound
      ? SecItemAdd(request.merging(attributes) { _, new in new } as CFDictionary, nil) : updated
    guard status == errSecSuccess else { throw VoiceConfigurationError.keychain }
  }
}
