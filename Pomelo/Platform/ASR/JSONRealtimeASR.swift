import AVFoundation
import Foundation
import Synchronization

enum RealtimeASRBackend: CaseIterable, Sendable {
  case elevenlabs, qwen, openai

  var model: String {
    switch self {
    case .elevenlabs: "scribe_v3_live"
    case .qwen: "qwen3-asr-flash-realtime"
    case .openai: "gpt-live-transcribe"
    }
  }

  static let openRouterScribe = "elevenlabs/scribe-v2-realtime"

  func request(key: String, hotwords: [String], region: ASRProviderID, viaOpenRouter: Bool = false) -> URLRequest {
    request(key: key, hotwords: hotwords, qwenSingapore: region == .qwenSingapore, viaOpenRouter: viaOpenRouter)
  }

  func request(key: String, hotwords: [String], qwenSingapore: Bool = false, viaOpenRouter: Bool = false) -> URLRequest {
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
      endpoint = qwenSingapore
        ? "wss://dashscope-intl.aliyuncs.com/api-ws/v1/realtime"
        : "wss://dashscope.aliyuncs.com/api-ws/v1/realtime"
      fields = [.init(name: "model", value: model)]
    case .openai:
      endpoint = "wss://api.openai.com/v1/realtime"
      fields = [.init(name: "intent", value: "transcription")]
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
    case .openai:
      let keywords = hotwords.filter {
        !$0.isEmpty && $0.rangeOfCharacter(from: CharacterSet(charactersIn: "<>\n\r")) == nil
      }
      var transcription: [String: Any] = ["model": model, "languages": ["zh", "en"]]
      if !keywords.isEmpty { transcription["keywords"] = keywords }
      return ["type": "session.update", "session": [
        "type": "transcription", "audio": ["input": [
          "format": ["type": "audio/pcm", "rate": 24_000], "turn_detection": NSNull(),
          "transcription": transcription,
        ]],
      ]]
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
    case .openai: ["type": "input_audio_buffer.commit"]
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
  let qwenSingapore: Bool
  let viaOpenRouter: Bool

  init(backend: RealtimeASRBackend, key: String, qwenSingapore: Bool = false) {
    self.backend = backend
    self.key = key
    self.qwenSingapore = qwenSingapore
    self.viaOpenRouter = false
  }

  init(backend: RealtimeASRBackend, key: String, region: ASRProviderID, viaOpenRouter: Bool = false) {
    self.backend = backend
    self.key = key
    self.qwenSingapore = region == .qwenSingapore
    self.viaOpenRouter = viaOpenRouter
  }

  func transcribe(id: UUID, hotwords: [String], audio: AsyncThrowingStream<Data, Error>,
    onPartial: @escaping @Sendable (String) async -> Void
  ) async throws -> String {
    let session = URLSession(configuration: .ephemeral)
    defer { session.invalidateAndCancel() }
    let socket = session.webSocketTask(with: backend.request(key: key, hotwords: hotwords, qwenSingapore: qwenSingapore, viaOpenRouter: viaOpenRouter))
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
          let converter = backend == .openai ? try OpenAIPCMConverter() : nil
          var bytesSent = 0
          var chunk: Data? = first
          while let next = chunk {
            try Task.checkCancellation()
            if !next.isEmpty {
              guard next.count.isMultiple(of: 2) else { throw ASRFailure.audio }
              let pcm = try converter?.convert(next) ?? next
              if !pcm.isEmpty {
                try await socket.sendText(backend.encode(backend.audioEvent(pcm)))
                bytesSent += pcm.count
              }
            }
            chunk = try await input.next()
          }
          try Task.checkCancellation()
          if let converter {
            var tail = try converter.convert(nil)
            // Realtime needs at least 100 ms in a committed buffer.
            let padding = max(0, 4_800 - bytesSent - tail.count)
            if padding > 0 { tail.append(Data(repeating: 0, count: padding)) }
            if !tail.isEmpty { try await socket.sendText(backend.encode(backend.audioEvent(tail))) }
          }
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
            switch try transcript.consume(try await socket.receiveData(), stopping: stopping.withLock { $0 }) {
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
    let delta: String?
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
  private var openAICommit: String?
  private var elevenLabsCommitted = ""

  init(backend: RealtimeASRBackend) { self.backend = backend }

  mutating func consume(_ data: Data, stopping: Bool) throws -> Update? {
    guard let event = try? JSONDecoder().decode(Event.self, from: data),
      let type = event.type ?? event.message_type
    else { throw ASRFailure.malformedResponse }
    if type == "error" || type == "conversation.item.input_audio_transcription.failed"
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
    case .openai:
      switch type {
      case "session.updated", "transcription_session.updated": return .ready
      case "input_audio_buffer.committed":
        guard stopping, let item = event.item_id, !item.isEmpty else { throw ASRFailure.malformedResponse }
        openAICommit = item
        if let match = segments.first(where: { $0.id == item && $0.final }) { return .finished(match.text) }
        return nil
      case "conversation.item.input_audio_transcription.delta":
        let index = try segmentIndex(event.item_id)
        guard let delta = event.delta else { throw ASRFailure.malformedResponse }
        if !segments[index].final { segments[index].text += delta }
        return .preview(segments[index].text)
      case "conversation.item.input_audio_transcription.completed":
        let index = try segmentIndex(event.item_id)
        guard stopping, let text = event.transcript else { throw ASRFailure.malformedResponse }
        segments[index].final = true
        segments[index].text = text
        return openAICommit == event.item_id ? .finished(text) : nil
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

/// Convert the common 16 kHz input and preserve the resampler's state until the final flush.
private final class OpenAIPCMConverter {
  private let inputFormat: AVAudioFormat
  private let outputFormat: AVAudioFormat
  private let converter: AVAudioConverter

  init() throws {
    guard let input = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true),
      let output = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: true),
      let converter = AVAudioConverter(from: input, to: output)
    else { throw ASRFailure.audio }
    self.inputFormat = input
    self.outputFormat = output
    self.converter = converter
  }

  func convert(_ pcm: Data?) throws -> Data {
    let input: AVAudioPCMBuffer?
    if let pcm {
      let frames = AVAudioFrameCount(pcm.count / MemoryLayout<Int16>.size)
      guard let buffer = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: frames),
        let samples = buffer.int16ChannelData?[0] else { throw ASRFailure.audio }
      buffer.frameLength = frames
      pcm.copyBytes(to: UnsafeMutableRawBufferPointer(start: samples, count: pcm.count))
      input = buffer
    } else {
      input = nil
    }
    let capacity = AVAudioFrameCount(ceil(Double(input?.frameLength ?? 0) * 1.5)) + 256
    guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { throw ASRFailure.audio }
    var supplied = false
    var bytes = Data()
    while true {
      let result = converter.convert(to: output, error: nil) { _, status in
        guard let input else { status.pointee = .endOfStream; return nil }
        status.pointee = supplied ? .noDataNow : .haveData
        defer { supplied = true }
        return supplied ? nil : input
      }
      guard result != .error, let samples = output.int16ChannelData?[0] else { throw ASRFailure.audio }
      bytes.append(Data(bytes: samples, count: Int(output.frameLength) * MemoryLayout<Int16>.size))
      // A final flush can span several buffers, even when no input is left.
      if input != nil || result == .endOfStream || output.frameLength == 0 { return bytes }
    }
  }
}
