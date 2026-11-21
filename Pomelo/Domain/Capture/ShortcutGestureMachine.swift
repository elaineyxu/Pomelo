import Foundation

struct ShortcutGestureMachine: Sendable {
  enum Intent: Equatable { case toggle, startHold, startContinuous, stop }
  struct Timing: Sendable {
    var doublePress: TimeInterval = 0.25
    var hold: TimeInterval = 0.35
  }
  private enum State: Sendable {
    case idle
    case firstDown(TimeInterval)
    case waiting(TimeInterval)
    case secondDown(TimeInterval)
    case holding, consumed
  }
  var timing = Timing()
  private var state: State = .idle
  private(set) var isDown = false

  var deadline: TimeInterval? {
    switch state {
    case .firstDown(let t), .secondDown(let t): t + timing.hold
    case .waiting(let t): t + timing.doublePress
    default: nil
    }
  }

  mutating func press(at time: TimeInterval, recording: Bool = false) -> [Intent] {
    guard !isDown else { return [] }
    let output = advance(to: time)
    isDown = true
    if recording {
      state = .consumed
      return output + [.stop]
    }
    if case .waiting = state { state = .secondDown(time) } else { state = .firstDown(time) }
    return output
  }

  mutating func release(at time: TimeInterval) -> [Intent] {
    guard isDown else { return [] }
    let output = advance(to: time)
    isDown = false
    switch state {
    case .firstDown: state = .waiting(time)
    case .secondDown:
      state = .idle
      return output + [.startContinuous]
    case .holding:
      state = .idle
      return output + [.stop]
    default: state = .idle
    }
    return output
  }

  mutating func advance(to time: TimeInterval) -> [Intent] {
    guard let deadline, time >= deadline else { return [] }
    switch state {
    case .waiting:
      state = .idle
      return [.toggle]
    case .firstDown, .secondDown:
      state = .holding
      return [.startHold]
    default: return []
    }
  }

  mutating func reset() {
    state = .idle
    isDown = false
  }
  mutating func rejectRecording() { state = isDown ? .consumed : .idle }
}
