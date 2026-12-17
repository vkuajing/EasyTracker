import AppKit
import ApplicationServices
import simd

// MARK: - Actions

@MainActor
enum Performer {
  #if VERIFY
    static var events = [[Int]]()
  #endif
  /// Taps and swipes: run once.
  static func run(_ action: Action) {
    begin(action)
    end(action)
  }

  /// Holds: a key stays down until `end`. Other actions run once when the hold starts.
  static func begin(_ action: Action) {
    switch action {
    case .key(let combo): post(combo, down: true)
    case .shortcut, .open: break
    }
  }

  static func end(_ action: Action) {
    if case .key(let combo) = action { post(combo, down: false) }
  }

  private static func post(_ combo: KeyCombo, down: Bool) {
    #if VERIFY
      events.append([Int(combo.keyCode), Int(combo.modifiers), down ? 1 : 0])
    #else
      guard let event = CGEvent(keyboardEventSource: nil, virtualKey: combo.keyCode, keyDown: down)
      else { return }
      var flags = combo.eventFlags
      if let own = combo.modifierFlag {
        event.type = .flagsChanged
        if down { flags.insert(own) } else { flags = [] }
      }
      event.flags = flags
      event.post(tap: .cghidEventTap)
    #endif
  }

}
// MARK: - Gesture detection

@MainActor
final class Detector {
  static let shared = Detector()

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
  private var holding: Mapping?
  private var held = false

  func frame(fingers n: Int, centroid: SIMD2<Float>, time t: Double) {
    let store = Panel.shared
    ScrollGuard.shared.contact(n, store)

    if n > 0, sessionStart == nil {
      sessionStart = t
    }
    if n > maxFingers {
      maxFingers = n
      anchor = centroid
      reachedAt = t
    }
    if n == maxFingers, let anchor {
      last = centroid
      if simd_distance(centroid, anchor) > moveTolerance { moved = true }
    }

    if holding == nil, !held, n == maxFingers, !moved, let reachedAt, t - reachedAt >= holdDelay,
      let mapping = store.executable(Slot(n, "hold"))
    {
      holding = mapping
      held = true
      Performer.begin(mapping.action)
      store.observe(Slot(n, "hold"))
    } else if let mapping = holding, n < mapping.trigger.fingers {
      holding = nil
      Performer.end(mapping.action)
    }

    guard n == 0, let start = sessionStart else { return }
    defer { reset() }
    let duration = t - start
    let delta = (last ?? .zero) - (anchor ?? .zero)
    guard !held else { return }

    let motion: Motion?
    if !moved {
      motion = (store.minimum...maxTapDuration).contains(duration) ? .tap : nil
    } else {
      if maxFingers == 3 && duration <= maxSwipeDuration && delta.y >= 0.165
        && abs(delta.x) * aspect < delta.y * 0.56
      {
        motion = .up
      } else {
        motion = duration <= maxSwipeDuration ? Motion.swipe([delta.x * aspect, delta.y]) : nil
      }
    }
    guard let motion, (2...5).contains(maxFingers) else { return }
    let slot = Slot(maxFingers, motion.rawValue)
    store.observe(slot)
    if let mapping = store.executable(slot) {
      ShortcutHUD.shared.dismiss()
      Performer.run(mapping.action)
      if case .key(let combo) = mapping.action {
        store.status = "已发送 " + combo.label
        ShortcutHUD.shared.present(combo)
      }
    } else if store.binding(slot) != nil && !store.trusted {
      store.status = "未发送 · 请允许辅助功能"
    }
  }
  func reset() {
    if let holding { Performer.end(holding.action) }
    sessionStart = nil
    maxFingers = 0
    anchor = nil
    last = nil
    reachedAt = nil
    moved = false
    holding = nil
    held = false
  }
}
