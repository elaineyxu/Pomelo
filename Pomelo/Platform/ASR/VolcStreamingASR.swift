import Foundation
import Synchronization
import zlib

enum ASRFailure: Error, Equatable {
  case malformedResponse, compression, network, timeout, audio, bufferOverflow
  case provider(UInt32)
}

enum VolcStreamingASR {
  static let frameBytes = 3_200 // 100 ms of 16 kHz, mono, signed 16-bit PCM.
  static let resourceID = "volc.seedasr.sauc.duration"

  static func request(key: String, id: UUID) -> URLRequest {
    var request = URLRequest(url: URL(string: "wss://openspeech.bytedance.com/api/v3/sauc/bigmodel_async")!)
    request.timeoutInterval = 15
    request.setValue(key, forHTTPHeaderField: "X-Api-Key")
    request.setValue(resourceID, forHTTPHeaderField: "X-Api-Resource-Id")
    request.setValue(id.uuidString, forHTTPHeaderField: "X-Api-Request-Id")
    return request
  }

  static func configuration(id: UUID, hotwords: [String]) throws -> Data {
    var options: [String: Any] = [
      "model_name": "bigmodel", "result_type": "full", "enable_nonstream": false,
      "enable_ddc": false, "enable_punc": true, "enable_itn": true,
    ]
    if !hotwords.isEmpty {
      let context = try JSONSerialization.data(withJSONObject: ["hotwords": hotwords.map { ["word": $0] }])
      options["corpus"] = ["context": String(decoding: context, as: UTF8.self)]
    }
    let payload = try JSONSerialization.data(withJSONObject: [
      "user": ["uid": id.uuidString],
      "audio": ["format": "pcm", "codec": "raw", "rate": 16000, "bits": 16, "channel": 1],
      "request": options,
    ])
    return try frame(typeAndFlags: 0x10, serialization: 0x10, payload: payload)
  }

  static func audio(_ pcm: Data, final: Bool) throws -> Data {
    try frame(typeAndFlags: final ? 0x22 : 0x20, serialization: 0, payload: pcm)
  }

  private static func frame(typeAndFlags: UInt8, serialization: UInt8, payload: Data) throws -> Data {
    let compressed = try gzip(payload, decode: false)
    var packet = Data([0x11, typeAndFlags, serialization | 1, 0])
    let size = UInt32(compressed.count)
    for shift in [24, 16, 8, 0] { packet.append(UInt8(truncatingIfNeeded: size >> shift)) }
    packet.append(compressed)
    return packet
  }

  struct Response: Equatable {
    let text: String?
    let isFinal: Bool
  }

  static func response(_ packet: Data) throws -> Response {
    let bytes = [UInt8](packet)
    guard bytes.count >= 4, bytes[0] >> 4 == 1 else { throw ASRFailure.malformedResponse }
    let type = bytes[1] >> 4
    let flags = bytes[1] & 0x0f
    var offset = Int(bytes[0] & 0x0f) * 4
    guard offset >= 4, offset <= bytes.count else { throw ASRFailure.malformedResponse }
    func readWord() throws -> UInt32 {
      guard bytes.count - offset >= 4 else { throw ASRFailure.malformedResponse }
      defer { offset += 4 }
      return bytes[offset..<(offset + 4)].reduce(0) { ($0 << 8) | UInt32($1) }
    }
    if type == 0x0f { throw ASRFailure.provider(try readWord()) }
    guard type == 9 else { throw ASRFailure.malformedResponse }
    if flags & 1 != 0 { _ = try readWord() }
    let size = Int(try readWord())
    guard bytes.count - offset == size else { throw ASRFailure.malformedResponse }
    let final = flags & 0x06 != 0
    if size == 0 { return Response(text: nil, isFinal: final) }
    let payload = Data(bytes[offset...])
    let json: Data
    switch bytes[2] & 0x0f {
    case 0: json = payload
    case 1: json = try gzip(payload, decode: true)
    default: throw ASRFailure.malformedResponse
    }
    guard let value = try JSONSerialization.jsonObject(with: json) as? [String: Any] else {
      throw ASRFailure.malformedResponse
    }
    if let code = value["code"] as? UInt32, code != 0, code != 10_000_000 {
      throw ASRFailure.provider(code)
    }
    let body = (value["payload_msg"] as? [String: Any]) ?? value
    let result = body["result"]
    let text = (result as? [String: Any])?["text"] as? String
      ?? (result as? [[String: Any]])?.last?["text"] as? String
    return Response(text: text, isFinal: final || value["is_last_package"] as? Bool == true)
  }

  private static func gzip(_ data: Data, decode: Bool) throws -> Data {
    var stream = z_stream()
    let windowBits: Int32 = 15 + 16
    let size = Int32(MemoryLayout<z_stream>.size)
    let version = zlibVersion()
    let status = decode
      ? inflateInit2_(&stream, windowBits, version, size)
      : deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, windowBits, 8, Z_DEFAULT_STRATEGY, version, size)
    guard status == Z_OK else { throw ASRFailure.compression }
    defer { if decode { inflateEnd(&stream) } else { deflateEnd(&stream) } }

