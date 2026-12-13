import Foundation
import Synchronization

struct DeepgramASRProvider: StreamingASRProvider {
  static let model = "nova-3"
  let key: String

  func request(hotwords: [String]) -> URLRequest {
    var url = URLComponents()
    url.scheme = "wss"
    url.host = "api.deepgram.com"
    url.path = "/v1/listen"
    var query = [
      URLQueryItem(name: "model", value: Self.model),
      URLQueryItem(name: "language", value: "multi"),
      URLQueryItem(name: "language_hint", value: "zh"),
      URLQueryItem(name: "language_hint", value: "en"),
      URLQueryItem(name: "encoding", value: "linear16"),
      URLQueryItem(name: "sample_rate", value: "16000"),
      URLQueryItem(name: "channels", value: "1"),
      URLQueryItem(name: "interim_results", value: "true"),
      URLQueryItem(name: "punctuate", value: "true"),
      URLQueryItem(name: "redact_usage", value: "true"),
    ]
    // Keep the request bounded for replay callers as well as the app's shared vocabulary budget.
    var remainingBytes = 480
    for term in hotwords where !term.isEmpty {
      let cost = term.utf8.count + 1
      guard cost <= remainingBytes else { continue }
      remainingBytes -= cost
      query.append(URLQueryItem(name: "keyterm", value: term))
    }
    // Deepgram accepts form-style query decoding, where an unescaped plus is a space.
    url.queryItems = query
    url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    var request = URLRequest(url: url.url!)
    request.timeoutInterval = 15
    request.setValue("Token \(key)", forHTTPHeaderField: "Authorization")
    return request
  }

  func transcribe(id: UUID, hotwords: [String], audio: AsyncThrowingStream<Data, Error>,
    onPartial: @escaping @Sendable (String) async -> Void
  ) async throws -> String {
    let session = URLSession(configuration: .ephemeral)
    let socket = session.webSocketTask(with: request(hotwords: hotwords))
    let ready = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let ending = Mutex(false)
    defer { session.invalidateAndCancel(); ready.continuation.finish() }

    return try await withTaskCancellationHandler {
      try await withThrowingTaskGroup(of: String.self) { group in
        group.addTask {
          var started = false
          for try await chunk in audio where !chunk.isEmpty {
            try Task.checkCancellation()
            if !started {
              socket.resume()
              ready.continuation.yield(())
              started = true
            }
            try await socket.send(.data(chunk))
          }
          try Task.checkCancellation()
          guard started else { return "" }
          ending.withLock { $0 = true }
          try await socket.send(.string(#"{"type":"CloseStream"}"#))
          try await Task.sleep(for: .seconds(10))
          throw ASRFailure.timeout
        }
        group.addTask {
          var readiness = ready.stream.makeAsyncIterator()
          guard await readiness.next() != nil else { return "" }
          var transcript = DeepgramTranscript()
          while true {
            let data: Data
            switch try await socket.receive() {
            case .data(let value): data = value
            case .string(let value): data = Data(value.utf8)
            @unknown default: throw ASRFailure.malformedResponse
            }
            switch try transcript.consume(data) {
            case .preview(let text): await onPartial(text)
            case .finished:
              guard ending.withLock({ $0 }) else { throw ASRFailure.network }
              return transcript.confirmed
            case nil: break
            }
          }
        }
        do {
          guard let result = try await group.next() else { throw ASRFailure.network }
          group.cancelAll()
          socket.cancel(with: .normalClosure, reason: nil)
          try Task.checkCancellation()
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

struct DeepgramTranscript {
  enum Update: Equatable {
    case preview(String), finished
  }

  private struct Message: Decodable {
    struct Channel: Decodable {
      struct Alternative: Decodable {
        let transcript: String
      }
      let alternatives: [Alternative]
    }
    let type: String
    let is_final: Bool?
    let channel: Channel?
  }

  private(set) var confirmed = ""

  mutating func consume(_ data: Data) throws -> Update? {
    guard let message = try? JSONDecoder().decode(Message.self, from: data) else {
      throw ASRFailure.malformedResponse
    }
    switch message.type {
    case "Results":
      guard let isFinal = message.is_final, let alternative = message.channel?.alternatives.first else {
        throw ASRFailure.malformedResponse
      }
      let segment = alternative.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
      let preview = [confirmed, segment].filter { !$0.isEmpty }.joined(separator: " ")
      if isFinal { confirmed = preview }
      return .preview(preview)
    case "Metadata": return .finished
    case "Error": throw ASRFailure.provider(0)
    default: return nil
    }
  }
}
