import AVFoundation
import Foundation
import OSLog
import Security

@MainActor
final class VoiceCaptureService: CaptureRecordingAdapter {
  var onEvent: ((CaptureRecordingEvent) -> Void)?
  private let vocabularyURL: URL
  private var apiKey: String?
  private(set) var vocabulary: [String]
  private var activeID: UUID?
  private var work: Task<Void, Never>?
  private var microphone: AVAudioEngine?
  private var input: AsyncThrowingStream<Data, Error>.Continuation?
  private var stopping = false
  private static let keychainService = "com.elaineyxu.Pomelo.Volcengine"
  private static let logger = Logger(subsystem: "com.elaineyxu.Pomelo", category: "VoiceCapture")

  init(root: URL) {
    vocabularyURL = root.appendingPathComponent("voice-vocabulary.json")
    vocabulary = (try? JSONDecoder().decode([String].self, from: Data(contentsOf: vocabularyURL))) ?? []
    apiKey = Self.readKey()
  }

  var availability: CaptureVoiceAvailability { apiKey == nil ? .needsConfiguration : .ready }

  func saveKey(_ value: String) throws {
    let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
    let query = Self.keychainQuery
    let status: OSStatus
    if key.isEmpty {
      status = SecItemDelete(query as CFDictionary)
      guard status == errSecSuccess || status == errSecItemNotFound else { throw VoiceConfigurationError.keychain }
      apiKey = nil
    } else {
      let data = Data(key.utf8)
      let attributes = [kSecValueData as String: data]
      let updated = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
      status = updated == errSecItemNotFound
        ? SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
        : updated
      guard status == errSecSuccess else { throw VoiceConfigurationError.keychain }
      apiKey = key
    }
  }

  func saveVocabulary(_ lines: String) throws {
    var seen = Set<String>()
    let words = lines.components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    try FileManager.default.createDirectory(at: vocabularyURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(words).write(to: vocabularyURL, options: .atomic)
    vocabulary = words
  }

  static func hotwords(_ personal: [String]) -> [String] {
    var remaining = 100
    var seen = Set<String>()
    return (personal + ["Pomelo", "Obsidian", "Todoist"]).filter { word in
      let cost = word.unicodeScalars.count
      guard cost > 0, cost <= remaining, seen.insert(word.lowercased()).inserted else { return false }
      remaining -= cost
      return true
    }
  }

  func start(id: UUID, mode: CaptureRecordingMode) throws {
    guard let apiKey else { throw VoiceConfigurationError.missingKey }
    guard activeID == nil else { return }
    activeID = id
    stopping = false
    let provider: any StreamingASRProvider = VolcASRProvider(key: apiKey)
    let hotwords = Self.hotwords(vocabulary)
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
        self.finish(id, event: .final(id, text))
      } catch {
        guard self.activeID == id && !Task.isCancelled else { return }
        let details = error as NSError
        let failure = (error as? ASRFailure).map { String(describing: $0) } ?? details.domain
        Self.logger.error("Session \(id.uuidString, privacy: .public) failed: \(failure, privacy: .public) [\(details.code)]")
        let key: String
        switch error as? ASRFailure {
        case .audio: key = "voice.device"
        case .timeout: key = "voice.timeout"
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
    do {
      return try startMicrophone()
    } catch ASRFailure.audio {
      // Core Audio can briefly report an unusable input during a device handoff.
      try await Task.sleep(for: .milliseconds(150))
      guard activeID == id, !stopping else { return nil }
      return try startMicrophone()
    }
  }

  private func startMicrophone() throws -> AsyncThrowingStream<Data, Error> {
    let engine = AVAudioEngine()
    let source = engine.inputNode
    let format = source.outputFormat(forBus: 0)
    let pair = AsyncThrowingStream<Data, Error>.makeStream(bufferingPolicy: .bufferingOldest(64))
    let continuation = pair.continuation
    guard let tap = Self.makeMicrophoneTap(format: format, continuation: continuation) else {
      Self.logger.error("Microphone input format is unavailable")
      throw ASRFailure.audio
    }
    source.installTap(onBus: 0, bufferSize: 2048, format: format, block: tap)
    do { try engine.start() } catch {
      source.removeTap(onBus: 0)
      continuation.finish()
      let details = error as NSError
      Self.logger.error("Microphone startup failed: \(details.domain, privacy: .public) [\(details.code)]")
      throw ASRFailure.audio
    }
    microphone = engine
    input = continuation
    return pair.stream
  }

  // AVAudioEngine delivers input on its audio queue, not on the main actor.
  nonisolated static func makeMicrophoneTap(
    format: AVAudioFormat, continuation: AsyncThrowingStream<Data, Error>.Continuation
  ) -> (@Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void)? {
    guard format.sampleRate > 0, format.channelCount > 0,
      let converter = CapturePCMConverter(format)
    else { return nil }
    return { buffer, _ in
      guard let data = converter.convert(buffer) else {
        continuation.finish(throwing: ASRFailure.audio)
        return
      }
      if !data.isEmpty, case .dropped = continuation.yield(data) {
        continuation.finish(throwing: ASRFailure.bufferOverflow)
      }
    }
  }

  private func stopMicrophone() {
    microphone?.inputNode.removeTap(onBus: 0)
    microphone?.stop()
    microphone = nil
    input?.finish()
    input = nil
  }

  private static var keychainQuery: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainService,
      kSecAttrAccount as String: "api-key",
    ]
  }

  private static func readKey() -> String? {
    let query = keychainQuery.merging([kSecReturnData as String: true]) { _, new in new }
    var result: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
      let data = result as? Data
    else { return nil }
    return String(data: data, encoding: .utf8)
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
