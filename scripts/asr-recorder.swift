import AVFoundation
import Darwin
import SwiftUI

private struct Prompt: Identifiable {
    let id: String
    let scenario: String
    let instructions: String
    let text: String

    static func read(from url: URL, prefix: String, expectedCount: Int) throws -> [Prompt] {
        let markdown = try String(contentsOf: url, encoding: .utf8)
        let rows = try markdown.split(separator: "\n").filter { $0.hasPrefix("| \(prefix)-") }.map { line in
            let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            guard cells.count == 5,
                  cells[0].range(of: #"^[A-Z]-[A-Z]+-[0-9]{2}$"#, options: .regularExpression) != nil,
                  cells.dropFirst().allSatisfy({ !$0.isEmpty }) else {
                throw RecorderError.invalidPrompts
            }
            return Prompt(id: cells[0], scenario: cells[1], instructions: cells[2], text: cells[3].replacingOccurrences(of: "<br>", with: "\n"))
        }
        guard expectedCount > 0, rows.count == expectedCount, Set(rows.map(\.id)).count == rows.count else {
            throw RecorderError.invalidPrompts
        }
        return rows
    }
}

private enum RecorderError: LocalizedError {
    case invalidPrompts
    case emptyRecording
    case cannotRecord

    var errorDescription: String? {
        switch self {
        case .invalidPrompts: "找不到完整的录音稿。"
        case .emptyRecording: "录音文件没有音频，请重录。"
        case .cannotRecord: "麦克风未能开始录音，请检查系统输入设备。"
        }
    }
}

private struct RecordingStore {
    let root: URL

    func directory(for speaker: Int) -> URL {
        root.appendingPathComponent(String(format: "speaker-%02d", speaker), isDirectory: true)
    }

    func recording(_ prompt: Prompt, speaker: Int) -> URL {
        directory(for: speaker).appendingPathComponent("\(prompt.id).wav")
    }

    func temporaryRecording(speaker: Int) throws -> URL {
        let directory = directory(for: speaker)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(".recording-\(UUID().uuidString).wav")
    }

    func complete(_ temporary: URL, as destination: URL) throws {
        let audio = try AVAudioFile(forReading: temporary)
        guard audio.length > 0 else { throw RecorderError.emptyRecording }
        // Both paths are in the same directory. Rename replaces an old take atomically.
        guard rename(temporary.path, destination.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    func completed(_ prompts: [Prompt], speaker: Int) -> Set<Prompt.ID> {
        Set(prompts.filter { FileManager.default.fileExists(atPath: recording($0, speaker: speaker).path) }.map(\.id))
    }
}

@MainActor
private final class Recorder: ObservableObject {
    @Published var selection = 0
    @Published var speaker = 1
    @Published private(set) var completed: Set<Prompt.ID> = []
    @Published private(set) var started: Date?
    @Published private(set) var waitingForPermission = false
    @Published private(set) var status = ""
    @Published private(set) var failure: String?

    let prompts: [Prompt]
    private let store: RecordingStore
    private var audioRecorder: AVAudioRecorder?
    private var audioPlayer: AVAudioPlayer?
    private var pending: URL?

    init(prompts: [Prompt], store: RecordingStore) {
        self.prompts = prompts
        self.store = store
        resume()
    }

    var prompt: Prompt { prompts[selection] }
    var folder: URL { store.directory(for: speaker) }
    var hasTake: Bool { completed.contains(prompt.id) }
    var isRecording: Bool { started != nil }

    func resume() {
        completed = store.completed(prompts, speaker: speaker)
        selection = prompts.firstIndex { !completed.contains($0.id) } ?? prompts.count - 1
        failure = nil
        status = completed.count == prompts.count ? "录完了" : ""
    }

    func select(_ index: Int) {
        audioPlayer?.stop()
        failure = nil
        selection = index
    }

    func toggleRecording() {
        if isRecording {
            stop()
            return
        }
        guard !waitingForPermission else { return }
        audioPlayer?.stop()
        failure = nil
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            start()
        case .notDetermined:
            waitingForPermission = true
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                Task { @MainActor in
                    guard let self, self.waitingForPermission else { return }
                    self.waitingForPermission = false
                    if granted { self.start() } else { self.permissionDenied() }
                }
            }
        default:
            permissionDenied()
        }
    }