    return try data.withUnsafeBytes { input in
      stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: UInt8.self).baseAddress)
      stream.avail_in = UInt32(input.count)
      var result = Data()
      var buffer = [UInt8](repeating: 0, count: 16_384)
      while true {
        let status = buffer.withUnsafeMutableBufferPointer { output in
          stream.next_out = output.baseAddress
          stream.avail_out = UInt32(output.count)
          return decode ? inflate(&stream, Z_NO_FLUSH) : deflate(&stream, Z_FINISH)
        }
        result.append(contentsOf: buffer.prefix(buffer.count - Int(stream.avail_out)))
        guard result.count <= 4_194_304 else { throw ASRFailure.compression }
        if status == Z_STREAM_END { return result }
        guard status == Z_OK else { throw ASRFailure.compression }
      }
    }
  }
}

protocol StreamingASRProvider: Sendable {
  func transcribe(
    id: UUID, hotwords: [String], audio: AsyncThrowingStream<Data, Error>,
    onPartial: @escaping @Sendable (String) async -> Void
  ) async throws -> String
}

struct VolcASRProvider: StreamingASRProvider {
  let key: String

  func transcribe(
    id: UUID, hotwords: [String], audio: AsyncThrowingStream<Data, Error>,
    onPartial: @escaping @Sendable (String) async -> Void
  ) async throws -> String {
    let session = URLSession(configuration: .ephemeral)
    let socket = session.webSocketTask(with: VolcStreamingASR.request(key: key, id: id))
    let ending = Mutex(false)
    let ready = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    socket.maximumMessageSize = 4_194_304
    defer { session.invalidateAndCancel() }

    return try await withTaskCancellationHandler {
      try await withThrowingTaskGroup(of: String.self) { group in
        group.addTask {
          var source = audio.makeAsyncIterator()
          guard let firstAudio = try await source.next() else {
            try Task.checkCancellation()
            return ""
          }
          try Task.checkCancellation()
          // Keep the WebSocket suspended until we have audio to send.
          socket.resume()
          try await socket.send(.data(VolcStreamingASR.configuration(id: id, hotwords: hotwords)))
          ready.continuation.yield(())
          ready.continuation.finish()
          var pending = firstAudio
          while true {
            while pending.count > VolcStreamingASR.frameBytes {
              let frame = pending.prefix(VolcStreamingASR.frameBytes)
              try await socket.send(.data(VolcStreamingASR.audio(frame, final: false)))
              pending.removeFirst(frame.count)
            }
            guard let chunk = try await source.next() else { break }
            pending.append(chunk)
          }
          ending.withLock { $0 = true }
          try await socket.send(.data(VolcStreamingASR.audio(pending, final: true)))
          try await Task.sleep(for: .seconds(10))
          throw ASRFailure.timeout
        }
        group.addTask {
          var readiness = ready.stream.makeAsyncIterator()
          guard await readiness.next() != nil else { throw CancellationError() }
          var latest = ""
          while !Task.isCancelled {
            guard case .data(let data) = try await socket.receive() else {
              throw ASRFailure.malformedResponse
            }
            let response = try VolcStreamingASR.response(data)
            if let text = response.text, !text.isEmpty, text != latest {
              latest = text
              if !response.isFinal || !ending.withLock({ $0 }) { await onPartial(text) }
            }
            if response.isFinal && ending.withLock({ $0 }) { return response.text ?? latest }
          }
          throw CancellationError()
        }
        do {
          guard let result = try await group.next() else { throw ASRFailure.network }
          group.cancelAll()
          socket.cancel(with: .normalClosure, reason: nil)
          return result
        } catch {
          group.cancelAll()
          socket.cancel(with: .goingAway, reason: nil)
          throw error
        }
      }
    } onCancel: {
      socket.cancel(with: .goingAway, reason: nil)
    }
  }
}

/// Stable identities shared by Settings, live capture and offline replay.
enum ASRProviderID: String, Codable, CaseIterable, Sendable {
  case volcengine, deepgram, elevenlabs, qwen, qwenSingapore, openai, soniox

  static let defaultProvider: Self = .qwen
  static let selectable: [Self] = [.qwen, .qwenSingapore, .elevenlabs, .soniox]
  var isRecommended: Bool { self == .qwen }
  var activeProvider: Self { Self.selectable.contains(self) ? self : Self.defaultProvider }

