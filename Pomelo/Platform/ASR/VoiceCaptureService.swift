import AVFoundation
import Foundation
import Combine
import OSLog
import Security
import Synchronization

@MainActor
final class VoiceCaptureService: ObservableObject, CaptureRecordingAdapter {
  var onEvent: ((CaptureRecordingEvent) -> Void)?
  private let vocabularyURL: URL
  private let replacementsURL: URL
  private var apiKey: String?
  private let credentials: any ASRCredentialStore
  @Published private(set) var configurationError = false
  private(set) var vocabulary: VoiceVocabulary
  private(set) var replacements: [VoiceTextReplacement]
  private var activeID: UUID?
  private var work: Task<Void, Never>?
  private var microphone: AVAudioEngine?
  private var inputHealth: MicrophoneInputHealth?
  private var microphoneMonitor: Task<Void, Never>?
  private var input: AsyncThrowingStream<Data, Error>.Continuation?
  private var stopping = false
  private let configurationURL: URL
  @Published private(set) var providerID = ASRProviderID.defaultProvider
  @Published private(set) var credentialError = false
  private static let logger = Logger(subsystem: "com.elaineyxu.Pomelo", category: "VoiceCapture")

  init(root: URL, credentials: any ASRCredentialStore = KeychainASRCredentialStore()) {
    self.credentials = credentials
    configurationURL = root.appendingPathComponent("asr-provider.json")
    vocabularyURL = root.appendingPathComponent("voice-vocabulary.json")
    replacementsURL = root.appendingPathComponent("voice-replacements.json")
    vocabulary = VoiceVocabulary.load(from: vocabularyURL)
    replacements = (try? JSONDecoder().decode(
      [VoiceTextReplacement].self, from: Data(contentsOf: replacementsURL))) ?? []
    if FileManager.default.fileExists(atPath: configurationURL.path) {
      do { providerID = try JSONDecoder().decode(ASRProviderID.self, from: Data(contentsOf: configurationURL)).activeProvider }
      catch { configurationError = true }
    }
    reloadKey()
  }

  var availability: CaptureVoiceAvailability { apiKey == nil || configurationError || credentialError ? .needsConfiguration : .ready }

  func verifyConnection() async throws {
    guard !configurationError else { throw VoiceConfigurationError.configuration }
    guard !credentialError else { throw VoiceConfigurationError.keychain }
    guard let apiKey else { throw VoiceConfigurationError.missingKey }
    let provider = providerID.makeProvider(key: apiKey)
    _ = try await provider.transcribe(id: UUID(), hotwords: [], audio: Self.connectionProbe(for: providerID)) { _ in }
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

  func selectProvider(_ provider: ASRProviderID) throws {
    guard ASRProviderID.selectable.contains(provider) else { throw VoiceConfigurationError.configuration }
    try CaptureAtomicFile.write(provider, to: configurationURL)
    providerID = provider
    configurationError = false
    reloadKey()
  }

  func saveKey(_ value: String) throws {
    let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
    try credentials.save(key.isEmpty ? nil : key, for: providerID)
    apiKey = key.isEmpty ? nil : key
    credentialError = false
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
    guard !configurationError else { throw VoiceConfigurationError.configuration }
    guard !credentialError else { throw VoiceConfigurationError.keychain }
    guard let apiKey else { throw VoiceConfigurationError.missingKey }
    guard activeID == nil else { return }
    activeID = id
    stopping = false
    let selectedProvider = providerID
    let provider = selectedProvider.makeProvider(key: apiKey)
    let hotwords = selectedProvider == .elevenlabs && (!vocabulary.enabled || vocabulary.words.isEmpty)
      ? [] : vocabulary.hotwords
    let replacements = replacements
    let previous = work
    work = Task { [weak self] in
      guard let self else { return }
      // A discarded request may still be closing its socket.
      await previous?.value
      guard self.activeID == id && !Task.isCancelled else { return }
      let allowed = await AVCaptureDevice.requestAccess(for: .audio)
      guard self.activeID == id && !Task.isCancelled else { return }
      guard allowed else {
        self.finish(id, event: .failed(id, L10n.text("voice.permission")))
        return
      }
      if self.stopping {
        self.finish(id, event: .final(id, ""))
        return
      }
      do {
        guard let stream = try await self.openMicrophone(id: id) else {
          self.finish(id, event: .final(id, ""))
          return
        }
        guard self.activeID == id && !Task.isCancelled else { return }
        self.onEvent?(.started(id))
        let text = try await provider.transcribe(id: id, hotwords: hotwords, audio: stream) { [weak self] text in
          await self?.emitPartial(id: id, text: text)
        }
        guard self.activeID == id else { return }
        guard self.stopping else { throw ASRFailure.network }
        let output = VoiceTextReplacement.apply(replacements, to: text)
        self.finish(id, event: .final(id, output))
      } catch {
        guard self.activeID == id && !Task.isCancelled else { return }
        let details = error as NSError
        let failure = (error as? ASRFailure).map { String(describing: $0) } ?? details.domain
        Self.logger.error("\(selectedProvider.rawValue, privacy: .public) session \(id.uuidString, privacy: .public) failed: \(failure, privacy: .public) [\(details.code)]")
        let key: String
        switch error as? ASRFailure {
        case .audio: key = "voice.device"
        case .timeout: key = "voice.timeout"
        case .malformedResponse: key = "voice.unexpected_response"
        case .provider: key = "voice.provider_error"
        default: key = "voice.connection_failed"
        }
        self.finish(id, event: .failed(id, L10n.text(key)))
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

  private func reloadKey() {
    do { apiKey = try credentials.read(for: providerID); credentialError = false }
    catch { apiKey = nil; credentialError = true }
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
  case keychain, missingKey, configuration
  var errorDescription: String? { L10n.text(self == .configuration ? "settings.configuration_failed" : self == .keychain ? "voice.keychain_failed" : "voice.configure") }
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
  func read(for provider: ASRProviderID) throws -> String?
  func save(_ key: String?, for provider: ASRProviderID) throws
}

struct KeychainASRCredentialStore: ASRCredentialStore {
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
