import Foundation
import Synchronization

enum ASRProviderID: String, Codable, CaseIterable, Identifiable, Sendable {
  case volcengine, deepgram, qwenBeijing, qwenSingapore, elevenlabs, soniox, openai, e3

  static let allCases: [Self] = [.volcengine, .deepgram, .qwenBeijing, .qwenSingapore, .elevenlabs, .soniox, .openai]
  static let selectable: [Self] = [.qwenBeijing, .qwenSingapore, .elevenlabs, .soniox]
  static let defaultProvider: Self = .qwenBeijing
  static let qwen: Self = .qwenBeijing

  var activeProvider: Self { Self.selectable.contains(self) ? self : Self.defaultProvider }
  var isRecommended: Bool { self == .qwenBeijing }

  init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    let name = try container.decode(String.self)
    guard let provider = name == "qwen" ? Self.qwenBeijing : Self(rawValue: name) else {
      throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown ASR provider")
    }
    self = provider
  }
  static func restored(from value: String?) -> Self {
    // Legacy ASR configurations remain in Keychain but new captures use the supported fusion path.
    .e3
  }

  var id: Self { self }

  var titleKey: String {
    switch self {
    case .volcengine: "voice.provider_volcengine"
    case .deepgram: "Deepgram"
    case .openai: "OpenAI"
    case .qwenBeijing: "voice.provider_qwen_beijing"
    case .qwenSingapore: "voice.provider_qwen_singapore"
    case .elevenlabs: "voice.provider_elevenlabs"
    case .soniox: "voice.provider_soniox"
    case .e3: "voice.provider_e3"
    }
  }

  var isQwen: Bool { self == .qwenBeijing || self == .qwenSingapore }

  var keychainService: String {
    let account: String
    switch self {
    case .volcengine: account = "Volcengine"
    case .deepgram: account = "Deepgram"
    case .openai: account = "OpenAI"
    case .qwenBeijing: account = "Qwen.Beijing"
    case .qwenSingapore: account = "Qwen.Singapore"
    case .elevenlabs: account = "ElevenLabs"
    case .soniox: account = "Soniox"
    case .e3: account = "Qwen.Singapore"
    }
    return "com.elaineyxu.Pomelo.\(account)"
  }

  var model: String {
    switch self {
    case .volcengine: "Doubao Streaming ASR 2.0"
    case .deepgram: DeepgramASRProvider.model
    case .elevenlabs: RealtimeASRBackend.elevenlabs.model
    case .qwenBeijing, .qwenSingapore, .e3: RealtimeASRBackend.qwen.model
    case .openai: RealtimeASRBackend.openai.model
    case .soniox: SonioxASR.model
    }
  }

  func makeProvider(key: String, viaOpenRouter: Bool = false) -> any StreamingASRProvider {
    switch self {
    case .volcengine: VolcASRProvider(key: key)
    case .deepgram: DeepgramASRProvider(key: key)
    case .openai: JSONRealtimeASR(backend: .openai, key: key)
    case .qwenBeijing, .qwenSingapore: JSONRealtimeASR(backend: .qwen, key: key, region: self)
    case .elevenlabs: JSONRealtimeASR(backend: .elevenlabs, key: key, region: self, viaOpenRouter: viaOpenRouter)
    case .soniox: SonioxASR(key: key)
    case .e3: JSONRealtimeASR(backend: .qwen, key: key, region: .qwenSingapore)
    }
  }

  func testConnection(key: String, viaOpenRouter: Bool = false) async throws {
    // 600 ms of generated silence checks the complete WebSocket exchange without opening the mic.
    let audio = AsyncThrowingStream<Data, Error> { continuation in
      for _ in 0..<6 { continuation.yield(Data(count: 3_200)) }
      continuation.finish()
    }
    _ = try await makeProvider(key: key, viaOpenRouter: viaOpenRouter).transcribe(id: UUID(), hotwords: [], audio: audio) { _ in }
  }
}

