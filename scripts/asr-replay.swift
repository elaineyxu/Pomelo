import Foundation
import Synchronization

@main
struct ASRReplay {
  struct Result: Encodable {
    var provider: String
    var model: String
    var text: String?
    var firstPartialMS: Double?
    var stopToFinalMS: Double?
    var inputMS: Double
    var error: String?
  }

  static func main() async throws {
    guard CommandLine.arguments.count >= 2 else {
      FileHandle.standardError.write(Data("Usage: asr-replay <16 kHz mono PCM file> [hotword ...]\n".utf8))
      exit(64)
    }
    let environment = ProcessInfo.processInfo.environment
    let providerName = environment["POMELO_ASR_PROVIDER"] ?? "volcengine"
    guard let provider = (providerName == "qwen" ? .qwenBeijing : ASRProviderID(rawValue: providerName)) else { exit(64) }
    let keyFile = provider == .qwen ? "qwen-beijing-api-key" : "\(provider.rawValue)-api-key"
    let keyURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/pomelo/\(keyFile)")
    let key = try (environment["POMELO_ASR_API_KEY"] ?? String(contentsOf: keyURL, encoding: .utf8)).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !key.isEmpty else { exit(78) }
    let pcm = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    guard !pcm.isEmpty, pcm.count % 2 == 0 else { exit(65) }
    let hotwords = Array(CommandLine.arguments.dropFirst(2))
    let pair = AsyncThrowingStream<Data, Error>.makeStream()
    let started = ContinuousClock.now
    let stopped = Mutex<ContinuousClock.Instant?>(nil)
    let first = Mutex<Double?>(nil)
    let producer = Task {
      for offset in stride(from: 0, to: pcm.count, by: VolcStreamingASR.frameBytes) {
        guard !Task.isCancelled else { break }
        let count = min(VolcStreamingASR.frameBytes, pcm.count - offset)
        pair.continuation.yield(pcm.subdata(in: offset..<(offset + count)))
        try? await Task.sleep(for: .microseconds(1_000_000 * count / 32_000))
      }
      stopped.withLock { $0 = .now }
      pair.continuation.finish()
    }
    defer { producer.cancel() }
    var result = Result(provider: provider.rawValue, model: provider.model, inputMS: Double(pcm.count) / 32)
    do {
      result.text = try await provider.makeProvider(key: key).transcribe(
        id: UUID(), hotwords: hotwords, audio: pair.stream
      ) { _ in
        first.withLock { if $0 == nil { $0 = milliseconds(started.duration(to: .now)) } }
      }
      if let stop = stopped.withLock({ $0 }) { result.stopToFinalMS = milliseconds(stop.duration(to: .now)) }
    } catch let failure as ASRFailure {
      result.error = String(describing: failure)
    } catch {
      let failure = error as NSError
      result.error = "\(failure.domain) \(failure.code)"
    }
    result.firstPartialMS = first.withLock { $0 }
    FileHandle.standardOutput.write(try JSONEncoder().encode(result))
    print()
  }

  static func milliseconds(_ duration: Duration) -> Double {
    let value = duration.components
    return Double(value.seconds) * 1_000 + Double(value.attoseconds) / 1e15
  }
}
