import Foundation
import Synchronization

enum RealtimeASRBackend: CaseIterable, Sendable {
  case elevenlabs, qwen

  var model: String {
    switch self {
    case .elevenlabs: "scribe_v3_live"
    case .qwen: "qwen3-asr-flash-realtime"
    }
  }

  static let openRouterScribe = "elevenlabs/scribe-v2-realtime"

  func request(key: String, hotwords: [String], region: ASRProviderID, viaOpenRouter: Bool = false) -> URLRequest {
    var endpoint: String
    var fields: [URLQueryItem]
    var header = "Authorization"
    var authorization = "Bearer \(key)"
    switch self {
    case .elevenlabs where viaOpenRouter:
      endpoint = "wss://openrouter.ai/api/alpha/realtime"
      fields = [.init(name: "model", value: Self.openRouterScribe),
        .init(name: "audio_format", value: "pcm_16000"),
        .init(name: "commit_strategy", value: "manual")]
    case .elevenlabs:
      endpoint = "wss://api.elevenlabs.io/v1/speech-to-text/realtime"
      fields = [.init(name: "model_id", value: model), .init(name: "audio_format", value: "pcm_16000"),
        .init(name: "commit_strategy", value: "manual"), .init(name: "multilang_mode", value: "true")]
      var remaining = 1000
      for term in hotwords.prefix(100) where !term.isEmpty {
        let cost = term.utf16.count
        guard cost <= remaining else { continue }
        remaining -= cost
        fields.append(.init(name: "keyterms", value: term))
      }
      header = "xi-api-key"
      authorization = key
    case .qwen:
      endpoint = region == .qwenSingapore
        ? "wss://dashscope-intl.aliyuncs.com/api-ws/v1/realtime"
        : "wss://dashscope.aliyuncs.com/api-ws/v1/realtime"
      fields = [.init(name: "model", value: model)]
    }
    var url = URLComponents(string: endpoint)!
    url.queryItems = fields
    url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    var request = URLRequest(url: url.url!, timeoutInterval: 15)
    request.setValue(authorization, forHTTPHeaderField: header)
    return request
  }

  func configuration(hotwords: [String]) -> [String: Any]? {
    switch self {
    case .elevenlabs: return nil
    case .qwen:
      var session: [String: Any] = [
        "input_audio_format": "pcm", "sample_rate": 16_000,
        "turn_detection": ["type": "server_vad", "threshold": 0.2, "silence_duration_ms": 800],
      ]
      if !hotwords.isEmpty {
        session["input_audio_transcription"] = ["corpus": ["text": hotwords.joined(separator: ", ")]]
      }
      return ["type": "session.update", "session": session]
    }
  }

  func audioEvent(_ data: Data) -> [String: Any] {
    if self == .elevenlabs {
      return ["message_type": "input_audio_chunk", "audio_base_64": data.base64EncodedString(),
        "sample_rate": 16_000, "commit": false]
    }
    return ["type": "input_audio_buffer.append", "audio": data.base64EncodedString()]
  }

  var finishEvent: [String: Any] {
    switch self {
    case .elevenlabs:
      ["message_type": "input_audio_chunk", "audio_base_64": "", "sample_rate": 16_000, "commit": true]
    case .qwen: ["type": "session.finish"]
    }
  }

  func encode(_ fields: [String: Any]) throws -> String {
    var message = fields
    if self == .qwen { message["event_id"] = UUID().uuidString }
    let bytes = try JSONSerialization.data(withJSONObject: message)
    return String(decoding: bytes, as: UTF8.self)
  }
}

struct JSONRealtimeASR: StreamingASRProvider {
  let backend: RealtimeASRBackend
  let key: String
  let region: ASRProviderID
  var viaOpenRouter = false

  func transcribe(id: UUID, hotwords: [String], audio: AsyncThrowingStream<Data, Error>,
    onPartial: @escaping @Sendable (String) async -> Void
  ) async throws -> String {
    let session = URLSession(configuration: .ephemeral)
    defer { session.invalidateAndCancel() }
    let socket = session.webSocketTask(with: backend.request(key: key, hotwords: hotwords, region: region, viaOpenRouter: viaOpenRouter))
    return try await run(socket: socket, hotwords: hotwords, audio: audio, onPartial: onPartial)
  }

  func run(socket: any RealtimeASRSocket, hotwords: [String], audio: AsyncThrowingStream<Data, Error>,
    onPartial: @escaping @Sendable (String) async -> Void
  ) async throws -> String {
    let started = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let ready = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let stopping = Mutex(false)
    defer { started.continuation.finish(); ready.continuation.finish() }
    return try await withTaskCancellationHandler {
      try await withThrowingTaskGroup(of: String.self) { group in
        group.addTask {
          var input = audio.makeAsyncIterator()
          var first: Data?
          while let chunk = try await input.next() {
            if !chunk.isEmpty { first = chunk; break }
          }
          try Task.checkCancellation()
          guard let first else { return "" }

          socket.resume()
          started.continuation.yield(())
          if let configuration = backend.configuration(hotwords: hotwords) {
            try await socket.sendText(backend.encode(configuration))
          }
          try await waitUntilReady(ready.stream)
          var chunk: Data? = first
          while let next = chunk {
            try Task.checkCancellation()
            if !next.isEmpty {
              guard next.count.isMultiple(of: 2) else { throw ASRFailure.audio }
              try await socket.sendText(backend.encode(backend.audioEvent(next)))
            }
            chunk = try await input.next()
          }
          try Task.checkCancellation()
          stopping.withLock { $0 = true }
          try await socket.sendText(backend.encode(backend.finishEvent))
          try await Task.sleep(for: .seconds(10))
          throw ASRFailure.timeout
        }
        group.addTask {
          var start = started.stream.makeAsyncIterator()
          guard await start.next() != nil else { throw CancellationError() }
          var transcript = JSONRealtimeTranscript(backend: backend)
          while true {
            let event = try await socket.receiveData()
            let update = try transcript.consume(event, stopping: stopping.withLock { $0 })
            switch update {
            case .ready: ready.continuation.yield(())
            case .preview(let text): await onPartial(text)
            case .finished(let text): return text
            case nil: break
            }
          }
        }
        do {
          guard let result = try await group.next() else { throw ASRFailure.network }
          group.cancelAll()
          socket.close(.normalClosure)
          try Task.checkCancellation()
          return result
        } catch {
          group.cancelAll()
          socket.close(.goingAway)
          throw error
        }
      }
    } onCancel: { socket.close(.goingAway) }
  }