struct VoiceRecognitionPair: Equatable {
  // Keep the evaluated Pomelo pairing when all three services are configured.
  static let priority: [ASRProviderID] = [.qwenBeijing, .elevenlabs, .soniox]
  static let supported = priority + [.qwenSingapore]

  static func defaultQwenRegion(configured: Set<ASRProviderID>) -> ASRProviderID {
    if !configured.contains(.qwenBeijing), configured.contains(.qwenSingapore) { return .qwenSingapore }
    return .qwenBeijing
  }

  let primary: ASRProviderID
  let secondary: ASRProviderID

  init(primary: ASRProviderID, secondary: ASRProviderID) {
    self.primary = primary
    self.secondary = secondary
  }

  init?(configured: Set<ASRProviderID>, qwenRegion: ASRProviderID? = nil) {
    let region = qwenRegion ?? Self.defaultQwenRegion(configured: configured)
    let selected = [region, .elevenlabs, .soniox].filter { configured.contains($0) }
    guard selected.count >= 2 else { return nil }
    primary = selected[0]
    secondary = selected[1]
  }
}

struct SonioxASR: StreamingASRProvider {
  static let model = "stt-rt-v6"
  let key: String

  private struct Response: Decodable {
    struct Token: Decodable {
      let text: String
      let is_final: Bool
    }
    let tokens: [Token]?
    let finished: Bool?
    let error_code: UInt32?
  }

  func transcribe(id: UUID, hotwords: [String], audio: AsyncThrowingStream<Data, Error>,
    onPartial: @escaping @Sendable (String) async -> Void
  ) async throws -> String {
    var request = URLRequest(url: URL(string: "wss://stt-rt.soniox.com/transcribe-websocket")!, timeoutInterval: 15)
    request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    var configuration: [String: Any] = [
      "model": Self.model, "audio_format": "pcm_s16le", "sample_rate": 16_000,
      "num_channels": 1, "enable_endpoint_detection": false,
    ]
    if !hotwords.isEmpty { configuration["context"] = ["terms": hotwords] }
    let configurationText = String(decoding: try JSONSerialization.data(withJSONObject: configuration), as: UTF8.self)
    let session = URLSession(configuration: .ephemeral)
    let socket = session.webSocketTask(with: request)
    let started = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let stopping = Mutex(false)
    defer { session.invalidateAndCancel() }
    return try await withTaskCancellationHandler {
      try await withThrowingTaskGroup(of: String.self) { group in
        group.addTask {
          var input = audio.makeAsyncIterator()
          guard let first = try await input.next() else {
            try Task.checkCancellation()
            return ""
          }
          socket.resume()
          started.continuation.yield(())
          try await socket.send(.string(configurationText))
          try await socket.send(.data(first))
          while let chunk = try await input.next() {
            try Task.checkCancellation()
            if !chunk.isEmpty { try await socket.send(.data(chunk)) }
          }
          stopping.withLock { $0 = true }
          try await socket.send(.string(""))
          try await Task.sleep(for: .seconds(10))
          throw ASRFailure.timeout
        }
        group.addTask {
          var start = started.stream.makeAsyncIterator()
          guard await start.next() != nil else { throw CancellationError() }
          var final = ""
          while true {
            let response = try JSONDecoder().decode(Response.self, from: try await socket.receiveData())
            if let error = response.error_code { throw ASRFailure.provider(error) }
            var preview = ""
            for token in response.tokens ?? [] where token.text != "<end>" && token.text != "<fin>" {
              if token.is_final {
                final += token.text
              } else {
                preview += token.text
              }
            }
            if response.finished == true {
              guard stopping.withLock({ $0 }) else { throw ASRFailure.malformedResponse }
              return final
            }
            if !(final + preview).isEmpty { await onPartial(final + preview) }
          }
        }
        defer {
          group.cancelAll()
          socket.cancel(with: .goingAway, reason: nil)
          started.continuation.finish()
        }
        guard let result = try await group.next() else { throw ASRFailure.network }
        return result
      }
    } onCancel: {
      socket.cancel(with: .goingAway, reason: nil)
      started.continuation.finish()
    }
  }
}