    func close() {
        waitingForPermission = false
        audioPlayer?.stop()
        if isRecording { stop() }
    }

    func play(_ prompt: Prompt) {
        do {
            audioPlayer?.stop()
            audioPlayer = try AVAudioPlayer(contentsOf: store.recording(prompt, speaker: speaker))
            audioPlayer?.play()
            failure = nil
        } catch {
            failure = "无法播放。\(error.localizedDescription)"
        }
    }

    func reveal() {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(folder)
        } catch {
            failure = "无法打开录音文件夹。\(error.localizedDescription)"
        }
    }

    private func start() {
        do {
            let url = try store.temporaryRecording(speaker: speaker)
            pending = url
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
            ]
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            guard recorder.record() else { throw RecorderError.cannotRecord }
            audioRecorder = recorder
            started = Date()
        } catch {
            if let pending { try? FileManager.default.removeItem(at: pending) }
            pending = nil
            failure = "无法开始。\(error.localizedDescription)"
        }
    }

    private func stop() {
        guard let audioRecorder, let pending else { return }
        let finished = prompt
        audioRecorder.stop()
        self.audioRecorder = nil
        self.pending = nil
        started = nil
        do {
            try store.complete(pending, as: store.recording(finished, speaker: speaker))
            completed.insert(finished.id)
            status = "已保存 \(finished.id).wav"
            if let next = prompts.indices.dropFirst(selection + 1).first(where: { !completed.contains(prompts[$0].id) })
                ?? prompts.indices.first(where: { !completed.contains(prompts[$0].id) }) {
                selection = next
            } else {
                status += " · 全部录完"
            }
        } catch {
            // Preserve the pending WAV for recovery if the disk write failed.
            failure = "保存失败。\(error.localizedDescription) 临时文件保留在录音文件夹，可重录这一条。"
        }
    }

    private func permissionDenied() {
        failure = "请在「系统设置 → 隐私与安全性 → 麦克风」允许 Pomelo 评测录音，再点击开始。"
    }
}

private struct RecorderView: View {
    @StateObject var recorder: Recorder

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("ASR 评测录音").font(.title2.bold())
                Spacer()
                Stepper("说话人 \(recorder.speaker)", value: $recorder.speaker, in: 1...99)
                    .fixedSize()
                    .disabled(recorder.isRecording || recorder.waitingForPermission)
                    .onChange(of: recorder.speaker) { _, _ in recorder.resume() }
                Button("打开录音文件夹") { recorder.reveal() }
            }

            ProgressView(value: Double(recorder.completed.count), total: Double(recorder.prompts.count)) {
                Text("已录 \(recorder.completed.count) / \(recorder.prompts.count)")
                    .monospacedDigit()
                    .font(.callout)
            }

            Divider()

            HStack {
                Text(recorder.prompt.id).font(.system(.callout, design: .monospaced))
                Text(recorder.prompt.scenario)
                Spacer()
                Picker("跳到", selection: Binding(get: { recorder.selection }, set: recorder.select)) {
                    ForEach(recorder.prompts.indices, id: \.self) { index in
                        let item = recorder.prompts[index]
                        Text(item.id + (recorder.completed.contains(item.id) ? " ✓" : "")).tag(index)
                    }
                }
                .fixedSize()
                .disabled(recorder.isRecording || recorder.waitingForPermission)
            }

            Text(recorder.prompt.instructions).foregroundStyle(.secondary)

            ScrollView {
                Text(recorder.prompt.text)
                    .font(.system(size: recorder.prompt.text.count > 220 ? 20 : 24))
                    .lineSpacing(8)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .frame(minHeight: recorder.prompt.text.count > 220 ? 326 : 132)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))

            if let failure = recorder.failure {
                Text(failure).foregroundStyle(.red)
            } else if let started = recorder.started {
                TimelineView(.periodic(from: started, by: 0.2)) { context in
                    let seconds = max(0, Int(context.date.timeIntervalSince(started)))
                    Label(String(format: "录音中  %d:%02d", seconds / 60, seconds % 60), systemImage: "record.circle")
                        .foregroundStyle(.red)
                        .monospacedDigit()
                }
            } else if recorder.waitingForPermission {
                Text("等待麦克风权限")
            } else {
                Text(recorder.status.isEmpty ? "录音保存在这台 Mac。" : recorder.status)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("上一条") { recorder.select(recorder.selection - 1) }
                    .disabled(recorder.selection == 0 || recorder.isRecording || recorder.waitingForPermission)
                Button("下一条") { recorder.select(recorder.selection + 1) }
                    .disabled(recorder.selection == recorder.prompts.count - 1 || recorder.isRecording || recorder.waitingForPermission)
                Button("试听这条") { recorder.play(recorder.prompt) }
                    .disabled(!recorder.hasTake || recorder.isRecording || recorder.waitingForPermission)
                Spacer()
                Button {
                    recorder.toggleRecording()
                } label: {
                    Label(recorder.isRecording ? "停录并保存" : recorder.hasTake ? "重录这条" : "开始录音",
                          systemImage: recorder.isRecording ? "stop.fill" : "mic.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.space, modifiers: [])
                .disabled(recorder.waitingForPermission)
            }
        }
        .padding(24)
        .frame(minWidth: 680, minHeight: 405)
        .onDisappear { recorder.close() }
    }
}

