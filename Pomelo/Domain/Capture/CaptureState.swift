import Foundation

struct CaptureShortcut: Codable, Equatable, Sendable {
  var schemaVersion = 1
  var keyCode: UInt32
  var modifiers: UInt32
  // Stable Carbon modifier values; Domain does not import platform frameworks.
  static let command: UInt32 = 1 << 8
  static let shift: UInt32 = 1 << 9
  static let option: UInt32 = 1 << 11
  static let control: UInt32 = 1 << 12
  static let `default` = Self(keyCode: 12, modifiers: control)
  var isValid: Bool {
    schemaVersion == 1 && keyCode < 128
      && ![54, 55, 56, 57, 58, 59, 60, 61, 62, 63].contains(keyCode)
      && modifiers & (Self.command | Self.option | Self.control) != 0
      && modifiers & ~(Self.command | Self.shift | Self.option | Self.control) == 0
  }
}

enum CaptureVoiceAvailability: Equatable, Sendable { case unavailable, needsConfiguration, ready }
enum CaptureInputPhase: Equatable, Sendable {
  case editing
  case recording(UUID)
  case transcribing(UUID)
  case sending(UUID)
}
enum CaptureRecordingMode: Sendable { case hold, continuous }

struct CaptureSendRequest: Equatable, Sendable {
  var id = UUID()
  var draftID: UUID
  var sourceRevision: UInt64
  var markdown: String
}

enum CaptureRecordingEvent: Sendable {
  case started(UUID)
  case partial(UUID, String)
  case final(UUID, String)
  case failed(UUID, String)
}

@MainActor
protocol CaptureDeliveryAdapter: AnyObject {
  func send(_ request: CaptureSendRequest) async throws
}

@MainActor
protocol CaptureRecordingAdapter: AnyObject {
  var availability: CaptureVoiceAvailability { get }
  var onEvent: ((CaptureRecordingEvent) -> Void)? { get set }
  func start(id: UUID, mode: CaptureRecordingMode) throws
  func stop(id: UUID)
  func discard(id: UUID)
}