  private func waitUntilReady(_ ready: AsyncStream<Void>) async throws {
    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask {
        var events = ready.makeAsyncIterator()
        guard await events.next() != nil else { throw CancellationError() }
      }
      group.addTask {
        try await Task.sleep(for: .seconds(10))
        throw ASRFailure.timeout
      }
      defer { group.cancelAll() }
      try await group.next()
    }
  }
}

/// A single full-duplex session, with no dependency on credentials in transcript tests.
protocol RealtimeASRSocket: Sendable {
  func resume()
  func sendText(_ text: String) async throws
  func receiveData() async throws -> Data
  func close(_ code: URLSessionWebSocketTask.CloseCode)
}

extension URLSessionWebSocketTask: RealtimeASRSocket {
  func sendText(_ text: String) async throws { try await send(.string(text)) }

  func receiveData() async throws -> Data {
    switch try await receive() {
    case .data(let value): return value
    case .string(let value): return Data(value.utf8)
    @unknown default: throw ASRFailure.malformedResponse
    }
  }

  func close(_ code: CloseCode) { cancel(with: code, reason: nil) }
}

struct JSONRealtimeTranscript {
  enum Update: Equatable {
    case ready, preview(String), finished(String)
  }

  private struct Event: Decodable {
    // Providers use different error payload shapes. Only the presence of one matters.
    struct ErrorMarker: Decodable {
      init(from decoder: Decoder) throws {}
    }
    let type: String?
    let message_type: String?
    let item_id: String?
    let text: String?
    let stash: String?
    let transcript: String?
    let error: ErrorMarker?
  }

  private struct Segment {
    let id: String
    var text = ""
    var final = false
  }

  let backend: RealtimeASRBackend
  private var segments: [Segment] = []
  private var elevenLabsCommitted = ""

  init(backend: RealtimeASRBackend) { self.backend = backend }

  mutating func consume(_ data: Data, stopping: Bool) throws -> Update? {
    guard let event = try? JSONDecoder().decode(Event.self, from: data),
      let type = event.type ?? event.message_type
    else { throw ASRFailure.malformedResponse }
    if type == "error" || type == "auth_error" || type == "quota_exceeded"
      || type == "conversation.item.input_audio_transcription.failed"
      || (backend == .elevenlabs && event.error != nil) { throw ASRFailure.provider(0) }

    switch backend {
    case .elevenlabs:
      switch type {
      case "session_started": return .ready
      case "partial_transcript":
        guard let text = event.text else { throw ASRFailure.malformedResponse }
        return .preview(join([elevenLabsCommitted, text]))
      case "committed_transcript":
        guard let text = event.text else { throw ASRFailure.malformedResponse }
        elevenLabsCommitted = join([elevenLabsCommitted, text])
        return stopping ? .finished(elevenLabsCommitted) : .preview(elevenLabsCommitted)
      default: return nil
      }
    case .qwen:
      switch type {
      case "session.updated": return .ready
      case "input_audio_buffer.committed":
        _ = try segmentIndex(event.item_id)
        return nil
      case "conversation.item.input_audio_transcription.text":
        let index = try segmentIndex(event.item_id)
        guard let text = event.text, let stash = event.stash else { throw ASRFailure.malformedResponse }
        if !segments[index].final { segments[index].text = text + stash }
        return .preview(joinedSegments)
      case "conversation.item.input_audio_transcription.completed":
        let index = try segmentIndex(event.item_id)
        guard let text = event.transcript else { throw ASRFailure.malformedResponse }
        segments[index].text = text
        segments[index].final = true
        return .preview(joinedSegments)
      case "session.finished":
        guard stopping, segments.allSatisfy(\.final) else { throw ASRFailure.network }
        return .finished(joinedSegments)
      default: return nil
      }
    }
  }

  private var joinedSegments: String {
    join(segments.map(\.text))
  }

  private func join(_ pieces: [String]) -> String {
    pieces.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }.joined(separator: " ")
  }

  private mutating func segmentIndex(_ itemID: String?) throws -> Int {
    guard let itemID, !itemID.isEmpty else { throw ASRFailure.malformedResponse }
    if let index = segments.firstIndex(where: { $0.id == itemID }) { return index }
    segments.append(Segment(id: itemID))
    return segments.count - 1
  }
}