  var model: String {
    switch self {
    case .volcengine: "Doubao Streaming ASR 2.0"
    case .deepgram: DeepgramASRProvider.model
    case .elevenlabs: RealtimeASRBackend.elevenlabs.model
    case .qwen, .qwenSingapore: RealtimeASRBackend.qwen.model
    case .openai: RealtimeASRBackend.openai.model
    case .soniox: "stt-rt-v6"
    }
  }
  var keychainService: String {
    switch self {
    case .volcengine: "com.elaineyxu.Pomelo.Volcengine"
    case .deepgram: "com.elaineyxu.Pomelo.Deepgram"
    case .elevenlabs: "com.elaineyxu.Pomelo.ElevenLabs"
    case .qwen: "com.elaineyxu.Pomelo.Qwen.Beijing"
    case .qwenSingapore: "com.elaineyxu.Pomelo.Qwen.Singapore"
    case .openai: "com.elaineyxu.Pomelo.OpenAI"
    case .soniox: "com.elaineyxu.Pomelo.Soniox"
    }
  }
  func makeProvider(key: String) -> any StreamingASRProvider {
    switch self {
    case .volcengine: VolcASRProvider(key: key)
    case .deepgram: DeepgramASRProvider(key: key)
    case .elevenlabs: JSONRealtimeASR(backend: .elevenlabs, key: key)
    case .qwen: JSONRealtimeASR(backend: .qwen, key: key)
    case .qwenSingapore: JSONRealtimeASR(backend: .qwen, key: key, qwenSingapore: true)
    case .openai: JSONRealtimeASR(backend: .openai, key: key)
    case .soniox: SonioxASRProvider(key: key)
    }
  }
}

struct SonioxTranscript {
  private(set) var confirmed = ""
  mutating func consume(_ data: Data) throws -> (preview: String, finished: Bool) {
    guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw ASRFailure.malformedResponse
    }
    if let code = object["error_code"] as? UInt32 { throw ASRFailure.provider(code) }
    var provisional = ""
    for token in object["tokens"] as? [[String: Any]] ?? [] {
      guard let text = token["text"] as? String, let final = token["is_final"] as? Bool else {
        throw ASRFailure.malformedResponse
      }
      if text == "<end>" || text == "<fin>" { continue }
      if final { confirmed += text } else { provisional += text }
    }
    return (confirmed + provisional, object["finished"] as? Bool == true)
  }
}

struct SonioxASRProvider: StreamingASRProvider {
  let key: String
  func transcribe(id: UUID, hotwords: [String], audio: AsyncThrowingStream<Data, Error>,
    onPartial: @escaping @Sendable (String) async -> Void
  ) async throws -> String {
    let session = URLSession(configuration: .ephemeral)
    var request = URLRequest(url: URL(string: "wss://stt-rt.soniox.com/transcribe-websocket")!)
    request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    request.timeoutInterval = 15
    let socket = session.webSocketTask(with: request)
    let ready = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let ending = Mutex(false)
    defer { session.invalidateAndCancel(); ready.continuation.finish() }
    return try await withTaskCancellationHandler {
      try await withThrowingTaskGroup(of: String.self) { group in
        group.addTask {
          defer { ready.continuation.finish() }
          var source = audio.makeAsyncIterator()
          guard let first = try await source.next() else { return "" }
          try Task.checkCancellation()
          socket.resume()
          var config: [String: Any] = ["model": "stt-rt-v6", "audio_format": "pcm_s16le",
            "sample_rate": 16000, "num_channels": 1, "enable_endpoint_detection": false]
          if !hotwords.isEmpty { config["context"] = ["terms": hotwords] }
          let data = try JSONSerialization.data(withJSONObject: config)
          try await socket.send(.string(String(decoding: data, as: UTF8.self)))
          ready.continuation.yield(())
          try await socket.send(.data(first))
          while let chunk = try await source.next() {
            try Task.checkCancellation()
            try await socket.send(.data(chunk))
          }
          ending.withLock { $0 = true }
          try await socket.send(.string(""))
          try await Task.sleep(for: .seconds(10))
          throw ASRFailure.timeout
        }
        group.addTask {
          var readiness = ready.stream.makeAsyncIterator()
          guard await readiness.next() != nil else { throw CancellationError() }
          var transcript = SonioxTranscript()
          while true {
            let message = try await socket.receive()
            let data: Data
            switch message {
            case .data(let value): data = value
            case .string(let value): data = Data(value.utf8)
            @unknown default: throw ASRFailure.malformedResponse
            }
            let result = try transcript.consume(data)
            if !result.preview.isEmpty { await onPartial(result.preview) }
            if result.finished {
              guard ending.withLock({ $0 }) else { throw ASRFailure.network }
              return transcript.confirmed
            }
          }
        }
        do {
          guard let result = try await group.next() else { throw ASRFailure.network }
          group.cancelAll()
          socket.cancel(with: .normalClosure, reason: nil)
          return result
        } catch {
          group.cancelAll()
          socket.cancel(with: .goingAway, reason: nil)
          throw error
        }
      }
    } onCancel: { socket.cancel(with: .goingAway, reason: nil) }
  }
}