private struct RecorderApp: App {
    var body: some Scene {
        Window(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Pomelo 评测录音", id: "recorder") {
            let prefix = Bundle.main.object(forInfoDictionaryKey: "PomeloSamplePrefix") as? String ?? "S"
            let expectedCount = Bundle.main.object(forInfoDictionaryKey: "PomeloSampleCount") as? Int ?? 20
            if let resource = Bundle.main.url(forResource: "recording-script", withExtension: "md"),
               let prompts = try? Prompt.read(from: resource, prefix: prefix, expectedCount: expectedCount),
               let output = Bundle.main.object(forInfoDictionaryKey: "PomeloRecordingDirectory") as? String {
                RecorderView(recorder: Recorder(prompts: prompts, store: RecordingStore(root: URL(fileURLWithPath: output))))
            } else {
                ContentUnavailableView("无法载入录音稿", systemImage: "waveform.slash")
                    .frame(minWidth: 440, minHeight: 240)
            }
        }
        .defaultSize(width: 740, height: 450)
    }
}

@main
private enum Main {
    @MainActor static func main() throws {
        let args = CommandLine.arguments
        if args.count > 1, args[1] == "--self-test" {
            guard args.count == 5, let expectedCount = Int(args[4]) else { throw RecorderError.invalidPrompts }
            let prompts = try Prompt.read(from: URL(fileURLWithPath: args[2]), prefix: args[3], expectedCount: expectedCount)
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = RecordingStore(root: directory)
            let result = store.recording(prompts[0], speaker: 1)
            let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
            for frames: AVAudioFrameCount in [48, 96] {
                let pending = try store.temporaryRecording(speaker: 1)
                let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
                buffer.frameLength = frames
                if let samples = buffer.floatChannelData?[0] {
                    for index in 0..<Int(frames) { samples[index] = 0 }
                }
                do {
                    let file = try AVAudioFile(forWriting: pending, settings: format.settings)
                    try file.write(from: buffer)
                }
                try store.complete(pending, as: result)
                precondition(tryReadFrames(result) == Int64(frames))
            }
            precondition(store.completed(prompts, speaker: 1) == [prompts[0].id])
            precondition(store.completed(prompts, speaker: 2).isEmpty)
            print("\(prompts.count) prompts verified; WAV saves, replaces, and resumes in the correct speaker folder")
        } else {
            RecorderApp.main()
        }
    }

    private static func tryReadFrames(_ url: URL) -> Int64 {
        (try? AVAudioFile(forReading: url).length) ?? -1
    }
}
