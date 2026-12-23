import AppKit
import ApplicationServices
import simd

// MARK: - Actions

@MainActor
enum Performer {
  #if VERIFY
    static var events = [[Int]]()
  #endif
  #if VERIFY
  static var fail = false
  #endif
  // Prepare both edges before posting. CGEvent.post has no delivery receipt.
  static func begin(_ action: Action) -> (() -> Void)? {
    guard case .key(let combo) = action else {
      Panel.shared.status = "不支持此动作"
      return nil
    }
    #if VERIFY
    guard !fail else { Panel.shared.status = "未投递 · 模拟失败"; return nil }
    let pair = [Int(combo.keyCode), Int(combo.modifiers)]
    events.append(pair + [1])
    return { events.append(pair + [0]) }
    #else
    guard AXIsProcessTrusted(),
      let down = event(combo, down: true), let up = event(combo, down: false)
    else { Panel.shared.status = "未投递 · 权限或按键事件不可用"; return nil }
    down.post(tap: .cghidEventTap)
    return { up.post(tap: .cghidEventTap) }
    #endif
  }
  #if !VERIFY
  private static func event(_ combo: KeyCombo, down: Bool) -> CGEvent? {
      guard let event = CGEvent(keyboardEventSource: nil, virtualKey: combo.keyCode, keyDown: down)
      else { return nil }
      var flags = combo.eventFlags
      if let own = combo.modifierFlag {
        event.type = .flagsChanged
        if down { flags.insert(own) } else { flags = [] }
      }
      event.flags = flags
      return event
  }
  #endif

}
// MARK: - Gesture detection

@MainActor
final class Detector {
  private static var devices = [UInt: Detector]()
  static func device(_ id: UInt) -> Detector {
    if let d = devices[id] { return d }
    let d = Detector()
    devices[id] = d
    return d
  }
  static func cancelAll() {
    for d in devices.values { d.cancel() }
    ScrollGuard.shared.clearContacts()
  }
  static func disconnect() {
    cancelAll()
    devices.removeAll()
  }
  private var cancelled = false
  private var focus: Focus?
  private var stable = false
  private var partialLift = false
  private var previousTime: Double?
  func cancel() {
    let active = sessionStart != nil || cancelled
    reset()
    cancelled = active
  }
  func receive(_ n: Int, _ point: SIMD2<Float>, _ time: Double, age: Double, id: UInt) {
    guard age >= 0, age <= 0.15, time.isFinite, point.x.isFinite, point.y.isFinite,
      previousTime.map({ time >= $0 }) ?? true else {
      reset()
      cancelled = n != 0
      ScrollGuard.shared.drop(id)
      return
    }
    if cancelled {
      if n == 0 { cancelled = false }
      return
    }
    previousTime = time
    if n >= 3 && focus == nil {
      guard let target = Focus.current() else {
        reset()
        cancelled = true
        ScrollGuard.shared.drop(id)
        return
      }
      focus = target
    }
    ScrollGuard.shared.contact(n, Panel.shared, id: id)
    frame(fingers: n, centroid: point, time: time)
  }

  private let maxTapDuration = 0.6  // seconds from first touch to last lift
  /// Seconds of resting fingers before a hold starts. Above the minimum tap, so a tap still fits
  /// before a hold on the same finger count takes over.
  private var holdDelay: Double { Panel.shared.minimum + 0.15 }
  private let maxSwipeDuration = 1.0  // slower movements are drags, not swipes
  private let moveTolerance: Float = 0.03  // normalized trackpad units
  /// Normalized x spans the trackpad's width, which is about 1.5 times its height. Scaling x by
  /// this makes a 45° finger movement come out at 45°.
  private let aspect: Float = 1.5

  private var sessionStart: Double?
  private var maxFingers = 0
  private var anchor: SIMD2<Float>?
  private var last: SIMD2<Float>?
  private var reachedAt: Double?
  private var moved = false
  private var release: (() -> Void)?
  private var holdWatch: Task<Void, Never>?
  private func releaseHold() {
    holdWatch?.cancel()
    holdWatch = nil
    release?()
    release = nil
  }
  private var held = false

  private func frame(fingers n: Int, centroid: SIMD2<Float>, time t: Double) {
    let store = Panel.shared
    if release != nil && n != maxFingers { releaseHold() }
    if n > 0, sessionStart == nil {
      sessionStart = t
    }
    if n > maxFingers {
      stable = false
      partialLift = false
      maxFingers = n
      anchor = centroid
      reachedAt = t
    }
    if n < maxFingers { partialLift = true }
    if n == maxFingers, let anchor {
      if partialLift { cancel(); return }
      if let reachedAt, t - reachedAt >= 0.045 { stable = true }
      last = centroid
      if simd_distance(centroid, anchor) > moveTolerance { moved = true }
    }

    if n >= 3, stable, !held, n == maxFingers, !moved, let reachedAt, t - reachedAt >= holdDelay,
      let mapping = store.executable(Slot(n, "hold"))
    {
      held = true
      guard focus == Focus.current(), focus != nil else { return }
      release = Performer.begin(mapping.action)
      if release != nil {
        holdWatch = Task { [weak self] in
          while !Task.isCancelled {
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            guard let self, self.release != nil else { return }
            if self.focus != Focus.current() { self.cancel(); return }
          }
        }
        store.status = "已请求按下"
        store.observe(Slot(n, "hold"))
      }
    }

    guard n == 0, let start = sessionStart else { return }
    defer { reset() }
    let duration = t - start
    let delta = (last ?? .zero) - (anchor ?? .zero)
    guard stable, !held, maxFingers >= 3 else { return }

    let motion: Motion?
    if !moved {
      motion = (duration >= store.minimum && duration <= maxTapDuration) ? .tap : nil
    } else {
      if maxFingers == 3 && duration <= maxSwipeDuration && delta.y >= 0.165
        && abs(delta.x) * aspect < delta.y * 0.56
      {
        motion = .up
      } else {
        motion = duration <= maxSwipeDuration ? Motion.swipe([delta.x * aspect, delta.y]) : nil
      }
    }
    guard let motion, (3...5).contains(maxFingers) else { return }
    let slot = Slot(maxFingers, motion.rawValue)
    store.observe(slot)
    if let mapping = store.executable(slot) {
      ShortcutHUD.shared.dismiss()
      guard focus != nil, focus == Focus.current() else { return }
      guard let up = Performer.begin(mapping.action) else { return }
      up()
      if case .key(let combo) = mapping.action {
        store.status = "已请求投递 " + combo.label
        ShortcutHUD.shared.present(combo)
      }
    } else if store.binding(slot) != nil && !store.trusted {
      store.status = "未发送 · 请允许辅助功能"
    }
  }
  func reset() {
    releaseHold()
    stable = false
    partialLift = false
    previousTime = nil
    focus = nil
    sessionStart = nil
    maxFingers = 0
    anchor = nil
    last = nil
    reachedAt = nil
    moved = false
    held = false
  }
}

struct Focus: Equatable {
  #if VERIFY
  static var simulated: Focus? = Focus(pid: 1, window: 1)
  let pid: Int
  let window: Int
  @MainActor static func current() -> Focus? { simulated }
  #else
  let pid: pid_t
  let window: AXUIElement
  static func == (lhs: Focus, rhs: Focus) -> Bool {
    lhs.pid == rhs.pid && CFEqual(lhs.window, rhs.window)
  }
  @MainActor static func current() -> Focus? {
    guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.035)
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value) == .success,
      let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return Focus(pid: pid, window: value as! AXUIElement)
  }
  #endif
}
