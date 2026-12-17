import AppKit

// A three-finger binding can coexist with macOS emitting two-finger scroll events.
// Limit interception to continuous scrolling on the bound axis, including its tail.
struct ScrollGate {
  var peak = 0, untilTime = 0.0
  var horizontal = false, vertical = false
  var swallowed = false
  mutating func contact(_ n: Int, _ now: Double) {
    if n == 0 {
      if peak == 3 { untilTime = now + 0.13 }
      peak = 0
    } else {
      if peak == 0 {
        untilTime = 0
        swallowed = false
        horizontal = false
        vertical = false
      }
      peak = max(n, peak)
      if peak > 3 { swallowed = false }
    }
  }
  mutating func blocks(x: Double, y: Double, momentum: Bool, now: Double) -> Bool {
    if momentum { return swallowed && now < untilTime + 1.2 }
    guard peak == 3 || (peak == 0 && now < untilTime) else { return false }
    if x == 0 && y == 0 { return swallowed }
    let suppress = abs(x) > abs(y) ? horizontal : vertical
    if suppress { swallowed = true }
    return suppress
  }
}
@MainActor final class ScrollGuard {
  static let shared = ScrollGuard()
  var gate = ScrollGate()
  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  func update(_ panel: Panel) {
    if !panel.running {
      if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
      gate = ScrollGate()
      panel.filterReady = false
      return
    }
    if tap == nil {
      let mask = CGEventMask(1) << CGEventType.scrollWheel.rawValue
      tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: mask,
        callback: { _, type, e, _ in
          let blocked = MainActor.assumeIsolated { ScrollGuard.shared.handle(type, e) }
          return blocked ? nil : Unmanaged.passUnretained(e)
        }, userInfo: nil)
      if let tap {
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
      }
    }
    if let tap {
      CGEvent.tapEnable(tap: tap, enable: true)
      panel.filterReady = CGEvent.tapIsEnabled(tap: tap)
    }
  }
  func handle(_ type: CGEventType, _ e: CGEvent) -> Bool {
    guard type == .scrollWheel else {
      update(Panel.shared)
      return false
    }
    guard e.getIntegerValueField(.scrollWheelEventIsContinuous) != 0 else { return false }
    return gate.blocks(
      x: e.getDoubleValueField(.scrollWheelEventPointDeltaAxis2),
      y: e.getDoubleValueField(.scrollWheelEventPointDeltaAxis1),
      momentum: e.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0,
      now: ProcessInfo.processInfo.systemUptime)
  }
  func contact(_ n: Int, _ p: Panel) {
    let old = gate.peak
    gate.contact(n, ProcessInfo.processInfo.systemUptime)
    if gate.peak == 3 && old != 3 {
      gate.horizontal =
        p.executable(Slot(3, "left")) != nil || p.executable(Slot(3, "right")) != nil
      gate.vertical = p.executable(Slot(3, "up")) != nil && p.executable(Slot(3, "down")) != nil
    }
  }
}
