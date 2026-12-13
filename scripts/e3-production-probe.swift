import Foundation
import Darwin

@main
struct Probe {
  static func main() async throws {
    setbuf(stdout, nil)
    guard CommandLine.arguments.count == 2 else {
      throw NSError(domain: "usage: e3-production-probe <16-kHz-mono-pcm>", code: 64)
    }
    let audio = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    guard let qwenKey = readLine(), let elevenKey = readLine(), let sonnetKey = readLine() else {
      throw NSError(domain: "missing-key", code: 1)
    }
    let qwenAudio = AsyncThrowingStream<Data, Error>.makeStream()
    let elevenAudio = AsyncThrowingStream<Data, Error>.makeStream()
    let start = ProcessInfo.processInfo.systemUptime
    let qwen = Task { try await JSONRealtimeASR(backend: .qwen, key: qwenKey, region: .qwenSingapore)
      .transcribe(id: UUID(), hotwords: [], audio: qwenAudio.stream) { _ in } }
    let eleven = Task { try await JSONRealtimeASR(backend: .elevenlabs, key: elevenKey, region: .elevenlabs)
      .transcribe(id: UUID(), hotwords: [], audio: elevenAudio.stream) { _ in } }
    print("providers_started")
    for offset in stride(from: 0, to: audio.count, by: 3_200) {
      let end = min(audio.count, offset + 3_200)
      let frame = audio.subdata(in: offset..<end)
      qwenAudio.continuation.yield(frame)
      elevenAudio.continuation.yield(frame)
      try await Task.sleep(for: .milliseconds(100))
    }
    let stop = ProcessInfo.processInfo.systemUptime
    qwenAudio.continuation.finish()
    elevenAudio.continuation.finish()
    print("audio_stopped")
    let primary = try await qwen.value
    print("qwen_finished")
    let provisional = ProcessInfo.processInfo.systemUptime
    let alternative = try await eleven.value
    print("eleven_finished")
    let corrected = try await E3CorrectionClient().correct(primary: primary, alternative: alternative, key: sonnetKey)
    let final = ProcessInfo.processInfo.systemUptime
    print("audioS=\(audio.count/32_000) firstModelChars=\(primary.count) secondModelChars=\(alternative.count) finalChars=\(corrected.count)")
    print("stopToProvisionalMS=\(Int((provisional-stop)*1000)) stopToFinalMS=\(Int((final-stop)*1000)) totalMS=\(Int((final-start)*1000))")
  }
}
