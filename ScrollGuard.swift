import AppKit

// A three-finger binding can coexist with macOS emitting two-finger scroll events.
// Limit interception to continuous scrolling on the bound axis, including its tail.
struct ScrollGate {
  var peak = 0, untilTime = 0.0
  var directions = Set<String>()
  var swallowed = false
  mutating func contact(_ n: Int, _ now: Double) {
    if n == 0 {
      if peak == 3 { untilTime = now + 0.13 }
      peak = 0
    } else {
      if peak == 0 {
        untilTime = 0
        swallowed = false
        directions.removeAll()
      }
      peak = max(n, peak)
      if peak > 3 { swallowed = false }
    }
  }
  mutating func blocks(x: Double, y: Double, momentum: Bool, now: Double) -> Bool {
    if momentum {
      guard swallowed && now < untilTime + 1.2 else { return false }
    } else if peak != 3 && !(peak == 0 && now < untilTime) { return false }
    if x == 0 && y == 0 { return swallowed }
    let direction = abs(x) > abs(y) ? (x < 0 ? "left" : "right") : (y > 0 ? "up" : "down")
    let suppress = directions.contains(direction)
    if suppress { swallowed = true }
    return suppress
  }
}
// Keep the backoff across short-lived successes, including immediate OS disable events.
struct RetryDelay {
  private var delay = 5.0
  private var next = 0.0
  private var stableSince: Double?
  func due(_ now: Double) -> Bool { now >= next }
  mutating func failed(_ now: Double) {
    stableSince = nil
    next = now + delay
    delay = min(60, delay * 2)
  }
  mutating func succeeded(_ now: Double) {
    if let start = stableSince {
      if now - start >= 30 { delay = 5 }
    } else { stableSince = now }
  }
}

@MainActor final class ScrollGuard {
  static let shared = ScrollGuard()
  private var gates = [UInt: ScrollGate]()
  func clearContacts() { gates.removeAll() }
  func drop(_ id: UInt) { gates[id] = nil }
  private(set) var creations = 0
  private(set) var disables = 0
  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var retry = RetryDelay()
  private var disabled = false
  #if VERIFY
  var attempts = 0
  var simulatedTap = false
  #endif

  private func releaseTap(_ panel: Panel) {
    if let source { CFRunLoopSourceInvalidate(source) }
    if let tap { CFMachPortInvalidate(tap) }
    source = nil
    tap = nil
    disabled = false
    clearContacts()
    if panel.filterReady { panel.filterReady = false }
  }
  func stop(_ panel: Panel) {
    releaseTap(panel)
    retry = RetryDelay()
  }
  func update(_ panel: Panel, now: Double) {
    guard panel.running, panel.filterEnabled else { stop(panel); return }
    if panel.filterReady {
      if !disabled && enabled {
        retry.succeeded(now)
        return
      }
      releaseTap(panel)
      retry.failed(now)
      return
    }
    guard retry.due(now) else { return }
    disabled = false
    creations += 1
    #if VERIFY
    attempts += 1
    #else
    let mask = CGEventMask(1) << CGEventType.scrollWheel.rawValue
    tap = CGEvent.tapCreate(
      tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
      eventsOfInterest: mask,
      callback: { _, type, e, _ in
        let blocked = MainActor.assumeIsolated { ScrollGuard.shared.handle(type, e) }
        return blocked ? nil : Unmanaged.passUnretained(e)
      }, userInfo: nil)
    if let tap, let runSource = CFMachPortCreateRunLoopSource(nil, tap, 0) {
      source = runSource
      CFRunLoopAddSource(CFRunLoopGetMain(), runSource, .commonModes)
      if !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
    }
    #endif
    if enabled {
      panel.filterReady = true
      retry.succeeded(now)
    } else {
      releaseTap(panel)
      retry.failed(now)
    }
  }
  private var enabled: Bool {
    #if VERIFY
    return simulatedTap
    #else
    guard let tap, source != nil, CFMachPortIsValid(tap) else { return false }
    return CGEvent.tapIsEnabled(tap: tap)
    #endif
  }
  // Never touch the port or publish UI state from a disable notification.
  func notify(_ type: CGEventType) {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { disabled = true; disables += 1 }
  }
  func handle(_ type: CGEventType, _ e: CGEvent) -> Bool {
    guard type == .scrollWheel else {
      notify(type)
      return false
    }
    guard !disabled else { return false }
    guard e.getIntegerValueField(.scrollWheelEventIsContinuous) != 0 else { return false }
    // A CG scroll event lacks the Multitouch device token. Fail open on ambiguity.
    let now = ProcessInfo.processInfo.systemUptime
    let active = gates.keys.filter { gates[$0]!.peak > 0 }
    let candidates = active.isEmpty ? gates.keys.filter { now < gates[$0]!.untilTime + 1.2 } : active
    guard candidates.count == 1, let id = candidates.first, let event = NSEvent(cgEvent: e) else { return false }
    let sign = event.isDirectionInvertedFromDevice ? -1.0 : 1.0
    return gates[id]!.blocks(x: sign * event.scrollingDeltaX, y: sign * event.scrollingDeltaY,
      momentum: event.momentumPhase != [], now: now)
  }
  func contact(_ n: Int, _ p: Panel, id: UInt) {
    guard p.filterEnabled else { return }
    let old = gates[id]?.peak
    gates[id, default: ScrollGate()].contact(n, ProcessInfo.processInfo.systemUptime)
    if gates[id]?.peak == 3 && old != 3 {
      gates[id]?.directions = Set(["left", "right", "up", "down"].filter {
        p.executable(Slot(3, $0)) != nil
      })
    }
  }
}
